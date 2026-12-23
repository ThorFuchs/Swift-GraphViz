#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Points Package.swift at a bridge release asset.

Bridges after 0.1.0 export the layout geometry; `releaseHasLayout` follows the version, also when
rolling back.

  Scripts/set-bridge-release.py bridge-v0.1.0 <checksum>
"""
import re
import sys
from pathlib import Path

if len(sys.argv) != 3 or not re.fullmatch(r"bridge-v\d+\.\d+\.\d+", sys.argv[1]) or not re.fullmatch(r"[0-9a-f]{64}", sys.argv[2]):
    sys.exit(__doc__)
manifest = Path(__file__).resolve().parent.parent / "Package.swift"
text = manifest.read_text()
text, releases = re.subn(r'let bridgeRelease = "[^"]*"', f'let bridgeRelease = "{sys.argv[1]}"', text)
text, checksums = re.subn(r'let bridgeChecksum = "[0-9a-f]{64}"', f'let bridgeChecksum = "{sys.argv[2]}"', text)
version = tuple(map(int, sys.argv[1].removeprefix("bridge-v").split(".")))
has_layout = "true" if version > (0, 1, 0) else "false"
text, layouts = re.subn(r'let releaseHasLayout = (true|false)', f'let releaseHasLayout = {has_layout}', text)
if (releases, checksums, layouts) != (1, 1, 1):
    sys.exit("Package.swift doesn't have exactly one bridgeRelease, bridgeChecksum and releaseHasLayout")
manifest.write_text(text)
print(f"Package.swift now uses {sys.argv[1]} with checksum {sys.argv[2]}")
