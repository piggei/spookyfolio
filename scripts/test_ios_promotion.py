#!/usr/bin/env python3
"""Regression tests for the iOS promotion boundary (no Xcode required)."""
import copy
import hashlib
import importlib.util
import os
from pathlib import Path
import plistlib
import stat
import struct
import tempfile
import unittest
from unittest.mock import call, patch
import warnings
import zipfile

spec = importlib.util.spec_from_file_location(
    "ios_promotion", Path(__file__).with_name("ios-promotion.py")
)
promotion = importlib.util.module_from_spec(spec)
spec.loader.exec_module(promotion)


def executable(platform=2, cpu=promotion.ARM64, filetype=2):
    # Synthetic structural fixture, not runnable machine code.
    return struct.pack(
        "<8I6I", 0xFEEDFACF, cpu, 0, filetype, 1, 24, 0, 0,
        0x32, 24, platform, 0, 0, 0,
    )


def universal(slices, wide=False):
    offset = 4096
    headers = []
    data = bytearray()
    for cpu, blob in slices:
        headers.append(struct.pack(
            ">IIQQII" if wide else ">IIIII",
            *((cpu, 0, offset, len(blob), 12, 0) if wide
              else (cpu, 0, offset, len(blob), 12)),
        ))
        data.extend(b"\0" * (offset - 4096 - len(data)))
        data.extend(blob)
        offset += 4096
    header = struct.pack(">II", 0xCAFEBABF if wide else 0xCAFEBABE, len(slices))
    header += b"".join(headers)
    return header.ljust(4096, b"\0") + data


def entry(name, data, mode=stat.S_IFREG | 0o644):
    info = zipfile.ZipInfo(name)
    info.create_system = 3
    info.external_attr = mode << 16
    return info, data


