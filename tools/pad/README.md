# Play Asset Delivery (Phase 5, 2027-01-02)

Goal: Play base module <= 200 MB without deleting/degrading content.
Full export pack: 662.1 MB. Measured result: **base module 29.7 MB
compressed** — gate met with no content change.

## Primary route (measured, shipped layout)
Godot 4.6's gradle AAB export already implements Play Asset Delivery:
exporting the `Android AAB` preset puts every game asset into the
template's install-time asset pack module and only engine/dex/res in
the base module. Measured 2027-01-02 (debug AAB, local, no upload):

| Module | Entries | Uncompressed | Compressed (download) |
|---|---|---|---|
| base | 114 | 85.4 MB | **29.7 MB** (limit 200 MB) |
| assetPackInstallTime | 3064 | 662.4 MB | 495.0 MB (install-time limit 1 GB) |
| total AAB | | | 525.6 MB |

Install-time packs are present at first launch as merged split-APK
assets, so no Play Core API / download UI is needed and every res://
path resolves unchanged. The old 563.8 MiB debug APK fused the pack
back into one APK; the AAB is the Play artifact. **No store upload**
until Ashraf's phone trial + explicit instruction.

Build: set JDK/Android SDK/gradle env, then
`godot --headless --path . --export-debug "Android AAB" builds/MotoRunner3D.aab`
(release signing is a separate, later step). Verify modules by listing
the .aab zip (`base/` vs `assetPackInstallTime/`).

## Optional split (verified locally, not the shipped layout)
`build_packs.py` + `pack_pcks.gd` split the full export into
base/vehicles/people/world .pck sets (union == full export, disjoint,
bytes only moved), and `Scripts/AssetPackLoader.gd` (first autoload,
no-op when no packs are present) mounts them before the main scene.
Split-layout boot + genuine-touch regression passed locally
(`--main-pack base.pck`, `MOTO_PACK_DIR=<packs>`), which keeps a future
fast-follow/on-demand move possible (each logical pack << 512 MB).
Known gap: Godot regenerates `android/build/assetPackInstallTime/`
on export and wipes pre-placed files, so assembling the split .pck
files into an AAB needs a gradle post-export step in the (gitignored)
Android template — not done, and not needed for the base-size gate.
The `Android PAD Base` preset is the base-only export used to measure
the split base set (978 entries, 32.2 MB, exactly the manifest base).
