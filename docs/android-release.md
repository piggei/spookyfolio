# Spookyfolio Android Release

## Workflow

The Android release workflow is manually dispatched from GitHub Actions.

Inputs:

- `mode=qualify`: validate and build a signed universal APK.
- `mode=publish`: build the same artifact and publish it as a GitHub Release.
- `ref`: an existing remote branch or tag.
- `confirm_publication`: must be explicitly set to `true` for publishing.

Both modes require the selected commit to be reachable from `origin/main`.
Publishing additionally requires an existing tag matching the version in
`pubspec.yaml`, in the form `vX.Y.Z`.

The workflow never creates or moves Git tags.

The workflow definition itself must be dispatched from `main`. The selected
source reference is resolved separately and must be reachable from `main`.

## Signing

The release keystore is PKCS12 and must remain outside the repository.

Configure these GitHub Actions secrets:

- `SPOOKYFOLIO_KEYSTORE_BASE64`: Base64-encoded PKCS12 keystore.
- `SPOOKYFOLIO_KEYSTORE_PASSWORD`: keystore password.
- `SPOOKYFOLIO_KEY_ALIAS`: private key alias (`spookyfolio`).
- `SPOOKYFOLIO_KEY_PASSWORD`: private key password (required; currently equal
  to the PKCS12 keystore password).

The expected certificate SHA-256 is:

`4123c8817e23238caf8cda29d0477cdee68f27c86cedffa9910df503313b16c9`

The workflow checks this fingerprint before uploading the artifact.

Never commit the keystore, passwords, decoded keystore, or local signing
configuration.

## GitHub environments

Create two environments:

### android-signing

Configure all four signing secrets at environment level:

- `SPOOKYFOLIO_KEYSTORE_BASE64`
- `SPOOKYFOLIO_KEYSTORE_PASSWORD`
- `SPOOKYFOLIO_KEY_ALIAS`
- `SPOOKYFOLIO_KEY_PASSWORD`

Require reviewer approval before the build job can access the keystore.
Restrict deployment branches to `main`.

### android-production

Require reviewer approval before publishing a GitHub Release.
Restrict deployment branches to `main`.

The publish job has `contents: write`; preflight and build jobs have only
`contents: read`.

## Artifacts

The build produces a universal APK for:

- `armeabi-v7a`
- `arm64-v8a`
- `x86_64`

The artifact contains the APK, its SHA-256 checksum, a release manifest,
and release notes.

Qualification artifacts are retained for 14 days.

## Development builds and published releases

A locally compiled APK is not automatically a GitHub Release.

Development builds may be qualified and tested on Android devices before their source commits are merged. Such builds must not be described as published artifacts.

The release workflow operates on committed source revisions reachable from `main`. A qualification artifact is distinct from a published release.

When the source contains uncommitted changes, a local verification manifest may identify the current Git HEAD but does not uniquely identify the complete source used to build the APK.

Before public publication, the source must be committed, integrated, tagged and qualified through the controlled workflow.

## Manual release procedure

1. Merge the qualified source commits into `main`.
2. Create and push an annotated version tag, for example `v0.1.0`.
3. Dispatch `Spookyfolio Android Release` with `mode=qualify`,
   `confirm_publication=false`, and the tag.
4. Download and install the qualified artifact for device testing.
5. After approval, dispatch the workflow with `mode=publish`,
   `confirm_publication=true`, and the same tag.
6. Approve the `android-production` environment deployment.
7. Verify the GitHub Release assets and SHA-256 checksum.

The workflow refuses an existing GitHub Release and never overwrites one.

## Recovery

If signing or verification fails, the workflow stops before publication.
Keep the original keystore and its password backed up independently of GitHub.
Losing the private key prevents signing compatible updates for installations
signed with the existing certificate.
