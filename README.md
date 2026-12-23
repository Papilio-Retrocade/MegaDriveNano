# MegaDriveNano (Papilio Retrocade)

Mega Drive / Genesis core for the Papilio Retrocade (Tang Primer 20K module, GW2A-LV18PG256C8/I7, ESP32-S3 FPGA-Companion,
16-bit SDRAM, HDMI). **Status: Phase 0, a fit / timing check only** (branch `feature/fit-check`). Nothing here has been
loaded onto a board.

* Console: `rtl/mdtang/` from dsayphen/PCEGT_TangNano `a95afb3` (nand2mario's mdtang, Genesis-MiSTer core, with PCEGT's Gowin
  memory-mapping fixes).
* Board glue: `rtl/pcegt/` (PCEGT's PLL scheme, line doubler, HDMI, audio) and `rtl/retrocade/` (16-bit SDRAM engine and
  adapter, loader, console wrapper). `rtl/pcegt/ref/` holds PCEGT's x32 SDRAM files, for reference only, not built.
* Shell: `src/mistle/` (Companion, SD card, OSD) and `src/retrocade/` (pins, constraints) from snescore `origin/retrocade`
  `455bb69`; `tools/check_pins.py` from papilio-works `60bcb19`.
* Build: `powershell -File tools/build.ps1 -Name <label>` (Gowin 1.9.11.03 at `C:\Gowin`), then `python tools/summarize.py`.

See `CHANGES.md` for the fit-check results and `CREDITS.md` for the sources and licences. GPL-3.
