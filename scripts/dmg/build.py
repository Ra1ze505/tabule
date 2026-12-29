"""Build the Finder installer and verify it on a read-only mount."""
import hashlib
import os
import subprocess
import sys
import tempfile
from pathlib import Path

import dmgbuild
from ds_store import DSStore
from mac_alias import Alias

ICONS = {"Tabule.app": (158, 210), "Applications": (482, 210)}


def run(*args):
    subprocess.run(args, check=True)


def manifest(app):
    # Frameworks use multiple aliases of Versions/Current. Compare the links
    # themselves and the actual files once, without following directory links.
    entries = {}
    for path in app.rglob("*"):
        name = path.relative_to(app)
        if path.is_symlink():
            entries[name] = ("link", os.readlink(path))
        elif path.is_file():
            entries[name] = ("file", hashlib.sha256(path.read_bytes()).digest())
        else:
            entries[name] = ("directory",)
    return entries


def check_layout(mount):
    background = mount / ".background.tiff"
    if not background.is_file():
        raise ValueError("Missing Finder background")
    with DSStore.open(str(mount / ".DS_Store"), "r") as store:
        # Tahoe 26.2+ ignores the image with a redundant pBBk bookmark.
        # https://github.com/dmgbuild/dmgbuild/issues/273
        if any(record.filename == "." and record.code == b"pBBk" for record in store):
            raise ValueError("Incompatible Finder background bookmark on macOS Tahoe")
        view = store["."]["icvp"]
        if view["backgroundType"] != 2 or store["."]["bwsp"]["ShowToolbar"]:
            raise ValueError("Incorrect Finder window settings")
        target = Alias.from_bytes(view["backgroundImageAlias"]).target
        if target.filename != background.name or target.cnid != background.stat().st_ino:
            raise ValueError("Finder alias does not identify the mounted background")
        for name, point in ICONS.items():
            if tuple(store[name]["Iloc"]) != point:
                raise ValueError(f"Incorrect position for {name}")


def verify(image, app, mount):
    run("hdiutil", "verify", image)
    mount.mkdir()
    run("hdiutil", "attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mount, image)
    try:
        if os.readlink(mount / "Applications") != "/Applications":
            raise ValueError("The Applications link must point to /Applications")
        check_layout(mount)
        installed = mount / "Tabule.app"
        run("codesign", "--verify", "--deep", "--strict", installed)
        if manifest(installed) != manifest(app) or not os.access(installed / "Contents/MacOS/Tabule", os.X_OK):
            raise ValueError("Installer contents differ from the original application")
    finally:
        run("hdiutil", "detach", mount)


def main(directory):
    app = directory / "Tabule.app"
    run("codesign", "--verify", "--deep", "--strict", app)
    with tempfile.TemporaryDirectory(dir=directory, prefix=".dmg-") as work:
        stage = Path(work)
        run("swift", Path(__file__).with_name("Background.swift"), stage)
        image = stage / "Tabule.dmg"
        dmgbuild.build_dmg(str(image), "Tabule", settings={
            "format": "UDZO",
            "filesystem": "HFS+",
            "files": [str(app)],
            "symlinks": {"Applications": "/Applications"},
            "icon": str(app / "Contents/Resources/Tabule.icns"),
            "background": str(stage / "background.png"),
            "window_rect": ((180, 160), (640, 360)),
            "default_view": "icon-view",
            "icon_locations": ICONS,
            "icon_size": 128,
            "text_size": 14,
            "show_icon_preview": True,
        })
        verify(image, app, stage / "mounted")
        image.replace(directory / image.name)
        print(f"Verified installer: {directory / image.name}")


if __name__ == "__main__":
    main(Path(sys.argv[1]).resolve())
