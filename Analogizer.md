# Amiga core for Analogue Pocket - Analogizer edition

Analogizer support for the Amiga core, rebuilt from scratch on top of the
latest upstream release (`Mazamars312/Analogue-Amiga` **0.2.4**, 2026-09-29).
It installs next to the original core (`Mazamars312.Amiga_Analogizer`) and does
not replace it.

This edition adds:

* **Analog video** through the Analogizer adapter. Because the Y/C encoder and
  the YPbPr matrix do not fit / meet timing together on the 5CEBA4, the core now
  ships as **two bitstreams** built from the same source tree, and a Chip32
  loader picks which one the Pocket boots from the `analogizer.bin` video setting:
  * `bitstream.rbf_r` (core id 0, **full**): RGBS, RGsB, YPbPr — video 0/1/2
  * `bitstream_yc.rbf_r` (core id 1, **yc**): RGBS, RGsB, Y/C NTSC+PAL — video 0/1/3/4
  No menu step is involved: set the video output with the Analogizer Configurator
  and relaunch the core. (The SVGA scandoubler, video 5-9, is still not built.)

  In the `yc` bitstream the **Y/C colour standard follows the machine**: the core
  encodes PAL or NTSC chroma to match the Amiga's current region (`ntsc_ena`, the
  live `chipset_config` region), so one `yc` bitstream serves both and a game's
  region is always matched. The `analogizer.bin` `video_type` 3 vs 4 therefore only
  selects the `yc` bitstream (both do); it does NOT dictate the colour standard.
  To deliberately emit PAL chroma on a 60 Hz/NTSC raster (**PAL60**), set the
  explicit force-PAL60 flag, `analogizer.bin` bit `[18]`.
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
| `[13:10]` | Video: 0 RGBS, 1 RGsB, 2 YPbPr (full bitstream); 3/4 Y/C (yc bitstream). The Chip32 loader boots the matching bitstream; 5-9 (SVGA) are not built. In `yc`, NTSC vs PAL follows the machine, not this value |
| `[18]` | Force PAL60 (yc bitstream): emit PAL chroma on a 60 Hz/NTSC raster. Default 0 = chroma follows the Amiga's region |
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
(`sim/snac_ps2/run.sh`, Icarus Verilog), then compiles with Quartus and packs
`Mazamars312.Amiga_Analogizer.zip` for the SD card with `pack.sh`. SignalTap is
disabled in `ap_core.qsf`.

## Status / not verified

* The PS/2 bridge is simulated (keyboard decoding, typematic filter, prefix
  handling, mouse scaling/limits/wheel, merging with the dock stream, event
  spacing). The whole design passes a Verilator lint, but it has **not been
  compiled with Quartus or tried on hardware** yet.
* Mouse speed is fixed 1:1 (`snac_ps2_minimig.v`, parameters `MAXSTEP`, `TICK`);
  adjust after trying a real mouse.
* Wheel direction and a PS/2 keyboard with Spanish layout keys (`<>`, `ñ`, `ç`)
  follow the firmware's HID table and need a check on real hardware.
