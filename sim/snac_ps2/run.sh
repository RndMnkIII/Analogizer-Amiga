#!/bin/sh
# Self-checking simulation of the SNAC PS/2 -> Minimig bridge (needs iverilog).
# Run from this directory:  sh run.sh
set -e
cd "$(dirname "$0")"
iverilog -g2005 -Wall -o /tmp/tb_snac_ps2 tb_snac_ps2_minimig.v ../../src/fpga/core/amiga/snac_ps2_minimig.v
vvp /tmp/tb_snac_ps2