class ArchiveTests(unittest.TestCase):
    version = "0.5.2"

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.directory = Path(self.tmp.name)

    def members(self, kind="device", runner=None, plist=None):
        _, root = promotion.KINDS[kind]
        if runner is None:
            runner = executable(2 if kind == "device" else 7)
        info = {
            "CFBundleIdentifier": promotion.PACKAGE,
            "CFBundleExecutable": "Runner",
            "CFBundleShortVersionString": self.version,
            "CFBundleVersion": "45",
            "CFBundleSupportedPlatforms": [
                "iPhoneOS" if kind == "device" else "iPhoneSimulator"
            ],
        }
        if plist is not None:
            info.update(plist)
        return [
            entry(root + "/", b"", stat.S_IFDIR | 0o755),
            entry(root + "/Runner", runner, stat.S_IFREG | 0o755),
            entry(root + "/Info.plist", plistlib.dumps(info)),
        ]

    def write(self, members, path=None):
        path = path or self.directory / "fixture.zip"
        with warnings.catch_warnings():
            warnings.simplefilter("ignore", UserWarning)
            with zipfile.ZipFile(path, "w") as archive:
                for info, data in members:
                    archive.writestr(info, data)
        return path

    def verify(self, members, kind="device"):
        path = self.write(members)
        return promotion.verify_archive(
            path, promotion.KINDS[kind][1], self.version, kind
        )

    def reject(self, members, kind="device"):
        with self.assertRaises(promotion.PromotionError):
            self.verify(members, kind)

    def test_device_and_thin_simulator(self):
        for kind in promotion.KINDS:
            with self.subTest(kind=kind):
                self.assertEqual(self.verify(self.members(kind), kind), "45")

    def test_universal_simulator(self):
        for wide in (False, True):
            with self.subTest(wide=wide):
                runner = universal([
                    (promotion.ARM64, executable(7)),
                    (promotion.X86_64, executable(7, promotion.X86_64)),
                ], wide)
                self.assertEqual(self.verify(
                    self.members("simulator", runner), "simulator"
                ), "45")

    def test_invalid_executables(self):
        bad = [
            b"not a Mach-O",
            executable(7),
            executable(2, promotion.X86_64),
            executable(2, filetype=6),
            executable()[:-1],
            executable()[:36] + struct.pack("<I", 0) + executable()[40:],
        ]
        for index, runner in enumerate(bad):
            with self.subTest(index=index):
                self.reject(self.members(runner=runner))

    def test_every_universal_slice_must_match_platform(self):
        runner = universal([
            (promotion.ARM64, executable(7)),
            (promotion.X86_64, executable(2, promotion.X86_64)),
        ])
        self.reject(self.members("simulator", runner), "simulator")

    def test_universal_overlap_and_declared_cpu(self):
        valid = universal([
            (promotion.ARM64, executable(7)),
            (promotion.X86_64, executable(7, promotion.X86_64)),
        ])
        overlap = bytearray(valid)
        struct.pack_into(">I", overlap, 36, 4096)
        for runner in [
            bytes(overlap),
            universal([(promotion.X86_64, executable(7))]),
            universal([(promotion.ARM64, executable(7))])[:100],
        ]:
            with self.subTest(length=len(runner)):
                self.reject(self.members("simulator", runner), "simulator")

    def test_runner_and_plist_must_be_regular(self):
        root = promotion.KINDS["device"][1]
        for name, mode in [
            ("Runner", stat.S_IFLNK | 0o777),
            ("Runner", stat.S_IFREG | 0o644),
            ("Info.plist", stat.S_IFLNK | 0o777),
            ("Runner", stat.S_IFIFO | 0o755),
        ]:
            with self.subTest(name=name, mode=mode):
                members = self.members()
                index = 1 if name == "Runner" else 2
                members[index] = entry(root + "/" + name, b"target", mode)
                self.reject(members)

    def test_reject_outside_and_ambiguous_paths(self):
        root = promotion.KINDS["device"][1]
        for name in [
            "Payload/Other.app/file", "unrelated", "/absolute",
            root + "/../escape", root + "//file", root + "/./file",
            root + "/a\\b", root + "/runner",
            root + "/Info.plist/child", root + "/Runner/",
        ]:
            with self.subTest(name=name):
                self.reject(self.members() + [entry(name, b"x")])
        self.reject(self.members() + [self.members()[1]])
        self.reject(self.members() + [
            entry(root + "/CAFÉ/a", b"x"),
            entry(root + "/CAFE\u0301/b", b"x"),
        ])

    def test_internal_framework_symlinks(self):
        root = promotion.KINDS["device"][1]
        base = root + "/Frameworks/Example.framework"
        members = self.members() + [
            entry(base + "/Versions/A/Example", b"framework"),
            entry(base + "/Versions/Current", b"A", stat.S_IFLNK | 0o777),
            entry(base + "/Example", b"Versions/Current/Example",
                  stat.S_IFLNK | 0o777),
        ]
        self.assertEqual(self.verify(members), "45")

    def test_reject_unsafe_links(self):
        root = promotion.KINDS["device"][1]
        for target in [b"/etc/passwd", b"../Runner.app/Runner",
                       b"missing", b"Link", b"Runner/child", b"a\\b"]:
            with self.subTest(target=target):
                self.reject(self.members() + [
                    entry(root + "/Link", target, stat.S_IFLNK | 0o777),
                ])
        self.reject(self.members() + [
            entry(root + "/Link", b"Runner", stat.S_IFLNK | 0o777),
            entry(root + "/Link/child", b"x"),
        ])
        self.reject(self.members() + [
            entry(root + "/Link", b"Other", stat.S_IFLNK | 0o777),
            entry(root + "/Other", b"Link", stat.S_IFLNK | 0o777),
        ])

    def test_appledouble_simulator_metadata(self):
        root = "Runner.app"
        valid = [
            entry("__MACOSX/", b"", stat.S_IFDIR | 0o755),
            entry("__MACOSX/Runner.app/", b"", stat.S_IFDIR | 0o755),
            entry("__MACOSX/._Runner.app", b"\x00\x05\x16\x07data"),
            entry("__MACOSX/Runner.app/._Runner", b"\x00\x05\x16\x07data"),
        ]
        self.assertEqual(self.verify(self.members("simulator") + valid,
                                     "simulator"), "45")
        for extra in [
            entry("__MACOSX/Runner.app/file", b"x"),
            entry("__MACOSX/Runner.app/._missing", b"\x00\x05\x16\x07data"),
            entry("__MACOSX/Runner.app/._Runner", b"fake"),
            entry("__MACOSX/Runner.app/._Runner", b"Runner",
                  stat.S_IFLNK | 0o777),
        ]:
            with self.subTest(name=extra[0].filename):
                self.reject(self.members("simulator") + [extra], "simulator")
        self.reject(self.members() + [
            entry("__MACOSX/._Runner.app", b"\x00\x05\x16\x07data"),
        ])

    def test_bundle_metadata_mismatch(self):
        for key, value in [
            ("CFBundleIdentifier", "other"),
            ("CFBundleExecutable", "Other"),
            ("CFBundleShortVersionString", "0.0.0"),
            ("CFBundleSupportedPlatforms", ["iPhoneSimulator"]),
            ("CFBundleVersion", "invalid"),
        ]:
            with self.subTest(key=key):
                self.reject(self.members(plist={key: value}))

    def test_archive_limits(self):
        for field in ("MAX_ENTRIES", "MAX_EXPANDED_BYTES",
                      "MAX_ARCHIVE_BYTES", "MAX_EXECUTABLE_BYTES", "MAX_PLIST_BYTES"):
            with self.subTest(field=field), patch.object(promotion, field, 1):
                self.reject(self.members())

    def test_package_integrity_and_manifest(self):
        kind = "device"
        name, _ = promotion.KINDS[kind]
        path = self.write(self.members(), self.directory / name)
        checksum = hashlib.sha256(path.read_bytes()).hexdigest()
        expected = {
            "commit": "a" * 40, "version": self.version, "tag": "v" + self.version,
            "runId": "123", "runAttempt": "2",
        }
        manifest = dict(expected, package=name, sha256=checksum)
        (self.directory / "ios-manifest.txt").write_text(
            "".join(f"{key}={value}\n" for key, value in manifest.items()),
            encoding="utf-8",
        )
        (self.directory / "SHA256SUMS.txt").write_text(
            f"{checksum}  {name}\n", encoding="utf-8"
        )
        self.assertEqual(promotion.verify_files(self.directory, kind, expected)[1], "45")
        with self.assertRaises(promotion.PromotionError):
            promotion.verify_files(self.directory, kind, dict(expected, runAttempt="3"))
        (self.directory / "unexpected").write_bytes(b"x")
        with self.assertRaises(promotion.PromotionError):
            promotion.verify_files(self.directory, kind, expected)
        (self.directory / "unexpected").unlink()
        path.write_bytes(path.read_bytes() + b"x")
        with self.assertRaises(promotion.PromotionError):
            promotion.verify_files(self.directory, kind, expected)


    def prepare_pair(self, simulator_build="45", simulator_runner=None):
        for kind, (name, _) in promotion.KINDS.items():
            directory = self.directory / f"dist-ios-{kind}"
            directory.mkdir()
            members = self.members(
                kind,
                simulator_runner if kind == "simulator" else None,
                {"CFBundleVersion": simulator_build} if kind == "simulator" else None,
            )
            path = self.write(members, directory / name)
            sha = hashlib.sha256(path.read_bytes()).hexdigest()
            manifest = {
                "commit": "a" * 40, "version": self.version, "tag": "v" + self.version,
                "runId": "123", "runAttempt": "2", "package": name, "sha256": sha,
            }
            (directory / "ios-manifest.txt").write_text(
                "".join(f"{key}={value}\n" for key, value in manifest.items()),
                encoding="utf-8",
            )
            (directory / "SHA256SUMS.txt").write_text(
                f"{sha}  {name}\n", encoding="utf-8"
            )

    def verify_pair(self):
        previous = Path.cwd()
        try:
            os.chdir(self.directory)
            with patch.dict(os.environ, {
                "EXPECTED_COMMIT": "a" * 40, "EXPECTED_VERSION": self.version,
                "EXPECTED_TAG": "v" + self.version, "IOS_QUALIFICATION_RUN_ID": "123",
                "IOS_RUN_ATTEMPT": "2",
            }), patch.object(promotion, "emit_output"):
                promotion.verify()
        finally:
            os.chdir(previous)

    def test_stage_only_valid_pair(self):
        self.prepare_pair()
        self.verify_pair()
        output = self.directory / "dist-ios-release"
        self.assertEqual({p.name for p in output.iterdir()}, {
            f"spookyfolio-{self.version}-ios-unsigned.ipa",
            f"spookyfolio-{self.version}-ios-simulator.zip",
            "ios-SHA256SUMS.txt", "ios-release-manifest.json",
        })
        for kind, (name, _) in promotion.KINDS.items():
            suffix = "unsigned.ipa" if kind == "device" else "simulator.zip"
            self.assertEqual(
                (output / f"spookyfolio-{self.version}-ios-{suffix}").read_bytes(),
                (self.directory / f"dist-ios-{kind}" / name).read_bytes(),
            )

    def test_no_staging_if_simulator_invalid(self):
        self.prepare_pair(simulator_runner=b"not Mach-O")
        with self.assertRaises(promotion.PromotionError):
            self.verify_pair()
        self.assertFalse((self.directory / "dist-ios-release").exists())

    def test_no_staging_if_build_numbers_differ(self):
        self.prepare_pair(simulator_build="46")
        with self.assertRaises(promotion.PromotionError):
            self.verify_pair()
        self.assertFalse((self.directory / "dist-ios-release").exists())


