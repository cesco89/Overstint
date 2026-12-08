#!/usr/bin/env python3
"""Local and CI pre-flight validator for Overstint.

Validates repository layout, XcodeGen project.yml, GitHub Actions YAML,
Apple String Catalog v1.0 schema / en-it parity / format specifiers,
and Swift 6 / iOS 27 guardrail rules using Python 3 stdlib only.
"""

from __future__ import annotations

import hashlib
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

REQUIRED_FILES = [
    ".gitignore",
    "project.yml",
    ".github/workflows/ci-test.yml",
    ".github/workflows/build-ipa.yml",
    "Resources/Localizable.xcstrings",
    "Resources/InfoPlist.xcstrings",
    "Resources/Assets.xcassets/Contents.json",
    "LICENSE",
    "Resources/Assets.xcassets/AuthorPhoto.imageset/Contents.json",
]

REQUIRED_INFOPLIST_KEYS = [
    "CFBundleDisplayName",
    "NSCameraUsageDescription",
    "NSPhotoLibraryUsageDescription",
    "NSPhotoLibraryAddUsageDescription",
]

REQUIRED_PROJECT_YML_SNIPPETS = [
    "com.local.overstint",
    'iOS: "26.0"',
    'SWIFT_VERSION: "6.0"',
    "SWIFT_STRICT_CONCURRENCY: complete",
    "Overstint",
    "OverstintTests",
    "Sources",
    "Resources",
    "Tests",
    "path: LICENSE",
    "buildPhase: resources",
]

APPICON_DIR = "Resources/Assets.xcassets/AppIcon.appiconset"
LICENSE_FILE = "LICENSE"
GPL3_SHA256 = "3972dc9744f6499f0f9b2dbf76696f2ae7ad8af9b23dde66d6af86c9dfb36986"
AUTHOR_PHOTO_DIR = "Resources/Assets.xcassets/AuthorPhoto.imageset"
AUTHOR_PHOTO_NAME = "AuthorPhoto.jpg"
AUTHOR_PHOTO_SIZE = (384, 384)
# key = luminosity appearance value (None = light); allowed PNG color types: 0 gray, 2 RGB, 6 RGBA
APPICON_VARIANTS: dict[str | None, tuple[str, set[int]]] = {
    None: ("AppIcon-Light.png", {2}),
    "dark": ("AppIcon-Dark.png", {6}),
    "tinted": ("AppIcon-Tinted.png", {0, 2}),
}
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"

PLACEHOLDER_RE = re.compile(r"%(?:(\d+)\$)?(lld|ld|d|u|f|\.\d+f|@)")


def strip_swift_comments_and_strings(source: str) -> str:
    """Returns Swift source with comments and string literals blanked out."""
    out: list[str] = []
    i = 0
    n = len(source)
    block_depth = 0
    in_line_comment = False
    in_string = False

    while i < n:
        ch = source[i]
        nxt = source[i + 1] if i + 1 < n else ""

        if in_line_comment:
            if ch == "\n":
                in_line_comment = False
                out.append("\n")
            else:
                out.append(" ")
            i += 1
            continue

        if block_depth > 0:
            if ch == "/" and nxt == "*":
                block_depth += 1
                out.extend((" ", " "))
                i += 2
            elif ch == "*" and nxt == "/":
                block_depth -= 1
                out.extend((" ", " "))
                i += 2
            elif ch == "\n":
                out.append("\n")
                i += 1
            else:
                out.append(" ")
                i += 1
            continue

        if in_string:
            if ch == "\\":
                out.extend((" ", " "))
                i += 2
            elif ch == '"':
                in_string = False
                out.append(" ")
                i += 1
            elif ch == "\n":
                in_string = False
                out.append("\n")
                i += 1
            else:
                out.append(" ")
                i += 1
            continue

        if ch == "/" and nxt == "/":
            in_line_comment = True
            out.extend((" ", " "))
            i += 2
            continue

        if ch == "/" and nxt == "*":
            block_depth = 1
            out.extend((" ", " "))
            i += 2
            continue

        if ch == '"':
            in_string = True
            out.append(" ")
            i += 1
            continue

        out.append(ch)
        i += 1

    return "".join(out)


