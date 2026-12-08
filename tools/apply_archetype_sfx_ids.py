"""Patch uploaded Roblox Audio Asset IDs for archetype attacks into SoundCatalog.luau.

Usage:
    1. Upload the 18 WAVs from assets/audio/archetype_attacks/ to Roblox Creator Hub / Studio.
    2. Put the uploaded IDs in assets/audio/archetype_attacks/sound_ids.json, e.g.:
       {
         "VanguardBasic": "rbxassetid://1234567890",
         "VanguardSpecial": "1234567891"
       }
    3. Run:
       python3 tools/apply_archetype_sfx_ids.py

Each matched entry in SoundCatalog.luau has its `Id` updated to the uploaded `rbxassetid://`
and its temporary AnimeSfxManifest `SourceFile` / `Variants` fallback removed so the custom
synthesized audio plays in both Studio and live servers.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_IDS = os.path.join(REPO, "assets", "audio", "archetype_attacks", "sound_ids.json")
CATALOG_PATH = os.path.join(REPO, "src", "ReplicatedStorage", "Shared", "Config", "SoundCatalog.luau")

VALID_KEYS = {
    "VanguardBasic",
    "VanguardSpecial",
    "VanguardSkill",
    "StrikerBasic",
    "StrikerSpecial",
    "StrikerSkill",
    "MarksmanBasic",
    "MarksmanSpecial",
    "MarksmanSkill",
    "BerserkerBasic",
    "BerserkerSpecial",
    "BerserkerSkill",
    "HealerBasic",
    "HealerSpecial",
    "HealerSkill",
    "ScholarBasic",
    "ScholarSpecial",
    "ScholarSkill",
}

ID_RE = re.compile(r"^rbxassetid://\d+$")


def normalize_id(raw: object, key: str) -> str:
    val = str(raw).strip()
    if not val:
        return ""
    if val.isdigit():
        val = f"rbxassetid://{val}"
    if not ID_RE.match(val):
        raise SystemExit(f"{key}: '{val}' is not a valid rbxassetid://<digits> or numeric asset ID")
    return val


def patch_catalog(catalog_text: str, id_map: dict[str, str]) -> tuple[str, list[str]]:
    updated: list[str] = []
    text = catalog_text

    for key, asset_id in id_map.items():
        if not asset_id:
            continue
        pattern = re.compile(
            rf"(^\t{re.escape(key)}\s*=\s*\{{\n)(.*?)(\n\t\}},)",
            re.MULTILINE | re.DOTALL,
        )
        match = pattern.search(text)
        if not match:
            raise SystemExit(f"Could not find entry '{key}' in {CATALOG_PATH}")

        body = match.group(2)
        if not re.search(r'^\t\tId\s*=\s*"[^"]*",', body, re.MULTILINE):
            raise SystemExit(f"Entry '{key}' has no Id field in {CATALOG_PATH}")

        new_body = re.sub(
            r'^(\t\tId\s*=\s*)"[^"]*"(,)',
            rf'\1"{asset_id}"\2',
            body,
            count=1,
            flags=re.MULTILINE,
        )
        # Drop temporary AnimeSfxManifest fallback once the custom audio is uploaded
        new_body = re.sub(r'^\t\tSourceFile\s*=\s*"[^"]*",\n', "", new_body, flags=re.MULTILINE)
        new_body = re.sub(
            r"^\t\tVariants\s*=\s*\{.*?\},\n",
            "",
            new_body,
            flags=re.MULTILINE | re.DOTALL,
        )
        new_body = re.sub(r"^\t\t-- Fallback pack cue until uploaded\n", "", new_body, flags=re.MULTILINE)

        text = text[: match.start(2)] + new_body + text[match.end(2) :]
        updated.append(key)

    return text, updated


def main() -> None:
    parser = argparse.ArgumentParser(description="Apply uploaded archetype attack SFX IDs to SoundCatalog.luau.")
    parser.add_argument("--ids", default=DEFAULT_IDS, help="Path to JSON mapping CatalogKey -> rbxassetid://...")
    parser.add_argument("--dry-run", action="store_true", help="Validate without modifying SoundCatalog.luau.")
    args = parser.parse_args()

    if not os.path.exists(args.ids):
        raise SystemExit(f"ID map not found: {args.ids}")

    with open(args.ids, encoding="utf-8") as f:
        raw = json.load(f)

    if not isinstance(raw, dict):
        raise SystemExit(f"{args.ids}: expected a JSON object mapping CatalogKey -> asset ID")

    id_map: dict[str, str] = {}
    for key, val in raw.items():
        if key not in VALID_KEYS:
            raise SystemExit(f"Unknown archetype SFX key '{key}' (expected one of {sorted(VALID_KEYS)})")
        id_map[key] = normalize_id(val, key)

    with open(CATALOG_PATH, encoding="utf-8") as f:
        original = f.read()

    patched, updated = patch_catalog(original, id_map)
    if args.dry_run:
        print(f"[dry-run] Would patch {len(updated)} entries in SoundCatalog.luau: {', '.join(updated)}")
        return

    if patched != original:
        with open(CATALOG_PATH, "w", encoding="utf-8", newline="") as f:
            f.write(patched)
    print(f"Patched {len(updated)} archetype attack SFX entries in SoundCatalog.luau: {', '.join(updated)}")


if __name__ == "__main__":
    main()
