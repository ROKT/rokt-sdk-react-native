#!/usr/bin/env bash

# Every guard function below is called as an if or ! condition on purpose: each one checks its own
# commands and returns its result explicitly, so it does not rely on set -e inside the function.
# shellcheck disable=SC2310
set -euo pipefail

# Enforces branch protection and maintenance-branch ordering guards for Release – Draft and
# Release – Publish so an unprotected maintenance/<major>.x branch cannot publish to npm and a new
# major cannot be drafted or published from main before the previous major's maintenance branch
# exists and is protected.

parse_major() {
	local version="$1"

	if [[ ${version} =~ ^([0-9]+)\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]]; then
		printf '%s\n' "${BASH_REMATCH[1]}"
		return 0
	fi

	return 1
}

is_branch_protected() {
	local branch="$1"
	local err_file err_text protected

	: "${GITHUB_REPOSITORY:?}" "${GH_TOKEN:?}"
	err_file="$(mktemp)" || return 2
	if ! protected="$(gh api "repos/${GITHUB_REPOSITORY}/branches/${branch}" --jq '.protected' 2>"${err_file}")"; then
		if grep -q '404' "${err_file}"; then
			rm -f "${err_file}"
			return 1
		fi
		err_text="$(tr '\n' ' ' <"${err_file}")"
		printf '::error::Failed to query branch protection for %s: %s\n' "${branch}" "${err_text}" >&2
		rm -f "${err_file}"
		return 2
	fi
	rm -f "${err_file}"
	[[ ${protected} == 'true' ]]
}

check_draft_guard() {
	local ref_name="$1"
	local bump_type="$2"
	local current_version="$3"
	local npm_latest="${4:-}"
	local current_major branch_major npm_major

	if ! current_major="$(parse_major "${current_version}")"; then
		printf '::error::VERSION is not a semantic version: %s\n' "${current_version}" >&2
		return 1
	fi

	case "${bump_type}" in
	patch | minor | major) ;;
	*)
		printf '::error::Unsupported bump-type: %s\n' "${bump_type}" >&2
		return 1
		;;
	esac

	if [[ ${ref_name} == 'main' ]]; then
		if ! is_branch_protected 'main'; then
			printf '::error::Branch main must be protected before drafting a release\n' >&2
			return 1
		fi

		if [[ ${bump_type} == 'major' ]]; then
			if ! is_branch_protected "maintenance/${current_major}.x"; then
				printf '::error::maintenance/%s.x must be created and protected before drafting a major release from main\n' "${current_major}" >&2
				return 1
			fi

			if [[ -z ${npm_latest} ]] || ! npm_major="$(parse_major "${npm_latest}")"; then
				printf '::error::Unable to determine npm latest version (%s) before drafting a major release\n' "${npm_latest}" >&2
				return 1
			fi
			if ((npm_major < current_major)) && ! is_branch_protected "maintenance/${npm_major}.x"; then
				printf '::error::maintenance/%s.x must be created and protected before drafting a new major release\n' "${npm_major}" >&2
				return 1
			fi
		fi

		return 0
	fi

	if [[ ${ref_name} =~ ^maintenance/([0-9]+)\.x$ ]]; then
		branch_major="${BASH_REMATCH[1]}"

		if [[ ${bump_type} == 'major' ]]; then
			printf '::error::Major releases can only be drafted from main\n' >&2
			return 1
		fi

		if [[ ${branch_major} != "${current_major}" ]]; then
			printf '::error::Branch %s cannot draft from VERSION %s\n' "${ref_name}" "${current_version}" >&2
			return 1
		fi

		if ! is_branch_protected "${ref_name}"; then
			printf '::error::Branch %s must be created and protected before drafting a release\n' "${ref_name}" >&2
			return 1
		fi

		return 0
	fi

	printf '::error::Draft releases from main or maintenance/<major>.x, not %s\n' "${ref_name}" >&2
	return 1
}

