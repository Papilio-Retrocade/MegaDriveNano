# Mega Drive on module DDR3: fit results (Dec 25 2026, Gowin 1.9.11.03 Education, GW2A-LV18PG256C8/I7)

Not a working core: `sdram16_ddr3.v` presents the sdram16 interface on nand2mario's ddr3_controller.v
(Apache-2.0, unchanged, LICENSE-ddr3-tang-primer-20k) with the controller's own rPLL, a toggle crossing between mclk and the
DDR3 clock, no byte mask (DM tied low) and a syn_keep placeholder of N stages (one register + one LUT4 each).
Build: `DDR3_FIT=1 powershell -File tools/build.ps1 -Name <label>` (SDRAM build: unchanged, add `SDRAM_PHASE=225`).

| Build | Logic | Registers | BSRAM | PLLs | Result |
|---|---|---|---|---|---|
| SDRAM, 225 deg (feature/fit-check f608abc) | 18050 (88%) | 9937 | 46/46 | 2/4 | placed; mclk 58.3 MHz (53.74 needed); timing met |
| DDR3, placeholder 750 | 19113 (93%) | 10950 | 46/46 | 3/4 | placed; timing met: mclk 54.8, ddr_pclk 118.8, z80 34.4, pixel 62.9 |
| DDR3, placeholder 1125 | 19523 (94%, synthesis) | - | 46/46 | 3/4 | place failed, 148 registers unplaced |
| DDR3, placeholder 1500 (the plan) | 19871 (96%, synthesis) | 11700 | 46/46 | 3/4 | place failed, 417 registers unplaced |

Fallbacks, in the order asked:
1. SNES shell scan doubler instead of megadrive_video.sv: megadrive_video alone is 251 logic, 141 registers, 1 BSRAM
   (synthesised on its own), so replacing it saves at most 251 logic (1.2%). The SNES doubler (snes2hdmi) needs a
   32-line x 256 x 15 bit buffer, 4 BSRAM, and all 46 are in use. Not built: it cannot close a gap of 1,100 or more.
2. FM lookup tables back to logic: moves 7 BSRAM (4 pROM, 3 pROMX9) into logic, which is the resource that ran out. Not built.
3. Smaller Companion OSD: the whole Companion path (menu, SD, HID, OSD) is 1245 logic and 3 BSRAM on its own
   (synthesised on its own); the OSD buffer is 1 BSRAM, and the 128x64 size is fixed by the Companion protocol. Not changed.

The largest placeholder that places is between 750 and 1125 stages. mclk has under 2% margin at 750 (54.8 against 53.74).
