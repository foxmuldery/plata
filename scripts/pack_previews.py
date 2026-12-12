#!/usr/bin/env python3
"""Export all six standalone HTML files for offline sharing, without modifying the working tree."""
import argparse
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
ENTRIES = ("index.html", "naming.html", "docs/index.html", "docs/naming.html",
           "preview/plata-preview.html", "preview/naming-studio.html")


def standalone(name):
    path = ROOT / name
    source = path.read_text()
    for kind, pattern in (("style", '<link rel="stylesheet" href="([^"]+)">'),
                          ("script", '<script src="([^"]+)"></script>')):
        match = re.search(pattern, source)
        if not match:
            raise ValueError(f"Missing {kind} link in {name}")
        asset = (path.parent / match[1]).resolve()
        if asset.parent != ROOT / "docs":
            raise ValueError(f"Unexpected asset {asset}")
        inline = f"<{kind}>\n{asset.read_text()}</{kind}>"
        source = source.replace(match[0], inline)
    return source


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("output", type=Path, help="New output directory")
    dest = cli.parse_args().output
    pages = {name: standalone(name) for name in ENTRIES}
    if len(set(pages.values())) != 2:
        raise ValueError("Preview aliases have drifted")
    dest.mkdir(parents=True, exist_ok=False)
    for name, source in pages.items():
        target = dest / name
        target.parent.mkdir(exist_ok=True)
        target.write_text(source)
