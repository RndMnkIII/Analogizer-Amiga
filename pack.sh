#!/usr/bin/env bash
# Packages the core after the Quartus compiles.
#
# Two video bitstreams are shipped from the SAME source tree (see src/fpga/build.sh
# and the AMIGA_VIDEO_VARIANT switch in ap_core.qsf):
#   - full : RGBS / RGsB / YPbPr          -> Cores/<core>/bitstream.rbf_r     (core id 0)
#   - yc   : RGBS / RGsB / Y/C NTSC+PAL    -> Cores/<core>/bitstream_yc.rbf_r  (core id 1)
# The Chip32 loader (chip32.bin) picks which one the Pocket boots, from the video
# setting stored in analogizer.bin.
#
# Usage: ./pack.sh [full.rbf] [yc.rbf]
#   defaults: src/fpga/output_files/ap_core_full.rbf and ap_core_yc.rbf
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
CORE="Mazamars312.Amiga_Analogizer"
RBF_FULL="${1:-$ROOT/src/fpga/output_files/ap_core_full.rbf}"
RBF_YC="${2:-$ROOT/src/fpga/output_files/ap_core_yc.rbf}"
OUT="$ROOT/release"

rm -rf "$OUT"
mkdir -p "$OUT"
cp -r "$ROOT/dist/Assets" "$ROOT/dist/Cores" "$ROOT/dist/Settings" "$OUT/"
cp -r "$ROOT/dist/Platforms" "$OUT/Platforms"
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

[ -f "$RBF_FULL" ] || { echo "ERROR: $RBF_FULL not found (compile the 'full' variant first)"; exit 1; }
[ -f "$RBF_YC" ]   || { echo "ERROR: $RBF_YC not found (compile the 'yc' variant first)"; exit 1; }
reverse_rbf "$RBF_FULL" "$OUT/Cores/$CORE/bitstream.rbf_r"
reverse_rbf "$RBF_YC"   "$OUT/Cores/$CORE/bitstream_yc.rbf_r"

# the Chip32 loader must be present (built by scripts/build_chip32.sh into dist/Cores/<core>)
if [ ! -f "$OUT/Cores/$CORE/chip32.bin" ]; then
  echo "ERROR: chip32.bin missing in Cores/$CORE (run scripts/build_chip32.sh before pack.sh)"; exit 1
fi

ZIP="$ROOT/$CORE.zip"
rm -f "$ZIP"
( cd "$OUT" && zip -rq "$ZIP" Assets Cores Platforms Settings )
echo "OK: $OUT and $ZIP (unzip at the root of the SD card)"
echo "  full -> Cores/$CORE/bitstream.rbf_r    (core id 0)"
echo "  yc   -> Cores/$CORE/bitstream_yc.rbf_r (core id 1)"
echo "  chip32.bin present: picks the bitstream from analogizer.bin at boot"
