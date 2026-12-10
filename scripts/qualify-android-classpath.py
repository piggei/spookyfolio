#!/usr/bin/env python3
"""Compare the actual Android dependency graphs and rescan exact versions."""
import argparse
from datetime import datetime, timezone
import hashlib
import importlib.util
import json
from pathlib import Path
import re
import sys

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parents[1]
SETTINGS = "android:settings"
RUNTIME = "android::app:releaseRuntimeClasspath"


def read_inventory(path):
    graphs = {SETTINGS: set(), RUNTIME: set()}
    counts = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line.startswith("SF_AUDIT\t"):
            continue
        _, kind, scope, value = line.split("\t", 3)
        if scope not in graphs:
            continue
        if kind in {"UNRESOLVED", "MISSING"}:
            raise ValueError(f"{scope}: {kind}: {value}")
        if kind == "COUNT":
            count = int(value)
            if scope in counts and counts[scope] != count:
                raise ValueError("Inconsistent count for " + scope)
            counts[scope] = count
        if kind == "GAV":
            graphs[scope].add(value)
    for scope, graph in graphs.items():
        if not graph or len(graph) != counts.get(scope):
            raise ValueError(f"Missing/incomplete graph: {scope}")
    return graphs


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--evidence-dir", type=Path, required=True)
    evidence = parser.parse_args().evidence_dir.resolve()
    target = evidence / "actual-classpath-validation.json"
    target.unlink(missing_ok=True)
    old = read_inventory(evidence / "dependency-inventory.tsv")
    actual = read_inventory(evidence / "actual-classpath.log")
    if old[RUNTIME] != actual[RUNTIME]:
        print("Runtime removed:", sorted(old[RUNTIME] - actual[RUNTIME]))
        print("Runtime added:", sorted(actual[RUNTIME] - old[RUNTIME]))
        raise ValueError("Android runtime graph changed")
    settings = (ROOT / "android/settings.gradle.kts").read_text()
    match = re.search(r"resolutionStrategy\.force\((.*?)\n\s*\)", settings, re.S)
    if not match:
        raise ValueError("Missing build-time pins")
    pins = set(re.findall(r'"([^"]+)"', match.group(1)))
    if len(pins) != 7:
        raise ValueError("Unexpected pin list")
    for pin in pins:
        key = pin.rsplit(":", 1)[0]
        chosen = {v for v in actual[SETTINGS] if v.rsplit(":", 1)[0] == key}
        if chosen != {pin}:
            raise ValueError(f"Actual settings pin mismatch: {pin}: {chosen}")
    spec = importlib.util.spec_from_file_location(
        "candidate_verifier", ROOT / "scripts/verify-android-classpath-candidate.py")
    verifier = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(verifier)
    records = verifier.scan(sorted(actual[SETTINGS] | actual[RUNTIME]))
    for record in records:
        record["scopes"] = [scope for scope, graph in actual.items()
                            if record["coordinate"] in graph]
    matches = [r for r in records if r["vulnerabilities"]]
    result = {
        "checkedAt": datetime.now(timezone.utc).isoformat(),
        "verificationMetadataSha256": hashlib.sha256(
            (ROOT / "android/gradle/verification-metadata.xml").read_bytes()
        ).hexdigest(),
        "settingsComponents": len(actual[SETTINGS]),
        "runtimeComponents": len(actual[RUNTIME]),
        "runtimeUnchanged": True,
        "pins": sorted(pins),
        "settingsAdded": sorted(actual[SETTINGS] - old[SETTINGS]),
        "settingsRemoved": sorted(old[SETTINGS] - actual[SETTINGS]),
        "osv": records,
        "componentsWithMatches": len(matches),
        "advisoryMatches": sum(len(r["vulnerabilities"]) for r in matches),
    }
    target.write_text(json.dumps(result, indent=2) + "\n")
    print(json.dumps({k: v for k, v in result.items() if k != "osv"}, indent=2))
    print("Report:", target)
    if matches:
        raise ValueError("OSV matches require review")
    print("PASS: actual settings pins, unchanged runtime, no OSV matches in both graphs.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError) as error:
        sys.exit(f"STOP: {error}")
