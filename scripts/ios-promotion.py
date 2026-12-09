#!/usr/bin/env python3
"""Select and verify experimental iOS release artifacts."""

import json
import os
from pathlib import Path
import plistlib
import re
import runpy
import shutil
import subprocess
import stat
import struct
import unicodedata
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


# Bounds for the current application, deliberately well above release sizes.
MAX_ENTRIES = 50_000
MAX_ARCHIVE_BYTES = 1024 ** 3
MAX_EXPANDED_BYTES = 2 * 1024 ** 3
MAX_EXECUTABLE_BYTES = 128 * 1024 ** 2
MAX_PLIST_BYTES = 1024 ** 2
MAX_LINK_BYTES = 4096
ARM64 = 0x0100000C
X86_64 = 0x01000007
MH_EXECUTE = 2
LC_BUILD_VERSION = 0x32


def check_mach_o(data, kind):
    """Check all slices' 64-bit executable headers and build-platform commands.

    This is structural validation, not code signing or executable attestation.
    """
    expected_platform = {"device": 2, "simulator": 7}[kind]
    allowed_cpus = {ARM64} if kind == "device" else {ARM64, X86_64}

    def thin(blob, declared_cpu=None):
        require(len(blob) >= 32, "Truncated Mach-O header")
        endian = {b"\xcf\xfa\xed\xfe": "<",
                  b"\xfe\xed\xfa\xcf": ">"}.get(bytes(blob[:4]))
        require(endian is not None, "Expected 64-bit Mach-O executable")
        _, cpu, _, filetype, count, size, _, _ = struct.unpack_from(
            endian + "8I", blob
        )
        require(cpu in allowed_cpus and (declared_cpu is None or cpu == declared_cpu),
                "Unexpected Mach-O CPU architecture")
        require(filetype == MH_EXECUTE, "Mach-O is not an executable")
        require(0 < count <= 4096 and 8 * count <= size <= len(blob) - 32,
                "Invalid Mach-O load command table")
        offset = 32
        limit = offset + size
        platforms = []
        for _ in range(count):
            require(offset + 8 <= limit, "Truncated Mach-O load command")
            command, length = struct.unpack_from(endian + "2I", blob, offset)
            require(length >= 8 and length % 8 == 0 and offset + length <= limit,
                    "Invalid Mach-O load command size")
            if command == LC_BUILD_VERSION:
                require(length >= 24, "Truncated Mach-O build version")
                platform, _, _, tools = struct.unpack_from(
                    endian + "4I", blob, offset + 8
                )
                require(length == 24 + 8 * tools,
                        "Invalid Mach-O build tool table")
                platforms.append(platform)
            # Do not accept conflicting legacy platform commands alongside
            # LC_BUILD_VERSION in a modern Xcode-produced binary.
            require(command not in {0x24, 0x25, 0x2F, 0x30},
                    "Unexpected legacy Mach-O platform command")
            offset += length
        require(offset == limit and platforms == [expected_platform],
                "Unexpected or missing Mach-O build platform")
        return cpu

    blob = memoryview(data)
    magic = bytes(blob[:4])
    fat = {
        b"\xca\xfe\xba\xbe": (">", False),
        b"\xbe\xba\xfe\xca": ("<", False),
        b"\xca\xfe\xba\xbf": (">", True),
        b"\xbf\xba\xfe\xca": ("<", True),
    }.get(magic)
    if fat is None:
        thin(blob)
        return
    require(len(blob) >= 8, "Truncated universal Mach-O header")
    endian, wide = fat
    count = struct.unpack_from(endian + "I", blob, 4)[0]
    entry_size = 32 if wide else 20
    table_end = 8 + count * entry_size
    require(0 < count <= len(allowed_cpus) and table_end <= len(blob),
            "Invalid universal Mach-O architecture table")
    ranges = []
    cpus = set()
    for index in range(count):
        fields = struct.unpack_from(
            endian + ("IIQQII" if wide else "IIIII"),
            blob, 8 + index * entry_size,
        )
        cpu, _, offset, size, alignment = fields[:5]
        require(cpu not in cpus and cpu in allowed_cpus,
                "Duplicate or unexpected universal Mach-O CPU")
        require(alignment <= 30 and offset % (1 << alignment) == 0
                and offset >= table_end and size >= 32
                and offset + size <= len(blob),
                "Invalid universal Mach-O slice range")
        require(all(offset + size <= a or offset >= b for a, b in ranges),
                "Overlapping universal Mach-O slices")
        thin(blob[offset:offset + size], cpu)
        ranges.append((offset, offset + size))
        cpus.add(cpu)