def extract_placeholders(value: str) -> list[str]:
    """Returns the argument layout of a format string as sorted 'position:%type' entries.

    Specifiers without an explicit position consume arguments in order of appearance,
    so '%@ %lld' and '%lld %@' are different layouts. Explicit positions ('%1$@') may
    be reordered freely by a translation.
    """
    without_escaped_percent = value.replace("%%", "")
    layout: list[tuple[int, str]] = []
    implicit_position = 0
    for match in PLACEHOLDER_RE.finditer(without_escaped_percent):
        if match.group(1):
            position = int(match.group(1))
        else:
            implicit_position += 1
            position = implicit_position
        layout.append((position, f"%{match.group(2)}"))
    return [f"{position}:{spec}" for position, spec in sorted(layout)]


def extract_localization_variants(
    catalog_name: str, key: str, lang: str, loc_obj: object, errors: list[str]
) -> dict[str, str]:
    """Extracts variant -> string value for a localization entry and checks state."""
    variants: dict[str, str] = {}
    if not isinstance(loc_obj, dict):
        errors.append(f"{catalog_name}: '{key}' [{lang}] must be a JSON object")
        return variants

    if "stringUnit" in loc_obj:
        su = loc_obj["stringUnit"]
        if not isinstance(su, dict):
            errors.append(f"{catalog_name}: '{key}' [{lang}].stringUnit must be an object")
            return variants
        state = su.get("state")
        val = su.get("value")
        if state != "translated":
            errors.append(
                f"{catalog_name}: '{key}' [{lang}] has state={state!r}, expected 'translated'"
            )
        if not isinstance(val, str) or not val.strip():
            errors.append(f"{catalog_name}: '{key}' [{lang}] has empty or non-string value")
        else:
            variants["single"] = val
        return variants

    variations = loc_obj.get("variations")
    if isinstance(variations, dict) and isinstance(variations.get("plural"), dict):
        plural = variations["plural"]
        if not plural:
            errors.append(f"{catalog_name}: '{key}' [{lang}].variations.plural is empty")
            return variants
        for category, cat_obj in plural.items():
            if not isinstance(cat_obj, dict) or not isinstance(cat_obj.get("stringUnit"), dict):
                errors.append(
                    f"{catalog_name}: '{key}' [{lang}].variations.plural.{category} missing stringUnit"
                )
                continue
            su = cat_obj["stringUnit"]
            state = su.get("state")
            val = su.get("value")
            if state != "translated":
                errors.append(
                    f"{catalog_name}: '{key}' [{lang}].{category} has state={state!r}, expected 'translated'"
                )
            if not isinstance(val, str) or not val.strip():
                errors.append(
                    f"{catalog_name}: '{key}' [{lang}].{category} has empty or non-string value"
                )
            else:
                variants[f"plural.{category}"] = val
        return variants

    errors.append(
        f"{catalog_name}: '{key}' [{lang}] missing stringUnit or variations.plural"
    )
    return variants


