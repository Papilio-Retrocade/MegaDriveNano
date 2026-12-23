# Credits and licences

All code here is GPL-3 (see `LICENSE`); original headers are kept in every file.

| Part | Author | Source |
|---|---|---|
| Genesis core (system.sv, VDP, I/O) | Sorgelig, Gregory Estrade (Genesis-MiSTer) | MiSTer-devel/Genesis_MiSTer |
| mdtang Tang port, Z80 clock split, T80 in Verilog | nand2mario | nand2mario/mdtang (vendored via PCEGT, upstream `903d30c`) |
| fx68k (68000) | Jorge Cwik | ijor/fx68k |
| JT12 (YM2612), JT89 (SN76489) | Jose Tejada (jotego) | jotego/jt12, jt89 |
| T80 (Z80) | Daniel Wallner, MikeJ, others | |
| PCEGT_TangNano megadrive profile: Gowin fixes, PLL, line doubler, HDMI + audio, x32 SDRAM adapter | dsayphen | dsayphen/PCEGT_TangNano `a95afb3` |
| `sdram.v` engine (basis of `sdram16.v`) | nand2mario, via sipeed/TangNano-20K-example | |
| MiSTle Companion glue (companion, sysctrl, hid, osd_u8g2, sd_card) | nand2mario, m1nl, Till Harbaum and the MiSTle authors | MiSTle-Dev/snescore via Papilio-Retrocade/snescore `455bb69` |
| `sdram16.v`, `megadrive_sdram16.sv`, `md_loader.sv`, `megadrive_console.sv`, `megadrive_top.sv`, build scripts | Papilio Works (with Claude) | this repo |
