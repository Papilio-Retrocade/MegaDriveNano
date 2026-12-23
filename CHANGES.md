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
