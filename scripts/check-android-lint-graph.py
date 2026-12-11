#!/usr/bin/env python3
"""Verify the resolved Android Lint graph and A3 security pins."""

import sys
from pathlib import Path

PINS = {
    "com.google.guava:guava:33.7.2-jre",
    "org.apache.commons:commons-lang3:3.20.0",
    "org.apache.httpcomponents:httpclient:4.5.14",
    "org.bouncycastle:bcpkix-jdk18on:1.87",
    "org.bouncycastle:bcprov-jdk18on:1.87",
    "org.bouncycastle:bcutil-jdk18on:1.87",
}

REQUIRED = {
    ":app:androidLintTool",
    ":flutter_secure_storage:androidLintTool",
    ":jni:androidLintTool",
    ":jni_flutter:androidLintTool",
    ":package_info_plus:androidLintTool",
    ":shared_preferences_android:androidLintTool",
    ":url_launcher_android:androidLintTool",
}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def validate(lines):
    configurations = set()
    graphs = {}
    counts = {}
    files = {}

    for line in lines:
        if not line.startswith("SF_LINT\t"):
            continue

        _, kind, scope, value = line.split("\t", 3)

        require(kind != "UNRESOLVED", line)

        if not scope.endswith(":androidLintTool"):
            continue

        if kind == "CONFIG":
            require(value == "true", f"Not resolvable: {scope}")
            configurations.add(scope)
        elif kind == "COUNT":
            require(scope not in counts, f"Duplicate count: {scope}")
            counts[scope] = int(value)
        elif kind == "FILES":
            require(scope not in files, f"Duplicate files: {scope}")
            files[scope] = int(value)
        elif kind == "GAV":
            graphs.setdefault(scope, set()).add(value)

    require(REQUIRED <= configurations,
            f"Missing required configurations: {REQUIRED - configurations}")

    require(configurations == set(graphs) == set(counts) == set(files),
            "Incomplete Lint inventory")

    for scope, entries in sorted(graphs.items()):
        require(entries and len(entries) == counts[scope],
                f"Invalid coordinate count: {scope}")

        require(files[scope] > 0, f"No artifact files: {scope}")

        for pin in sorted(PINS):
            name = pin.rsplit(":", 1)[0]
            selected = {
                entry for entry in entries
                if entry.rsplit(":", 1)[0] == name
            }

            require(selected == {pin},
                    f"{scope}: expected {pin}, got {selected}")

        print(
            f"{scope}: {len(entries)} coordinates, "
            f"{files[scope]} artifact files, six pins PASS"
        )

    print(f"Android Lint graph gate: PASS ({len(graphs)} graphs)")

    return graphs


if __name__ == "__main__":
    try:
        validate(Path(sys.argv[1]).read_text().splitlines())
    except (OSError, ValueError, IndexError) as error:
        sys.exit(f"STOP: {error}")
