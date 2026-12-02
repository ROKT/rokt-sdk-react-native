#!/usr/bin/env bash

set -euo pipefail

script_directory="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${script_directory}/release-guard.sh"

check_count=0
protected_branches=""

is_branch_protected() {
	local branch="$1"
	local entry

	for entry in ${protected_branches}; do
		if [[ ${entry} == "${branch}" ]]; then
			return 0
		fi
	done

	return 1
}

assert_draft() {
	local description="$1"
	local expected="$2"
	local branches="$3"
	shift 3
	local actual='pass'

	protected_branches="${branches}"
	# shellcheck disable=SC2310 # failing guard is an expected outcome here, recorded as 'fail'
	if ! check_draft_guard "$@" 2>/dev/null; then
		actual='fail'
	fi

	check_count=$((check_count + 1))
	if [[ ${actual} != "${expected}" ]]; then
		printf 'not ok  %s: expected %s, got %s\n' "${description}" "${expected}" "${actual}" >&2
		exit 1
	fi

	printf 'ok  %s -> %s\n' "${description}" "${actual}"
}

assert_publish() {
	local description="$1"
	local expected="$2"
	local branches="$3"
	shift 3
	local actual='pass'

	protected_branches="${branches}"
	# shellcheck disable=SC2310 # failing guard is an expected outcome here, recorded as 'fail'
	if ! check_publish_guard "$@" 2>/dev/null; then
		actual='fail'
	fi

	check_count=$((check_count + 1))
	if [[ ${actual} != "${expected}" ]]; then
		printf 'not ok  %s: expected %s, got %s\n' "${description}" "${expected}" "${actual}" >&2
		exit 1
	fi

	printf 'ok  %s -> %s\n' "${description}" "${actual}"
}

# Draft guard checks
assert_draft 'draft patch on protected main' 'pass' 'main' 'main' 'patch' '6.0.0' '6.0.0'
assert_draft 'draft minor on protected main' 'pass' 'main' 'main' 'minor' '6.0.0' '6.0.0'
assert_draft 'draft major on main fails when maintenance branch missing or unprotected' 'fail' 'main' 'main' 'major' '6.0.0' '6.0.0'
assert_draft 'draft major on main passes when maintenance branch is protected' 'pass' 'main maintenance/6.x' 'main' 'major' '6.0.0' '6.0.0'
assert_draft 'draft patch on unprotected main fails' 'fail' '' 'main' 'patch' '6.0.0' '6.0.0'
assert_draft 'draft patch on protected maintenance branch' 'pass' 'main maintenance/6.x' 'maintenance/6.x' 'patch' '6.0.1' '6.0.1'
assert_draft 'draft patch on unprotected maintenance branch fails' 'fail' 'main' 'maintenance/6.x' 'patch' '6.0.1' '6.0.1'
assert_draft 'draft major on maintenance branch fails' 'fail' 'main maintenance/6.x' 'maintenance/6.x' 'major' '6.0.1' '6.0.1'
assert_draft 'draft on mismatched maintenance branch fails' 'fail' 'main maintenance/5.x' 'maintenance/5.x' 'patch' '6.0.0' '6.0.0'
assert_draft 'draft on feature branch fails' 'fail' 'main feature/foo' 'feature/foo' 'patch' '6.0.0' '6.0.0'

