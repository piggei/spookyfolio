#!/usr/bin/env python3
"""Regression tests for the Gradle verification policy."""
import importlib.util
from pathlib import Path
import unittest

spec = importlib.util.spec_from_file_location(
    "verification", Path(__file__).with_name("check-gradle-verification.py")
)
verification = importlib.util.module_from_spec(spec)
spec.loader.exec_module(verification)

VALID = f"""<verification-metadata xmlns="{verification.NS}">
<configuration><verify-metadata>true</verify-metadata><verify-signatures>false</verify-signatures></configuration>
<components><component group="example" name="library" version="1.0">
<artifact name="library.jar"><sha256 value="{'a' * 64}" origin="test"/></artifact>
</component></components></verification-metadata>"""


class VerificationTest(unittest.TestCase):
    def test_valid(self):
        self.assertEqual(verification.validate(VALID.encode()), (1, 1))

    def test_repository_baseline(self):
        components, artifacts = verification.validate(verification.DEFAULT.read_bytes())
        self.assertGreater(components, 0)
        self.assertGreater(artifacts, 0)

    def test_reject_weakened_policy(self):
        mutations = [
            VALID.replace(">true<", ">false<"),
            VALID.replace("</configuration>", '<trusted-artifacts><trust group="example"/></trusted-artifacts></configuration>'),
            VALID.replace('version="1.0"', 'version="1.0-SNAPSHOT"'),
            VALID.replace("a" * 64, "invalid"),
            VALID.replace("</artifact>", f'<sha256 value="{"b" * 64}"/></artifact>'),
            VALID.replace('origin="test"', 'origin="test" reason="ignored"'),
            VALID.replace('origin="test"/>', 'origin="test"><also-trust value="' + "b" * 64 + '"/></sha256>'),
            VALID.replace('<artifact name="library.jar">', '<artifact name="../library.jar">'),
            VALID.replace("<components>", "<components><unknown/>"),
            '<!DOCTYPE verification-metadata>' + VALID,
        ]
        for data in mutations:
            with self.subTest(data=data):
                with self.assertRaises(ValueError):
                    verification.validate(data.encode())


if __name__ == "__main__":
    unittest.main()
