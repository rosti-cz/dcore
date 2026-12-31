"""Reject incomplete Debian scans and summarize distinct package findings."""
import json
import sys
from collections import Counter
from email.parser import Parser
from pathlib import Path


def summarize(status, report, image):
    records = (Parser().parsestr(block) for block in status.split("\n\n"))
    expected = {p["Package"] + "@" + p["Version"] for p in records
                if p.get("Status", "").endswith(" ok installed")}
    results = report["Results"]
    scanned = {p["ID"] for r in results if r["Type"] == "debian"
               for p in r.get("Packages", [])}
    if not expected or expected != scanned:
        raise SystemExit(f"Incomplete Debian scan: {len(expected)} installed, "
                         f"{len(scanned)} detected, {len(expected - scanned)} missing")

    findings = {}
    for result in results:
        for v in result.get("Vulnerabilities", []):
            key = (result["Type"], v["VulnerabilityID"], v["PkgName"], v["InstalledVersion"])
            findings[key] = v

    counts = Counter(v["Severity"] for v in findings.values())
    fixes = Counter(v["Severity"] for v in findings.values() if v.get("FixedVersion"))
    print(f"## Trivy scan of `{image}`\n")
    print(f"Verified all {len(scanned)} Debian packages. "
          f"{len(findings)} package findings cover {len({k[1] for k in findings})} distinct IDs.\n")
    print("| Severity | Findings | Fixed version listed |")
    print("| --- | ---: | ---: |")
    for severity in ("CRITICAL", "HIGH", "MEDIUM", "LOW", "UNKNOWN"):
        print(f"| {severity} | {counts[severity]} | {fixes[severity]} |")
    print("\nFindings are informational. See the Trivy artifact for package details.")


if __name__ == "__main__":
    status_file, report_file, image_name = sys.argv[1:]
    summarize(Path(status_file).read_text(), json.loads(Path(report_file).read_text()), image_name)