class SelectionTests(unittest.TestCase):
    def setUp(self):
        self.repo = "piggei/spookyfolio"
        self.run_data = {
            "id": 123, "workflow_id": 456, "event": "workflow_dispatch",
            "head_branch": "main", "repository": {"full_name": self.repo},
            "head_repository": {"full_name": self.repo},
            "status": "completed", "conclusion": "success",
            "head_sha": "a" * 40, "run_attempt": 2,
        }
        self.artifacts = {
            kind: {
                "total_count": 1,
                "artifacts": [{
                    "id": index, "name": f"spookyfolio-ios-{kind}-123-2",
                    "expired": False, "size_in_bytes": 1000,
                    "workflow_run": {"id": 123},
                }],
            }
            for index, kind in enumerate(promotion.KINDS, 1)
        }

    def select(self):
        def api(endpoint):
            if endpoint.endswith("/workflows/ios-release.yml"):
                return {"id": 456}
            if endpoint.endswith("/runs/123"):
                return self.run_data
            for kind in promotion.KINDS:
                if endpoint.endswith(
                    f"/runs/123/artifacts?name=spookyfolio-ios-{kind}-123-2&per_page=100"
                ):
                    return self.artifacts[kind]
            self.fail(f"Unexpected endpoint: {endpoint}")

        with patch.dict(os.environ, {
            "GITHUB_REPOSITORY": self.repo, "IOS_QUALIFICATION_RUN_ID": "123",
            "GITHUB_RUN_ID": "124",
        }), patch.object(promotion, "github_api", side_effect=api), \
                patch.object(promotion.subprocess, "run") as git, \
                patch.object(promotion, "emit_output") as output:
            promotion.select()
            git.assert_called_once_with(
                ["git", "merge-base", "--is-ancestor", "a" * 40, "origin/main"],
                check=True,
            )
            self.assertEqual(output.call_args_list, [
                call("device_artifact_id", 1), call("simulator_artifact_id", 2),
                call("run_attempt", 2),
            ])

    def test_select_success(self):
        self.select()

    def test_reject_wrong_run_provenance(self):
        valid = copy.deepcopy(self.run_data)
        for key, value in [
            ("id", 999), ("workflow_id", 999), ("event", "push"),
            ("head_branch", "feature"), ("repository", {"full_name": "other/repo"}),
            ("head_repository", None), ("status", "in_progress"),
            ("conclusion", "failure"), ("head_sha", "bad"), ("run_attempt", 0),
        ]:
            with self.subTest(key=key):
                self.run_data = dict(valid, **{key: value})
                with self.assertRaises(promotion.PromotionError):
                    self.select()

    def test_reject_wrong_artifact(self):
        valid = copy.deepcopy(self.artifacts)
        for key, value in [
            ("id", 1), ("expired", True), ("name", "wrong"),
            ("size_in_bytes", 0), ("workflow_run", {"id": 999}),
        ]:
            with self.subTest(key=key):
                self.artifacts = copy.deepcopy(valid)
                self.artifacts["simulator"]["artifacts"][0][key] = value
                with self.assertRaises(promotion.PromotionError):
                    self.select()



if __name__ == "__main__":
    unittest.main()
