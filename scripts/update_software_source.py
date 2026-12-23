#!/usr/bin/env python3
"""Build docs/apps.json from an uploaded GitHub Release and its formal IPA.

The IPA is the source of truth for the marketing version, build number and
SHA-256. GitHub Release metadata proves that the same bytes are public: the
attachment name, size, URL and API digest must all match the inspected IPA.
"""

import argparse
import hashlib
import json
import pathlib
import plistlib
import urllib.parse
import zipfile


ROOT = pathlib.Path(__file__).resolve().parents[1]
SOURCE_PATH = ROOT / "docs/apps.json"
SOURCE_URL = "https://raw.githubusercontent.com/Tesget512/TiebaArc/main/docs/apps.json"
PROJECT_URL = "https://github.com/Tesget512/TiebaArc"
ICON_URL = (
    "https://raw.githubusercontent.com/Tesget512/TiebaArc/main/"
    "App/Resources/Assets.xcassets/TiebaArcAboutIcon.imageset/TiebaArcAboutIcon.png"
)
SCREENSHOT_BASE = "https://raw.githubusercontent.com/Tesget512/TiebaArc/main/docs/images/screenshots/"
MINIMUM_OS = "17.0"
PRIVACY = {
    "NSPhotoLibraryAddUsageDescription": "将你选择的帖子图片保存到相册。",
}


def inspect_ipa(path):
    """Read the embedded app metadata and digest without extracting the IPA."""
    ipa_path = pathlib.Path(path)
    if not ipa_path.is_file():
        raise ValueError("找不到正式 IPA")
    with zipfile.ZipFile(ipa_path) as archive:
        plist_names = [
            name for name in archive.namelist()
            if name.startswith("Payload/")
            and name.endswith(".app/Info.plist")
            and name.count("/") == 2
        ]
        if len(plist_names) != 1:
            raise ValueError("IPA 必须且只能包含一个 App Info.plist")
        info = plistlib.loads(archive.read(plist_names[0]))
    version = str(info.get("CFBundleShortVersionString") or "").strip()
    build = str(info.get("CFBundleVersion") or "").strip()
    bundle_id = str(info.get("CFBundleIdentifier") or "").strip()
    if not version or not build or bundle_id != "com.tieba.arc":
        raise ValueError("IPA 缺少版本号、构建号或 Bundle ID 不匹配")
    return {
        "version": version,
        "build": build,
        "bundle_id": bundle_id,
        "size": ipa_path.stat().st_size,
        "sha256": hashlib.sha256(ipa_path.read_bytes()).hexdigest(),
    }


def _asset_digest(asset):
    digest = str(asset.get("digest") or "").strip().lower()
    if digest.startswith("sha256:"):
        digest = digest.removeprefix("sha256:")
    if digest and (len(digest) != 64 or any(c not in "0123456789abcdef" for c in digest)):
        raise ValueError("GitHub Release 附件 digest 格式异常")
    return digest


def side_store_add_url(source_url=SOURCE_URL):
    return "sidestore://source?url=" + urllib.parse.quote(source_url, safe="")


def _version_entry(release, ipa):
    version = str(release.get("tag_name") or "").strip()
    if release.get("draft") or release.get("prerelease"):
        raise ValueError("软件源只收录正式 Release，不能使用草稿或预发布版本")
    assets = release.get("assets") or []
    expected_name = f"TiebaArc-{ipa['version']}-adhoc.ipa"
    asset = next(
        (value for value in assets
         if str(value.get("name") or "") == expected_name),
        None,
    )
    if version != ipa["version"] or asset is None:
        raise ValueError("发布标签或正式 IPA 附件名称与 IPA 版本不一致")
    size = asset.get("size")
    if not isinstance(size, int) or size <= 0 or size != ipa["size"]:
        raise ValueError("正式 IPA 尚未上传，不能写入软件源")
    download_url = str(asset.get("browser_download_url") or "").strip()
    expected_url = (
        f"https://github.com/Tesget512/TiebaArc/releases/download/"
        f"{version}/{expected_name}"
    )
    if download_url != expected_url:
        raise ValueError("正式 IPA 必须使用 GitHub Release 官方下载地址")
    digest = _asset_digest(asset)
    if not digest:
        raise ValueError("GitHub Release 附件缺少 SHA-256 digest")
    if digest != ipa["sha256"]:
        raise ValueError("正式 IPA 与 GitHub Release 附件 digest 不一致")
    published_at = str(release.get("published_at") or "").strip()
    if not published_at:
        raise ValueError("发布元数据缺少发布时间")
    entry = {
        "version": version,
        "buildVersion": ipa["build"],
        "date": published_at,
        "localizedDescription": str(release.get("body") or ""),
        "downloadURL": download_url,
        "size": size,
        "minOSVersion": MINIMUM_OS,
        "sha256": ipa["sha256"],
    }
    return entry


def build_source(release, ipa, existing=None):
    entry = _version_entry(release, ipa)
    previous = []
    if existing:
        apps = existing.get("apps") or []
        if apps:
            previous = list(apps[0].get("versions") or [])
    identity = (entry["version"], entry["buildVersion"])
    versions = [entry] + [
        value for value in previous
        if (str(value.get("version")), str(value.get("buildVersion"))) != identity
    ]
    return {
        "name": "TiebaArc",
        "subtitle": "TiebaArc 官方软件源",
        "description": "TiebaArc 的 iOS / iPadOS 第三方百度贴吧客户端。",
        "iconURL": ICON_URL,
        "headerURL": ICON_URL,
        "website": PROJECT_URL,
        "tintColor": "#3478F6",
        "apps": [{
            "name": "TiebaArc",
            "bundleIdentifier": "com.tieba.arc",
            "developerName": "Tesget512",
            "subtitle": "原生第三方百度贴吧客户端",
            "localizedDescription": "基于 SwiftUI 与 UIKit 构建的 iOS / iPadOS 原生第三方百度贴吧客户端。",
            "iconURL": ICON_URL,
            "tintColor": "#3478F6",
            "category": "social",
            "screenshots": {
                "iphone": [
                    {"imageURL": SCREENSHOT_BASE + "iphone-feed.jpg", "width": 1206, "height": 2622},
                    {"imageURL": SCREENSHOT_BASE + "iphone-thread.jpg", "width": 1206, "height": 2622},
                    {"imageURL": SCREENSHOT_BASE + "iphone-forum.jpg", "width": 1206, "height": 2622},
                ],
                "ipad": [
                    {"imageURL": SCREENSHOT_BASE + "ipad-feed.jpg", "width": 1600, "height": 1200},
                    {"imageURL": SCREENSHOT_BASE + "ipad-thread.jpg", "width": 1600, "height": 1200},
                ],
            },
            "versions": versions,
            "appPermissions": {"entitlements": [], "privacy": dict(PRIVACY)},
        }],
        "news": [],
        "sourceURL": SOURCE_URL,
    }


def _read_json(path):
    return json.loads(path.read_text(encoding="utf-8")) if path.is_file() else None


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--release", required=True, help="GitHub Release API JSON file")
    parser.add_argument("--ipa", required=True, help="同一正式 Release 下载的 IPA")
    parser.add_argument("--output", type=pathlib.Path, default=SOURCE_PATH)
    args = parser.parse_args()
    source = build_source(
        _read_json(pathlib.Path(args.release)),
        inspect_ipa(args.ipa),
        existing=_read_json(args.output),
    )
    args.output.write_text(
        json.dumps(source, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    print(args.output)


if __name__ == "__main__":
    main()
