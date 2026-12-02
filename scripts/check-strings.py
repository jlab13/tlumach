#!/usr/bin/env python3
"""Compare the strings the compiler extracted from String(localized:) calls
with Tlumach/Resources/Localizable.xcstrings. Run after a build."""
import glob, json, sys

catalog = set(json.load(open("Tlumach/Resources/Localizable.xcstrings"))["strings"])
extracted = set()
for path in glob.glob("build/Build/Intermediates.noindex/Tlumach.build/*/Tlumach.build/Objects-normal/*/*.stringsdata"):
    for table, entries in json.load(open(path)).get("tables", {}).items():
        if table == "Localizable":
            extracted |= {entry["key"] for entry in entries}

if not extracted:
    sys.exit("no .stringsdata found: build first (make build)")
missing, unused = sorted(extracted - catalog), sorted(catalog - extracted)
for key in missing:
    print(f"missing from catalog: {key!r}")
for key in unused:
    print(f"unused in catalog:    {key!r}")
sys.exit(1 if missing or unused else 0)