check_publish_guard() {
	local ref_name="$1"
	local version="$2"
	local prev_version="${3:-}"
	local main_version="${4:-}"
	local npm_latest="${5:-}"
	local major branch_major prev_major main_major npm_major

	if ! major="$(parse_major "${version}")"; then
		printf '::error::VERSION is not a semantic version: %s\n' "${version}" >&2
		return 1
	fi

	if [[ ${ref_name} == 'main' ]]; then
		if ! is_branch_protected 'main'; then
			printf '::error::Branch main must be protected before publishing a release\n' >&2
			return 1
		fi

		if [[ -z ${prev_version} ]] || ! prev_major="$(parse_major "${prev_version}")"; then
			printf '::error::Unable to determine previous VERSION (%s) before publishing from main\n' "${prev_version}" >&2
			return 1
		fi
		if ((prev_major < major)) && ! is_branch_protected "maintenance/${prev_major}.x"; then
			printf '::error::maintenance/%s.x must be created and protected before publishing major %s from main\n' "${prev_major}" "${major}" >&2
			return 1
		fi

		if [[ -z ${npm_latest} ]] || ! npm_major="$(parse_major "${npm_latest}")"; then
			printf '::error::Unable to determine npm latest version (%s) before publishing from main\n' "${npm_latest}" >&2
			return 1
		fi
		if ((npm_major < major)) && ! is_branch_protected "maintenance/${npm_major}.x"; then
			printf '::error::maintenance/%s.x must be created and protected before publishing major %s from main\n' "${npm_major}" "${major}" >&2
			return 1
		fi

		return 0
	fi

	if [[ ${ref_name} =~ ^maintenance/([0-9]+)\.x$ ]]; then
		branch_major="${BASH_REMATCH[1]}"

		if [[ ${branch_major} != "${major}" ]]; then
			printf '::error::Branch %s cannot publish version %s\n' "${ref_name}" "${version}" >&2
			return 1
		fi

		if [[ -z ${main_version} ]] || ! main_major="$(parse_major "${main_version}")"; then
			printf '::error::Unable to determine main VERSION (%s) before publishing from %s\n' "${main_version}" "${ref_name}" >&2
			return 1
		fi
		if ((branch_major > main_major)); then
			printf '::error::Maintenance branch %s cannot publish ahead of main (%s)\n' "${ref_name}" "${main_version}" >&2
			return 1
		fi

		if ! is_branch_protected "${ref_name}"; then
			printf '::error::Branch %s must be created and protected before publishing to npm\n' "${ref_name}" >&2
			return 1
		fi

		return 0
	fi

	printf '::error::Publish releases only from main or maintenance/<major>.x, not %s\n' "${ref_name}" >&2
	return 1
}

main() {
	local mode="${1:-}"
	local ref_name="${REF_NAME:?}"
	local version prev_version main_version npm_latest bump_type

	version="${CURRENT_VERSION:-$(head -n 1 VERSION)}"

	case "${mode}" in
	draft)
		bump_type="${BUMP_TYPE:?}"
		npm_latest="${NPM_LATEST:-$(npm view @rokt/react-native-sdk dist-tags.latest 2>/dev/null || true)}"
		check_draft_guard "${ref_name}" "${bump_type}" "${version}" "${npm_latest}"
		;;
	publish)
		prev_version="${PREV_VERSION:-$(git show HEAD~1:VERSION 2>/dev/null | head -n 1 || true)}"
		main_version="${MAIN_VERSION:-}"
		if [[ -z ${main_version} && ${ref_name} != 'main' ]]; then
			git fetch origin main --depth=1 >/dev/null 2>&1 || true
			main_version="$(git show origin/main:VERSION 2>/dev/null | head -n 1 || true)"
		fi
		npm_latest="${NPM_LATEST:-}"
		if [[ -z ${npm_latest} && ${ref_name} == 'main' ]]; then
			npm_latest="$(npm view @rokt/react-native-sdk dist-tags.latest 2>/dev/null || true)"
		fi
		check_publish_guard "${ref_name}" "${version}" "${prev_version}" "${main_version}" "${npm_latest}"
		;;
	*)
		printf 'Usage: %s <draft|publish>\n' "$0" >&2
		return 1
		;;
	esac
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
	main "$@"
fi
