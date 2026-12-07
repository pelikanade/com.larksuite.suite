#!/usr/bin/env python3
"""Check upstream Lark Linux .deb releases and update Flatpak manifest & metainfo."""

from __future__ import annotations

import argparse
import datetime
import hashlib
import json
import os
import re
import sys
import urllib.request
from pathlib import Path

API_URL = "https://www.larksuite.com/api/downloads"
USER_AGENT = "com.larksuite.suite-flatpak-updater/1.0"

ROOT = Path(__file__).resolve().parent.parent
MANIFEST_PATH = ROOT / "com.larksuite.suite.yaml"
METAINFO_PATH = ROOT / "com.larksuite.suite.metainfo.xml"


def fetch_json(url: str) -> dict:
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(req, timeout=30) as resp:
        return json.load(resp)


def parse_version(version_number: str) -> str:
    match = re.search(r"@V(.+)$", version_number)
    if not match:
        raise ValueError(f"Unexpected version_number format: {version_number!r}")
    return match.group(1).strip()


def format_release_date(release_time: str | int | None) -> str:
    if release_time:
        ts = int(release_time)
        return datetime.datetime.fromtimestamp(ts, tz=datetime.timezone.utc).strftime("%Y-%m-%d")
    return datetime.datetime.now(tz=datetime.timezone.utc).strftime("%Y-%m-%d")


def download_and_hash(url: str, expected_md5: str | None = None) -> tuple[str, int]:
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    sha256 = hashlib.sha256()
    md5 = hashlib.md5()
    size = 0
    with urllib.request.urlopen(req, timeout=300) as resp:
        while True:
            chunk = resp.read(1024 * 1024)
            if not chunk:
                break
            sha256.update(chunk)
            md5.update(chunk)
            size += len(chunk)

    actual_md5 = md5.hexdigest()
    if expected_md5 and actual_md5 != expected_md5.lower():
        raise ValueError(
            f"MD5 mismatch for {url}: expected {expected_md5.lower()}, got {actual_md5}"
        )
    return sha256.hexdigest(), size


def extract_arch_url(manifest_text: str, arch: str) -> str | None:
    pattern = re.compile(
        rf"only-arches:\s*\n\s*-\s*{re.escape(arch)}\s*\n"
        r"(?:[^\n]*\n)*?\s*url:\s*(\S+)",
    )
    match = pattern.search(manifest_text)
    return match.group(1) if match else None


def extract_current_version(metainfo_text: str) -> str | None:
    match = re.search(r'<release\s+version="([^"]+)"', metainfo_text)
    return match.group(1) if match else None


def update_manifest_arch(
    manifest_text: str, arch: str, url: str, sha256: str, size: int
) -> str:
    pattern = re.compile(
        rf"(only-arches:\s*\n\s*-\s*{re.escape(arch)}\s*\n"
        r"\s*filename:\s*Lark-linux\.deb\s*\n"
        r"\s*url:\s*)(\S+)(\n"
        r"\s*sha256:\s*)([0-9a-fA-F]+)(\n"
        r"\s*size:\s*)(\d+)",
    )
    updated, count = pattern.subn(
        lambda m: f"{m.group(1)}{url}{m.group(3)}{sha256}{m.group(5)}{size}",
        manifest_text,
        count=1,
    )
    if count != 1:
        raise RuntimeError(f"Failed to locate extra-data block for arch {arch} in {MANIFEST_PATH}")
    return updated


def update_metainfo(metainfo_text: str, version: str, release_date: str) -> str:
    if re.search(rf'<release\s+version="{re.escape(version)}"', metainfo_text):
        return metainfo_text

    pattern = re.compile(r"(<releases>\s*\n)")
    replacement = rf'\1    <release version="{version}" date="{release_date}"/>\n'
    updated, count = pattern.subn(replacement, metainfo_text, count=1)
    if count != 1:
        raise RuntimeError(f"Failed to locate <releases> element in {METAINFO_PATH}")
    return updated


def write_github_outputs(outputs: dict[str, str]) -> None:
    output_file = os.environ.get("GITHUB_OUTPUT")
    if not output_file:
        return
    with open(output_file, "a", encoding="utf-8") as f:
        for key, value in outputs.items():
            f.write(f"{key}={value}\n")


