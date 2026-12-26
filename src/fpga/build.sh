#!/usr/bin/env bash
# Compile ONE video variant of the Amiga Analogizer core with Quartus.
#
#   ./build.sh full   -> RGBS / RGsB / YPbPr        -> output_files/ap_core_full.rbf
#   ./build.sh yc     -> RGBS / RGsB / Y/C NTSC+PAL -> output_files/ap_core_yc.rbf
#
# Both variants are the same project (ap_core) and the same source tree; the only
# difference is the VIDEO_YC_ONLY Verilog macro. A .qsf only takes assignments
# (no Tcl), so for the 'yc' variant we APPEND the macro assignment to ap_core.qsf
# before compiling - exactly how seeds.yml appends SEED. Each CI job is a fresh
# checkout, so this edit is ephemeral.
#
# Run from src/fpga, inside the Quartus Docker image, e.g.:
#   docker run --rm -v "$PWD:/build" -w /build/src/fpga raetro/quartus:21.1 ./build.sh yc
set -euo pipefail

variant="${1:-full}"
case "$variant" in
  full) echo "=== Compiling ap_core (variant: full) ===" ;;
  yc)
    echo "=== Compiling ap_core (variant: yc) ==="
    printf '\nset_global_assignment -name VERILOG_MACRO "VIDEO_YC_ONLY=1"\n' >> ap_core.qsf
    ;;
  *) echo "usage: $0 [full|yc]"; exit 2 ;;
esac

# Stock flow: honours GENERATE_RBF_FILE ON -> output_files/ap_core.rbf
quartus_sh --flow compile ap_core

# Stage the variant-specific .rbf so both can coexist / be uploaded separately
cp -f output_files/ap_core.rbf "output_files/ap_core_${variant}.rbf"
echo "=== Done: output_files/ap_core_${variant}.rbf ==="
