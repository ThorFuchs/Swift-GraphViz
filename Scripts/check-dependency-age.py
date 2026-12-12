#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Checks that every crate in Rust/Cargo.lock was published at least two weeks ago.

  Scripts/check-dependency-age.py           fail on a younger crate
  Scripts/check-dependency-age.py --fix     pin each younger crate to its newest
                                            compatible version that is old enough
"""
import datetime
import json
import re
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MINIMUM_AGE = datetime.timedelta(days=14)
AGENT = {"User-Agent": "dependency-age-check (https://github.com/ThorFuchs)"}


def versions(name: str) -> list:
    """The crate's versions from crates.io, retrying rate limits and server errors."""
    request = urllib.request.Request(f"https://crates.io/api/v1/crates/{name}/versions", headers=AGENT)
    for attempt in range(6):
        try:
            with urllib.request.urlopen(request, timeout=30) as response:
                return json.load(response)["versions"]
        except (urllib.error.HTTPError, urllib.error.URLError, TimeoutError) as error:
            status = getattr(error, "code", None)
            if attempt == 5 or (status is not None and status != 429 and status < 500):
                raise
            time.sleep(2 ** attempt)
    raise AssertionError("unreachable")


def published(entry: dict) -> datetime.datetime:
    return datetime.datetime.fromisoformat(entry["created_at"].replace("Z", "+00:00"))


def compatible(old: str, new: str) -> bool:
    """Cargo's caret compatibility: the same leftmost non-zero component."""
    a, b = [int(x) for x in old.split("-")[0].split(".")], [int(x) for x in new.split("-")[0].split(".")]
    if a[0] != 0:
        return a[0] == b[0]
    return a[:2] == b[:2] if a[1] != 0 else a == b


def main() -> int:
    fix = "--fix" in sys.argv
    now = datetime.datetime.now(datetime.timezone.utc)
    lock = (ROOT / "Rust" / "Cargo.lock").read_text()
    locked = re.findall(r'name = "([^"]+)"\nversion = "([^"]+)"\nsource = "registry', lock)
    young = []
    for name, version in locked:
        time.sleep(1)  # the crates.io crawler policy: at most one request per second
        entries = versions(name)
        entry = next((e for e in entries if e["num"] == version), None)
        if entry is None or now - published(entry) >= MINIMUM_AGE:
            continue
        older = [e for e in entries if not e["yanked"] and "-" not in e["num"] and now - published(e) >= MINIMUM_AGE
                 and compatible(version, e["num"])]
        replacement = max(older, key=published)["num"] if older else None
        young.append((name, version, published(entry).date(), replacement))
    for name, version, date, replacement in young:
        print(f"{name} {version} was published on {date}; newest old enough: {replacement or 'none'}", file=sys.stderr)
        if fix and replacement:
            subprocess.run(["cargo", "update", "--manifest-path", str(ROOT / "Rust" / "Cargo.toml"), "-p",
                            f"{name}@{version}", "--precise", replacement], check=True)
    if young and not fix:
        print("error: crates younger than two weeks; run Scripts/check-dependency-age.py --fix", file=sys.stderr)
        return 1
    print(f"Every one of {len(locked)} locked crates is at least two weeks old" if not young else "Pinned older versions")
    return 0


if __name__ == "__main__":
    sys.exit(main())
