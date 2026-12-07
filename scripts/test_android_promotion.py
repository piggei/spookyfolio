#!/usr/bin/env python3
import copy
import hashlib
import importlib.util
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import zipfile

spec = importlib.util.spec_from_file_location('promotion', Path(__file__).with_name('android-promotion.py'))
promotion = importlib.util.module_from_spec(spec)
spec.loader.exec_module(promotion)


class PromotionTests(unittest.TestCase):
    repo = 'piggei/spookyfolio'
    commit = 'a' * 40
    version = '0.6.0'
    run_id = 123
    workflow_id = 456

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.dist = Path(self.tmp.name)
        self.run_data = {
            'id': self.run_id, 'workflow_id': self.workflow_id,
            'event': 'workflow_dispatch', 'head_branch': 'main',
            'repository': {'full_name': self.repo},
            'head_repository': {'full_name': self.repo},
            'status': 'completed', 'conclusion': 'success',
            'head_sha': self.commit, 'run_attempt': 2,
        }
        self.name = f'spookyfolio-{self.version}-42-android-universal.apk'
        self.apk = self.dist / self.name
        self.apk.write_bytes(b'fake APK bytes: only file integrity is under test')
        self.sha = hashlib.sha256(self.apk.read_bytes()).hexdigest()
        self.manifest = {'applicationId': promotion.PACKAGE, 'version': self.version,
                         'versionCode': '42', 'commit': self.commit,
                         'certificateSha256': promotion.CERT, 'apk': self.name,
                         'apkSha256': self.sha, 'architectures': promotion.ARCHITECTURES}
        self.write_manifest()
        self.checksum = self.dist / f'{self.name}.sha256'
        self.checksum.write_text(f'{self.sha}  {self.name}\n')
        (self.dist / 'release-notes.md').write_text('Reviewed notes\n')

    def write_manifest(self):
        (self.dist / 'release-manifest.txt').write_text(''.join(f'{k}={v}\n' for k, v in self.manifest.items()))

    def validate_run(self, data=None, current=124):
        return promotion.validate_run(self.run_data if data is None else data,
                                      self.workflow_id, self.repo, self.run_id, current)

    def verify_files(self, sha=None):
        return promotion.verify_files(self.dist, self.commit, self.version, self.sha if sha is None else sha)

    def test_select_latest_successful_attempt(self):
        self.assertEqual(self.validate_run(), 'spookyfolio-qualified-123-2')

    def test_reject_wrong_run_provenance(self):
        for key, value in (('id', 99), ('workflow_id', 99), ('head_branch', 'feature'),
                           ('event', 'push'), ('conclusion', 'failure'),
                           ('status', 'in_progress'), ('run_attempt', 0),
                           ('head_sha', 'bad'), ('repository', {'full_name': 'other/fork'}),
                           ('head_repository', None)):
            with self.subTest(key=key):
                data = copy.deepcopy(self.run_data)
                data[key] = value
                with self.assertRaises(promotion.PromotionError):
                    self.validate_run(data)
        with self.assertRaises(promotion.PromotionError):
            self.validate_run(current=self.run_id)

    def test_artifact_selection_and_expiration(self):
        name = self.validate_run()
        artifact = {'name': name, 'id': 42, 'expired': False, 'size_in_bytes': 1234,
                    'workflow_run': {'id': self.run_id}}
        data = {'total_count': 1, 'artifacts': [artifact]}
        self.assertEqual(promotion.validate_artifact(data, name, self.run_id), 42)
        for key, value in (('expired', True), ('name', 'legacy-build'),
                           ('size_in_bytes', 0), ('workflow_run', {'id': 999})):
            with self.subTest(key=key):
                invalid = copy.deepcopy(data)
                invalid['artifacts'][0][key] = value
                with self.assertRaises(promotion.PromotionError):
                    promotion.validate_artifact(invalid, name, self.run_id)
        for bad in ({'total_count': 0, 'artifacts': []}, {'total_count': 2, 'artifacts': [artifact, artifact]}):
            with self.assertRaises(promotion.PromotionError):
                promotion.validate_artifact(bad, name, self.run_id)

    def test_exact_tested_binary(self):
        self.assertEqual(self.verify_files(), self.manifest)
        self.assertEqual(self.verify_files(self.sha.upper()), self.manifest)
        with self.assertRaises(promotion.PromotionError):
            self.verify_files('b' * 64)
        self.apk.write_bytes(b'different binary')
        with self.assertRaises(promotion.PromotionError):
            self.verify_files()

    def test_manifest_validation(self):
        for key, value in (('version', '0.5.0'), ('commit', 'b' * 40),
                           ('versionCode', '39'), ('versionCode', '2100000001'),
                           ('versionCode', '042'), ('certificateSha256', 'b' * 64),
                           ('apk', '../escape.apk'), ('applicationId', 'io.other.app'),
                           ('architectures', 'x86_64')):
            with self.subTest(key=key, value=value):
                old = self.manifest[key]
                self.manifest[key] = value
                self.write_manifest()
                with self.assertRaises(promotion.PromotionError):
                    self.verify_files()
                self.manifest[key] = old
        self.write_manifest()
        path = self.dist / 'release-manifest.txt'
        with path.open('a') as f:
            f.write('version=0.6.0\n')
        with self.assertRaises(promotion.PromotionError):
            self.verify_files()

    def test_reject_bad_checksum_and_extra_files(self):
        self.checksum.write_text('b' * 64 + '  ' + self.name + '\n')
        with self.assertRaises(promotion.PromotionError):
            self.verify_files()
        self.checksum.write_text(f'{self.sha}  {self.name}\n')
        (self.dist / 'extra.apk').write_bytes(b'extra')
        with self.assertRaises(promotion.PromotionError):
            self.verify_files()

    def test_reject_symlink(self):
        self.apk.unlink()
        self.apk.symlink_to(self.dist / 'release-notes.md')
        with self.assertRaises(promotion.PromotionError):
            self.verify_files()

    def test_reverify_without_rewriting_original_artifact(self):
        # The real shell verifier is exercised with synthetic APK bytes and fake
        # SDK tools; this tests orchestration, not Android cryptography.
        with tempfile.TemporaryDirectory() as workdir:
            work = Path(workdir)
            dist = work / 'dist'
            dist.mkdir()
            for path in self.dist.iterdir():
                (dist / path.name).write_bytes(path.read_bytes())
            apk = dist / self.name
            with zipfile.ZipFile(apk, 'w') as archive:
                for abi in ('armeabi-v7a', 'arm64-v8a', 'x86_64'):
                    for lib in ('libapp.so', 'libflutter.so'):
                        archive.writestr(f'lib/{abi}/{lib}', b'fake native library')
            sha = hashlib.sha256(apk.read_bytes()).hexdigest()
            manifest = dict(self.manifest, apkSha256=sha)
            (dist / 'release-manifest.txt').write_text(''.join(f'{k}={v}\n' for k, v in manifest.items()))
            (dist / f'{self.name}.sha256').write_text(f'{sha}  {self.name}\n')
            tools = work / 'sdk/build-tools/36.0.0'
            tools.mkdir(parents=True)
            signer = tools / 'apksigner'
            signer.write_text('#!/bin/sh\nprintf "Signer #1 certificate SHA-256 digest: %s\\n" "$FAKE_CERT"\n')
            signer.chmod(0o755)
            aapt = tools / 'aapt'
            aapt.write_text("#!/bin/sh\ncat <<'EOF'\n"
                            f"package: name='{promotion.PACKAGE}' versionCode='42' versionName='{self.version}'\n"
                            "sdkVersion:'24'\ntargetSdkVersion:'36'\nEOF\n")
            aapt.chmod(0o755)
            env = {'ANDROID_HOME': str(work / 'sdk'), 'FAKE_CERT': promotion.CERT,
                   'EXPECTED_COMMIT': self.commit, 'EXPECTED_VERSION': self.version,
                   'QUALIFIED_APK_SHA256': sha, 'GITHUB_REPOSITORY': self.repo,
                   'GITHUB_OUTPUT': str(work / 'output')}
            original = {p.name: p.read_bytes() for p in dist.iterdir()}
            old_cwd = Path.cwd()
            try:
                os.chdir(work)
                with patch.dict(os.environ, env), patch.object(promotion, 'github_api', return_value=[[]]):
                    promotion.verify()
                    self.assertEqual((work / 'output').read_text(), f'apk={self.name}\n')
                    with patch.dict(os.environ, {'FAKE_CERT': '0' * 64}):
                        with self.assertRaises(promotion.subprocess.CalledProcessError):
                            promotion.verify()
                with patch.dict(os.environ, env), patch.object(promotion, 'github_api', return_value=[[{'assets': [{'name': 'spookyfolio-0.7.0-50-android-universal.apk'}]}]]):
                    with self.assertRaises(promotion.PromotionError):
                        promotion.verify()
            finally:
                os.chdir(old_cwd)
            self.assertEqual({p.name: p.read_bytes() for p in dist.iterdir()}, original)

    def test_monotonic_published_floor(self):
        pages = [[{'assets': [{'name': 'spookyfolio-0.5.0-39-android-universal.apk'}]}],
                 [{'assets': [{'name': 'spookyfolio-0.6.0-50-android-universal.apk'},
                               {'name': 'release-manifest.txt'}]}]]
        self.assertEqual(promotion.published_floor(pages), 50)
        self.assertEqual(promotion.published_floor([[]]), 39)
        with self.assertRaises(promotion.PromotionError):
            promotion.published_floor([[{'assets': [{'name': 'unknown-android-universal.apk'}]}]])


if __name__ == '__main__':
    unittest.main()
