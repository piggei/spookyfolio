#!/usr/bin/env python3
"""Report missing verification hashes from failed strict Android CI logs.

Only downloads bytes from Maven Central or Google Maven; never modifies metadata,
executes the downloads, accepts a mismatched pinned hash or retries Gradle.
Output is diagnostic evidence for maintainer review, not automatic trust.
"""
import argparse
import hashlib
from pathlib import Path
import re
import time
import urllib.error
import urllib.request
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
NS = "{https://schema.gradle.org/dependency-verification}"
PART = r"[A-Za-z0-9_.-]+"
ENTRY = re.compile(
    rf"({PART}) \(({PART}):({PART}):({PART})\) from repository"
)
MAX_BYTES = 128 * 1024 * 1024


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        raise ValueError(f"Unexpected redirect: HTTP {code}")


def main():
    xml = ET.parse(ROOT / "android/gradle/verification-metadata.xml")
    known = {
        (c.attrib["group"], c.attrib["name"], c.attrib["version"], a.attrib["name"])
        for c in xml.getroot().find(NS + "components")
        for a in c
    }
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--artifact", action="append", default=[],
                        help="Previously observed group:artifact:version:filename")
    parser.add_argument("logs", nargs="*")
    args = parser.parse_args()
    missing = set()

    def add(parts):
        if len(parts) != 4 or any(
            not re.fullmatch(PART, part) or part in {".", ".."} for part in parts
        ):
            raise ValueError("Invalid artifact coordinate")
        group, artifact, version, filename = parts
        if any(not p for p in group.split(".")):
            raise ValueError("Invalid Maven group")
        if not filename.startswith(f"{artifact}-{version}"):
            raise ValueError("Invalid artifact filename")
        if parts in known:
            print("Already pinned; investigate failure:", ":".join(parts))
            return
        missing.add(parts)

    for value in args.artifact:
        add(tuple(value.split(":")))
    for arg in args.logs:
        log = Path(arg)
        if not log.is_file():
            continue
        for match in ENTRY.finditer(log.read_text(encoding="utf-8", errors="replace")):
            filename, group, artifact, version = match.groups()
            add((group, artifact, version, filename))

    print("Unpinned artifacts requested or named in logs:", len(missing))
    opener = urllib.request.build_opener(NoRedirect())
    for group, artifact, version, filename in sorted(missing)[:40]:
        google = group == "androidx" or group.startswith("androidx.") or (
            group == "com.android" or group.startswith("com.android.")
        )
        base = ("https://dl.google.com/dl/android/maven2/" if google
                else "https://repo.maven.apache.org/maven2/")
        url = base + group.replace(".", "/") + "/" + artifact + "/" + version + "/" + filename
        for attempt in range(3):
            digest = hashlib.sha256()
            size = 0
            try:
                request = urllib.request.Request(
                    url, headers={"Accept-Encoding": "identity"}
                )
                with opener.open(request, timeout=30) as response:
                    if response.status != 200 or response.geturl() != url:
                        raise ValueError("Unexpected response")
                    while True:
                        data = response.read(1024 * 1024)
                        if not data:
                            break
                        size += len(data)
                        if size > MAX_BYTES:
                            raise ValueError("Artifact exceeds diagnostic size limit")
                        digest.update(data)
                if not size:
                    raise ValueError("Empty response")
                print("SF_MISSING_SHA256", group, artifact, version, filename,
                      digest.hexdigest(), size, sep="\t", flush=True)
                print("Source:", url, flush=True)
                break
            except urllib.error.HTTPError as error:
                if error.code == 429 and attempt < 2:
                    print("HTTP 429; retrying diagnostic download:", url, flush=True)
                    time.sleep(30 * (attempt + 1))
                    continue
                print("Download failed:", url, str(error), flush=True)
                break
            except (OSError, ValueError) as error:
                print("Download failed:", url, str(error), flush=True)
                break
    if len(missing) > 40:
        print("Diagnostic limited to first 40 distinct missing artifacts")


if __name__ == "__main__":
    main()
