#!/usr/bin/env python3
"""Regression tests for the Android Lint dependency gate."""

import contextlib
import io
import runpy
import unittest
from pathlib import Path

module = runpy.run_path(
    str(Path(__file__).with_name("check-android-lint-graph.py"))
)

validate = module["validate"]
PINS = module["PINS"]
REQUIRED = module["REQUIRED"]


def fixture():
    rows = []

    for scope in sorted(REQUIRED):
        rows.extend([
            f"SF_LINT\tCONFIG\t{scope}\ttrue",
            f"SF_LINT\tCOUNT\t{scope}\t{len(PINS)}",
            f"SF_LINT\tFILES\t{scope}\t{len(PINS)}",
        ])

        rows.extend(
            f"SF_LINT\tGAV\t{scope}\t{pin}"
            for pin in sorted(PINS)
        )

    return rows


class LintGraphTests(unittest.TestCase):

    def check(self, rows):
        with contextlib.redirect_stdout(io.StringIO()):
            return validate(rows)

    def test_valid_graphs(self):
        graphs = self.check(fixture())
        self.assertEqual(set(graphs), REQUIRED)

    def test_missing_configuration(self):
        scope = sorted(REQUIRED)[0]
        rows = [r for r in fixture() if scope not in r]
        with self.assertRaises(ValueError):
            self.check(rows)

    def test_missing_file_record(self):
        rows = [
            r for r in fixture()
            if "\tFILES\t" not in r
        ]
        with self.assertRaises(ValueError):
            self.check(rows)

    def test_literal_tab_escaping(self):
        rows = [
            r.replace("\t", r"\t")
            if "\tFILES\t" in r else r
            for r in fixture()
        ]
        with self.assertRaises(ValueError):
            self.check(rows)

    def test_zero_files(self):
        rows = [
            r.rsplit("\t", 1)[0] + "\t0"
            if "\tFILES\t" in r else r
            for r in fixture()
        ]
        with self.assertRaises(ValueError):
            self.check(rows)

    def test_wrong_version(self):
        rows = [
            r.replace("33.7.2-jre", "33.4.0-jre")
            for r in fixture()
        ]
        with self.assertRaises(ValueError):
            self.check(rows)

    def test_incorrect_coordinate_count(self):
        rows = [
            r.rsplit("\t", 1)[0] + "\t999"
            if "\tCOUNT\t" in r else r
            for r in fixture()
        ]
        with self.assertRaises(ValueError):
            self.check(rows)

    def test_unresolved_dependency(self):
        rows = fixture() + [
            "SF_LINT\tUNRESOLVED\t"
            ":app:androidLintTool\tmissing:artifact:1"
        ]
        with self.assertRaises(ValueError):
            self.check(rows)

    def test_non_resolvable_configuration(self):
        rows = [
            r.replace("\ttrue", "\tfalse")
            if "\tCONFIG\t" in r else r
            for r in fixture()
        ]
        with self.assertRaises(ValueError):
            self.check(rows)

    def test_empty_inventory(self):
        with self.assertRaises(ValueError):
            self.check([])


if __name__ == "__main__":
    unittest.main()
