# Amiga core for Analogue Pocket - Analogizer edition

Analogizer support for the Amiga core, rebuilt from scratch on top of the
latest upstream release (`Mazamars312/Analogue-Amiga` **0.2.4**, 2026-09-29).
It installs next to the original core and does not replace it.

This edition adds:

* **Analog video** through the Analogizer adapter. Because the Y/C encoder and
  the YPbPr matrix do not fit / meet timing together on the 5CEBA4, the core
  ships as **two separate cores** built from the same source tree (one bitstream
  each). You pick the video output by choosing the core — APF loads it with its
  normal flow (so the IDE/HDD mount works), no Chip32 loader involved:
  * `RndMnkIII.Amiga_Analogizer` → `bitstream.rbf_r`: RGBS, RGsB, YPbPr — video 0/1/2
  * `RndMnkIII.Amiga_Analogizer_YC`  → `bitstr_yc.rbf_r`: Y/C (S-Video) NTSC+PAL — video 3/4
  Set the matching video output in the Analogizer Configurator for the core you
  launch (`analogizer.bin` is shared by both). (The SVGA scandoubler, video 5-9,
  is still not built.)

  In the `yc` bitstream you pick **Y/C PAL or Y/C NTSC** in the config tool, as
  usual. **PAL60 is not a separate setting**: it simply emerges when PAL chroma
  meets a 60 Hz (NTSC) raster. A PAL machine always uses PAL chroma (so the broken
  "NTSC chroma on a 50 Hz raster" combination never happens):

  | Y/C chosen | Amiga at 60 Hz (NTSC) | Amiga at 50 Hz (PAL) |
  |---|---|---|
  | NTSC | NTSC | PAL (machine wins) |
  | PAL  | PAL60 | PAL |
* **SNAC game pads**: DB15 (2 players), NES, SNES and PC Engine pads (no PSX, GunCon or N64: removed to make the design fit the FPGA).
* **PS/2 keyboard and mouse** on the SNAC port (needs the PS/2 SNAC adapter),
  optionally with a NES / SNES (1 pad) or DB15 (2 pads) adapter chained on the
  adapter's pass-thru connector.

The MPU firmware (`src/MPUBIOS`) is **unchanged**: the SNAC keyboard and mouse
are merged into the Minimig input stream in the FPGA
(`src/fpga/core/amiga/snac_ps2_minimig.v`).

## Configuration

Settings live in `Assets/analogizer/common/analogizer.bin` (data slot 330, bridge
address `0xF7000000`), written with the Analogizer Toolbox / Configurator. One
32-bit word:

| Bits    | Meaning |
|---------|---------|
| `[4:0]` | SNAC type (table below) |
| `[9:6]` | Pad assignment: 0 SNAC P1 -> Pocket P1, 1 SNAC P1 -> Pocket P2, 2 P1->P1 and P2->P2, 3 swapped |
| `[13:10]` | Video: 0 RGBS, 1 RGsB, 2 YPbPr (RGB core); 3 Y/C NTSC, 4 Y/C PAL (YC core). Launch the core that matches the video output; 5-9 (SVGA) are not built. In the YC core, 3/4 picks the chroma standard (PAL60 emerges from PAL chroma on a 60 Hz raster) |
| `[14]`  | Blank the Pocket screen |
| `[15]`  | OSD also on the analog output |

SNAC types (PS/2 ones in bold):

| Type | Meaning |
|------|---------|
| 0x00 | SNAC disabled |
| 0x01 DB15, 0x02 NES, 0x03 SNES, 0x04..0x06 PC Engine, 0x09 DB15 fast, 0x0B SNES swap | game pads only |
| **0x0C** | **PS/2 keyboard + mouse, NES pad (1 player)** |
| **0x0D** | **PS/2 keyboard + mouse, SNES pad (1 player)** |
| **0x0E** | **PS/2 keyboard + mouse, DB15 (2 players)** |
| **0x0F** | **PS/2 keyboard + mouse, no pad** (the Pocket's own controls stay active) |

## PS/2 SNAC adapter

SNAC pin usage for types 0x0C..0x0F:

| Signal | Analogizer SNAC pin |
|--------|---------------------|
| pad CLK | D- |
| pad LAT | D+ |
| pad DAT | RX- |
| keyboard DAT / CLK | RX+ / GND_DRAIN |
| mouse CLK / DAT | TX- / TX+ |

Set the adapter's **TX/RX switch** so the chained pad adapter's data line is read
on RX- (the FPGA always samples the pad data on RX-, so nothing else changes).
Both pads of a DB15 adapter share that single data line, so DB15 works through
the pass-thru.

With the PS/2 mouse in the Amiga's mouse port (port 1) and a pad as joystick
(port 2), use assignment **1** (SNAC P1 -> Pocket P2) so the pad lands in
port 2.

### How the keyboard and mouse reach the Amiga

* **Keyboard**: PS/2 scan code set 2 bytes become Amiga raw keycodes through
  the same HID -> Amiga table the firmware uses for the dock keyboard, so both
  keyboards behave alike. Typematic repeats are filtered (the Amiga does its own
  repeat), Pause/Break and Print Screen are ignored, left/right Ctrl share the
  Amiga Ctrl key, the left/right Windows keys are the left/right Amiga keys.
* **Mouse**: counts are passed 1:1 and rate limited to 12 counts per axis per 2 ms
  (same as the firmware, so a fast flick cannot alias in the Amiga's
  once-per-frame counter). While a PS/2 mouse is present the dock mouse movement is
  ignored (its buttons still work) and the pointer continues from where the dock
  mouse left it. The wheel is delivered to the scroll register.
* The Pocket menu (OSD) is still driven by the Pocket buttons / dock keyboard;
  the SNAC keyboard only types into the Amiga.

## Build

CI (`.github/workflows/build.yml`) first runs the testbench of the PS/2 bridge
(`sim/snac_ps2/run.sh`, Icarus Verilog), then compiles BOTH video bitstreams
with Quartus (matrix `full`/`yc`) and packs `Analogizer-Amiga.zip` — the two
cores (`Amiga_Analogizer`, `Amiga_Analogizer_YC`) generated from `dist/core_src/` — for
the SD card with `pack.sh`. SignalTap is disabled in `ap_core.qsf`.

## Status / not verified

* The PS/2 bridge is simulated (keyboard decoding, typematic filter, prefix
  handling, mouse scaling/limits/wheel, merging with the dock stream, event
  spacing). The whole design passes a Verilator lint, but it has **not been
  compiled with Quartus or tried on hardware** yet.
* Mouse speed is fixed 1:1 (`snac_ps2_minimig.v`, parameters `MAXSTEP`, `TICK`);
  adjust after trying a real mouse.
* Wheel direction and a PS/2 keyboard with Spanish layout keys (`<>`, `ñ`, `ç`)
  follow the firmware's HID table and need a check on real hardware.
