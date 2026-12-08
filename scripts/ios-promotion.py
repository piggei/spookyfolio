#!/usr/bin/env python3
"""Select and verify experimental iOS release artifacts."""

import json
import os
from pathlib import Path, PurePosixPath
import plistlib
import re
import runpy
import shutil
import subprocess
import sys
import zipfile


COMMON = runpy.run_path(
    str(Path(__file__).with_name("android-promotion.py"))
)

require = COMMON["require"]
github_api = COMMON["github_api"]
emit_output = COMMON["emit_output"]
digest = COMMON["digest"]
regular_file = COMMON["regular_file"]
validate_artifact = COMMON["validate_artifact"]
PromotionError = COMMON["PromotionError"]

PACKAGE = "io.github.piggei.spookyfolio"

KINDS = {
    "device": (
        "spookyfolio-ios-unsigned.ipa",
        "Payload/Runner.app",
    ),
    "simulator": (
        "spookyfolio-ios-simulator.zip",
        "Runner.app",
    ),
}

MANIFEST_KEYS = {
    "commit",
    "version",
    "tag",
    "runId",
    "runAttempt",
    "package",
    "sha256",
}


def select():
    repo = os.environ["GITHUB_REPOSITORY"]
    run_id = os.environ["IOS_QUALIFICATION_RUN_ID"]
    current_run = os.environ["GITHUB_RUN_ID"]

    require(
        re.fullmatch(r"[1-9][0-9]*", run_id),
        "Invalid iOS qualification run ID",
    )

    base = f"repos/{repo}/actions"

    workflow = github_api(
        f"{base}/workflows/ios-release.yml"
    )

    run = github_api(f"{base}/runs/{run_id}")

    require(str(run.get("id")) == run_id,
            "iOS qualification run ID mismatch")

    require(run_id != current_run,
            "Cannot promote current run")

    require(run.get("workflow_id") == workflow["id"],
            "Unexpected iOS qualification workflow")

    require(run.get("event") == "workflow_dispatch",
            "Unexpected iOS qualification event")

    require(run.get("head_branch") == "main",
            "iOS qualification must originate from main")

    for key in ("repository", "head_repository"):
        source = run.get(key) or {}
        require(
            source.get("full_name", "").lower() == repo.lower(),
            f"Unexpected iOS qualification {key}",
        )

    require(
        run.get("status") == "completed"
        and run.get("conclusion") == "success",
        "iOS qualification did not complete successfully",
    )

    head = run.get("head_sha", "")

    require(re.fullmatch(r"[0-9a-f]{40}", head),
            "Invalid iOS workflow revision")

    subprocess.run(
        ["git", "merge-base", "--is-ancestor",
         head, "origin/main"],
        check=True,
    )

    attempt = run.get("run_attempt")

    require(type(attempt) is int and attempt > 0,
            "Invalid iOS qualification attempt")

    ids = {}

    for kind in KINDS:
        name = f"spookyfolio-ios-{kind}-{run_id}-{attempt}"

        data = github_api(
            f"{base}/runs/{run_id}/artifacts"
            f"?name={name}&per_page=100"
        )

        ids[kind] = validate_artifact(data, name, run_id)

    require(ids["device"] != ids["simulator"],
            "Duplicate iOS artifact IDs")

    for kind, artifact_id in ids.items():
        emit_output(f"{kind}_artifact_id", artifact_id)

    emit_output("run_attempt", attempt)

    print(
        f"iOS run {run_id}, attempt {attempt}: "
        f"device={ids['device']}, simulator={ids['simulator']}"
    )


def read_manifest(path):
    values = {}

    for line in path.read_text(encoding="utf-8").splitlines():
        key, sep, value = line.partition("=")

        require(
            sep and key in MANIFEST_KEYS
            and key not in values and value,
            "Invalid iOS manifest field",
        )

        values[key] = value

    require(values.keys() == MANIFEST_KEYS,
            "Incomplete iOS manifest")

    return values


def verify_archive(path, root, version, kind):
    with zipfile.ZipFile(path) as archive:
        entries = archive.namelist()
        names = set(entries)

        require(len(entries) == len(names),
                "Duplicate archive entries")

        for name in names:
            parts = PurePosixPath(name)

            require(
                not parts.is_absolute()
                and ".." not in parts.parts
                and "\\" not in name,
                "Invalid archive path",
            )

        require(f"{root}/Runner" in names,
                "Missing iOS executable")

        require(f"{root}/Info.plist" in names,
                "Missing iOS Info.plist")

        require(
            archive.getinfo(f"{root}/Runner").file_size > 0,
            "Empty iOS executable",
        )

        require(archive.testzip() is None,
                "Corrupt iOS archive")

        info = plistlib.loads(
            archive.read(f"{root}/Info.plist")
        )

    require(info.get("CFBundleIdentifier") == PACKAGE,
            "Unexpected iOS bundle identifier")

    require(info.get("CFBundleExecutable") == "Runner",
            "Unexpected iOS executable name")

    require(info.get("CFBundleShortVersionString") == version,
            "iOS application version mismatch")

    platforms = info.get("CFBundleSupportedPlatforms", [])

    expected_platform = {
        "device": "iPhoneOS",
        "simulator": "iPhoneSimulator",
    }[kind]

    require(expected_platform in platforms,
            "Unexpected iOS bundle platform")

    build = str(info.get("CFBundleVersion", ""))

    require(re.fullmatch(r"[0-9]+(?:\.[0-9]+){0,2}", build),
            "Invalid iOS build number")

    return build


