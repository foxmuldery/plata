#!/usr/bin/env python3
"""Check the two shipped dictionaries. Edit the iOS copy and use --write to sync Android."""
import argparse
import json
import os
from pathlib import Path
import re
import tempfile

ROOT = Path(__file__).resolve().parents[1]
IOS = ROOT / "PLATA/Resources/plata_l10n_9lang.json"
ANDROID = ROOT / "android/app/src/main/assets/plata_l10n_9lang.json"
LANGS = set("zh-Hant en ja ko de fr es it pt ru tr th id vi nl pl sv ar".split())
FORMAT = re.compile(r"%(?:\d+\$)?[-+0-9.]*[difs@]")


def unique(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f"Duplicate localization key: {key}")
        result[key] = value
    return result


def validate(data):
    rows = json.loads(data, object_pairs_hook=unique)
    if not isinstance(rows, dict) or len(rows) < 880:
        raise ValueError("Incomplete localization bundle")
    for phrase, row in rows.items():
        if not phrase.strip() or not isinstance(row, dict) or row.keys() != LANGS:
            raise ValueError(f"Expected all 18 translations for {phrase!r}")
        for lang, value in row.items():
            if not isinstance(value, str) or not value.strip() or FORMAT.findall(phrase) != FORMAT.findall(value):
                raise ValueError(f"Invalid {lang} translation or placeholder for {phrase!r}")
    return rows


def sync(source, target, write=False):
    data = source.read_bytes()
    rows = validate(data)
    before = target.read_bytes() if target.exists() else None
    if before == data:
        return len(rows)
    if not write:
        raise ValueError("Dictionaries differ. Inspect the changes before using --write.")
    if before and (validate(before).keys() - rows.keys()):
        raise ValueError("Refusing to delete existing phrases")
    with tempfile.NamedTemporaryFile(dir=target.parent, delete=False) as out:
        temp = Path(out.name)
        try:
            out.write(data)
            out.flush()
            os.fsync(out.fileno())
            out.close()
            temp.chmod(0o644)
            if (target.read_bytes() if target.exists() else None) != before:
                raise RuntimeError("Target changed during sync")
            temp.replace(target)
        finally:
            temp.unlink(missing_ok=True)
    return len(rows)


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--write", action="store_true", help="Atomically update only the Android copy")
    count = sync(IOS, ANDROID, cli.parse_args().write)
    print(f"iOS = Android: {count} phrases, {count * len(LANGS)} translations")
