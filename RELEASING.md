# Releasing

Releases are published to npm as `@rokt/react-native-sdk` by GitHub Actions. Nobody publishes from a
local machine.

## Release lines

| Branch              | Releases                          | npm dist-tag                                       |
| ------------------- | --------------------------------- | -------------------------------------------------- |
| `main`              | the current major                 | `latest` (`next` for a prerelease)                 |
| `maintenance/<N>.x` | patches and minors of major `<N>` | `maintenance-<N>.x`, or `latest` while it is newer |

A stable release takes `latest` only when it is newer than npm's current `latest`, so `latest` never
moves backwards. A maintenance release therefore takes `latest` until the next major ships; after
that it is published as `maintenance-<N>.x`. A release from `main` that is not newer than `latest`
fails instead of publishing. A prerelease never moves a stable tag: it is published as `next` from
`main` and as `maintenance-<N>.x-next` from a maintenance branch.

## Publishing a release

1. In Actions, run **Release – Draft** on `main` or on `maintenance/<N>.x`, and choose `patch`,
   `minor` or `major`. Major releases can only be drafted from `main`, and only after
   `maintenance/<N>.x` for the current major `<N>` exists and is protected. Both
   **Release – Draft** and **Release – Publish** verify that the target branch is protected and
   that `maintenance/<N>.x` is created and protected before a new major can be drafted or published.
2. The workflow opens a `release/<version>` pull request into the branch it ran on. That pull request
   bumps `VERSION` and the `package.json` versions, and adds the `CHANGELOG.md` entry generated from
   the commit history.
3. Review the changelog and merge the pull request.
4. The `VERSION` change on the branch starts **Release – Publish**. It builds the package, publishes
   that tarball to npm after checking its SHA-256, and creates the GitHub release and the
   `<version>` tag that the podspec points to. The iOS and Android sample app builds and tests run on
   every change before it merges, so the release does not run them again.

## Maintenance branches

- **Cutting one.** Before the first breaking change for the next major merges into `main`:
  1. Create `maintenance/<N>.x` from `main`, where `<N>` is the current major, and protect it like
     `main`.
  2. Add `maintenance/<N>.x` by its exact name to the deployment branches of the `npm-publish` and
     `release` environments (Settings › Environments). Without it, drafting and publishing from the
     branch fail. Do not add a pattern such as `maintenance/*`: any branch it matches could publish.
- **Fixes.** Open a pull request against the branch the fix is for. A fix that applies to both lines
  goes to each branch in its own pull request.
- **Installing.** Apps that stay on an older major pin a range, for example
  `npm install @rokt/react-native-sdk@^<N>.0.0`. The `maintenance-<N>.x` tag only exists once a
  maintenance release has shipped after the next major.
