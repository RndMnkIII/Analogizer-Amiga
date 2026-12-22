#!/bin/sh
# SVGA line doubler (linedbl_sd.sv): 7/14/28 MHz pixel rates, scanlines, native 31 kHz pass-through
set -e
cd "$(dirname "$0")"
iverilog -g2012 -o /tmp/tb_linedbl tb_linedbl.v ../../src/fpga/analogizer/linedbl_sd.sv
vvp /tmp/tb_linedbl
