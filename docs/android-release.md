# Spookyfolio Android Release

## Workflow

The Android release workflow is manually dispatched from GitHub Actions.

Inputs:

- `mode=qualify`: reserve a new Android build number, test, build and verify a
  signed universal APK. Leave both qualification inputs empty.
- `mode=verify`: retrieve and verify a previously qualified artifact
  without compilation, build number reservation or publication.
- `mode=publish`: promote a previously qualified artifact without compiling,
  testing the source again, signing again, or reserving another build number.
- `ref`: an existing remote branch or tag; `verify` also accepts an
  exact 40-character commit SHA reachable from `main`.
- `qualification_run_id`: the successful qualification run ID (verify/publish).
- `qualified_apk_sha256`: the SHA-256 of the APK tested on the device
  (verify/publish).
- `ios_qualification_run_id`: optional successful iOS qualification run ID,
  accepted in verification and publication modes only.
- `confirm_publication`: `false` for qualification and verification; explicitly `true` for
  publishing.

All modes require the selected commit to be reachable from `origin/main`.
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

The reservation job has `contents: write` to advance the counter; the
publication job has `contents: write` and `actions: read` to retrieve the
selected artifact. Preflight and signing/build jobs have only `contents: read`.
Signing secrets remain restricted to `android-signing` and are not required for
publication.

## Artifacts

The build produces a universal APK for:

- `armeabi-v7a`
- `arm64-v8a`
- `x86_64`

The artifact contains the APK, its SHA-256 checksum, a release manifest,
and release notes.

Qualification artifacts are retained for 14 days. The artifact name is
`spookyfolio-qualified-RUN_ID-RUN_ATTEMPT`. The job summary records the run ID,
attempt and manifest including the allocated build number and APK SHA-256.

Publication selects the artifact by its immutable ID from the successful
qualification attempt of this workflow on `main`. It validates the manifest,
package ID, version, commit, versionCode, signature, native architectures,
checksum and explicitly supplied device-tested APK SHA-256. It also checks that
the build number exceeds those of already published universal APKs. Expired,
missing or mismatched artifacts are rejected. The workflow never falls back to
rebuilding an APK during publication.

## Android build numbering

The semantic application version is read from `pubspec.yaml`. The `+39` build
suffix is a legacy fallback for uncontrolled Flutter builds; it is no longer
the authoritative number for maintained Android APKs. Do not edit that suffix
for each build.

All controlled local debug/release compilations and signed CI qualifications
reserve a monotonically increasing Android `versionCode` from the same
append-only Git branch, `build-state/android`. It contains only `last-build.txt`
and its reservation history. It must never be merged into `main`, deleted,
reset, or force-pushed. Protect the exact branch against deletion and
non-fast-forward updates. Do not require pull requests or source-code CI checks
for counter updates: both authenticated maintainers and the reservation job
must be allowed to perform fast-forward pushes. Keep a backup of this state.

Initialize the counter exactly once, after confirming the largest previously
issued versionCode. For the 0.5.0 transition that value is 39. From the trusted
pipeline source checkout, after explicit approval and with Git authentication
configured:

```bash
git remote -v
python3 scripts/reserve-android-build.py --initialize 39
```

The initial commit records the last used number, not the next one. If the
branch exists or an initialization outcome is ambiguous, inspect it; do not
reinitialize it. If the counter is missing, controlled builds fail closed. Do
not restore an older counter value. The next reservation after 39 is 40.

A number is consumed as soon as the reservation succeeds. Failed builds or
failed qualification checks may therefore leave gaps. Every new controlled
APK build requires a new number, even with identical source or a different
build mode. Analysis, tests alone, reinstalling an APK and publication do not
reserve numbers. CI qualification retries must rerun all jobs, or start a new
workflow dispatch, to ensure a new number is allocated.

### Maintainer builds on Linux / WSL

Use the controlled script rather than raw `flutter build apk`:

```bash
./scripts/build-android.sh debug
```

