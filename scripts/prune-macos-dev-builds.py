#!/usr/bin/env python3
"""Keep the three newest complete local Mac development builds."""
import plistlib
import re
import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
VERSION = re.compile(r"TiDoctor-v(\d+)\.(\d+)\.(\d+)$")
LEGACY = {"TiDoctor-builtins.app", "TiDoctor-skills.app", "钛医院.app"}


def tracked(path):
    result = subprocess.run(
        ["git", "ls-files", "--", str(path.relative_to(ROOT))],
        cwd=ROOT, capture_output=True, text=True, check=True,
    )
    return bool(result.stdout.strip())


def valid_bundle(app):
    if app.is_symlink() or not app.is_dir():
        return False
    try:
        info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
        return (
            info.get("CFBundleIdentifier") == "local.taiyiyuan.prototype"
            and info.get("CFBundleExecutable") == "Tai"
            and (app / "Contents/MacOS/Tai").is_file()
            and not (app / "Contents/Resources/ModelKeys").exists()
            and subprocess.run(["codesign", "--verify", "--strict", str(app)],
                               capture_output=True).returncode == 0
        )
    except (OSError, ValueError, plistlib.InvalidFileException):
        return False


def main():
    builds = []
    for folder in ROOT.iterdir():
        match = VERSION.fullmatch(folder.name)
        if not match or folder.is_symlink() or not folder.is_dir():
            continue
        app = folder / "钛医院.app"
        if (all(p.name in {"钛医院.app", ".DS_Store"} for p in folder.iterdir())
                and valid_bundle(app) and not tracked(folder)):
            builds.append((tuple(map(int, match.groups())), folder))
    for _, folder in sorted(builds, reverse=True)[3:]:
        shutil.rmtree(folder)
        print("Removed old development build:", folder.name)

    # Older builds used app/ as the output directory.
    legacy_root = ROOT / "app"
    for folder in legacy_root.iterdir():
        if folder.is_symlink() or not folder.is_dir():
            continue
        if folder.name in LEGACY:
            app = folder
        elif VERSION.fullmatch(folder.name):
            if not all(p.name in {"钛医院.app", ".DS_Store"} for p in folder.iterdir()):
                continue
            app = folder / "钛医院.app"
        else:
            continue
        if valid_bundle(app) and not tracked(folder):
            shutil.rmtree(folder)
            print("Removed legacy development build:", folder.relative_to(ROOT))


if __name__ == "__main__":
    main()