def validate_xcstrings(rel_path: str, errors: list[str], required_keys: list[str] | None = None) -> int:
    path = ROOT / rel_path
    if not path.is_file():
        return 0

    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except Exception as exc:
        errors.append(f"{rel_path}: invalid JSON ({exc})")
        return 0

    if not isinstance(data, dict):
        errors.append(f"{rel_path}: root must be a JSON object")
        return 0

    if data.get("version") != "1.0":
        errors.append(f"{rel_path}: version must be '1.0', got {data.get('version')!r}")
    if data.get("sourceLanguage") != "en":
        errors.append(
            f"{rel_path}: sourceLanguage must be 'en', got {data.get('sourceLanguage')!r}"
        )

    strings = data.get("strings")
    if not isinstance(strings, dict) or len(strings) == 0:
        errors.append(f"{rel_path}: 'strings' must be a non-empty object")
        return 0

    if required_keys:
        for req_key in required_keys:
            if req_key not in strings:
                errors.append(f"{rel_path}: missing required key '{req_key}'")

    for key, entry in strings.items():
        if not isinstance(entry, dict):
            errors.append(f"{rel_path}: key '{key}' entry must be an object")
            continue
        localizations = entry.get("localizations")
        if not isinstance(localizations, dict):
            errors.append(f"{rel_path}: key '{key}' missing 'localizations' object")
            continue

        if "en" not in localizations:
            errors.append(f"{rel_path}: key '{key}' missing 'en' localization")
        if "it" not in localizations:
            errors.append(f"{rel_path}: key '{key}' missing 'it' localization")
        if "en" not in localizations or "it" not in localizations:
            continue

        en_variants = extract_localization_variants(rel_path, key, "en", localizations["en"], errors)
        it_variants = extract_localization_variants(rel_path, key, "it", localizations["it"], errors)

        if en_variants and it_variants:
            if set(en_variants.keys()) != set(it_variants.keys()):
                # Allow plural form differences if both use plural and at least 'other' exists,
                # otherwise flag mismatched structure.
                if "single" in en_variants or "single" in it_variants:
                    errors.append(
                        f"{rel_path}: key '{key}' mixes stringUnit and plural forms between en and it"
                    )
                else:
                    common = set(en_variants.keys()) & set(it_variants.keys())
                    if not common:
                        errors.append(
                            f"{rel_path}: key '{key}' has incompatible plural categories between en and it"
                        )
                    for variant in sorted(common):
                        if extract_placeholders(en_variants[variant]) != extract_placeholders(
                            it_variants[variant]
                        ):
                            errors.append(
                                f"{rel_path}: key '{key}' ({variant}) format specifier mismatch between en and it"
                            )
            else:
                for variant in sorted(en_variants.keys()):
                    en_ph = extract_placeholders(en_variants[variant])
                    it_ph = extract_placeholders(it_variants[variant])
                    if en_ph != it_ph:
                        errors.append(
                            f"{rel_path}: key '{key}' ({variant}) format specifier mismatch: en={en_ph} vs it={it_ph}"
                        )

    return len(strings)


def validate_yaml_files(errors: list[str]) -> None:
    yaml_paths = [ROOT / "project.yml"]
    workflows_dir = ROOT / ".github" / "workflows"
    if workflows_dir.is_dir():
        yaml_paths.extend(sorted(workflows_dir.glob("*.yml")))
        yaml_paths.extend(sorted(workflows_dir.glob("*.yaml")))

    for path in yaml_paths:
        if not path.is_file():
            continue
        rel = path.relative_to(ROOT).as_posix()
        text = path.read_text(encoding="utf-8")
        for line_no, line in enumerate(text.splitlines(), start=1):
            if "\t" in line:
                errors.append(f"{rel}:{line_no}: contains forbidden tab character")

        if rel == "project.yml":
            for snippet in REQUIRED_PROJECT_YML_SNIPPETS:
                if snippet not in text:
                    errors.append(f"project.yml: missing required declaration '{snippet}'")
            if "ImageCreator" in text:
                errors.append("project.yml: forbidden reference to 'ImageCreator'")
            if re.search(r"\bapp-extension\b", text):
                errors.append("project.yml: forbidden 'app-extension' target type")


def validate_gitignore(errors: list[str]) -> None:
    path = ROOT / ".gitignore"
    if not path.is_file():
        return
    lines = [
        line.strip().rstrip("/")
        for line in path.read_text(encoding="utf-8").splitlines()
        if line.strip() and not line.strip().startswith("#")
    ]
    if "*.xcodeproj" not in lines:
        errors.append(".gitignore: must ignore '*.xcodeproj'")