def main() -> int:
    parser = argparse.ArgumentParser(description="Check and update Lark Flatpak manifest.")
    parser.add_argument(
        "--check-only",
        action="store_true",
        help="Only check whether a newer version is available without downloading or modifying files.",
    )
    parser.add_argument(
        "--force",
        action="store_true",
        help="Re-download packages and update manifest/metainfo even if version matches.",
    )
    parser.add_argument(
        "--api-url",
        default=API_URL,
        help="Override Lark downloads API URL.",
    )
    parser.add_argument(
        "--manifest",
        type=Path,
        default=MANIFEST_PATH,
        help="Path to com.larksuite.suite.yaml.",
    )
    parser.add_argument(
        "--metainfo",
        type=Path,
        default=METAINFO_PATH,
        help="Path to com.larksuite.suite.metainfo.xml.",
    )
    args = parser.parse_args()

    data = fetch_json(args.api_url)
    versions = data.get("versions", {})
    x64 = versions.get("Linux_deb_x64")
    arm64 = versions.get("Linux_deb_arm")
    if not x64 or not arm64:
        raise RuntimeError("Missing Linux_deb_x64 or Linux_deb_arm in API response")

    x64_version = parse_version(x64["version_number"])
    arm64_version = parse_version(arm64["version_number"])
    if x64_version != arm64_version:
        print(
            f"Upstream versions mismatch (x86_64={x64_version}, aarch64={arm64_version}); "
            "skipping update until both architectures match.",
            file=sys.stderr,
        )
        write_github_outputs({"updated": "false"})
        return 0

    latest_version = x64_version
    release_date = format_release_date(x64.get("release_time"))
    x64_url = x64["download_link"]
    arm64_url = arm64["download_link"]

    manifest_text = args.manifest.read_text(encoding="utf-8")
    metainfo_text = args.metainfo.read_text(encoding="utf-8")

    current_version = extract_current_version(metainfo_text)
    current_x64_url = extract_arch_url(manifest_text, "x86_64")
    current_arm64_url = extract_arch_url(manifest_text, "aarch64")

    up_to_date = (
        current_version == latest_version
        and current_x64_url == x64_url
        and current_arm64_url == arm64_url
    )

    if up_to_date and not args.force:
        print(f"Already up to date: Lark {latest_version}")
        write_github_outputs(
            {
                "updated": "false",
                "version": latest_version,
                "release_date": release_date,
                "tag": f"v{latest_version}-1",
            }
        )
        return 0

    print(f"Update available: {current_version or 'unknown'} -> {latest_version} ({release_date})")

    if args.check_only:
        write_github_outputs(
            {
                "updated": "true",
                "version": latest_version,
                "release_date": release_date,
                "tag": f"v{latest_version}-1",
            }
        )
        return 0

    print(f"Downloading x86_64 package: {x64_url}")
    x64_sha256, x64_size = download_and_hash(x64_url, expected_md5=x64.get("hash"))
    print(f"  sha256={x64_sha256} size={x64_size}")

    print(f"Downloading aarch64 package: {arm64_url}")
    arm64_sha256, arm64_size = download_and_hash(arm64_url, expected_md5=arm64.get("hash"))
    print(f"  sha256={arm64_sha256} size={arm64_size}")

    new_manifest = update_manifest_arch(manifest_text, "x86_64", x64_url, x64_sha256, x64_size)
    new_manifest = update_manifest_arch(
        new_manifest, "aarch64", arm64_url, arm64_sha256, arm64_size
    )
    new_metainfo = update_metainfo(metainfo_text, latest_version, release_date)

    args.manifest.write_text(new_manifest, encoding="utf-8")
    args.metainfo.write_text(new_metainfo, encoding="utf-8")

    print(f"Updated {args.manifest.name} and {args.metainfo.name} to Lark {latest_version}.")
    write_github_outputs(
        {
            "updated": "true",
            "version": latest_version,
            "release_date": release_date,
            "tag": f"v{latest_version}-1",
        }
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
