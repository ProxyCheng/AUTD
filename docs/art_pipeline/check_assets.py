"""Read-only audit of AUTD import sources and dynamically named model scenes."""
import csv
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
MEDIA = set(".blend .fbx .glb .gltf .obj .svg .png .jpg .webp .ttf .otf .ogg .wav .mp3".split())
errors = []


def check(condition, message):
    if not condition:
        errors.append(message)


def key(path):
    return path.relative_to(ROOT).as_posix()


def main():
    with (ROOT / "docs/asset_inventory.csv").open(encoding="utf-8-sig", newline="") as source:
        rows = list(csv.DictReader(source))
    records = {row["path"]: row for row in rows}
    check(len(records) == len(rows), "Duplicate inventory entry")
    files = [p for p in (ROOT / "runtime").rglob("*") if p.is_file()]
    media = sorted([key(p) for p in files if p.suffix.lower() in MEDIA] + ["icon.svg"])
    hashes = subprocess.check_output(["git", "hash-object", "--stdin-paths"], cwd=ROOT,
                                     input="".join(p + "\n" for p in media), text=True).splitlines()
    check(len(hashes) == len(media), "Incomplete hash output")
    for name, blob in zip(media, hashes):
        row = records.get(name, {})
        check(row.get("git_blob") == blob, f"Review inventory: {name},{blob}")
        check(row.get("status") and row.get("evidence"), f"Missing provenance: {name}")
        meta = ROOT / (name + ".import")
        check(meta.exists() and f'source_file="res://{name}"' in meta.read_text(encoding="utf8"),
              f"Missing or mismatched import: {name}")
    for name in sorted(set(records) - set(media)):
        errors.append(f"Stale record: {name}")
    for path in files:
        if path.suffix == ".import":
            check(path.with_suffix("").is_file(), f"Orphan import: {key(path)}")
        if path.suffix.lower() in {".zip", ".blend1", ".tmp", ".bak"}:
            errors.append(f"Archive or backup: {key(path)}")
        if path.suffix in {".tscn", ".tres", ".gd"}:
            text = path.read_text(encoding="utf8")
            for ref in re.findall(r'(?:path=|(?:pre)?load\()"res://([^"]+)"', text):
                if "%" not in ref:
                    check((ROOT / ref).is_file(), f"Missing dependency: {key(path)} -> {ref}")
    count = 0
    for kind in ("buildings", "entities"):
        for folder in sorted((ROOT / "runtime/frontend/models" / kind).iterdir()):
            if not folder.is_dir() or folder.name.startswith("."):
                continue
            count += 1
            name = folder.name
            check(re.fullmatch("[a-z][a-z0-9_]*", name), f"Invalid type: {name}")
            scene = folder / (name + ".tscn")
            check(scene.is_file(), f"Missing scene: {key(scene)}")
            for blend in folder.glob("*.blend"):
                check(scene.is_file() and key(blend) in scene.read_text(encoding="utf8"),
                      f"Review Blender scene reference: {key(blend)}")
    print(f"{len(media)} media files, {count} model folders, {len(errors)} findings")
    for message in errors:
        print(message)
    return int(bool(errors))


if __name__ == "__main__":
    raise SystemExit(main())