def check_entries(archive, root, kind):
    entries = archive.infolist()
    require(0 < len(entries) <= MAX_ENTRIES, "Invalid archive entry count")
    require(sum(entry.file_size for entry in entries) <= MAX_EXPANDED_BYTES,
            "iOS archive expands beyond size limit")
    nodes = {}
    folded = {}
    links = {}
    metadata = []
    root_parts = tuple(root.split("/"))

    def prefix(parts, parent):
        return parts[:len(parent)] == parent

    def valid_component(part):
        return (part not in {"", ".", ".."} and "\\" not in part
                and ":" not in part and not any(ord(c) < 32 or ord(c) == 127 for c in part))

    for entry in entries:
        name = entry.filename
        require(entry.orig_filename == name, "Truncated archive path")
        parts = tuple(name.rstrip("/").split("/"))
        require(name == "/".join(parts) + ("/" if entry.is_dir() else "")
                and all(valid_component(part) for part in parts),
                "Invalid archive path")
        require(not entry.flag_bits & 1, "Encrypted iOS archive entry")
        mode = entry.external_attr >> 16 if entry.create_system in {3, 19} else 0
        filetype = stat.S_IFMT(mode)
        require(filetype in {0, stat.S_IFREG, stat.S_IFDIR, stat.S_IFLNK},
                "Unsupported archive entry type")
        require(filetype != stat.S_IFDIR or entry.is_dir(),
                "Inconsistent archive directory type")
        require(not entry.is_dir() or (filetype in {0, stat.S_IFDIR}
                                      and entry.file_size == 0),
                "Invalid archive directory")
        require(parts not in nodes, "Duplicate archive path")
        # Also compare implicit directories, since Apple filesystems may be
        # case-insensitive and normalize Unicode names.
        for depth in range(1, len(parts) + 1):
            partial = parts[:depth]
            canonical = tuple(unicodedata.normalize("NFC", part).casefold()
                              for part in partial)
            require(folded.setdefault(canonical, partial) == partial,
                    "Case or Unicode collision in iOS archive")
        nodes[parts] = (entry, filetype, mode)
        if prefix(parts, root_parts):
            if parts == root_parts:
                require(entry.is_dir(), "Application root must be a directory")
        elif prefix(root_parts, parts):
            require(entry.is_dir(), "Application ancestor must be a directory")
        elif kind == "simulator" and parts[0] == "__MACOSX":
            # ditto --sequesterRsrc emits AppleDouble sidecars. Do not allow
            # arbitrary files, links, or unrelated roots in this namespace.
            require(filetype != stat.S_IFLNK, "Symlink in AppleDouble metadata")
            metadata.append(parts)
        else:
            require(False, "Archive entry outside expected application")

        if filetype == stat.S_IFLNK:
            require(not entry.is_dir() and 0 < entry.file_size <= MAX_LINK_BYTES,
                    "Invalid symbolic link size")
            target = archive.read(entry).decode("utf-8")
            target_parts = tuple(target.split("/"))
            require(all(part in {".", ".."} or valid_component(part)
                        for part in target_parts),
                    "Invalid symbolic link target")
            links[parts] = target_parts

    directories = {parts[:depth] for parts in nodes
                   for depth in range(1, len(parts))}
    directories.update(parts for parts, (entry, _, _) in nodes.items()
                       if entry.is_dir())
    for directory in directories:
        if directory in nodes:
            require(nodes[directory][0].is_dir(),
                    "Archive file or symlink used as a parent directory")

    for parts in metadata:
        entry = nodes[parts][0]
        if entry.is_dir():
            target = parts[1:]
            require(not target or (prefix(target, root_parts)
                                   and target in directories),
                    "Unrelated AppleDouble metadata directory")
        else:
            require(parts[-1].startswith("._") and len(parts[-1]) > 2,
                    "Unexpected AppleDouble metadata filename")
            target = parts[1:-1] + (parts[-1][2:],)
            require(prefix(target, root_parts)
                    and (target in nodes or target in directories),
                    "Unrelated AppleDouble sidecar")
            require(entry.file_size >= 4, "Truncated AppleDouble sidecar")
            with archive.open(entry) as stream:
                require(stream.read(4) == b"\x00\x05\x16\x07",
                        "Invalid AppleDouble sidecar header")

    def resolve_link(path):
        current = path[:-1]
        pending = list(links[path])
        traversed = 0
        while pending:
            part = pending.pop(0)
            if part == ".":
                continue
            if part == "..":
                require(len(current) > len(root_parts),
                        "Symbolic link escapes application")
                current = current[:-1]
                continue
            current += (part,)
            require(prefix(current, root_parts), "Symbolic link escapes application")
            if current in links:
                traversed += 1
                require(traversed <= 40, "Cyclic or excessive symbolic link chain")
                pending = list(links[current]) + pending
                current = current[:-1]
            elif pending:
                require(current in directories, "Symbolic link target is not a directory")
        require(current in directories or current in nodes,
                "Dangling symbolic link")

    for path in links:
        resolve_link(path)

    def regular(name, max_size, executable=False):
        path = root_parts + (name,)
        require(path in nodes, f"Missing iOS {name}")
        entry, filetype, mode = nodes[path]
        require(not entry.is_dir() and filetype in {0, stat.S_IFREG}
                and 0 < entry.file_size <= max_size,
                f"Invalid iOS {name} file")
        if executable:
            require(filetype == stat.S_IFREG and mode & 0o111,
                    "Runner must be a regular executable file")
        return entry

    return (
        regular("Runner", MAX_EXECUTABLE_BYTES, executable=True),
        regular("Info.plist", MAX_PLIST_BYTES),
    )


