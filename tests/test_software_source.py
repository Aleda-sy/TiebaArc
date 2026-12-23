import importlib.util
import json
import pathlib
import plistlib
import subprocess
import sys
import tempfile
import unittest
import zipfile


ROOT = pathlib.Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location(
    "update_software_source", ROOT / "scripts/update_software_source.py"
)
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)


def ipa_metadata(version="1.2.0", build="20", size=9_700_000, digest="a" * 64):
    return {
        "version": version,
        "build": build,
        "bundle_id": "com.tieba.arc",
        "size": size,
        "sha256": digest,
    }


def metadata(version="1.2.0", size=9_700_000, digest="a" * 64):
    return {
        "tag_name": version,
        "body": "# TiebaArc Release Note\n\n## 新功能\n\n- 新增软件源。",
        "html_url": f"https://github.com/Tesget512/TiebaArc/releases/tag/{version}",
        "published_at": "2026-12-22T10:00:00Z",
        "assets": [{
            "name": f"TiebaArc-{version}-adhoc.ipa",
            "browser_download_url":
                f"https://github.com/Tesget512/TiebaArc/releases/download/{version}/"
                f"TiebaArc-{version}-adhoc.ipa",
            "size": size,
            "digest": f"sha256:{digest}",
        }],
    }


def write_ipa(directory, version="1.2.0", build="20", size=9_700_000):
    path = pathlib.Path(directory) / f"TiebaArc-{version}-adhoc.ipa"
    info = {
        "CFBundleShortVersionString": version,
        "CFBundleVersion": build,
        "CFBundleIdentifier": "com.tieba.arc",
    }
    with zipfile.ZipFile(path, "w") as archive:
        archive.writestr("Payload/TiebaArc.app/Info.plist", plistlib.dumps(info))
        archive.writestr("Payload/TiebaArc.app/TiebaArc", b"x" * size)
    return path


class SoftwareSourceTests(unittest.TestCase):
    def test_new_release_is_prepended_with_real_attachment_metadata(self):
        existing = MODULE.build_source(
            metadata("1.1.9", 9_621_903),
            ipa_metadata("1.1.9", "19", 9_621_903),
        )
        source = MODULE.build_source(metadata(), ipa_metadata(), existing=existing)

        versions = source["apps"][0]["versions"]
        self.assertEqual([(v["version"], v["buildVersion"]) for v in versions],
                         [("1.2.0", "20"), ("1.1.9", "19")])
        self.assertEqual(versions[0]["size"], 9_700_000)
        self.assertEqual(versions[0]["sha256"], "a" * 64)
        self.assertEqual(versions[0]["minOSVersion"], "17.0")
        self.assertEqual(source["apps"][0]["appPermissions"], {
            "entitlements": [],
            "privacy": {
                "NSPhotoLibraryAddUsageDescription": "将你选择的帖子图片保存到相册。"
            },
        })
        self.assertEqual(source["apps"][0]["bundleIdentifier"], "com.tieba.arc")
        self.assertEqual(source["sourceURL"],
                         "https://raw.githubusercontent.com/Tesget512/TiebaArc/main/docs/apps.json")

    def test_same_version_and_build_is_updated_without_duplication(self):
        existing = MODULE.build_source(metadata(), ipa_metadata())
        changed = metadata(size=9_800_000)
        changed["body"] = "更新后的完整日志"
        source = MODULE.build_source(
            changed,
            ipa_metadata(size=9_800_000),
            existing=existing,
        )

        versions = source["apps"][0]["versions"]
        self.assertEqual(len(versions), 1)
        self.assertEqual(versions[0]["size"], 9_800_000)
        self.assertEqual(versions[0]["localizedDescription"], "更新后的完整日志")

    def test_unpublished_ipa_size_is_rejected(self):
        with self.assertRaisesRegex(ValueError, "正式 IPA"):
            MODULE.build_source(metadata(size=None), ipa_metadata())

    def test_release_digest_must_match_the_formal_ipa(self):
        with self.assertRaisesRegex(ValueError, "digest 不一致"):
            MODULE.build_source(metadata(digest="b" * 64), ipa_metadata())

    def test_draft_and_prerelease_are_rejected(self):
        draft = metadata()
        draft["draft"] = True
        with self.assertRaisesRegex(ValueError, "正式 Release"):
            MODULE.build_source(draft, ipa_metadata())

        prerelease = metadata()
        prerelease["prerelease"] = True
        with self.assertRaisesRegex(ValueError, "正式 Release"):
            MODULE.build_source(prerelease, ipa_metadata())

    def test_inspect_ipa_reads_version_build_and_digest(self):
        with tempfile.TemporaryDirectory() as directory:
            path = write_ipa(directory, version="1.2.0", build="20", size=128)
            inspected = MODULE.inspect_ipa(path)

        self.assertEqual(inspected["version"], "1.2.0")
        self.assertEqual(inspected["build"], "20")
        self.assertEqual(inspected["bundle_id"], "com.tieba.arc")
        self.assertGreater(inspected["size"], 128)
        self.assertRegex(inspected["sha256"], r"^[0-9a-f]{64}$")

    def test_cli_regenerates_source_from_release_json_and_ipa(self):
        with tempfile.TemporaryDirectory() as directory:
            directory = pathlib.Path(directory)
            ipa = write_ipa(directory, size=128)
            release = directory / "release.json"
            release.write_text(json.dumps(metadata(size=ipa.stat().st_size,
                                                   digest=MODULE.inspect_ipa(ipa)["sha256"])),
                               encoding="utf-8")
            output = directory / "apps.json"
            result = subprocess.run(
                [sys.executable, str(ROOT / "scripts/update_software_source.py"),
                 "--release", str(release), "--ipa", str(ipa), "--output", str(output)],
                check=True,
                capture_output=True,
                text=True,
            )
            source = json.loads(output.read_text(encoding="utf-8"))

        self.assertEqual(result.stdout.strip(), str(output))
        self.assertEqual(source["apps"][0]["versions"][0]["buildVersion"], "20")

    def test_side_store_add_url_encodes_the_source_address(self):
        self.assertEqual(
            MODULE.side_store_add_url(
                "https://raw.githubusercontent.com/Tesget512/TiebaArc/main/docs/apps.json"
            ),
            "sidestore://source?url=https%3A%2F%2Fraw.githubusercontent.com%2F"
            "Tesget512%2FTiebaArc%2Fmain%2Fdocs%2Fapps.json",
        )


if __name__ == "__main__":
    unittest.main()
