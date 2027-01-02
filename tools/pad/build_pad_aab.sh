#!/bin/bash
# Build the PAD AAB locally (NO store upload) and report module sizes.
# Godot's gradle AAB export puts game assets in the install-time asset
# pack module; base module is engine/dex/res only. See README.md.
# Usage: GODOT=/path/to/godot tools/pad/build_pad_aab.sh [debug|release]
# Env for gradle (JAVA_HOME, ANDROID_HOME, ...) must already be set.
set -euo pipefail
cd "$(dirname "$0")/../.."
GODOT="${GODOT:-godot}"
MODE="${1:-debug}"
mkdir -p builds
"$GODOT" --headless --path . --export-"$MODE" "Android AAB" builds/MotoRunner3D.aab
python3 - <<'PY'
import zipfile, collections, os
p = "builds/MotoRunner3D.aab"
z = zipfile.ZipFile(p)
mods = collections.defaultdict(lambda: [0, 0, 0])
for i in z.infolist():
    m = i.filename.split("/")[0]
    mods[m][0] += i.file_size; mods[m][1] += i.compress_size; mods[m][2] += 1
print(f"AAB total {os.path.getsize(p)/1e6:.1f} MB")
for m, (u, c, n) in sorted(mods.items()):
    print(f"{m:24s} entries={n:5d} uncompressed={u/1e6:.1f} MB compressed={c/1e6:.1f} MB")
PY