def verify_archive(path, root, version, kind):
    require(regular_file(path) and path.stat().st_size <= MAX_ARCHIVE_BYTES,
            "Invalid iOS archive file size or type")
    with zipfile.ZipFile(path) as archive:
        runner, plist = check_entries(archive, root, kind)
        check_mach_o(archive.read(runner), kind)
        info = plistlib.loads(archive.read(plist))
        require(isinstance(info, dict), "Invalid iOS Info.plist")
        require(archive.testzip() is None, "Corrupt iOS archive")

    require(info.get("CFBundleIdentifier") == PACKAGE,
            "Unexpected iOS bundle identifier")
    require(info.get("CFBundleExecutable") == "Runner",
            "Unexpected iOS executable name")
    require(info.get("CFBundleShortVersionString") == version,
            "iOS application version mismatch")
    expected_platform = {"device": "iPhoneOS", "simulator": "iPhoneSimulator"}[kind]
    require(info.get("CFBundleSupportedPlatforms") == [expected_platform],
            "Unexpected iOS bundle platform")
    build = str(info.get("CFBundleVersion", ""))
    require(re.fullmatch(r"[0-9]+(?:\.[0-9]+){0,2}", build),
            "Invalid iOS build number")
    return build


def verify_archive_command():
    _, _, kind, path, version = sys.argv
    require(kind in KINDS, "Invalid iOS archive kind")
    require(re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version),
            "Invalid expected iOS version")
    build = verify_archive(Path(path), KINDS[kind][1], version, kind)
    print(f"Verified {kind} iOS archive, version {version}, build {build}")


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
        if len(sys.argv) == 5 and sys.argv[1] == "archive":
            verify_archive_command()
        else:
            require(
                len(sys.argv) == 2
                and sys.argv[1] in ("select", "verify"),
                "Usage: ios-promotion.py select|verify|archive KIND PATH VERSION",
            )
            {"select": select, "verify": verify}[sys.argv[1]]()

    except (
        PromotionError,
        OSError,
        ValueError,
        KeyError,
        TypeError,
        zipfile.BadZipFile,
        NotImplementedError,
        RuntimeError,
        struct.error,
        plistlib.InvalidFileException,
        subprocess.CalledProcessError,
    ) as exc:
        print(f"STOP: {exc}", file=sys.stderr)
        return 1

    return 0


if __name__ == "__main__":
    sys.exit(main())
