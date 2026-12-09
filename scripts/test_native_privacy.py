#!/usr/bin/env python3
import importlib.util
import tempfile
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

spec = importlib.util.spec_from_file_location(
    "native_privacy", Path(__file__).with_name("check-native-privacy.py")
)
privacy = importlib.util.module_from_spec(spec)
spec.loader.exec_module(privacy)


class NativePrivacyTests(unittest.TestCase):
    def exclusions(self):
        node = ET.Element("cloud-backup")
        for domain in sorted(privacy.DOMAINS):
            ET.SubElement(node, "exclude", domain=domain, path=".")
        return node

    def test_complete_domain_exclusions(self):
        privacy.validate_exclusions(self.exclusions())

    def test_missing_domain(self):
        node = self.exclusions()
        node.remove(node[0])
        with self.assertRaises(ValueError):
            privacy.validate_exclusions(node)

    def test_incomplete_path_or_include(self):
        for tag, path in [("exclude", "one-file"), ("include", ".")]:
            with self.subTest(tag=tag, path=path):
                node = self.exclusions()
                node[0].tag = tag
                node[0].set("path", path)
                with self.assertRaises(ValueError):
                    privacy.validate_exclusions(node)

    def test_missing_device_transfer_section(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            legacy = self.exclusions()
            legacy.tag = "full-backup-content"
            ET.ElementTree(legacy).write(directory / "backup_rules.xml")
            modern = ET.Element("data-extraction-rules")
            modern.append(self.exclusions())
            ET.ElementTree(modern).write(directory / "data_extraction_rules.xml")
            with self.assertRaises(ValueError):
                privacy.validate_rules(directory)

    def test_manifest_cannot_enable_backup(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "AndroidManifest.xml"
            path.write_text(
                '<manifest xmlns:android="http://schemas.android.com/apk/res/android">'
                '<application android:allowBackup="true" '
                'android:fullBackupContent="@xml/backup_rules" '
                'android:dataExtractionRules="@xml/data_extraction_rules"/>'
                '</manifest>',
                encoding="utf-8",
            )
            with self.assertRaises(ValueError):
                privacy.validate_manifest(path)


if __name__ == "__main__":
    unittest.main()
