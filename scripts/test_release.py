import json
import os
import re
import subprocess
import unittest
from unittest.mock import patch
from xml.etree import ElementTree as ET

import release


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        self.info = release.metadata()

    def test_localizations(self):
        def strings(language, table):
            path = release.ROOT / "Resources" / f"{language}.lproj" / f"{table}.strings"
            return json.loads(subprocess.check_output(["plutil", "-convert", "json", "-o", "-", path]))

        # English source strings double as the lookup keys and fallback text.
        self.assertEqual(self.info["CFBundleDevelopmentRegion"], "en")
        localized = strings("ru", "Localizable")
        keys = set()
        for source in (release.ROOT / "Sources").rglob("*.swift"):
            keys.update(re.findall(r'String\(localized:\s*"([^"]+)"', source.read_text()))
        self.assertIn("Check for Updates…", keys)
        self.assertEqual(keys, set(localized))
        self.assertTrue(all(value.strip() for value in localized.values()))

        english = strings("en", "InfoPlist")
        russian = strings("ru", "InfoPlist")
        for key in ("NSAccessibilityUsageDescription", "NSScreenCaptureUsageDescription"):
            self.assertEqual(english[key], self.info[key])
            self.assertTrue(russian[key].strip())
            self.assertNotEqual(russian[key], english[key])

    def test_require_matching_stable_tag(self):
        for value in (self.info["CFBundleShortVersionString"], "v0.2.0-beta.1", "v1", "v01.2.3", "v9.9.9;exit"):
            with self.subTest(tag=value), self.assertRaises(ValueError):
                release.metadata(value)
        release.metadata("v" + self.info["CFBundleShortVersionString"])

    def test_require_newer_build_and_version(self):
        info = dict(self.info, CFBundleShortVersionString="1.10.0", CFBundleVersion="101")
        release.check_previous(info, "v1.9.0", "100")
        for tag, build in [("v1.10.0", "99"), ("v1.11.0", "100"), ("v1.9.0", "101"), ("v1.9.0", "102")]:
            with self.subTest(tag=tag, build=build), self.assertRaises(ValueError):
                release.check_previous(info, tag, build)

    def test_feed_binds_bundle_and_immutable_version_url(self):
        root = ET.fromstring(release.feed(self.info, "example/tabule", 123, "test"))
        self.assertEqual(root.findtext("channel/" + release.S + "bundleIdentifier"), "app.tabule.switcher")
        item = root.find("channel/item")
        self.assertEqual(item.findtext(release.S + "version"), self.info["CFBundleVersion"])
        self.assertEqual(item.findtext(release.S + "minimumSystemVersion"), self.info["LSMinimumSystemVersion"])
        short = self.info["CFBundleShortVersionString"]
        self.assertEqual(item.findtext(release.S + "shortVersionString"), short)
        asset = item.find("enclosure")
        self.assertEqual(asset.get("url"), f"https://github.com/example/tabule/releases/download/v{short}/Tabule.zip")
        self.assertEqual(asset.get("length"), "123")
        self.assertEqual(asset.get(release.S + "edSignature"), "test")

    def test_ci_cannot_sign_without_key(self):
        with patch.dict(os.environ, {"GITHUB_ACTIONS": "true", "SPARKLE_PRIVATE_KEY": ""}):
            with self.assertRaisesRegex(ValueError, "Missing SPARKLE_PRIVATE_KEY"):
                release.sign_tool("-p", "unused")

    def test_release_cannot_fall_back_to_ad_hoc_signing(self):
        variables = ["TABULE_SIGNING_P12_BASE64", "TABULE_SIGNING_PASSWORD", "TABULE_CERT_SHA256"]
        for missing in variables:
            with self.subTest(missing=missing):
                env = {name: "placeholder" for name in variables if name != missing}
                result = subprocess.run([release.ROOT / "scripts/sign-release.sh"], env=env,
                                        text=True, capture_output=True)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(missing, result.stderr)


if __name__ == "__main__":
    unittest.main()