def validate_sources(errors: list[str]) -> int:
    sources_dir = ROOT / "Sources"
    if not sources_dir.is_dir():
        return 0

    swift_files = sorted(sources_dir.rglob("*.swift"))
    stripped_by_file: dict[Path, str] = {}
    model_names: set[str] = set()

    model_class_re = re.compile(
        r"@Model\b[^{}]*?\bclass\s+([A-Za-z_]\w*)", re.DOTALL
    )
    model_header_re = re.compile(r"@Model\b([^{]*)\{", re.DOTALL)

    for swift_file in swift_files:
        raw = swift_file.read_text(encoding="utf-8")
        stripped = strip_swift_comments_and_strings(raw)
        stripped_by_file[swift_file] = stripped
        rel = swift_file.relative_to(ROOT).as_posix()

        if re.search(r"\bImageCreator\b", stripped):
            errors.append(f"{rel}: forbidden usage of 'ImageCreator' (SPEC/ADR-004)")

        for match in model_header_re.finditer(stripped):
            header = match.group(1)
            if re.search(r"@unchecked\s+Sendable", header):
                errors.append(
                    f"{rel}: @Model class must not conform to '@unchecked Sendable'"
                )

        for match in model_class_re.finditer(stripped):
            model_names.add(match.group(1))

    if model_names:
        names_pattern = "|".join(re.escape(name) for name in sorted(model_names))
        ext_re = re.compile(
            rf"\bextension\s+(?:{names_pattern})\b([^{{]*)\{{", re.DOTALL
        )
        for swift_file, stripped in stripped_by_file.items():
            rel = swift_file.relative_to(ROOT).as_posix()
            for match in ext_re.finditer(stripped):
                if re.search(r"@unchecked\s+Sendable", match.group(1)):
                    errors.append(
                        f"{rel}: extension on @Model class must not conform to '@unchecked Sendable'"
                    )

    return len(swift_files)


def strip_swift_comments_only(source: str) -> str:
    """Blanks // and /* */ comments while keeping string literals intact."""
    out: list[str] = []
    i = 0
    n = len(source)
    block_depth = 0
    in_line_comment = False
    in_string = False
    while i < n:
        ch = source[i]
        nxt = source[i + 1] if i + 1 < n else ""
        if in_line_comment:
            if ch == "\n":
                in_line_comment = False
                out.append("\n")
            else:
                out.append(" ")
            i += 1
            continue
        if block_depth > 0:
            if ch == "/" and nxt == "*":
                block_depth += 1
                out.extend((" ", " "))
                i += 2
            elif ch == "*" and nxt == "/":
                block_depth -= 1
                out.extend((" ", " "))
                i += 2
            else:
                out.append("\n" if ch == "\n" else " ")
                i += 1
            continue
        if in_string:
            if ch == "\\":
                out.extend((ch, nxt))
                i += 2
                continue
            if ch == '"' or ch == "\n":
                in_string = False
            out.append(ch)
            i += 1
            continue
        if ch == "/" and nxt == "/":
            in_line_comment = True
            out.extend((" ", " "))
            i += 2
            continue
        if ch == "/" and nxt == "*":
            block_depth = 1
            out.extend((" ", " "))
            i += 2
            continue
        if ch == '"':
            in_string = True
        out.append(ch)
        i += 1
    return "".join(out)


L10N_KEY_PATTERNS = [
    re.compile(r'L10n\s*\.\s*(?:string|format)\s*\(\s*"([^"\n\\]+)"'),
    re.compile(r'\bTab\s*\(\s*"([^"\n\\]+)"'),
    re.compile(r'OverstintPillBadge\s*\([^)]*?\btitleKey\s*:\s*"([^"\n\\]+)"'),
    re.compile(r'\b(?:labelKey|placeholderKey)\s*:\s*"([^"\n\\]+)"'),
]
FORMAT_CALL_RE = re.compile(r'L10n\s*\.\s*format\s*\(\s*"([^"\n\\]+)"')
RISKY_INT_ARG_RE = re.compile(r"^(?:\d+|[\w.]*\.count)$")


