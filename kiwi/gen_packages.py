#!/usr/bin/env python3
"""Regenerate the common <packages type="image"> block of each KIWI description from
config/packages.yml (base_packages), so the KIWI images and the Packer/mmdebstrap image cannot
drift. Run from the repo root."""
import re

import yaml

DESCRIPTIONS = ("kiwi/amd64/config.xml", "kiwi/rpi5/config.xml")
PATTERN = r"  <!-- GENERATED.*?-->\n  <packages type=\"image\">\n.*?  </packages>\n"

base = yaml.safe_load(open("config/packages.yml"))["base_packages"]
block = (
    "  <!-- GENERATED from config/packages.yml by kiwi/gen_packages.py. Do not edit. -->\n"
    '  <packages type="image">\n'
    + "".join(f'    <package name="{p}"/>\n' for p in base)
    + "  </packages>\n"
)

for path in DESCRIPTIONS:
    xml = open(path).read()
    xml, n = re.subn(PATTERN, lambda _: block, xml, flags=re.S)
    assert n == 1, f"{path}: generated block not found"
    open(path, "w").write(xml)