def verify_files(directory, kind, expected):
    require(directory.is_dir() and not directory.is_symlink(),
            "Invalid iOS artifact directory")

    name, root = KINDS[kind]

    expected_files = {
        name,
        "SHA256SUMS.txt",
        "ios-manifest.txt",
    }

    require(
        {p.name for p in directory.iterdir()} == expected_files,
        "Unexpected iOS artifact contents",
    )

    require(
        all(regular_file(directory / p) for p in expected_files),
        "Missing, empty or non-regular iOS artifact files",
    )

    manifest = read_manifest(directory / "ios-manifest.txt")

    for key, value in expected.items():
        require(manifest[key] == value,
                f"iOS manifest mismatch: {key}")

    require(manifest["package"] == name,
            "Unexpected iOS package name")

    sha = manifest["sha256"]

    require(re.fullmatch(r"[0-9a-f]{64}", sha),
            "Invalid iOS package SHA-256")

    package = directory / name

    require(digest(package) == sha,
            "iOS package checksum mismatch")

    checksum = (
        directory / "SHA256SUMS.txt"
    ).read_text(encoding="utf-8")

    require(checksum == f"{sha}  {name}\n",
            "iOS checksum file mismatch")

    build = verify_archive(
        package, root, expected["version"], kind
    )

    return manifest, build


def verify():
    expected = {
        "commit": os.environ["EXPECTED_COMMIT"],
        "version": os.environ["EXPECTED_VERSION"],
        "tag": os.environ["EXPECTED_TAG"],
        "runId": os.environ["IOS_QUALIFICATION_RUN_ID"],
        "runAttempt": os.environ["IOS_RUN_ATTEMPT"],
    }

    require(re.fullmatch(r"[0-9a-f]{40}", expected["commit"]),
            "Invalid expected source commit")

    require(re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+",
                         expected["version"]),
            "Invalid expected version")

    require(expected["tag"] == "v" + expected["version"],
            "Expected tag/version mismatch")

    require(re.fullmatch(r"[1-9][0-9]*", expected["runId"]),
            "Invalid iOS run ID")

    require(re.fullmatch(r"[1-9][0-9]*", expected["runAttempt"]),
            "Invalid iOS run attempt")

    results = {}

    for kind in KINDS:
        directory = Path(f"dist-ios-{kind}")

        manifest, build = verify_files(
            directory, kind, expected
        )

        results[kind] = {
            "directory": directory,
            "manifest": manifest,
            "build": build,
        }

    require(
        results["device"]["build"] == results["simulator"]["build"],
        "Device and simulator build numbers differ",
    )

    # Do not stage any release files until both artifacts pass.

    output = Path("dist-ios-release")

    require(not output.exists(),
            "iOS release staging directory already exists")

    output.mkdir()

    version = expected["version"]

    names = {
        "device": f"spookyfolio-{version}-ios-unsigned.ipa",
        "simulator": f"spookyfolio-{version}-ios-simulator.zip",
    }

    checksums = []
    release_manifest = dict(expected)
    release_manifest["bundleIdentifier"] = PACKAGE
    release_manifest["build"] = results["device"]["build"]
    release_manifest["support"] = "experimental"
    release_manifest["deviceSigning"] = "unsigned"

    for kind, result in results.items():
        manifest = result["manifest"]

        target = output / names[kind]

        shutil.copyfile(
            result["directory"] / manifest["package"],
            target,
        )

        require(digest(target) == manifest["sha256"],
                "Staged iOS package checksum mismatch")

        checksums.append(
            f"{manifest['sha256']}  {target.name}\n"
        )

        release_manifest[kind] = {
            "package": target.name,
            "sha256": manifest["sha256"],
        }

        emit_output(kind, target.name)

    (output / "ios-SHA256SUMS.txt").write_text(
        "".join(checksums),
        encoding="utf-8",
    )

    (output / "ios-release-manifest.json").write_text(
        json.dumps(release_manifest, indent=2) + "\n",
        encoding="utf-8",
    )

    print("Both iOS packages verified for release.")
    print(json.dumps(release_manifest, indent=2))


def main():
    try:
        require(
            len(sys.argv) == 2
            and sys.argv[1] in ("select", "verify"),
            "Usage: ios-promotion.py select|verify",
        )

        {"select": select, "verify": verify}[sys.argv[1]]()

    except (
        PromotionError,
        OSError,
        ValueError,
        KeyError,
        TypeError,
        zipfile.BadZipFile,
        plistlib.InvalidFileException,
        subprocess.CalledProcessError,
    ) as exc:
        print(f"STOP: {exc}", file=sys.stderr)
        return 1

    return 0


if __name__ == "__main__":
    sys.exit(main())
