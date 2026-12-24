# MegaDriveNano (Papilio Retrocade)

Mega Drive / Genesis core for the Papilio Retrocade (Tang Primer 20K module, GW2A-LV18PG256C8/I7, ESP32-S3 FPGA-Companion,
16-bit SDRAM, HDMI). **Status: v0.1.0, first bench-tested release.** Plays Sonic the Hedgehog and Sonic the Hedgehog 2 from the
SD card with HDMI video and audio and an Xbox pad. Early: only simple cartridges (plain ROM up to 1 MB) have been tried.

## Using it

1. Load `megadrive_retrocade.bin` (release asset) to the FPGA with the Papilio Loader (SRAM to try it, flash to keep it).
2. Copy Mega Drive ROMs (`.md`, `.bin`, `.gen`, `.smd`) to the SD card, for example into `/roms`. No ROMs are shipped.
3. Open the Companion menu (Xbox Menu button, F12, or Select + Start), choose **Cartridge** and pick the ROM.
4. Pads: the Companion maps pads to the SNES button order. Mega Drive Start is Start **or Select**; on an Xbox Bluetooth pad
   use **View**, because the Menu button always opens the Companion menu. Settings has `Buttons: YX/BA` (default) or
   `XY/AB`; on an Xbox pad `XY/AB` makes X jump as Mega Drive A (and A = C, B = B).

* Console: `rtl/mdtang/` from dsayphen/PCEGT_TangNano `a95afb3` (nand2mario's mdtang, Genesis-MiSTer core, with PCEGT's Gowin
  memory-mapping fixes).
* Board glue: `rtl/pcegt/` (PCEGT's PLL scheme, line doubler, HDMI, audio) and `rtl/retrocade/` (16-bit SDRAM engine and
  adapter, loader, console wrapper). `rtl/pcegt/ref/` holds PCEGT's x32 SDRAM files, for reference only, not built.
* Shell: `src/mistle/` (Companion, SD card, OSD) and `src/retrocade/` (pins, constraints) from snescore `origin/retrocade`
  `455bb69`; `tools/check_pins.py` from papilio-works `60bcb19`.
* Build: `powershell -File tools/build.ps1 -Name <label>` (Gowin 1.9.11.03 at `C:\Gowin`), then `python tools/summarize.py`.

See `CHANGES.md` for the fit-check results and `CREDITS.md` for the sources and licences. GPL-3.
