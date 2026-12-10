#!/usr/bin/env python3
"""Verify proposed checksum additions directly against Maven Central and OSV.

No Gradle execution, repository changes, production signing or artifact execution.
Maven Central byte comparison is independent of the local Gradle cache, not
independent publisher signature verification.
"""
import argparse
from datetime import datetime, timezone
import hashlib
import importlib.util
import json
from pathlib import Path
import re
import sys
import urllib.request
import xml.etree.ElementTree as ET

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parents[1]
BASELINE = ROOT / "android/gradle/verification-metadata.xml"
NS = "{https://schema.gradle.org/dependency-verification}"
MAVEN = "https://repo.maven.apache.org/maven2/"
OSV = "https://api.osv.dev/v1/querybatch"
SEGMENT = re.compile(r"[A-Za-z0-9_.-]+")
SHA256 = re.compile(r"[0-9a-f]{64}")
MAX_ARTIFACT = 128 * 1024 * 1024


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        raise ValueError(f"Unexpected HTTP redirect ({code}): {req.full_url}")


OPENER = urllib.request.build_opener(NoRedirect())


def require(condition, message):
    if not condition:
        raise ValueError(message)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def coordinates(value):
    parts = value.split(":")
    require(len(parts) == 3 and all(SEGMENT.fullmatch(p) and p not in {".", ".."}
                                    for p in parts), "Invalid Maven coordinate")
    return tuple(parts)


def metadata_entries(data):
    root = ET.fromstring(data)
    return {
        (c.attrib["group"], c.attrib["name"], c.attrib["version"], a.attrib["name"]):
        a.find(NS + "sha256").attrib["value"]
        for c in root.find(NS + "components")
        for a in c
    }


def verify_artifact(key, expected):
    group, artifact, version, filename = key
    url = MAVEN + group.replace(".", "/") + "/" + artifact + "/" + version + "/" + filename
    request = urllib.request.Request(url, headers={"Accept-Encoding": "identity"})
    sha = hashlib.sha256()
    size = 0
    with OPENER.open(request, timeout=90) as response:
        require(response.status == 200 and response.geturl() == url,
                "Unexpected artifact response")
        while True:
            chunk = response.read(1024 * 1024)
            if not chunk:
                break
            size += len(chunk)
            require(size <= MAX_ARTIFACT, "Artifact exceeds audit limit")
            sha.update(chunk)
    actual = sha.hexdigest()
    require(size > 0 and actual == expected, f"Checksum mismatch: {url}")
    return {"coordinate": ":".join(key[:3]), "file": filename,
            "url": url, "bytes": size, "sha256": actual}


def osv_batch(batch):
    request = urllib.request.Request(
        OSV, data=json.dumps({"queries": batch}).encode("utf-8"),
        headers={"Content-Type": "application/json"}, method="POST",
    )
    with OPENER.open(request, timeout=90) as response:
        require(response.status == 200 and response.geturl() == OSV,
                "Unexpected OSV response")
        results = json.load(response)["results"]
    require(isinstance(results, list) and len(results) == len(batch),
            "OSV response count mismatch")
    return results