# Publish guard checks
assert_publish 'publish patch on protected main' 'pass' 'main' 'main' '6.0.1' '6.0.0' '6.0.1' '6.0.0'
assert_publish 'publish on unprotected main fails' 'fail' '' 'main' '6.0.1' '6.0.0' '6.0.1' '6.0.0'
assert_publish 'publish new major from main fails when previous maintenance branch unprotected' 'fail' 'main' 'main' '7.0.0' '6.1.0' '7.0.0' '6.1.0'
assert_publish 'publish new major from main fails when npm latest major maintenance branch unprotected' 'fail' 'main' 'main' '7.0.0' '7.0.0-beta.1' '7.0.0' '6.1.0'
assert_publish 'publish new major from main passes when previous maintenance branch is protected' 'pass' 'main maintenance/6.x' 'main' '7.0.0' '6.1.0' '7.0.0' '6.1.0'
assert_publish 'publish on protected maintenance branch' 'pass' 'main maintenance/6.x' 'maintenance/6.x' '6.0.1' '6.0.0' '7.0.0' '7.0.0'
assert_publish 'publish on unprotected maintenance branch fails' 'fail' 'main' 'maintenance/6.x' '6.0.1' '6.0.0' '7.0.0' '7.0.0'
assert_publish 'publish on maintenance branch ahead of main fails' 'fail' 'main maintenance/7.x' 'maintenance/7.x' '7.0.0' '6.0.0' '6.1.0' '6.1.0'
assert_publish 'publish on mismatched maintenance branch fails' 'fail' 'main maintenance/5.x' 'maintenance/5.x' '6.0.1' '6.0.0' '6.0.1' '6.0.0'
assert_publish 'publish on arbitrary branch fails' 'fail' 'main maintenance/foo' 'maintenance/foo' '6.0.1' '6.0.0' '6.0.1' '6.0.0'
assert_publish 'publish on main fails when prev_version is empty' 'fail' 'main' 'main' '6.0.1' '' '6.0.1' '6.0.0'
assert_publish 'publish on main fails when npm_latest is empty' 'fail' 'main' 'main' '6.0.1' '6.0.0' '6.0.1' ''
assert_publish 'publish on maintenance branch fails when main_version is empty' 'fail' 'main maintenance/6.x' 'maintenance/6.x' '6.0.1' '6.0.0' '' '6.0.0'
assert_draft 'draft major on main fails when npm_latest is empty' 'fail' 'main maintenance/6.x' 'main' 'major' '6.0.0' ''

# main() argument order and env wiring checks
protected_branches='main'
# shellcheck disable=SC2310 # the guard's result is the outcome under test here
if ! REF_NAME='main' CURRENT_VERSION='6.0.0' BUMP_TYPE='patch' NPM_LATEST='6.0.0' main draft 2>/dev/null; then
	printf 'not ok  main draft wiring failed\n' >&2
	exit 1
fi
check_count=$((check_count + 1))
printf 'ok  main draft wiring -> pass\n'

# shellcheck disable=SC2310 # the guard's result is the outcome under test here
if ! REF_NAME='main' CURRENT_VERSION='6.0.1' PREV_VERSION='6.0.0' NPM_LATEST='6.0.0' main publish 2>/dev/null; then
	printf 'not ok  main publish wiring failed\n' >&2
	exit 1
fi
check_count=$((check_count + 1))
printf 'ok  main publish wiring -> pass\n'

# is_branch_protected gh api error mapping checks
unset -f is_branch_protected
source "${script_directory}/release-guard.sh"
gh() {
	if [[ $2 == *'branches/err500' ]]; then
		printf 'HTTP 502 Bad Gateway\n' >&2
		return 1
	fi
	if [[ $2 == *'branches/missing' ]]; then
		printf 'gh: Not Found (HTTP 404)\n' >&2
		return 1
	fi
	printf 'true\n'
}
export GITHUB_REPOSITORY='ROKT/rokt-sdk-react-native'
export GH_TOKEN='test-token'
# shellcheck disable=SC2310 # the guard's result is the outcome under test here
if ! is_branch_protected 'main'; then
	printf 'not ok  is_branch_protected true case failed\n' >&2
	exit 1
fi
check_count=$((check_count + 1))
printf 'ok  is_branch_protected true -> pass\n'

# shellcheck disable=SC2310 # the guard's result is the outcome under test here
err_msg="$(is_branch_protected 'err500' 2>&1 || true)"
if [[ ${err_msg} != *'HTTP 502 Bad Gateway'* ]]; then
	printf 'not ok  is_branch_protected 502 error not surfaced: %s\n' "${err_msg}" >&2
	exit 1
fi
check_count=$((check_count + 1))
printf 'ok  is_branch_protected surfaces API errors -> pass\n'

# shellcheck disable=SC2310 # the guard's result is the outcome under test here
if is_branch_protected 'missing' 2>/dev/null; then
	printf 'not ok  is_branch_protected 404 should return non-zero\n' >&2
	exit 1
fi
check_count=$((check_count + 1))
printf 'ok  is_branch_protected 404 -> fail\n'

printf '\n%s checks, 0 failures\n' "${check_count}"
