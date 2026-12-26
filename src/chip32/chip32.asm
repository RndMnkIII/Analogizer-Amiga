// Chip32 loader for the Amiga Analogizer core
// -----------------------------------------------------------------------------
// Picks which FPGA bitstream the Pocket boots, from the Analogizer video setting
// stored in analogizer.bin:
//     video_type 3 (Y/C NTSC) or 4 (Y/C PAL) -> core id 1  (bitstream_yc.rbf_r)
//     anything else / no analogizer.bin       -> core id 0  (bitstream.rbf_r, full)
//
// Because declaring chip32_vm in core.json hands ALL load operations to Chip32,
// this program also reproduces what APF did automatically before: it loads the
// host-pushed data slots (MPU BIOS, AmigaVision ROM, analogizer.bin) and hands
// control back with HOST 0x4002. The floppy/HDD slots are streamed by the core
// itself through the target-dataslot interface, so Chip32 must NOT LOADF them
// (their JSON address 0x0 would otherwise clobber the MPU BIOS region).
//
// Style/structure adapted from the SMS core loader (agg23/openfpga-wonderswan).
// -----------------------------------------------------------------------------

architecture chip32.vm
output "chip32.bin", create

// ---- data slot IDs (must match data.json) ----
constant mpu_bios_slot   = 200   // host-push -> 0x00000000, first slot (cold-boot id)
constant bios_rom_slot   = 210   // host-push -> 0x90f00000 (AmigaVision/Kickstart)
constant analogizer_slot = 330   // host-push -> 0xF7000000 (Analogizer config)

// ---- bitstream (core) IDs (must match core.json "cores") ----
constant core_full = 0           // RGBS / RGsB / YPbPr
constant core_yc   = 1           // RGBS / RGsB / Y/C NTSC+PAL

// ---- host commands ----
constant host_init = 0x4002

// scratch RAM: last 1K of the 8K Chip32 memory
constant rambuf = 0x1b00

// ============================================================================
// Error vector (address 0x0)
// ============================================================================
jp error_handler

// ============================================================================
// Init vector (address 0x2)
// R0 = JSON id of the data slot that invoked us. At cold boot it is the id of
// data slot index 0 (the MPU BIOS, 200).
// ============================================================================
cmp r0,#mpu_bios_slot
jp z,cold_boot
cmp r0,#0                      // defensive: treat a bare index-0 as cold boot too
jp z,cold_boot

// ---- runtime (deferred) slot event ----
// Only the host-pushed slots need streaming here; everything else (floppies,
// hard drives) is read by the core on demand, so there is nothing to push.
cmp r0,#bios_rom_slot
jp z,loadf_and_finish
cmp r0,#analogizer_slot
jp z,loadf_and_finish
jp finish

loadf_and_finish:
ld r14,#load_err_msg
loadf r0
jp nz,print_error_and_exit
jp finish

// ============================================================================
// Cold boot: choose the bitstream, load it, then load the boot slots.
// ============================================================================
cold_boot:
ld r10,#core_full              // default: full (RGBS/RGsB/YPbPr)

// Inspect analogizer.bin only if the slot actually has a file, so a missing
// file never pops the Pocket file browser (QUERYSLOT: Z=1 when a file exists).
ld r1,#analogizer_slot
queryslot r1
jp nz,load_core                // no analogizer.bin -> keep full

ld r1,#analogizer_slot
open r1,r2                     // r2 = filesize, Z=1 on success
jp nz,load_core                // could not open -> keep full

ld r0,#rambuf
ld r1,#4
read r0,r1                     // read 4 bytes (little-endian config word 0)
jp nz,close_and_full           // short/failed read -> keep full
close

// video_type = bits [13:10] of the little-endian config word
// (matches AnalogizerConfigurator: data = ... | (video << 10) | ...)
ld.l r4,(rambuf)
lsr r4,#10
and r4,#0xf
cmp r4,#3                      // 3 = Y/C NTSC
jp z,want_yc
cmp r4,#4                      // 4 = Y/C PAL
jp z,want_yc
jp load_core                   // 0,1,2 (and SVGA 5-9, not built) -> full

want_yc:
ld r10,#core_yc
jp load_core

close_and_full:
close
ld r10,#core_full

load_core:
core r10                       // load the selected bitstream

// Boot-time host-pushed slots (APF would have auto-loaded these).
ld r3,#mpu_bios_slot
ld r14,#mpu_err_msg
loadf r3
jp nz,print_error_and_exit

ld r3,#analogizer_slot         // push analogizer.bin to 0xF7000000 for the core
loadf r3                       // optional: a missing file is not fatal here

finish:
ld r0,#host_init
host r0,r0
exit 0

// ============================================================================
// Error handling
// ============================================================================
error_handler:
ld r14,#generic_err_msg
print_error_and_exit:
printf r14
exit 1

mpu_err_msg:
db "Could not load MPU BIOS",0
load_err_msg:
db "Could not load data slot",0
generic_err_msg:
db "Chip32 error",0
