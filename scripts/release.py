#!/usr/bin/env python3
"""Validate a stable version, sign its update feed, and verify release assets."""
import argparse
import base64
import hashlib
import json
import os
import plistlib
import re
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
from email.utils import formatdate
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SPARKLE = "http://www.andymatuschak.org/xml-namespaces/sparkle"
ET.register_namespace("sparkle", SPARKLE)
S = "{" + SPARKLE + "}"
ACCOUNT = "app.tabule.switcher"


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def version(text):
    require(re.fullmatch(r"(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)", text),
            f"Expected a stable version X.Y.Z, got {text!r}")
    return tuple(map(int, text.split(".")))


def metadata(tag=None):
    info = plistlib.loads((ROOT / "Resources/Info.plist").read_bytes())
    short = info["CFBundleShortVersionString"]
    version(short)
    require(not tag or tag == "v" + short, "Tag does not match CFBundleShortVersionString")
    require(re.fullmatch(r"[1-9][0-9]*", info["CFBundleVersion"]), "Build number must be a positive integer")
    require(info["CFBundleIdentifier"] == ACCOUNT, "Unexpected bundle identifier")
    require(len(base64.b64decode(info["SUPublicEDKey"], validate=True)) == 32, "Invalid public key")
    require((ROOT / f"docs/releases/v{short}.md").read_text().strip(), "Missing release notes")
    return info


def check_previous(info, tag, build):
    require(tag.startswith("v") and version(tag[1:]) < version(info["CFBundleShortVersionString"]),
            "The release version must be newer than the latest release")
    require(int(build) < int(info["CFBundleVersion"]), "Increment CFBundleVersion before releasing")


def remote_check(info, repo):
    def gh(*args):
        return subprocess.check_output(["gh", *args], text=True)
    # A missing latest release is normal on the first run. API errors are fatal.
    releases = json.loads(gh("api", "--paginate", "--slurp", f"repos/{repo}/releases?per_page=100"))
    stable = [r for page in releases for r in page if not r["draft"] and not r["prerelease"]]
    require(not any(r["tag_name"] == "v" + info["CFBundleShortVersionString"]
                    for page in releases for r in page), "This tag already has a release or draft")
    if not stable:
        return
    latest = max(stable, key=lambda r: version(r["tag_name"][1:]))
    with tempfile.TemporaryDirectory() as folder:
        gh("release", "download", latest["tag_name"], "--repo", repo, "--pattern", "appcast.xml", "--dir", folder)
        item = ET.parse(Path(folder) / "appcast.xml").find("channel/item")
        require(item is not None, "Missing previous Sparkle feed item")
        check_previous(info, latest["tag_name"], item.findtext(S + "version"))


def sign_tool(*args):
    tools = list((ROOT / ".build/artifacts").glob("*/Sparkle/bin/sign_update"))
    require(len(tools) == 1, "Run swift package resolve before signing")
    private = os.environ.get("SPARKLE_PRIVATE_KEY", "").strip()
    require(private or os.environ.get("GITHUB_ACTIONS") != "true", "Missing SPARKLE_PRIVATE_KEY secret")
    source = ["--ed-key-file", "-"] if private else ["--account", ACCOUNT]
    env = os.environ.copy()
    env.pop("SPARKLE_PRIVATE_KEY", None)
    return subprocess.check_output([str(tools[0]), *source, *map(str, args)], text=True,
                                   input=private + "\n" if private else None, env=env).strip()


def feed(info, repo, length, signature):
    short = info["CFBundleShortVersionString"]
    root = ET.Element("rss", version="2.0")
    channel = ET.SubElement(root, "channel")
    ET.SubElement(channel, "title").text = "Tabule"
    ET.SubElement(channel, S + "bundleIdentifier").text = info["CFBundleIdentifier"]
    item = ET.SubElement(channel, "item")
    ET.SubElement(item, "title").text = "Tabule " + short
    ET.SubElement(item, "pubDate").text = formatdate(usegmt=True)
    ET.SubElement(item, "link").text = f"https://github.com/{repo}/releases/tag/v{short}"
    for field, key in [("version", "CFBundleVersion"), ("shortVersionString", "CFBundleShortVersionString"),
                       ("minimumSystemVersion", "LSMinimumSystemVersion")]:
        ET.SubElement(item, S + field).text = info[key]
    ET.SubElement(item, "enclosure", {
        "url": f"https://github.com/{repo}/releases/download/v{short}/Tabule.zip",
        "type": "application/octet-stream", "length": str(length), S + "edSignature": signature
    })
    return ET.tostring(root, encoding="utf-8", xml_declaration=True)


def sign(info, repo, folder):
    installer = folder / "Tabule.dmg"
    require(installer.stat().st_size > 0, "Empty installer")
    archive = folder / "Tabule.zip"
    xml = folder / "appcast.xml"
    signature = sign_tool("-p", archive)
    require(len(base64.b64decode(signature, validate=True)) == 64, "Invalid archive signature")
    # Verify with the public key in the application, not just the runner's signing key.
    public_env = os.environ.copy()
    public_env.pop("SPARKLE_PRIVATE_KEY", None)
    subprocess.run(["swift", str(ROOT / "scripts/verify-signature.swift"), info["SUPublicEDKey"],
                    signature, str(archive)], check=True, env=public_env)
    xml.write_bytes(feed(info, repo, archive.stat().st_size, signature))
    sign_tool(xml)
    sign_tool("--verify", xml)
    sign_tool("--verify", archive, signature)
    digest = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
    (folder / "SHA256SUMS").write_text("".join(f"{digest(p)}  {p.name}\n" for p in (installer, archive, xml)))
    print("Signed appcast and archive verified for", repo, info["CFBundleShortVersionString"])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=["validate", "preflight", "sign"])
    parser.add_argument("--tag")
    parser.add_argument("--dir", type=Path, default=ROOT / "dist")
    args = parser.parse_args()
    info = metadata(args.tag)
    if args.command == "validate":
        print(info["CFBundleShortVersionString"], "build", info["CFBundleVersion"])
        return
    repo = os.environ.get("UPDATE_REPOSITORY", "")
    require(re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9][A-Za-z0-9_.-]*", repo), "Expected owner/repo")
    if args.command == "preflight":
        remote_check(info, repo)
    else:
        bundle = plistlib.loads((args.dir / "Tabule.app/Contents/Info.plist").read_bytes())
        expected = dict(info, SUFeedURL=f"https://github.com/{repo}/releases/latest/download/appcast.xml")
        require(bundle == expected, "The packaged app does not match this repository and version")
        sign(info, repo, args.dir)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, KeyError, OSError, subprocess.CalledProcessError) as error:
        sys.exit(f"Release failed: {error}")
