#!/bin/sh
# Equivalence test of cpu_cache_new (two-step read hit) against the original
set -e
cd "$(dirname "$0")"
iverilog -g2012 -o /tmp/tb_cpu_cache tb_cpu_cache.v dpram_model.v cpu_cache_orig.v ../../src/fpga/core/amiga/cpu_cache_new.v
for s in 12345 1 777 31337 2026; do vvp /tmp/tb_cpu_cache +seed=$s; done
