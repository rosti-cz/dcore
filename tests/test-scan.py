"""Regression tests for the Debian package coverage gate and Trivy summary."""
import io
import runpy
import unittest
from contextlib import redirect_stdout
from pathlib import Path

summarize = runpy.run_path(str(Path(__file__).resolve().parents[1] /
                               "scripts/summarize-scan.py"))["summarize"]
STATUS = """Package: example
Status: install ok installed
Version: 1:2.0-1+deb13u1

Package: removed
Status: deinstall ok config-files
Version: 1
"""


class ScanTest(unittest.TestCase):
    def test_missing_or_mismatched_inventory(self):
        for packages in ([], [{"ID": "example@2.0"}]):
            report = {"Results": [{"Type": "debian", "Packages": packages}]}
            with self.assertRaisesRegex(SystemExit, "Incomplete Debian scan"):
                summarize(STATUS, report, "test")
        with self.assertRaises(SystemExit):
            summarize("", {"Results": []}, "test")

    def test_repeated_finding_counts_once(self):
        package = {"ID": "example@1:2.0-1+deb13u1", "Name": "example",
                   "Version": "2.0", "Epoch": 1, "Release": "1+deb13u1"}
        finding = {"VulnerabilityID": "CVE-TEST", "PkgName": "stdlib",
                   "InstalledVersion": "1", "FixedVersion": "2", "Severity": "HIGH"}
        binary = {"Type": "gobinary", "Vulnerabilities": [finding]}
        report = {"Results": [{"Type": "debian", "Packages": [package]}, binary, binary]}
        with redirect_stdout(io.StringIO()) as output:
            summarize(STATUS, report, "test")
        self.assertIn("| HIGH | 1 | 1 |", output.getvalue())


if __name__ == "__main__":
    unittest.main()