For a locally signed release, supply the existing signing environment variables
and use `./scripts/build-android.sh release`. The required NDK version is
`28.2.13676358` with the current Flutter SDK; build tools are `36.0.0`.
Authenticate Git with the official repository before building. The build
script uses the shared counter; if GitHub is unavailable or the reservation
cannot be confirmed, it stops without compiling.

The default Gradle heap is 1536 MiB, with one worker, no parallel execution,
no persistent daemon, and in-process Kotlin compilation. On a larger machine,
set `SPOOKYFOLIO_GRADLE_HEAP_MB` for the individual build as appropriate.
Output is preserved in `dist/VERSION-BUILD-MODE/` with the allocated number,
APK checksum and local metadata. Debug APKs use the `.debug` application ID;
locally signed release builds are marked local-only and cannot be promoted by
this workflow.

Independent contributors without write access to the project's counter may
still build from source using Flutter's ordinary commands. These unmanaged
builds use the fallback or an independently chosen versionCode and are not
part of the project's centrally numbered artifact sequence.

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
5. Compute the SHA-256 of the actual installed/tested APK. After approval,
   dispatch `mode=publish`, `confirm_publication=true`, with the same tag,
   the qualification run ID and the tested APK SHA-256. The number in the
   artifact manifest is reused without a new reservation.
6. Approve the `android-production` environment deployment.
7. Verify the GitHub Release assets and confirm the published APK SHA-256 is
   identical to the device-tested SHA-256.

The qualification and publication dispatches use the same release workflow
on `main`, but run different jobs. Only qualification executes reservation,
Flutter analysis, tests and signing. Publication performs reference and
artifact verification, then uploads the original qualified files.

The workflow refuses an existing GitHub Release and never overwrites one.

## Coordinated Android and iOS publication

The experimental iOS workflow operates independently of Android
qualification. See [iOS release qualification](ios-release.md).

To publish both platforms:

1. Qualify Android using the normal release procedure.
2. Qualify iOS using the same existing version tag.
3. Test the exact qualified Android APK on a physical device.
4. Test the iOS simulator package on a compatible simulator.
5. Dispatch verification with the Android qualification run ID,
   tested APK SHA-256 and iOS qualification run ID.
6. After verification and explicit authorization, dispatch publication
   with the same inputs and the existing release tag.

The promotion workflow checks both iOS packages against the Android
release source commit and semantic version.

For coordinated publication, all seven release assets are uploaded
to a draft release. The workflow verifies asset names and sizes and
revalidates the remote tag before publishing the draft.

A failed upload may leave an unpublished draft. Inspect its assets
and provenance before retrying. Do not automatically delete, overwrite
or publish an incomplete draft.

Omitting the optional iOS run ID retains the existing Android-only
publication behavior. Providing an invalid iOS run ID causes the
operation to fail instead of silently publishing Android alone.

Android build numbering, APK signature verification and device-tested
APK approval remain mandatory and unchanged.

## Verification without publication

Dispatch the workflow with `mode=verify`, `confirm_publication=false`,
the original qualification run ID, the tested APK SHA-256, and the original
source commit SHA or an unchanged source reference.

Verification shares artifact selection, download, signature inspection,
manifest validation and checksum checks with publication. It skips release
tag validation and GitHub Release creation. The production environment gate
is retained, but no release is created and no build number is reserved.

This mode is also suitable for testing the promotion infrastructure against
a qualification artifact whose semantic version already has a public release.

## Recovery

If signing or verification fails, the workflow stops before publication.
If a qualification artifact expires, qualify again with a fresh build number
and test the new APK before authorizing promotion. If the counter is damaged
or unavailable, stop and inspect its Git history and all previously allocated
numbers before any recovery; never assume that the last public versionCode is
the highest allocated number.
Keep the original keystore and its password backed up independently of GitHub.
Losing the private key prevents signing compatible updates for installations
signed with the existing certificate.
