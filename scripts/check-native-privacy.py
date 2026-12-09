#!/usr/bin/env python3
"""Verify the native privacy configuration without running a mobile build."""
import argparse
import plistlib
import re
import subprocess
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ANDROID = "{http://schemas.android.com/apk/res/android}"
DOMAINS = {
    "root", "file", "database", "sharedpref", "external",
    "device_root", "device_file", "device_database", "device_sharedpref",
}
LANGUAGES = {
    "en", "it", "ca", "de", "es", "fr", "ja", "ko", "nl", "pl", "pt", "tr",
    "uk", "zh-Hans",
}
KEY = "NSLocalNetworkUsageDescription"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def validate_manifest(path):
    app = ET.parse(path).getroot().find("application")
    require(app is not None, "Missing application manifest")
    for key, value in {
        "allowBackup": "false",
        "fullBackupContent": "@xml/backup_rules",
        "dataExtractionRules": "@xml/data_extraction_rules",
    }.items():
        require(app.get(ANDROID + key) == value, f"Unexpected android:{key}")


def validate_exclusions(node):
    require(not node.attrib, "Unexpected backup section attributes")
    require(
        len(node) == len(DOMAINS)
        and all(
            child.tag == "exclude"
            and set(child.attrib) == {"domain", "path"}
            and child.get("path") == "."
            and len(child) == 0
            for child in node
        )
        and {child.get("domain") for child in node} == DOMAINS,
        "Backup rules must exclude every supported app storage domain",
    )


def validate_rules(resources):
    legacy = ET.parse(resources / "backup_rules.xml").getroot()
    require(legacy.tag == "full-backup-content", "Invalid legacy backup root")
    validate_exclusions(legacy)
    modern = ET.parse(resources / "data_extraction_rules.xml").getroot()
    require(
        modern.tag == "data-extraction-rules"
        and [node.tag for node in modern] == ["cloud-backup", "device-transfer"],
        "Cloud and device transfer rules are both required",
    )
    for node in modern:
        validate_exclusions(node)


def validate_ios(runner, project):
    with (runner / "Info.plist").open("rb") as stream:
        info = plistlib.load(stream)
    require(isinstance(info.get(KEY), str) and info[KEY].strip(),
            "Missing iOS local network purpose")
    locales = {path.parent.stem for path in runner.glob("*.lproj/InfoPlist.strings")}
    require(locales == LANGUAGES, "Unexpected iOS purpose localizations")
    source = project.read_text(encoding="utf-8")
    for locale in sorted(LANGUAGES):
        text = (runner / f"{locale}.lproj/InfoPlist.strings").read_text(
            encoding="utf-8"
        )
        match = re.fullmatch(r'\s*"NSLocalNetworkUsageDescription"\s*=\s*"([^"\n]+)";\s*', text)
        require(match is not None and match[1].strip(), f"Invalid purpose: {locale}")
        require(f'{locale}.lproj/InfoPlist.strings' in source,
                f"Missing project localization: {locale}")
        if locale == "en":
            require(match[1] == info[KEY], "English purpose differs from fallback")
    require("InfoPlist.strings in Resources" in source,
            "Missing iOS resource registration")


def validate_ios_bundle(app):
    # Xcode may compile .strings to binary plists; plutil reads either format.
    def purpose(path):
        result = subprocess.run(
            ["plutil", "-extract", KEY, "raw", "-o", "-", str(path)],
            check=True, capture_output=True, text=True,
        )
        require(result.stdout.strip(), f"Empty local network purpose: {path.name}")
        return result.stdout.strip()

    fallback = purpose(app / "Info.plist")
    for locale in sorted(LANGUAGES):
        localized = purpose(app / f"{locale}.lproj/InfoPlist.strings")
        if locale == "en":
            require(localized == fallback, "Bundle English purpose differs from fallback")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--android-manifest", type=Path)
    parser.add_argument("--ios-app", type=Path)
    args = parser.parse_args()
    android = ROOT / "android/app/src/main"
    validate_manifest(android / "AndroidManifest.xml")
    validate_rules(android / "res/xml")
    validate_ios(ROOT / "ios/Runner", ROOT / "ios/Runner.xcodeproj/project.pbxproj")
    if args.android_manifest:
        validate_manifest(args.android_manifest)
    if args.ios_app:
        validate_ios_bundle(args.ios_app)
    print("Native privacy configuration OK: 9 backup domains, 14 iOS localizations")


if __name__ == "__main__":
    main()
