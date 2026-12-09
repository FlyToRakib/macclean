#!/usr/bin/env python3
"""Keeps MacClean's String Catalog (Resources/Localizable.xcstrings) without Xcode.

  scripts/strings.py extract           update the catalog from the app's source code
  scripts/strings.py compile OUT_DIR   write OUT_DIR/<lang>.lproj/Localizable.strings
                                       for every language that has translations

`extract` asks the Swift compiler for every string SwiftUI looks up (Text("..."),
Button("..."), labels, help tags). New keys are added, translations are kept, and keys no
longer in the code are marked "stale", as Xcode does. Open the catalog in Xcode, or edit its
JSON, to add a language. `compile` runs from scripts/build-app.sh.
"""
import glob
import json
import os
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CATALOG = os.path.join(ROOT, "Resources", "Localizable.xcstrings")
APP_SOURCES = os.path.join(ROOT, "Sources", "MacClean") + os.sep


def extract():
    with tempfile.TemporaryDirectory() as out:
        env = dict(os.environ)
        cmd = ["swift", "build", "--target", "MacClean",
               "-Xswiftc", "-emit-localized-strings", "-Xswiftc", "-emit-localized-strings-path", "-Xswiftc", out]
        # Make the compiler see every file again, or unchanged files emit nothing.
        for f in glob.glob(os.path.join(ROOT, ".build", "*", "*", "MacClean.build", "*.o")):
            os.remove(f)
        subprocess.run(cmd, cwd=ROOT, env=env, check=True, stdout=subprocess.DEVNULL)
        keys = {}
        for f in sorted(glob.glob(os.path.join(out, "*.stringsdata"))):
            data = json.load(open(f))
            if not data.get("source", "").startswith(APP_SOURCES):
                continue
            for entry in data.get("tables", {}).get("Localizable", []):
                # Skip keys with nothing to translate, such as "%@".
                if not any(c.isalpha() for c in entry["key"].replace("%@", "").replace("%lld", "")):
                    continue
                keys.setdefault(entry["key"], entry.get("comment", ""))

    catalog = {"sourceLanguage": "en", "strings": {}, "version": "1.0"}
    if os.path.exists(CATALOG):
        catalog = json.load(open(CATALOG))
    strings = catalog.setdefault("strings", {})
    added = stale = 0
    for key, comment in keys.items():
        if key not in strings:
            strings[key] = {}
            added += 1
        strings[key].pop("extractionState", None)
        if comment:
            strings[key]["comment"] = comment
    for key in [k for k, v in strings.items() if k not in keys and not v.get("localizations")]:
        del strings[key]  # Never translated: nothing to keep.
    for key, value in strings.items():
        if key not in keys and value.get("extractionState") != "manual":
            value["extractionState"] = "stale"
            stale += 1
    catalog["strings"] = dict(sorted(strings.items(), key=lambda kv: kv[0].lower()))
    with open(CATALOG, "w") as f:
        json.dump(catalog, f, ensure_ascii=False, indent=2, separators=(",", " : "))
        f.write("\n")
    print(f"{len(keys)} strings in the app, {added} new, {stale} stale -> {os.path.relpath(CATALOG, ROOT)}")


def escape(s):
    return s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")


def compile_catalog(out_dir):
    if not os.path.exists(CATALOG):
        return
    catalog = json.load(open(CATALOG))
    source = catalog.get("sourceLanguage", "en")
    tables = {}
    for key, value in catalog.get("strings", {}).items():
        for lang, loc in value.get("localizations", {}).items():
            unit = loc.get("stringUnit")
            if lang == source or not unit or unit.get("state") not in ("translated", "needs_review"):
                continue  # Plural and device variations aren't used by MacClean yet.
            tables.setdefault(lang, []).append((key, unit["value"]))
    # The source language needs a folder too, so macOS knows the app speaks it.
    for lang in [source, *tables]:
        os.makedirs(os.path.join(out_dir, f"{lang}.lproj"), exist_ok=True)
    for lang, pairs in tables.items():
        path = os.path.join(out_dir, f"{lang}.lproj", "Localizable.strings")
        with open(path, "w", encoding="utf-8") as f:
            for key, value in pairs:
                f.write(f'"{escape(key)}" = "{escape(value)}";\n')
        print(f"{lang}: {len(pairs)} translated strings")


if __name__ == "__main__":
    if len(sys.argv) >= 2 and sys.argv[1] == "extract":
        extract()
    elif len(sys.argv) == 3 and sys.argv[1] == "compile":
        compile_catalog(sys.argv[2])
    else:
        sys.exit(__doc__)
