#!/usr/bin/env python3
"""Structural verifier for Overstint-unsigned.ipa (Python 3 stdlib only)."""

from __future__ import annotations

import argparse
import plistlib
import sys
import zipfile

APP = "Payload/Overstint.app/"


def main() -> int:
    parser = argparse.ArgumentParser(description="Verify an unsigned Overstint .ipa")
    parser.add_argument("ipa")
    parser.add_argument("--expect-version", default="1.0.0")
    args = parser.parse_args()

    errors: list[str] = []
    try:
        zf = zipfile.ZipFile(args.ipa)
    except Exception as exc:
        print(f"Cannot open {args.ipa}: {exc}")
        return 1

    names = zf.namelist()
    apps = {n.split("/")[1] for n in names if n.startswith("Payload/") and n.count("/") >= 2}
    if apps != {"Overstint.app"}:
        errors.append(f"Payload must contain exactly Overstint.app, found {sorted(apps)}")

    for required in (APP + "Info.plist", APP + "Overstint"):
        if required not in names:
            errors.append(f"missing {required}")

    info: dict = {}
    if APP + "Info.plist" in names:
        info = plistlib.loads(zf.read(APP + "Info.plist"))
        expected = {
            "CFBundleIdentifier": "com.local.overstint",
            "CFBundleShortVersionString": args.expect_version,
            "CFBundleDisplayName": "Overstint",
        }
        for key, value in expected.items():
            if info.get(key) != value:
                errors.append(f"{key} is {info.get(key)!r}, expected {value!r}")
        if not str(info.get("CFBundleVersion", "")).strip():
            errors.append("CFBundleVersion is empty")
        if not str(info.get("MinimumOSVersion", "")).startswith("26"):
            errors.append(f"MinimumOSVersion is {info.get('MinimumOSVersion')!r}, expected 26.x")

    for forbidden in ("PlugIns/", "Extensions/", "_CodeSignature/", "embedded.mobileprovision"):
        if any(n.startswith(APP + forbidden) for n in names):
            errors.append(f"forbidden entry present: {forbidden}")

    lprojs = sorted({n[len(APP):].split("/")[0] for n in names if n.startswith(APP) and ".lproj/" in n})
    for lang in ("en.lproj", "it.lproj"):
        if lang not in lprojs:
            errors.append(f"missing {lang}")

    size_mb = sum(i.file_size for i in zf.infolist()) / 1_048_576
    print(f"Bundle ID : {info.get('CFBundleIdentifier')}")
    print(f"Version   : {info.get('CFBundleShortVersionString')} ({info.get('CFBundleVersion')})")
    print(f"Min iOS   : {info.get('MinimumOSVersion')}")
    print(f"Size      : {size_mb:.1f} MB uncompressed")
    print(f"Lprojs    : {', '.join(lprojs)}")

    if errors:
        print("IPA verification FAILED:")
        for e in errors:
            print(f"  - {e}")
        return 1
    print("IPA verification PASSED")
    return 0


if __name__ == "__main__":
    sys.exit(main())
