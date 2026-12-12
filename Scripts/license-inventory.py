#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Inventory of the Rust crates linked into the bridge, with their license texts.

Only crates the bridge links on Apple platforms count: normal (not build or dev)
dependencies, without proc-macro crates. Every license expression must be
satisfiable with permissive licenses, and every crate must ship a license text.
The graphviz-pure crates are the exception: they're EPL-2.0 (weak copyleft, as
Graphviz itself), allowed only because their unmodified source archives ship in
Licenses/Source/graphviz-pure, checked against Rust/Cargo.lock.

  Scripts/license-inventory.py --write    regenerate Licenses/Rust and THIRD-PARTY.md, and copy
                                          the graphviz-pure source archives from Cargo's cache
  Scripts/license-inventory.py --check    fail if they're out of date or a license isn't allowed
"""
import argparse
import hashlib
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TARGETS = ["aarch64-apple-darwin", "x86_64-apple-darwin", "aarch64-apple-ios", "aarch64-apple-ios-sim", "x86_64-apple-ios"]
ALLOWED = {"MIT", "Apache-2.0", "BSD-2-Clause", "BSD-3-Clause", "ISC", "Zlib", "0BSD", "Unlicense", "BSL-1.0", "Unicode-3.0"}
# Crates whose license is allowed only with their source shipped, and that license.
SOURCE_SHIPPED = {"graphviz-pure", "graphviz-pure-core", "graphviz-pure-geom", "graphviz-pure-layout",
                  "graphviz-pure-parser", "graphviz-pure-render"}
SOURCE_LICENSES = {"EPL-2.0"}
SOURCE_DIRECTORY = ROOT / "Licenses" / "Source" / "graphviz-pure"
LICENSE_FILE = re.compile(r"^(LICEN[CS]E|COPYING|NOTICE|UNLICENSE|COPYRIGHT)", re.IGNORECASE)


def allowed(expression: str, permitted: set = ALLOWED) -> bool:
    """Evaluates an SPDX expression (AND, OR, parentheses, legacy '/') against `permitted`."""
    tokens = re.findall(r"\(|\)|[^\s()]+", expression.replace("/", " OR "))
    position = 0

    def term() -> bool:
        nonlocal position
        token = tokens[position]
        position += 1
        if token == "(":
            value = disjunction()
            position += 1  # ")"
            return value
        return token in permitted

    def conjunction() -> bool:
        nonlocal position
        value = term()
        while position < len(tokens) and tokens[position] == "AND":
            position += 1
            value = term() and value
        return value

    def disjunction() -> bool:
        nonlocal position
        value = conjunction()
        while position < len(tokens) and tokens[position] == "OR":
            position += 1
            value = conjunction() or value
        return value

    return disjunction()


def shipped_packages() -> list:
    packages = {}
    for target in TARGETS:
        metadata = json.loads(subprocess.run(
            ["cargo", "metadata", "--format-version", "1", "--locked", "--filter-platform", target,
             "--manifest-path", str(ROOT / "Rust" / "Cargo.toml")],
            check=True, capture_output=True, text=True).stdout)
        by_id = {p["id"]: p for p in metadata["packages"]}
        nodes = {n["id"]: n for n in metadata["resolve"]["nodes"]}
        root = metadata["resolve"]["root"]
        stack, seen = [root], set()
        while stack:
            node = stack.pop()
            if node in seen:
                continue
            seen.add(node)
            for dependency in nodes[node]["deps"]:
                package = by_id[dependency["pkg"]]
                normal = any(kind["kind"] is None for kind in dependency["dep_kinds"])
                macro = any("proc-macro" in t["kind"] for t in package["targets"])
                if normal and not macro:
                    stack.append(dependency["pkg"])
        for node in seen - {root}:
            packages[node] = by_id[node]
    return sorted(packages.values(), key=lambda p: (p["name"], p["version"]))


def license_files(package: dict) -> list:
    """License, notice and copyright files at the crate root and in its LICENSES directory."""
    directory = Path(package["manifest_path"]).parent
    files = [f for f in directory.iterdir() if f.is_file() and LICENSE_FILE.match(f.name)]
    if (directory / "LICENSES").is_dir():
        files += [f for f in (directory / "LICENSES").iterdir() if f.is_file()]
    return sorted(files, key=lambda f: str(f.relative_to(directory)))


def locked_archives() -> dict:
    """The checksum of each source-shipped crate in Rust/Cargo.lock, by archive file name."""
    lock = (ROOT / "Rust" / "Cargo.lock").read_text()
    entries = re.findall(r'name = "([^"]+)"\nversion = "([^"]+)"\nsource = "[^"]+"\nchecksum = "([0-9a-f]{64})"', lock)
    return {f"{name}-{version}.crate": checksum for name, version, checksum in entries if name in SOURCE_SHIPPED}


def copy_archives() -> None:
    """Copies the locked source archives from Cargo's download cache (after `cargo fetch`)."""
    SOURCE_DIRECTORY.mkdir(parents=True, exist_ok=True)
    wanted = locked_archives()
    for stale in SOURCE_DIRECTORY.glob("*.crate"):
        if stale.name not in wanted:
            stale.unlink()
    cache = Path.home() / ".cargo" / "registry" / "cache"
    for name in wanted:
        found = sorted(cache.glob(f"*/{name}"))
        if found and not (SOURCE_DIRECTORY / name).is_file():
            (SOURCE_DIRECTORY / name).write_bytes(found[0].read_bytes())


