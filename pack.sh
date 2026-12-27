#!/usr/bin/env bash
# Packages the two Amiga Analogizer cores after the Quartus compiles.
#
# Two video bitstreams are compiled from the SAME source tree (see src/fpga/build.sh
# and the AMIGA_VIDEO_VARIANT switch in ap_core.qsf). Each ships as its OWN openFPGA
# core, so the user picks the video output by choosing the core (no Chip32):
#   - full : RGBS / RGsB / YPbPr       -> Cores/RndMnkIII.Amiga_Analogizer/bitstream.rbf_r
#   - yc   : Y/C (S-Video) NTSC+PAL    -> Cores/RndMnkIII.Amiga_Analogizer_YC/bitstr_yc.rbf_r
#
# Both cores are generated from dist/core_src/ (the single source of truth for the
# shared JSONs). All heavy assets (Kickstart ROM, HDF, ADF) and the MPU bios live in
# /Assets/amiga/common/ and are shared by both cores.
#
# Usage: ./pack.sh [full.rbf] [yc.rbf]
#   defaults: src/fpga/output_files/ap_core_full.rbf and ap_core_yc.rbf
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
AUTHOR="RndMnkIII"
SRC="$ROOT/dist/core_src"
RBF_FULL="${1:-$ROOT/src/fpga/output_files/ap_core_full.rbf}"
RBF_YC="${2:-$ROOT/src/fpga/output_files/ap_core_yc.rbf}"
OUT="$ROOT/release"

[ -f "$RBF_FULL" ] || { echo "ERROR: $RBF_FULL not found (compile the 'full' variant first)"; exit 1; }
[ -f "$RBF_YC" ]   || { echo "ERROR: $RBF_YC not found (compile the 'yc' variant first)"; exit 1; }

rm -rf "$OUT"
mkdir -p "$OUT/Cores"
cp -r "$ROOT/dist/Assets" "$OUT/Assets"
cp -r "$ROOT/dist/Platforms" "$OUT/Platforms"
cp -r "$ROOT/dist/Settings" "$OUT/Settings" 2>/dev/null || mkdir -p "$OUT/Settings"
# an empty folder does not survive some unzip tools (phones mostly): give it a file
echo "The Analogizer Configurator / Toolbox saves analogizer.bin in this folder. Keep it." > "$OUT/Assets/analogizer/common/Analogizer.txt"

# bit-reverse an .rbf into the Pocket's .rbf_r
reverse_rbf() {
  python3 -I - "$1" "$2" <<'PY'
import sys
lut = bytes(int(f"{b:08b}"[::-1], 2) for b in range(256))
open(sys.argv[2], 'wb').write(open(sys.argv[1], 'rb').read().translate(lut))
PY
}

# assemble one core folder from core_src + its core.json/info.txt + its bitstream
# $1 = variant tag (rgb|yc)  $2 = shortname  $3 = forward .rbf  $4 = .rbf_r filename
make_core() {
  local tag="$1" short="$2" rbf="$3" rbfr="$4"
  local dir="$OUT/Cores/$AUTHOR.$short"
  mkdir -p "$dir"
  cp "$SRC"/data.json "$SRC"/interact.json "$SRC"/video.json "$SRC"/audio.json \
     "$SRC"/input.json "$SRC"/variants.json "$SRC"/icon.bin "$dir/"
  cp "$SRC/core.$tag.json" "$dir/core.json"
  cp "$SRC/info.$tag.txt"  "$dir/info.txt"
  reverse_rbf "$rbf" "$dir/$rbfr"
  echo "  $short -> Cores/$AUTHOR.$short/$rbfr"
}

make_core rgb Amiga_Analogizer    "$RBF_FULL" bitstream.rbf_r
make_core yc  Amiga_Analogizer_YC "$RBF_YC"   bitstr_yc.rbf_r

ZIP="$ROOT/Analogizer-Amiga.zip"
rm -f "$ZIP"
( cd "$OUT" && zip -rq "$ZIP" Assets Cores Platforms Settings )
echo "OK: $OUT and $ZIP (unzip at the root of the SD card, merging folders)"
echo "  shared assets (ROM/HDF/ADF + amiga_mpu_bios.bin) in Assets/amiga/common/"
