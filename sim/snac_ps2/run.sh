#!/bin/sh
# Self-checking simulation of the SNAC PS/2 -> Minimig bridge (needs iverilog).
# Run from this directory:  sh run.sh
set -e
cd "$(dirname "$0")"
iverilog -g2005 -Wall -o /tmp/tb_snac_ps2 tb_snac_ps2_minimig.v ../../src/fpga/core/amiga/snac_ps2_minimig.v
vvp /tmp/tb_snac_ps2
# PS/2 keyboard LED transmitter against a keyboard model
iverilog -g2012 -o /tmp/tb_kbd_leds tb_kbd_leds.v ../../src/fpga/analogizer/ps2_kbd_leds.sv
vvp /tmp/tb_kbd_leds
