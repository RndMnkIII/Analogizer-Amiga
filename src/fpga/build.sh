#!/usr/bin/env bash
# Compile ONE video variant of the Amiga Analogizer core with Quartus.
#
#   ./build.sh full   -> RGBS / RGsB / YPbPr        -> output_files/ap_core_full.rbf
#   ./build.sh yc     -> RGBS / RGsB / Y/C NTSC+PAL -> output_files/ap_core_yc.rbf
#
# Both variants are the same project (ap_core) and the same source tree; the only
# difference is the VIDEO_YC_ONLY Verilog macro, selected here through the
# AMIGA_VIDEO_VARIANT environment variable that ap_core.qsf reads. This keeps a
# single .qsf / single netlist definition (no duplicated Quartus revisions).
#
# Run from src/fpga, inside the Quartus Docker image, e.g.:
#   docker run --rm -v "$PWD:/build" -w /build/src/fpga raetro/quartus:21.1 ./build.sh yc
set -euo pipefail

variant="${1:-full}"
case "$variant" in
  full|yc) : ;;
  *) echo "usage: $0 [full|yc]"; exit 2 ;;
esac

export AMIGA_VIDEO_VARIANT="$variant"
echo "=== Compiling ap_core (variant: $variant) ==="

# Reuse the stock flow (honours GENERATE_RBF_FILE ON -> output_files/ap_core.rbf)
quartus_sh --flow compile ap_core

# Stage the variant-specific .rbf so both can coexist / be uploaded separately
cp -f output_files/ap_core.rbf "output_files/ap_core_${variant}.rbf"
echo "=== Done: output_files/ap_core_${variant}.rbf ==="
