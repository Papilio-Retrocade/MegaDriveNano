# Phase 0 fit check: results

Target: Papilio Retrocade, GW2A-LV18PG256C8/I7 (20,736 logic, 16,173 registers, 46 BSRAM), Gowin 1.9.11.03 Education.
mclk = 53.740 MHz (27 MHz x 23/4 x 9/26, PCEGT's two-PLL scheme), SDRAM pin clock the same rate, Z80 at half.
Reference (PCEGT on the Tang Nano 20K, with its RISC-V menu): 19,593 / 20,736 logic (95%), 46 / 46 BSRAM.
Builds are done with `tools/build.ps1`; the reports behind every number below are kept in `logs/build-NN-*/` in the working
copy (git-ignored; copied to the journey evidence folder in papilio-works).

| Build | What | Logic | Registers | BSRAM | mclk Fmax | Setup / hold violations | check_pins |
|---|---|---|---|---|---|---|---|
| 01 `c9cd562` | baseline: PCEGT line doubler, 180 deg SDRAM clock, PCEGT's SDC exceptions as they were | 18,050 / 20,736 (88%) | 9,937 / 16,173 (62%) | 46 / 46 (100%) | **52.069 MHz** | 4 / 0 | OK, 56 ports |
| 02 SDC edits of `7b19fac` (run just before that commit added the variant switches) | + SDC: `nanoAddr*/D` multicycle, OSER10 reset false path | 18,050 (88%) | 9,937 | 46 / 46 | **58.282 MHz** | 1 / 0 | OK |
| 03 `12188f7`, `SDRAM_PHASE=225` | 02 with PCEGT's own 225 deg SDRAM pin clock (PSDA 1010, 11.630 ns shift) | 18,050 (88%) | 9,937 | 46 / 46 | **58.282 MHz** | **0 / 0** | OK |
| 04 `12188f7`, `PLACE_OPTION=2` | 02 with place option 2 (180 deg) | 18,050 (88%) | 9,937 | 46 / 46 | 58.282 MHz | 1 / 0 | OK |

Other numbers (build 03): DSP 0.5 / 24 (one MULT18X18), 60 / 207 I/O. clk_z80 Fmax 40.2 MHz (26.87 needed), clk_pixel 60.2 MHz
(31.05 needed), mcu_clk 132 MHz. Worst setup slack +1.365 ns (SDRAM read data into mclk). Gowin reports no Fmax for the
SDRAM pin clock: it only drives an output pin, so it is checked as mclk-to-clk_sdram output timing instead.

## What each step was

* **01 to 02, the constraints.** Three of the four violations were not logic. (a) PCEGT's multicycle exception for the
  68000 `Ir` to nano-ROM address path names `nanoAddr*/AD*` (a BSRAM pin, because its synthesis absorbed the register);
  here `nanoAddr` stayed a flop, so the exception never matched and the path (19.17 ns against 18.61) failed. `fx68k.sv:284`
  loads `nanoAddr` only on `enT1`, so the same two-cycle exception holds for the flop's D pin and was added. (b) Two
  half-cycle paths into the HDMI serializers' OSER10 `RESET` pins from the reset synchroniser; the reset only changes at PLL
  lock, so it is a false path. After these two edits mclk Fmax went from 52.07 to 58.28 MHz.
* **02, one violation left, and it is real:** `SDRAM_A_5` to the pin, -0.737 ns at the 180 deg SDRAM clock (budget 2.0 ns
  output delay, 9.304 ns half-cycle, 2.27 ns of clock-insertion difference). The command, DQM and DQ outputs pass with at
  least +0.86 ns; only that address bit (which gets the mode-register constant) is slow at 5.73 ns against 3.92 ns.
* **03:** PCEGT ships a 225 deg pin clock (PSDA 1010). That adds 2.33 ns on the output side and timing closes with
  zero violations; the SDRAM read data path still has +1.365 ns. This is the setting to take to the bench.
* **04:** place option 2 at 180 deg gives exactly the same result as 02, so it is the phase budget and not placement luck.
  An RTL fix for A[5] (a plain output register) could still close 180 deg; not tried.

## Not done, and limits

* Fallbacks 1 to 3 (SNES scan doubler, FM tables back to logic, smaller OSD) were not needed: the design fit and met mclk
  with the first choices, so none was tried.
* **Nothing was simulated or run on a board.** This shows fit and static timing only. The 16-bit engine, the byte-swap and
  split writes, the loader and the HDMI mode (PCEGT's 988-pixel, 31.05 MHz-clock lines) have never run on a Retrocade.
* BSRAM is 46 / 46: the VDP, 68000 microcode ROMs, FM tables, line buffer, SD sector buffer and OSD fill it. Phase 1 has no room
  for another BSRAM user without moving something to logic (the FM tables are the first candidate).
* The SDC edits (b) and the 225 deg choice are judgement calls on constraints, not RTL fixes; both are recorded above.

# Phase 1: bench on the Retrocade (branch `feature/phase1-bench`)

Board: Papilio Retrocade, bitstreams loaded to FPGA SRAM through the Papilio Loader (flash untouched). All builds with the
SDRAM pin clock at 225 deg unless stated. HDMI seen through OBS; sound judged by ear (the OBS meter reads -100 dBFS for this
source and is not usable). Test ROMs are commercial and stay local; nothing on this branch contains a ROM.

| Build | Commit | What | Logic | BSRAM | Setup / hold violations |
|---|---|---|---|---|---|
| 05 | `f608abc` | Phase 0 baseline at 225 deg (rebuilt: `impl/pnr` held a 180 deg bitstream) | 18,050 (88%) | 46 / 46 | 0 / 0 |
| 06 | `9e1b582` | OSD gated to its box, debug boxes, Start also on Select | 18,107 (88%) | 46 / 46 | 0 / 0 |
| 07 | `09227ce`, later reverted | 180 deg, `syn_useioff` on `SDRAM_A` | 18,107 (88%) | 46 / 46 | **1 / 0** (`SDRAM_A_5`, -0.854 ns) |

## Results

* **SDRAM clock phase: 225 deg.** It closes timing with +1.365 ns worst slack and has run on the board all session. At 180 deg
  `SDRAM_A_5` misses (-0.737 ns in build 02, -0.854 ns in build 07). Gowin ignored `syn_useioff` (the flop stayed 5.85 ns from
  its pin), so the attribute was reverted (`d1ddf8d`). A pipelined A[5] would need the commands delayed too; not tried.
* **HDMI mode:** PCEGT's 988-pixel, 31.05 MHz-clock lines are accepted by the capture card; the game picture is full frame.
* **ROM loader and 16-bit SDRAM engine:** Sonic the Hedgehog (512 KB) and Sonic the Hedgehog 2 (1 MB) load from the SD card
  through the Companion Cartridge menu and run (title, attract demos, play). With the debug boxes: `init_done` 1, `loaded` 1,
  `loader_fault` 0, `console_fault` 0.
* **Sound:** works (heard by Jack).
* **Xbox pad (BLE):** directions, A, B, X (with `Buttons: XY/AB`) jump; Start works on View. See the pad notes below.

## Changes in this phase

* `src/megadrive_top.sv`: the OSD overlay is gated to its real 256 x 128 box. Before, `osd_px`/`osd_py` wrapped and the
  Companion's window test was true everywhere, so the menu was drawn 3 across and 4 down.
* `src/megadrive_top.sv`: debug boxes at the top left (flags row: `init_done`, `loaded`, `loader_fault`, `console_fault`;
  rows 2 and 3: `joy1_btns` and the `md_map` output). Yellow = 1. Kept for the bench; remove before a release.
* `src/megadrive_top.sv` `md_map`: Mega Drive Start = Start or Select.

## Pad notes (Xbox Wireless Controller over BLE)

* The Companion uses the Xbox Menu button for the OSD and never forwards it, and the SNES-order Start bit is fed by that
  button, so no Start reaches any core from an Xbox BLE pad. Here View (Select) is also Start.
* The Xbox report has an unused slot at bit 2, so the Companion's "first four buttons" are A, B, (nothing), X. With the
  default `Buttons: YX/BA`: Xbox A = Mega Drive B, B = C, X = X (a 6-button pad button, ignored by Sonic). With
  `XY/AB` (Settings menu): A = C, B = B, X = A. Y is Companion button 4, which it treats as D-pad Up.
* The `Buttons:` default is left at `YX/BA`.

## Not done, and limits

* Pad: no second pad, no 6-button games, no USB (wired) pad tried. Only two simple mappers (plain ROM up to 1 MB) tried; no
  battery RAM, no bank-switched or large games, no Japanese or PAL games.
* The OSD box sits right of centre (cosmetic).
* The debug boxes are still in the bitstream. 46 / 46 BSRAM is unchanged: still no room for another BSRAM user.

# v0.1.0 release

Build 08 is the release: commit `12e8ce4` plus the README rewrite, 225 deg SDRAM clock (now the default; `SDRAM_PHASE=180`
builds the old clock), debug boxes removed.

| Build | Commit | What | Logic | BSRAM | Setup / hold violations |
|---|---|---|---|---|---|
| 08 | `12e8ce4` | release candidate | 18,206 / 20,736 (88%) | 46 / 46 | 0 / 0 |

Bench check of the release bitstream (SRAM load, Sonic the Hedgehog 2 from the SD card): clean menu, ROM boots to the title
screen. A second core on the same board (Game Boy) independently reported wrong SDRAM read data at 180 deg and correct data from
225 to 270 deg, which agrees with using 225 deg. (Reported by that session; not measured here.)

