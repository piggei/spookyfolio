#!/usr/bin/env python3
"""Resolve candidate build dependencies without applying AGP or Kotlin.

The generated checksum metadata is review evidence, not an accepted baseline.
Never run with production signing credentials.
"""
import argparse
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
ANDROID = ROOT / "android"
NS = "{https://schema.gradle.org/dependency-verification}"
BASELINE = ANDROID / "gradle/verification-metadata.xml"


def entries(path):
    return {
        (c.attrib["group"], c.attrib["name"], c.attrib["version"], a.attrib["name"]):
        a.find(NS + "sha256").attrib["value"]
        for c in ET.parse(path).getroot().find(NS + "components")
        for a in c
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output-dir", type=Path, required=True)
    output = parser.parse_args().output_dir.resolve()
    if output.is_relative_to(ROOT):
        raise SystemExit("STOP: use an evidence directory outside the repository")
    output.mkdir(parents=True, exist_ok=True)

    spec = importlib.util.spec_from_file_location(
        "verification_policy", ROOT / "scripts/check-gradle-verification.py"
    )
    policy = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(policy)
    policy.validate(BASELINE.read_bytes())

    settings = (ANDROID / "settings.gradle.kts").read_text()
    match = re.search(r"resolutionStrategy\.force\((.*?)\n\s*\)", settings, re.S)
    if not match:
        raise SystemExit("STOP: candidate pins missing")
    pins = re.findall(r'"([^"]+)"', match.group(1))
    if len(pins) != 7 or len({p.rsplit(":", 1)[0] for p in pins}) != 7:
        raise SystemExit("STOP: unexpected candidate pin list")
    if any(not re.fullmatch(r"[A-Za-z0-9_.-]+:[A-Za-z0-9_.-]+:[A-Za-z0-9_.-]+", p)
           for p in pins):
        raise SystemExit("STOP: invalid candidate coordinate")
    agp = re.search(r'id\("com\.android\.application"\) version "([^"]+)"', settings)
    kotlin = re.search(r'id\("org\.jetbrains\.kotlin\.android"\) version "([^"]+)"', settings)
    if not agp or not kotlin:
        raise SystemExit("STOP: missing plugin versions")

    build = '''
import org.gradle.api.artifacts.component.ModuleComponentIdentifier
import org.gradle.api.artifacts.result.UnresolvedDependencyResult
import org.gradle.api.attributes.*
import org.gradle.api.attributes.java.*
import org.gradle.api.attributes.plugin.GradlePluginApiVersion

plugins {
    id 'java-gradle-plugin'
}

repositories {
    google {
        content { includeGroupByRegex('androidx(\\\\..*)?'); includeGroupByRegex('com\\\\.android(\\\\..*)?') }
    }
    mavenCentral {
        content { excludeGroupByRegex('androidx(\\\\..*)?'); excludeGroupByRegex('com\\\\.android(\\\\..*)?') }
    }
    gradlePluginPortal {
        content { excludeGroupByRegex('androidx(\\\\..*)?'); excludeGroupByRegex('com\\\\.android(\\\\..*)?') }
    }
}

def candidate = configurations.create('securityCandidate') {
    canBeResolved = true
    canBeConsumed = false
    attributes {
        attribute(Usage.USAGE_ATTRIBUTE, objects.named(Usage, Usage.JAVA_RUNTIME))
        attribute(Category.CATEGORY_ATTRIBUTE, objects.named(Category, Category.LIBRARY))
        attribute(LibraryElements.LIBRARY_ELEMENTS_ATTRIBUTE, objects.named(LibraryElements, LibraryElements.JAR))
        attribute(Bundling.BUNDLING_ATTRIBUTE, objects.named(Bundling, Bundling.EXTERNAL))
        attribute(TargetJvmEnvironment.TARGET_JVM_ENVIRONMENT_ATTRIBUTE,
                  objects.named(TargetJvmEnvironment, TargetJvmEnvironment.STANDARD_JVM))
        attribute(TargetJvmVersion.TARGET_JVM_VERSION_ATTRIBUTE, JavaVersion.current().majorVersion.toInteger())
        attribute(GradlePluginApiVersion.GRADLE_PLUGIN_API_VERSION_ATTRIBUTE,
                  objects.named(GradlePluginApiVersion, gradle.gradleVersion))
    }
    resolutionStrategy.force(PINS)
}

dependencies.add(candidate.name, 'com.android.tools.build:gradle:AGP_VERSION')
dependencies.add(candidate.name, 'org.jetbrains.kotlin:kotlin-gradle-plugin:KOTLIN_VERSION')

tasks.register('sfAuditCandidate') {
    doLast {
        def result = candidate.incoming.resolutionResult
        def unresolved = result.allDependencies.findAll { it instanceof UnresolvedDependencyResult }
        unresolved.each { println(it.failure.message) }
        if (!unresolved.isEmpty()) throw new GradleException('Unresolved candidate dependencies')
        def gavs = result.allComponents.findAll {
            it.id instanceof ModuleComponentIdentifier
        }.collect {
            def id = it.id
            id.group + ':' + id.module + ':' + id.version
        } as Set
        def expected = [PINS] as Set
        if (!gavs.containsAll(expected)) {
            throw new GradleException('Missing expected pins: ' + (expected - gavs))
        }
        // Download and checksum selected files; never apply these plugins.
        candidate.incoming.artifacts.artifactFiles.files
        gavs.sort().each { println("SF_CANDIDATE\\t" + it) }
    }
}
'''.replace("PINS", ", ".join("'" + p + "'" for p in pins))
    build = build.replace("AGP_VERSION", agp.group(1)).replace("KOTLIN_VERSION", kotlin.group(1))
    env = {k: v for k, v in os.environ.items() if not k.startswith("SPOOKYFOLIO_KEY")}
    env["PYTHONDONTWRITEBYTECODE"] = "1"
    with tempfile.TemporaryDirectory(prefix="sf-build-audit-") as directory:
        work = Path(directory)
        (work / "settings.gradle").write_text("rootProject.name = 'spookyfolio-build-audit'\n")
        (work / "build.gradle").write_text(build)
        (work / "gradle").mkdir()
        metadata = work / "gradle/verification-metadata.xml"
        shutil.copyfile(BASELINE, metadata)
        command = [
            str(ANDROID / "gradlew"), "--project-dir", str(work),
            "--no-daemon", "--no-parallel", "--no-configuration-cache",
            "--max-workers=1", "--console=plain", "-Dorg.gradle.jvmargs=-Xmx1536m",
            "--write-verification-metadata", "sha256", "sfAuditCandidate",
        ]
        lines = []
        log = output / "classpath-candidate.log"
        with log.open("w", encoding="utf-8") as stream:
            with subprocess.Popen(command, env=env, cwd=work, text=True,
                                  stdout=subprocess.PIPE, stderr=subprocess.STDOUT) as process:
                for line in process.stdout:
                    print(line, end="")
                    stream.write(line)
                    if line.startswith("SF_CANDIDATE\t"):
                        lines.append(line.strip().split("\t", 1)[1])
                if process.wait():
                    raise SystemExit("STOP: candidate resolution failed; see " + str(log))
        if not lines or not set(pins).issubset(lines):
            raise SystemExit("STOP: incomplete candidate inventory")
        policy.validate(metadata.read_bytes())
        old, new = entries(BASELINE), entries(metadata)
        if any(new.get(key) != value for key, value in old.items()):
            raise SystemExit("STOP: existing trusted checksum changed or was removed")
        delta = [
            {"group": key[0], "artifact": key[1], "version": key[2],
             "file": key[3], "sha256": new[key]}
            for key in sorted(new.keys() - old.keys())
        ]
        if not delta:
            raise SystemExit("STOP: expected new checksum entries")
        shutil.copyfile(metadata, output / "verification-metadata.candidate.xml")
        (output / "classpath-verification-delta.json").write_text(
            json.dumps({
                "baselineSha256": hashlib.sha256(BASELINE.read_bytes()).hexdigest(),
                "pins": pins, "components": sorted(set(lines)), "newArtifacts": delta,
            }, indent=2) + "\n"
        )
        (output / "classpath-candidate.tsv").write_text("\n".join(sorted(set(lines))) + "\n")
        print(f"Candidate: {len(set(lines))} components; {len(delta)} new artifact hashes")
        print("Evidence:", output)
        print("NOT TRUSTED YET: review and independently verify the new checksums.")


if __name__ == "__main__":
    main()
