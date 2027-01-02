#!/usr/bin/env python3
"""MotoRunner3D Play Asset Delivery split (Phase 5).

Input: a full export pack as ZIP (Godot --export-pack "Android" full.zip)
plus the project tree (for .import -> imported-file mapping).
Output: staging/<pack>/<entry> files + manifest.json classifying every
exported entry into base / vehicles / people / world. Union of the four
sets == full export, disjoint, nothing deleted or recompressed: the
split only moves bytes between modules. pack_pcks.gd then turns each
staging set into a .pck with Godot's own PCKPacker.

Delivery: all three packs ship in the Godot template's single
install-time PAD pack (android/build/assetPackInstallTime, present at
first launch, merged split-APK assets, no Play Core API). Logical pack
boundaries keep a future fast-follow/on-demand move possible; each pack
is far under the 512 MB fast-follow/on-demand limit and the install-time
total is far under 1 GB.
"""
import argparse, hashlib, json, os, re, sys, zipfile

# Source-path prefixes -> pack. Everything else is base (scripts, scenes,
# UI, audio, weapons, police, core city textures, project.binary).
PACK_RULES = [
    ("vehicles", ["Assets/Vehicles/"]),
    ("people", ["Assets/Characters/", "Assets/Heroes/",
                "Character_Integration_Test/Models/",
                "Assets/Animation/", "Assets/Animations/"]),
    ("world", ["Assets/CoastalDistrict/", "Assets/CityV2_Rehab/",
               "Assets/Showcase/", "Assets/City/Phase4/",
               "Assets/City/ColorPass/", "Assets/City/Realistic/"]),
]

def classify(src, entry=""):
    # Converted scenes in .godot/exported keep their source basename;
    # marina_optimized.tscn lives in Assets/CoastalDistrict (world pack),
    # matching what the Android PAD Base preset excludes.
    if entry.startswith(".godot/exported/") and "marina" in entry:
        return "world"
    for pack, prefixes in PACK_RULES:
        for pre in prefixes:
            if src.startswith(pre):
                return pack
    return "base"

def import_map(project):
    """imported filename -> source res path, from every .import file."""
    m = {}
    for dp, dn, fn in os.walk(project):
        dn[:] = [d for d in dn if d not in (".godot", ".git", "android", "builds")]
        for f in fn:
            if f.endswith(".import"):
                p = os.path.join(dp, f)
                src = os.path.relpath(p[:-len(".import")], project)
                try:
                    t = open(p, errors="ignore").read()
                except OSError:
                    continue
                for hit in re.finditer(r'res://\.godot/imported/([^"\]]+)', t):
                    m[hit.group(1)] = src
    return m

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--project", required=True)
    ap.add_argument("--full-zip", required=True)
    ap.add_argument("--out", required=True, help="staging output dir")
    args = ap.parse_args()
    imp = import_map(args.project)
    z = zipfile.ZipFile(args.full_zip)
    packs = {name: {"entries": [], "bytes": 0, "zip_bytes": 0}
             for name in ["base", "vehicles", "people", "world"]}
    unmapped = []
    for info in z.infolist():
        entry = info.filename
        if entry.startswith(".godot/imported/"):
            src = imp.get(entry.split("/")[-1])
            if src is None:
                unmapped.append(entry)
                src = entry
        else:
            src = entry
        pack = classify(src, entry)
        packs[pack]["entries"].append(
            {"entry": entry, "source": src, "bytes": info.file_size,
             "zip_bytes": info.compress_size})
        packs[pack]["bytes"] += info.file_size
        packs[pack]["zip_bytes"] += info.compress_size
        dest = os.path.join(args.out, pack, entry)
        os.makedirs(os.path.dirname(dest), exist_ok=True)
        with z.open(info) as r, open(dest, "wb") as w:
            while True:
                chunk = r.read(1 << 20)
                if not chunk:
                    break
                w.write(chunk)
    if unmapped:
        print("UNMAPPED imported entries (kept in base):", len(unmapped),
              unmapped[:5], file=sys.stderr)
    manifest = {"full_zip": os.path.abspath(args.full_zip),
                "full_entries": len(z.infolist()),
                "full_bytes": sum(i.file_size for i in z.infolist()),
                "full_zip_bytes": sum(i.compress_size for i in z.infolist()),
                "unmapped_imported": unmapped,
                "packs": {}}
    for name, data in packs.items():
        manifest["packs"][name] = {
            "entries": len(data["entries"]), "bytes": data["bytes"],
            "zip_bytes": data["zip_bytes"],
            "files": [e["entry"] for e in data["entries"]]}
        print(f"{name:9s} entries={len(data['entries']):5d} "
              f"bytes={data['bytes']:12d} ({data['bytes']/1e6:.1f} MB) "
              f"zip={data['zip_bytes']/1e6:.1f} MB")
    total = sum(len(p["entries"]) for p in packs.values())
    assert total == len(z.infolist()), (total, len(z.infolist()))
    with open(os.path.join(args.out, "manifest.json"), "w") as f:
        json.dump(manifest, f, indent=1)
    print("manifest:", os.path.join(args.out, "manifest.json"))

if __name__ == "__main__":
    main()