def split_top_level_args(text: str) -> list[str]:
    args: list[str] = []
    depth = 0
    cur: list[str] = []
    in_str = False
    i = 0
    while i < len(text):
        ch = text[i]
        if in_str:
            cur.append(ch)
            if ch == "\\" and i + 1 < len(text):
                cur.append(text[i + 1])
                i += 1
            elif ch == '"':
                in_str = False
        elif ch == '"':
            in_str = True
            cur.append(ch)
        elif ch in "([{":
            depth += 1
            cur.append(ch)
        elif ch in ")]}":
            if depth == 0:
                break
            depth -= 1
            cur.append(ch)
        elif ch == "," and depth == 0:
            args.append("".join(cur).strip())
            cur = []
        else:
            cur.append(ch)
        i += 1
    args.append("".join(cur).strip())
    return args


def validate_l10n_keys(errors: list[str]) -> None:
    catalog_path = ROOT / "Resources/Localizable.xcstrings"
    sources_dir = ROOT / "Sources"
    if not catalog_path.is_file() or not sources_dir.is_dir():
        return
    try:
        strings = json.loads(catalog_path.read_text(encoding="utf-8")).get("strings", {})
    except Exception:
        return
    for key in strings:
        if key.startswith("placeholder.") or key.startswith("vehicle.track_preview."):
            errors.append(f"Resources/Localizable.xcstrings: forbidden dead scaffold key '{key}'")

    def has_lld(key: str) -> bool:
        loc = strings.get(key, {}).get("localizations", {}).get("en", {})
        return "%lld" in json.dumps(loc)

    for swift_file in sorted(sources_dir.rglob("*.swift")):
        rel = swift_file.relative_to(ROOT).as_posix()
        text = strip_swift_comments_only(swift_file.read_text(encoding="utf-8"))
        for pattern in L10N_KEY_PATTERNS:
            for m in pattern.finditer(text):
                key = m.group(1)
                if key not in strings:
                    line = text.count("\n", 0, m.start(1)) + 1
                    errors.append(f"{rel}:{line}: localization key '{key}' missing from Localizable.xcstrings")
        for m in FORMAT_CALL_RE.finditer(text):
            key = m.group(1)
            if not has_lld(key):
                continue
            args = split_top_level_args(text[m.end():])
            for arg in args:
                if RISKY_INT_ARG_RE.match(arg):
                    line = text.count("\n", 0, m.start()) + 1
                    errors.append(
                        f"{rel}:{line}: '{key}' uses %lld but passes uncast Int argument '{arg}' (wrap in Int64(...))"
                    )


def validate_png_header(rel: str, path: Path, allowed: set[int], errors: list[str]) -> bool:
    with path.open("rb") as handle:
        header = handle.read(26)
    if len(header) < 26 or header[0:8] != PNG_SIGNATURE or header[12:16] != b"IHDR":
        errors.append(f"{rel}: not a valid PNG file")
        return False
    ok = True
    width = int.from_bytes(header[16:20], "big")
    height = int.from_bytes(header[20:24], "big")
    if (width, height) != (1024, 1024):
        errors.append(f"{rel}: PNG size {width}x{height} not allowed (expected 1024x1024)")
        ok = False
    if header[24] != 8:
        errors.append(f"{rel}: PNG bit depth {header[24]} not allowed (expected 8)")
        ok = False
    if header[25] not in allowed:
        errors.append(f"{rel}: PNG color type {header[25]} not allowed (expected one of {sorted(allowed)})")
        ok = False
    return ok


