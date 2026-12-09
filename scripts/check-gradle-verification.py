#!/usr/bin/env python3
"""Reject weakened or malformed Android dependency verification metadata."""
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

NS = "https://schema.gradle.org/dependency-verification"
XSI = "http://www.w3.org/2001/XMLSchema-instance"
DEFAULT = Path(__file__).resolve().parents[1] / "android/gradle/verification-metadata.xml"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def validate(data):
    require(b"<!DOCTYPE" not in data.upper() and b"<!ENTITY" not in data.upper(),
            "DTD and entities are not permitted")
    root = ET.fromstring(data)
    def tag(name):
        return f"{{{NS}}}{name}"
    require(root.tag == tag("verification-metadata"), "Unexpected root")
    require(set(root.attrib) <= {f"{{{XSI}}}schemaLocation"}, "Unexpected root attributes")
    require([e.tag for e in root] == [tag("configuration"), tag("components")],
            "Unexpected root elements")
    config, components = root
    require(not config.attrib and not components.attrib, "Unexpected attributes")
    require([e.tag for e in config] == [tag("verify-metadata"), tag("verify-signatures")],
            "Unexpected configuration or trust exceptions")
    require(all(not e.attrib and not len(e) for e in config), "Invalid configuration")
    require(config[0].text == "true" and config[1].text == "false",
            "Expected SHA-256 policy with metadata verification enabled")
    seen = set()
    count = 0
    for component in components:
        require(component.tag == tag("component"), "Unexpected component element")
        require(set(component.attrib) == {"group", "name", "version"}, "Invalid coordinates")
        key = tuple(component.get(k) for k in ("group", "name", "version"))
        require(all(key) and key not in seen, f"Empty or duplicate coordinates: {key}")
        require("SNAPSHOT" not in key[2].upper(), f"Snapshot dependency: {key}")
        seen.add(key)
        names = set()
        require(len(component) > 0, f"No artifacts: {key}")
        for artifact in component:
            require(artifact.tag == tag("artifact") and set(artifact.attrib) == {"name"},
                    f"Invalid artifact: {key}")
            name = artifact.get("name")
            require(name and name not in names and "/" not in name and "\\" not in name,
                    f"Invalid or duplicate artifact: {key}/{name}")
            names.add(name)
            require(len(artifact) == 1 and artifact[0].tag == tag("sha256"),
                    f"Expected exactly one SHA-256: {key}/{name}")
            checksum = artifact[0]
            require(set(checksum.attrib) <= {"value", "origin"} and not len(checksum),
                    f"Unexpected checksum exception: {key}/{name}")
            require(re.fullmatch(r"[0-9a-f]{64}", checksum.get("value", "")),
                    f"Invalid SHA-256: {key}/{name}")
            count += 1
    require(seen and count, "Empty verification metadata")
    return len(seen), count


if __name__ == "__main__":
    try:
        components, artifacts = validate(DEFAULT.read_bytes())
        print(f"Verification policy OK: {components} components, {artifacts} artifacts")
    except (OSError, ValueError, ET.ParseError) as error:
        sys.exit(f"STOP: {error}")
