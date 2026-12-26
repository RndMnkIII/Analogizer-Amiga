#!/usr/bin/env bash
# Assemble src/chip32/chip32.asm into the core's chip32.bin.
#
# Uses the official bass assembler (ARM9/bass, devel branch) with Analogue's
# chip32 architecture file (open-fpga/bass-chip32). bass expects the
# "architectures" folder next to the executable, so the built binary is dropped
# into the bass-chip32 checkout.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CORE="Mazamars312.Amiga_Analogizer"
ASM="$ROOT/src/chip32/chip32.asm"
OUTBIN="$ROOT/dist/Cores/$CORE/chip32.bin"

ARCH_DIR="$ROOT/build_output/bass-chip32"
BASS_SRC="$ROOT/build_output/bass-src"
BASS_BIN="$ARCH_DIR/bass"

if [ ! -x "$BASS_BIN" ]; then
    mkdir -p "$ROOT/build_output"
    [ -d "$ARCH_DIR" ] || git clone --depth 1 https://github.com/open-fpga/bass-chip32.git "$ARCH_DIR"
    [ -d "$BASS_SRC" ] || git clone --depth 1 -b devel https://github.com/ARM9/bass.git "$BASS_SRC"
    # nall misses <stdexcept> with newer GCC
    grep -q '#include <stdexcept>' "$BASS_SRC/nall/arithmetic/natural.hpp" || \
        sed -i '1a #include <stdexcept>' "$BASS_SRC/nall/arithmetic/natural.hpp"
    make -C "$BASS_SRC/bass" -j"$(nproc)"
    cp "$BASS_SRC/bass/out/bass" "$BASS_BIN"
fi

# bass finds its architectures/ folder next to the executable ($BASS_BIN, absolute),
# and the 'output' directive writes chip32.bin into the current directory.
workdir="$(mktemp -d)"
cp "$ASM" "$workdir/chip32.asm"
( cd "$workdir" && "$BASS_BIN" chip32.asm )
mv "$workdir/chip32.bin" "$OUTBIN"
rm -rf "$workdir"
echo "chip32.bin -> dist/Cores/$CORE/chip32.bin ($(wc -c < "$OUTBIN") bytes)"