def validate_app_icon(errors: list[str], root: Path = ROOT) -> int:
    folder = root / APPICON_DIR
    contents_rel = f"{APPICON_DIR}/Contents.json"
    try:
        data = json.loads((folder / "Contents.json").read_text(encoding="utf-8"))
    except FileNotFoundError:
        errors.append(f"Missing required file: {contents_rel}")
        return 0
    except json.JSONDecodeError as exc:
        errors.append(f"{contents_rel}: invalid JSON ({exc})")
        return 0

    images = data.get("images") if isinstance(data, dict) else None
    if not isinstance(images, list):
        errors.append(f"{contents_rel}: missing 'images' list")
        return 0
    if len(images) != len(APPICON_VARIANTS):
        errors.append(f"{contents_rel}: expected {len(APPICON_VARIANTS)} images, found {len(images)}")

    seen: set[str | None] = set()
    listed: set[str] = set()
    valid = 0
    for index, image in enumerate(images):
        where = f"{contents_rel}: images[{index}]"
        if not isinstance(image, dict):
            errors.append(f"{where}: not an object")
            continue
        for key, expected in (("idiom", "universal"), ("platform", "ios"), ("size", "1024x1024")):
            if image.get(key) != expected:
                errors.append(f"{where}: {key} is {image.get(key)!r} (expected {expected!r})")
        appearances = image.get("appearances")
        if appearances is None:
            variant = None
        elif (
            isinstance(appearances, list)
            and len(appearances) == 1
            and isinstance(appearances[0], dict)
            and appearances[0].get("appearance") == "luminosity"
            and appearances[0].get("value") in APPICON_VARIANTS
            and appearances[0].get("value") is not None
        ):
            variant = appearances[0]["value"]
        else:
            errors.append(f"{where}: unknown appearances {appearances!r}")
            continue
        if variant in seen:
            errors.append(f"{where}: variant {variant or 'light'} listed more than once")
            continue
        seen.add(variant)
        expected_name, allowed = APPICON_VARIANTS[variant]
        filename = image.get("filename")
        if isinstance(filename, str):
            listed.add(filename)
        if filename != expected_name:
            errors.append(f"{where}: filename is {filename!r} (expected {expected_name!r})")
            continue
        path = folder / expected_name
        rel = f"{APPICON_DIR}/{expected_name}"
        if not path.is_file():
            errors.append(f"Missing required file: {rel}")
            continue
        if validate_png_header(rel, path, allowed, errors):
            valid += 1

    for variant, (name, _) in APPICON_VARIANTS.items():
        if variant not in seen:
            errors.append(f"{contents_rel}: no entry for {name}")

    if folder.is_dir():
        for png in sorted(folder.glob("*.png")):
            if png.name not in listed:
                errors.append(f"{APPICON_DIR}/{png.name}: not listed in Contents.json")
    return valid


def validate_license(errors: list[str], root: Path = ROOT) -> bool:
    path = root / LICENSE_FILE
    if not path.is_file():
        return False
    data = path.read_bytes().replace(b"\r\n", b"\n")
    digest = hashlib.sha256(data).hexdigest()
    if digest != GPL3_SHA256:
        errors.append(f"LICENSE: not the verbatim GPLv3 text from gnu.org (sha256 {digest})")
        return False
    return True


def validate_jpeg_markers(rel: str, data: bytes, errors: list[str]) -> None:
    name = AUTHOR_PHOTO_NAME
    if data[:2] != b"\xff\xd8":
        errors.append(f"{rel}: not a JPEG (missing SOI marker)")
        return
    pos = 2
    found_sof0 = False
    while True:
        if pos + 4 > len(data):
            errors.append(f"{rel}: truncated JPEG (no SOS marker)")
            return
        if data[pos] != 0xFF:
            errors.append(f"{rel}: invalid JPEG marker at offset {pos}")
            return
        marker = data[pos + 1]
        if marker == 0xFF:
            pos += 1
            continue
        if marker == 0xDA:
            break
        if marker == 0x01 or 0xD0 <= marker <= 0xD7:
            pos += 2
            continue
        length = int.from_bytes(data[pos + 2:pos + 4], "big")
        if length < 2 or pos + 2 + length > len(data):
            errors.append(f"{rel}: truncated JPEG segment at offset {pos}")
            return
        if marker == 0xE1:
            errors.append(f"{name}: APP1 (EXIF/XMP) metadata not allowed")
        elif marker == 0xE2:
            errors.append(f"{name}: ICC profile not allowed")
        elif marker == 0xFE:
            errors.append(f"{name}: COM comment metadata not allowed")
        elif 0xE3 <= marker <= 0xEF:
            errors.append(f"{name}: APP{marker - 0xE0} metadata not allowed")
        elif marker == 0xC2:
            errors.append(f"{name}: progressive JPEG not allowed")
        elif marker == 0xC0:
            if length < 7:
                errors.append(f"{rel}: truncated SOF0 segment")
                return
            found_sof0 = True
            height = int.from_bytes(data[pos + 5:pos + 7], "big")
            width = int.from_bytes(data[pos + 7:pos + 9], "big")
            if (width, height) != AUTHOR_PHOTO_SIZE:
                errors.append(
                    f"{name}: size {width}x{height} (expected {AUTHOR_PHOTO_SIZE[0]}x{AUTHOR_PHOTO_SIZE[1]})"
                )
        pos += 2 + length
    if not found_sof0:
        errors.append(f"{name}: no baseline SOF0 frame")