def verify_evidence() -> list:
    """Every source-shipped crate in Rust/Cargo.lock must have its unmodified archive."""
    problems = []
    wanted = locked_archives()
    if len(wanted) != len(SOURCE_SHIPPED):
        problems.append("Rust/Cargo.lock doesn't contain every graphviz-pure crate")
    for name, checksum in sorted(wanted.items()):
        archive = SOURCE_DIRECTORY / name
        if not archive.is_file() or hashlib.sha256(archive.read_bytes()).hexdigest() != checksum:
            problems.append(f"Licenses/Source/graphviz-pure/{name} is missing or differs from Rust/Cargo.lock")
    shipped = {p.name for p in SOURCE_DIRECTORY.glob("*.crate")} if SOURCE_DIRECTORY.is_dir() else set()
    problems += [f"Licenses/Source/graphviz-pure/{name} isn't in Rust/Cargo.lock" for name in sorted(shipped - set(wanted))]
    return problems


def generate(output: Path) -> list:
    problems = verify_evidence()
    texts = output / "Rust" / "texts"
    texts.mkdir(parents=True)
    inventory = []
    for package in shipped_packages():
        expression = package["license"] or ""
        permitted = ALLOWED | SOURCE_LICENSES if package["name"] in SOURCE_SHIPPED else ALLOWED
        if not allowed(expression, permitted):
            problems.append(f"{package['name']} {package['version']}: license '{expression}' isn't allowed")
        files = license_files(package)
        if not files:
            problems.append(f"{package['name']} {package['version']}: no license text")
        entries = []
        for file in files:
            data = file.read_bytes().replace(b"\r\n", b"\n")
            digest = hashlib.sha256(data).hexdigest()
            (texts / f"{digest}.txt").write_bytes(data)
            entries.append({"file": str(file.relative_to(Path(package["manifest_path"]).parent)), "sha256": digest})
        inventory.append({"name": package["name"], "version": package["version"], "license": expression,
                          "repository": package.get("repository") or "", "texts": entries})
    (output / "Rust" / "inventory.json").write_text(json.dumps(inventory, indent=1, sort_keys=True) + "\n")
    lines = ["# Third-party software", "",
             "The Swift-GraphViz Rust bridge links these crates. Their license texts are in",
             "[`Licenses/Rust/texts`](Licenses/Rust/texts), indexed by", "[`Licenses/Rust/inventory.json`](Licenses/Rust/inventory.json).",
             "The graphviz-pure crates, a port of Graphviz, are licensed under the Eclipse Public",
             "License 2.0; their unmodified source archives are in",
             "[`Licenses/Source/graphviz-pure`](Licenses/Source/graphviz-pure).",
             "Generated by `Scripts/license-inventory.py --write`.", "",
             "| Crate | Version | License |", "| --- | --- | --- |"]
    lines += [f"| [{p['name']}]({p['repository']}) | {p['version']} | {p['license']} |" if p["repository"]
              else f"| {p['name']} | {p['version']} | {p['license']} |" for p in inventory]
    (output / "THIRD-PARTY.md").write_text("\n".join(lines) + "\n")
    return problems


def files_under(directory: Path) -> dict:
    return {str(p.relative_to(directory)): p.read_bytes() for p in sorted(directory.rglob("*")) if p.is_file()}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--write", action="store_true")
    mode.add_argument("--check", action="store_true")
    arguments = parser.parse_args()
    if arguments.write:
        copy_archives()
    with tempfile.TemporaryDirectory() as temporary:
        output = Path(temporary)
        problems = generate(output)
        for problem in problems:
            print(f"error: {problem}", file=sys.stderr)
        if problems:
            return 1
        # Paths relative to the repository root.
        generated = {f"Licenses/Rust/{k}": v for k, v in files_under(output / "Rust").items()}
        generated["THIRD-PARTY.md"] = (output / "THIRD-PARTY.md").read_bytes()
        rust = ROOT / "Licenses" / "Rust"
        committed = {f"Licenses/Rust/{k}": v for k, v in files_under(rust).items()} if rust.exists() else {}
        third_party = ROOT / "THIRD-PARTY.md"
        committed["THIRD-PARTY.md"] = third_party.read_bytes() if third_party.exists() else b""
        count = len(json.loads(generated["Licenses/Rust/inventory.json"]))
        if arguments.check:
            if generated != committed:
                changed = sorted(k for k in set(generated) | set(committed) if generated.get(k) != committed.get(k))
                print("error: the license inventory is out of date; run Scripts/license-inventory.py --write", file=sys.stderr)
                for name in changed[:20]:
                    print(f"  {name}", file=sys.stderr)
                return 1
            print(f"License inventory is current: {count} crates")
            return 0
        if rust.exists():
            for path in sorted(rust.rglob("*"), reverse=True):
                path.unlink() if path.is_file() else path.rmdir()
        for name, data in generated.items():
            path = ROOT / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
        print(f"Wrote the inventory of {count} crates")
        return 0


if __name__ == "__main__":
    sys.exit(main())
