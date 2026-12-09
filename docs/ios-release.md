# Spookyfolio iOS Release Qualification

## Scope

Android remains the primary supported platform.
iOS support is experimental.

The experimental iOS implementation has been compiled successfully
for devices and simulators. Connection to Ghostfolio and portfolio
navigation were tested on Revyl.

Physical device installation and signing renewal have not yet been
qualified.

## Workflow

The dedicated workflow is `.github/workflows/ios-release.yml`.

Dispatch it manually from `main`, specifying an existing version tag
in the form `vX.Y.Z`.

The workflow:

1. Validates the tag and resolves its exact source commit.
2. Requires the source commit to be reachable from `origin/main`.
3. Checks that the tag matches the semantic application version.
4. Installs the pinned Flutter SDK on a macOS runner.
5. Resolves locked dependencies and executes analysis and tests.
6. Builds and verifies the unsigned device application.
7. Packages the application as an IPA.
8. Builds and verifies the debug simulator application.
9. Uploads separate artifacts with checksums and provenance manifests.

The workflow has read-only repository permissions.
No Apple signing secrets are required.

It does not create tags or publish releases.

## Qualification command

After integrating and tagging the release:

    gh workflow run ios-release.yml \
      --repo piggei/spookyfolio \
      --ref main \
      -f ref=v0.5.2

Use the actual version tag for subsequent releases.

## Qualification artifacts

The workflow produces two artifacts:

- `spookyfolio-ios-device-RUN_ID-RUN_ATTEMPT`
- `spookyfolio-ios-simulator-RUN_ID-RUN_ATTEMPT`

The device artifact contains:

- `spookyfolio-ios-unsigned.ipa`
- `SHA256SUMS.txt`
- `ios-manifest.txt`

The simulator artifact contains:

- `spookyfolio-ios-simulator.zip`
- `SHA256SUMS.txt`
- `ios-manifest.txt`

Each manifest identifies the source commit, semantic version, tag,
workflow run, attempt, package filename and SHA-256.

Artifacts are retained for 14 days.

The Android build-number counter is not used by the iOS workflow.
The iOS build number follows the application source configuration.

## Promotion

Publication is coordinated through the existing Android release
workflow.

Supply the optional `ios_qualification_run_id` in verification
or publication mode.

The iOS promotion verifier checks:

- Trusted workflow and repository identity.
- Successful workflow execution dispatched from main.
- Workflow revision ancestry.
- Artifact identity and qualification attempt.
- Exact expected files and package integrity.
- Source commit, semantic version and tag.
- Application bundle identifier and executable.
- Bounded archive integrity, canonical paths, entry types and internal symlink
  resolution; simulator AppleDouble metadata must refer to the application.
- Regular executable Runner and 64-bit Mach-O headers, architecture and
  LC_BUILD_VERSION platform for every slice, independently of plist metadata.
- Matching iOS build numbers.

The same archive verifier runs on the trusted workflow revision before uploading
qualification artifacts, even when building an older tagged source revision.
Native PR CI also packages and verifies actual unsigned device and simulator
builds without releasing them. The verifier performs structural checks, not
signature verification, full executable validation or malware analysis. It
does not extract an archive. Limits are 1 GiB compressed, 2 GiB expanded,
50,000 entries, 128 MiB Runner and 1 MiB Info.plist; revise these explicitly
if legitimate release sizes grow.

Both iOS packages must pass verification before release staging.
Publication never recompiles the packages.

The iOS package names are versioned for public distribution:

- `spookyfolio-VERSION-ios-unsigned.ipa`
- `spookyfolio-VERSION-ios-simulator.zip`
- `ios-SHA256SUMS.txt`
- `ios-release-manifest.json`

The normal Android signing and promotion requirements remain in force.

A coordinated release is uploaded as a draft before publication.
Explicit publication confirmation is mandatory.

## Testing

The simulator package can be tested using a compatible local Xcode
simulator or a cloud simulator such as Revyl.

Use a demonstration portfolio and dedicated test credentials.
Do not expose personal financial data or production tokens to a
third-party simulator.

The unsigned IPA requires an appropriate signing and installation
method on a physical device.

A successful compilation or structurally valid IPA does not establish
physical device compatibility or installation success.

## Recovery

If GitHub cannot allocate a macOS runner, rerun the qualification
workflow without changing the source.

If qualification fails after uploading one artifact, do not promote
the incomplete attempt.

Promotion requires both artifacts from the same successful attempt.
Expired artifacts require a new qualification run.

Android qualification can remain unchanged while iOS qualification
is repeated for the same source commit.

If coordinated publication leaves a draft release, inspect the draft
and its assets before attempting recovery.

See the [Android release workflow](android-release.md) for the
existing signing and publication controls.