def validate_author_photo(errors: list[str], root: Path = ROOT) -> bool:
    start = len(errors)
    folder = root / AUTHOR_PHOTO_DIR
    contents_rel = f"{AUTHOR_PHOTO_DIR}/Contents.json"
    try:
        data = json.loads((folder / "Contents.json").read_text(encoding="utf-8"))
    except FileNotFoundError:
        errors.append(f"Missing required file: {contents_rel}")
        return False
    except json.JSONDecodeError as exc:
        errors.append(f"{contents_rel}: invalid JSON ({exc})")
        return False

    images = data.get("images") if isinstance(data, dict) else None
    if (
        not isinstance(images, list)
        or len(images) != 1
        or not isinstance(images[0], dict)
        or images[0].get("filename") != AUTHOR_PHOTO_NAME
        or images[0].get("idiom") != "universal"
    ):
        errors.append(
            f"{contents_rel}: expected exactly one universal image with filename {AUTHOR_PHOTO_NAME!r}"
        )

    rel = f"{AUTHOR_PHOTO_DIR}/{AUTHOR_PHOTO_NAME}"
    path = folder / AUTHOR_PHOTO_NAME
    if not path.is_file():
        errors.append(f"Missing required file: {rel}")
    else:
        validate_jpeg_markers(rel, path.read_bytes(), errors)

    if folder.is_dir():
        for item in sorted(folder.iterdir()):
            if item.name not in ("Contents.json", AUTHOR_PHOTO_NAME):
                errors.append(f"{AUTHOR_PHOTO_DIR}/{item.name}: not listed in Contents.json")
    return len(errors) == start


def main() -> int:
    errors: list[str] = []

    for rel in REQUIRED_FILES:
        if not (ROOT / rel).is_file():
            errors.append(f"Missing required file: {rel}")

    validate_yaml_files(errors)
    validate_gitignore(errors)
    localizable_count = validate_xcstrings("Resources/Localizable.xcstrings", errors)
    infoplist_count = validate_xcstrings(
        "Resources/InfoPlist.xcstrings", errors, required_keys=REQUIRED_INFOPLIST_KEYS
    )
    swift_count = validate_sources(errors)
    validate_l10n_keys(errors)
    icon_count = validate_app_icon(errors)
    license_ok = validate_license(errors)
    photo_ok = validate_author_photo(errors)

    print(f"Localizable keys: {localizable_count}")
    print(f"InfoPlist keys: {infoplist_count}")
    print(f"Swift source files scanned: {swift_count}")
    print(f"App icon variants: {icon_count}")
    if license_ok:
        print("License: GPL-3.0 verbatim")
    if photo_ok:
        print("Author photo: 384x384 JPEG, no metadata")

    if errors:
        print("Validation FAILED:")
        for err in errors:
            print(f"  - {err}")
        return 1

    print("Validation PASSED")
    return 0


if __name__ == "__main__":
    sys.exit(main())