def scan(components):
    queries = []
    for value in components:
        group, artifact, version = coordinates(value)
        queries.append({"package": {"ecosystem": "Maven", "name": group + ":" + artifact},
                        "version": version})
    records = []
    for offset in range(0, len(queries), 100):
        batch = queries[offset:offset + 100]
        for index, result in enumerate(osv_batch(batch)):
            matches = list(result.get("vulns", []))
            token = result.get("next_page_token")
            seen = set()
            while token:
                require(token not in seen and len(seen) < 100,
                        "Unexpected OSV pagination")
                seen.add(token)
                result = osv_batch([dict(batch[index], page_token=token)])[0]
                matches.extend(result.get("vulns", []))
                token = result.get("next_page_token")
            for match in matches:
                require(isinstance(match.get("id"), str) and match["id"],
                        "Invalid OSV advisory record")
            records.append({"coordinate": components[offset + index],
                            "vulnerabilities": matches})
        print(f"OSV: {len(records)}/{len(queries)}", flush=True)
    return records


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--evidence-dir", required=True, type=Path)
    evidence = parser.parse_args().evidence_dir.resolve()
    require(not evidence.is_relative_to(ROOT), "Evidence directory must be outside repository")
    delta_path = evidence / "classpath-verification-delta.json"
    candidate_path = evidence / "verification-metadata.candidate.xml"
    report = evidence / "classpath-candidate-validation.json"
    # Never leave a stale PASS report after a new unsuccessful run.
    report.unlink(missing_ok=True)
    delta = json.loads(delta_path.read_text(encoding="utf-8"))
    baseline, candidate = BASELINE.read_bytes(), candidate_path.read_bytes()
    require(digest(baseline) == delta["baselineSha256"], "Baseline SHA-256 mismatch")

    spec = importlib.util.spec_from_file_location(
        "verification_policy", ROOT / "scripts/check-gradle-verification.py")
    policy = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(policy)
    policy.validate(baseline)
    policy.validate(candidate)
    old, new = metadata_entries(baseline), metadata_entries(candidate)
    require(all(new.get(key) == value for key, value in old.items()),
            "Existing verification metadata changed or was removed")
    added = {}
    for item in delta["newArtifacts"]:
        key = (item["group"], item["artifact"], item["version"], item["file"])
        coordinates(":".join(key[:3]))
        require(all(SEGMENT.fullmatch(part) and part not in {".", ".."}
                    for part in key), "Invalid artifact path")
        require(all(part not in {"", ".", ".."} for part in key[0].split(".")),
                "Invalid Maven group")
        require(key[3].startswith(key[1] + "-" + key[2]) and
                key[3].endswith((".jar", ".pom", ".module")),
                "Unexpected artifact filename")
        require(key not in added and SHA256.fullmatch(item["sha256"]),
                "Duplicate or invalid checksum")
        added[key] = item["sha256"]
    require(added and added == {key: new[key] for key in new.keys() - old.keys()},
            "Candidate XML additions do not exactly match the delta")

    settings = (ROOT / "android/settings.gradle.kts").read_text(encoding="utf-8")
    match = re.search(r"resolutionStrategy\.force\((.*?)\n\s*\)", settings, re.S)
    require(match is not None, "Missing classpath pins")
    pins = re.findall(r'"([^"]+)"', match.group(1))
    require(len(pins) == 7 and pins == delta["pins"], "Classpath pin mismatch")
    components = sorted(set(delta["components"]))
    require(len(components) == len(delta["components"]) and set(pins).issubset(components),
            "Incomplete candidate coordinates")
    for value in components:
        coordinates(value)
    for pin in pins:
        group, artifact, version = coordinates(pin)
        require(not any(coordinates(c)[:2] == (group, artifact) and c != pin
                        for c in components), "Multiple versions of a pinned coordinate")
        require(any(key[:3] == (group, artifact, version) and key[3].endswith(".jar")
                    for key in new), "Missing pinned JAR checksum")

    verified = []
    for key, expected in sorted(added.items()):
        verified.append(verify_artifact(key, expected))
        print(f"SHA256 {len(verified)}/{len(added)} OK: {key[3]}", flush=True)

    records = scan(components)
    matches = [record for record in records if record["vulnerabilities"]]
    result = {
        "checkedAt": datetime.now(timezone.utc).isoformat(),
        "baselineSha256": digest(baseline),
        "candidateSha256": digest(candidate),
        "deltaSha256": digest(delta_path.read_bytes()),
        "pins": pins,
        "verifiedArtifacts": verified,
        "osv": {"endpoint": OSV, "components": records},
        "summary": {
            "baselineArtifacts": len(old), "candidateArtifacts": len(new),
            "newArtifactsVerified": len(verified), "componentsChecked": len(records),
            "componentsWithMatches": len(matches),
            "advisoryMatches": sum(len(r["vulnerabilities"]) for r in matches),
        },
    }
    temporary = report.with_suffix(".tmp")
    temporary.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    temporary.replace(report)
    print(json.dumps(result["summary"], indent=2))
    for record in matches:
        print(record["coordinate"], ", ".join(v["id"] for v in record["vulnerabilities"]))
    print("Report:", report)
    if matches:
        raise SystemExit("STOP: OSV matches require review")
    print("PASS: new bytes match Maven Central; no OSV matches in candidate graph.")
    print("Actual settings classpath and Android build qualification remain pending.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, TypeError, ET.ParseError) as error:
        sys.exit(f"STOP: {error}")
