#!/usr/bin/env python3
"""Regenerate the common <packages type="image"> block of kiwi/config.xml from
config/packages.yml (base_packages), so the KIWI image and the Packer/mmdebstrap image cannot
drift. Run from the repo root."""
import re
import yaml

base = yaml.safe_load(open("config/packages.yml"))["base_packages"]
xml = open("kiwi/config.xml").read()
block = (
    "  <!-- GENERATED from config/packages.yml by kiwi/gen_packages.py. Do not edit. -->\n"
    '  <packages type="image">\n'
    + "".join(f'    <package name="{p}"/>\n' for p in base)
    + "  </packages>\n"
)
xml, n = re.subn(
    r"  <!-- GENERATED.*?-->\n  <packages type=\"image\">\n.*?  </packages>\n", block, xml, flags=re.S
)
assert n == 1, "generated block not found"
open("kiwi/config.xml", "w").write(xml)
