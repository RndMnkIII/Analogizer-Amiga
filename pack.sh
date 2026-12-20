#!/usr/bin/env bash
# Packages the core after the Quartus compile: reverses the bits of the .rbf and
# builds release/ (Assets, Cores, Platforms, Settings) plus the ZIP to unzip at
# the root of the Pocket SD card.
# Usage: ./pack.sh [path/to/file.rbf]   (default: src/fpga/output_files/ap_core.rbf)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
CORE="Mazamars312.Amiga_Analogizer"
RBF="${1:-$ROOT/src/fpga/output_files/ap_core.rbf}"
[ -f "$RBF" ] || { echo "ERROR: $RBF not found (compile with Quartus first)"; exit 1; }
OUT="$ROOT/release"
rm -rf "$OUT"
mkdir -p "$OUT"
cp -r "$ROOT/dist/Assets" "$ROOT/dist/Cores" "$ROOT/dist/Settings" "$OUT/"
cp -r "$ROOT/dist/platforms" "$OUT/Platforms"
# an empty folder does not survive some unzip tools (phones mostly): give it a file
echo "The Analogizer Configurator / Toolbox saves analogizer.bin in this folder. Keep it." > "$OUT/Assets/analogizer/common/Analogizer.txt"
python3 -I - "$RBF" "$OUT/Cores/$CORE/bitstream.rbf_r" <<'PY'
import sys
lut = bytes(int(f"{b:08b}"[::-1], 2) for b in range(256))
open(sys.argv[2], 'wb').write(open(sys.argv[1], 'rb').read().translate(lut))
PY
ZIP="$ROOT/$CORE.zip"
rm -f "$ZIP"
( cd "$OUT" && zip -rq "$ZIP" Assets Cores Platforms Settings )
echo "OK: $OUT and $ZIP (unzip at the root of the SD card)"
