#!/usr/bin/env python3
"""Verify the structure of an unsigned Overstint .ipa for SideStore compatibility."""

import argparse
import pathlib
import plistlib
import re
import sys
import zipfile
from typing import Optional

PROJECT_YML = pathlib.Path(__file__).resolve().parent.parent / "project.yml"


def read_project_setting(name: str, path: pathlib.Path = PROJECT_YML) -> Optional[str]:
    """Return the single `name: "value"` setting from project.yml, or None if missing/ambiguous."""
    try:
        text = path.read_text(encoding="utf-8")
    except OSError:
        return None
    values = re.findall(rf'^[ \t]*{re.escape(name)}:[ \t]*"?([^"\s]+)"?[ \t]*\r?$', text, re.MULTILINE)
    return values[0] if len(values) == 1 else None


def verify_ipa(ipa_path: pathlib.Path, expect_version: str, expect_build: Optional[str] = None) -> int:
    if not ipa_path.is_file():
        print(f"ERROR: IPA file not found: {ipa_path}", file=sys.stderr)
        return 1

    try:
        zf = zipfile.ZipFile(ipa_path, "r")
    except zipfile.BadZipFile as exc:
        print(f"ERROR: Invalid zip/ipa archive ({exc}): {ipa_path}", file=sys.stderr)
        return 1

    with zf:
        names = zf.namelist()
        errors: list[str] = []

        # 1. Exactly one .app directly under Payload/
        app_dirs = {
            parts[1]
            for name in names
            if name.startswith("Payload/")
            for parts in [name.split("/")]
            if len(parts) >= 2 and parts[1].endswith(".app")
        }
        if app_dirs != {"Overstint.app"}:
            errors.append(f"Expected only Payload/Overstint.app/, found: {sorted(app_dirs)}")

        # 2. Main executable and Info.plist
        info_plist_entry = "Payload/Overstint.app/Info.plist"
        exec_entry = "Payload/Overstint.app/Overstint"
        if info_plist_entry not in names:
            errors.append(f"Missing {info_plist_entry}")
        if exec_entry not in names:
            errors.append(f"Missing main executable {exec_entry}")

        # 3. Parse Info.plist
        bundle_id = ""
        short_version = ""
        build_version = ""
        display_name = ""
        min_os = ""
        icon_name = ""
        if info_plist_entry in names:
            try:
                plist = plistlib.loads(zf.read(info_plist_entry))
            except Exception as exc:
                errors.append(f"Failed to parse Info.plist: {exc}")
                plist = {}

            bundle_id = str(plist.get("CFBundleIdentifier", ""))
            short_version = str(plist.get("CFBundleShortVersionString", ""))
            build_version = str(plist.get("CFBundleVersion", ""))
            display_name = str(plist.get("CFBundleDisplayName", ""))
            min_os = str(plist.get("MinimumOSVersion", ""))

            if bundle_id != "com.local.overstint":
                errors.append(f"CFBundleIdentifier expected 'com.local.overstint', got '{bundle_id}'")
            if short_version != expect_version:
                errors.append(f"CFBundleShortVersionString expected '{expect_version}', got '{short_version}'")
            if not build_version:
                errors.append("CFBundleVersion is empty")
            elif expect_build is not None and build_version != expect_build:
                errors.append(f"CFBundleVersion expected '{expect_build}', got '{build_version}'")
            if display_name != "Overstint":
                errors.append(f"CFBundleDisplayName expected 'Overstint', got '{display_name}'")
            if not min_os.startswith("26"):
                errors.append(f"MinimumOSVersion expected to start with '26', got '{min_os}'")

            icons = plist.get("CFBundleIcons")
            primary = icons.get("CFBundlePrimaryIcon") if isinstance(icons, dict) else None
            if isinstance(primary, dict):
                icon_name = str(primary.get("CFBundleIconName", ""))
            elif isinstance(primary, str):
                icon_name = primary
            if icon_name != "AppIcon":
                errors.append(f"CFBundleIcons.CFBundlePrimaryIcon.CFBundleIconName expected 'AppIcon', got {icon_name!r}")

        # 4. Zero App Extensions
        forbidden_ext = [
            n for n in names
            if n.startswith("Payload/Overstint.app/PlugIns/")
            or n.startswith("Payload/Overstint.app/Extensions/")
        ]
        if forbidden_ext:
            errors.append(f"Found App Extensions / PlugIns (forbidden): {forbidden_ext[:5]}")

        # 5. Bilingual en.lproj and it.lproj
        has_en = any(n.startswith("Payload/Overstint.app/en.lproj/") for n in names)
        has_it = any(n.startswith("Payload/Overstint.app/it.lproj/") for n in names)
        if not has_en:
            errors.append("Missing Payload/Overstint.app/en.lproj/ resources")
        if not has_it:
            errors.append("Missing Payload/Overstint.app/it.lproj/ resources")

        # 6. Truly unsigned
        if "Payload/Overstint.app/embedded.mobileprovision" in names:
            errors.append("Found embedded.mobileprovision (IPA must be unsigned)")
        if any(n.startswith("Payload/Overstint.app/_CodeSignature/") for n in names):
            errors.append("Found _CodeSignature/ (IPA must be unsigned)")

        # 7. App icon (compiled asset catalog + loose PNG read by SideStore)
        if "Payload/Overstint.app/Assets.car" not in names:
            errors.append("Missing Payload/Overstint.app/Assets.car (compiled asset catalog)")
        loose_icons = sorted(
            n.rsplit("/", 1)[1]
            for n in names
            if n.startswith("Payload/Overstint.app/AppIcon") and n.endswith(".png") and n.count("/") == 2
        )
        if not loose_icons:
            errors.append("Missing loose Payload/Overstint.app/AppIcon*.png (SideStore list icon)")

        # 8. Bundled license (GPLv3 §5(d)/§6: the license text ships with the app)
        license_entry = "Payload/Overstint.app/LICENSE"
        if license_entry not in names:
            errors.append("Missing Payload/Overstint.app/LICENSE (bundled GPLv3 text)")
        elif not zf.read(license_entry).lstrip().startswith(b"GNU GENERAL PUBLIC LICENSE"):
            errors.append("Payload/Overstint.app/LICENSE is not the GPLv3 text")

        size_mb = ipa_path.stat().st_size / (1024 * 1024)
        lprojs = sorted({
            n.split("/")[2]
            for n in names
            if n.startswith("Payload/Overstint.app/") and len(n.split("/")) > 3 and n.split("/")[2].endswith(".lproj")
        })

        if errors:
            print("IPA verification FAILED:", file=sys.stderr)
            for err in errors:
                print(f"  - {err}", file=sys.stderr)
            return 1

        print("IPA verification PASSED:")
        print(f"  Bundle ID   : {bundle_id}")
        print(f"  Version     : {short_version} ({build_version})")
        print(f"  Display Name: {display_name}")
        print(f"  Min OS      : {min_os}")
        print(f"  Size        : {size_mb:.2f} MB")
        print(f"  Locales     : {', '.join(lprojs)}")
        print(f"  App Icon    : {icon_name} (Assets.car, {', '.join(loose_icons)})")
        print("  License     : LICENSE (GPL-3.0)")
        return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Verify Overstint unsigned .ipa structure.")
    parser.add_argument("ipa", type=pathlib.Path, help="Path to Overstint-v<version>.ipa")
    parser.add_argument(
        "--expect-version",
        default=None,
        help="Expected CFBundleShortVersionString (default: MARKETING_VERSION from project.yml)",
    )
    parser.add_argument(
        "--expect-build",
        default=None,
        help="Expected CFBundleVersion (default: only checked to be non-empty)",
    )
    args = parser.parse_args()
    if args.expect_version is None:
        args.expect_version = read_project_setting("MARKETING_VERSION")
        if args.expect_version is None:
            print(f"ERROR: --expect-version not given and MARKETING_VERSION not found in {PROJECT_YML}", file=sys.stderr)
            return 2
    return verify_ipa(args.ipa, args.expect_version, args.expect_build)


if __name__ == "__main__":
    sys.exit(main())
