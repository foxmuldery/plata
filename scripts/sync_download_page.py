"""Check static pages, or regenerate from a published release's GitHub API JSON."""
import argparse
import json
from pathlib import Path
import re

HERE = Path(__file__).resolve().parent
SNAPSHOT = HERE / "android_public.json"
SITE = HERE.parent / "website"


def metadata(release):
    if release["draft"] is not False or release["prerelease"] is not False or not release["published_at"]:
        raise ValueError("Only a published production release may be displayed")
    version, build = re.fullmatch(r"android-v(\d+\.\d+\.\d+)-b([1-9]\d*)", release["tag_name"]).groups()
    apk, = [asset for asset in release["assets"] if asset["name"].endswith(".apk")]
    if apk["name"] != f"Ag47-Android-v{version}-Build{build}.apk" or apk["size"] <= 0:
        raise ValueError("APK name or size does not match the release")
    if not re.fullmatch("sha256:[0-9a-f]{64}", apk["digest"]):
        raise ValueError("Missing APK SHA-256")
    view = {k: release[k] for k in ("tag_name", "draft", "prerelease", "published_at")}
    view["assets"] = [{k: apk[k] for k in ("name", "size", "digest")}]
    return view, (
        f"v{version} Build {build} / {apk['size']/1e6:.1f} MB",
        apk["name"],
        apk["digest"][7:],
        release["tag_name"],
        f"Ag47 v{version}",
    )


def sync(new=None):
    _, before = metadata(json.loads(SNAPSHOT.read_text()))
    index, support = SITE / "index.html", SITE / "support.html"
    pages = [index.read_text(), support.read_text()]
    checks = [
        (pages[0], before[0], 1),
        (pages[0], before[1], 1),
        (pages[0], before[3], 1),
        (pages[0], before[4], 1),
        (pages[1], before[1], 4),
        (pages[1], before[2], 2),
        (pages[1], before[3], 2),
    ]
    for content, expected, count in checks:
        if content.count(expected) != count:
            raise ValueError("Download page differs from the public release snapshot")
    if new is None:
        return
    data, after = metadata(new)
    old_build, new_build = (int(row[0].split()[2]) for row in (before, after))
    if new_build <= old_build and before != after:
        raise ValueError("Refusing to roll back or replace a published build")
    index.write_text(
        pages[0]
        .replace(before[0], after[0])
        .replace(before[1], after[1])
        .replace(before[3], after[3])
        .replace(before[4], after[4])
    )
    support.write_text(
        pages[1]
        .replace(before[1], after[1])
        .replace(before[2], after[2])
        .replace(before[3], after[3])
    )
    SNAPSHOT.write_text(json.dumps(data, indent=2) + "\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--from-release", type=Path, help="Local JSON obtained from releases/latest")
    path = parser.parse_args().from_release
    sync(json.loads(path.read_text()) if path else None)
    print("Public download metadata matches both pages")
