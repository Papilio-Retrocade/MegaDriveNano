// Papilio Retrocade Mega Drive fit check. Based on PCEGT_TangNano constraints/megadrive_nano20k.sdc (a95afb3, GPL-3):
// instance paths changed from core/console/console_0/ to console/ (megadrive_top.sv), SDRAM pin clock shift 9.304 ns
// (180 degrees of the 18.61 ns mclk), Companion/SD pins constrained as false paths, Nano flash/UART inputs removed.
create_clock -name sys_clk -period 37.037 [get_ports {sys_clk}]
// mclk = 27 MHz * 23/4 (video PLL) * 9/26 (main PLL fed by clk_serial).
create_generated_clock -name mclk -source [get_ports {sys_clk}] -multiply_by 207 -divide_by 104 [get_pins {clocks/main/CLKOUT}]
create_generated_clock -name clk_z80 -source [get_ports {sys_clk}] -multiply_by 207 -divide_by 208 [get_pins {clocks/main/CLKOUTD}]
create_generated_clock -name clk_sdram -source [get_pins {clocks/main/CLKOUT}] -edges {1 2 3} -edge_shift {9.304 9.304 9.304} [get_pins {clocks/main/CLKOUTP}]
create_generated_clock -name clk_serial -source [get_ports {sys_clk}] -multiply_by 23 -divide_by 4 [get_pins {clocks/video/CLKOUT}]
create_generated_clock -name clk_pixel -source [get_pins {clocks/video/CLKOUT}] -divide_by 5 [get_pins {clocks/pixels/CLKOUT}]
set_clock_groups -asynchronous -group [get_clocks {sys_clk}] -group [get_clocks {mclk clk_z80 clk_sdram}] -group [get_clocks {clk_serial clk_pixel}]
create_clock -name mcu_clk -period 50 -waveform {0 25} [get_ports {mcu_clk}]
set_clock_groups -asynchronous -group [get_clocks {mcu_clk}]
set_false_path -from [get_ports {s0_n mcu_din mcu_ss sdcmd sddat[*]}]
set_false_path -to [get_ports {mcu_dout mcu_intn sdcmd sddat[*] sdclk}]
// Conservative external budgets; verify against the fitted SDRAM's AC table.
set_input_delay -clock clk_sdram -max 5.5 [get_ports {IO_sdram_dq[*]}]
set_input_delay -clock clk_sdram -min 1.5 [get_ports {IO_sdram_dq[*]}]
set_output_delay -clock clk_sdram -max 2.0 [get_ports {IO_sdram_dq[*] O_sdram_addr[*] O_sdram_ba[*] O_sdram_dqm[*] O_sdram_cs_n O_sdram_cas_n O_sdram_ras_n O_sdram_wen_n}]
set_output_delay -clock clk_sdram -min -1.0 [get_ports {IO_sdram_dq[*] O_sdram_addr[*] O_sdram_ba[*] O_sdram_dqm[*] O_sdram_cs_n O_sdram_cas_n O_sdram_ras_n O_sdram_wen_n}]
// These endpoint pairs share the same sparse clock enable, not arbitrary logic.
// JT12 cur_ch/cur_op and phinc_II all advance on clk_en (>=14 MCLKs here).
set_multicycle_path 2 -setup -from [get_pins {console/u_console/fm/u_jt12/u_mmr/u_reg/cur_ch*/Q console/u_console/fm/u_jt12/u_mmr/u_reg/cur_op*/Q}] -to [get_pins {console/u_console/fm/u_jt12/u_pg/phinc_II*/D}]
set_multicycle_path 1 -hold -from [get_pins {console/u_console/fm/u_jt12/u_mmr/u_reg/cur_ch*/Q console/u_console/fm/u_jt12/u_mmr/u_reg/cur_op*/Q}] -to [get_pins {console/u_console/fm/u_jt12/u_pg/phinc_II*/D}]
// LFO output and phase-increment registers share clk_en. LFO advances only
// on clk_en; the phase increment consumes the previous value at the next
// clk_en (at least two MCLKs later, normally fourteen or more).
set_multicycle_path 2 -setup -from [get_pins {console/u_console/fm/u_jt12/gen_lfo.u_lfo/lfo_mod*/Q}] -to [get_pins {console/u_console/fm/u_jt12/u_pg/phinc_II*/D}]
set_multicycle_path 1 -hold -from [get_pins {console/u_console/fm/u_jt12/gen_lfo.u_lfo/lfo_mod*/Q}] -to [get_pins {console/u_console/fm/u_jt12/u_pg/phinc_II*/D}]
// CCR feedback registers capture on enT3, a subset of enPhi1 (every 7 MCLKs,
// TURBO=0). pwrUp overrides the feedback with zero, so it cannot launch it.
set_multicycle_path 2 -setup -from [get_pins {console/u_console/M68K/excUnit/alu/pswCcr*/Q}] -to [get_pins {console/u_console/M68K/excUnit/alu/pswCcr*/D console/u_console/M68K/excUnit/alu/ccrCore*/D}]
set_multicycle_path 1 -hold -from [get_pins {console/u_console/M68K/excUnit/alu/pswCcr*/Q}] -to [get_pins {console/u_console/M68K/excUnit/alu/pswCcr*/D console/u_console/M68K/excUnit/alu/ccrCore*/D}]
// IR and both ROM address registers capture only on enT1 (fx68k.sv: nanoAddr <= orgAddr under enT1). PCEGT's synthesis
// absorbed the nano address register into the BSRAM address port (nanoAddr*/AD*); here it stays a flop, so /D is added.
set_multicycle_path 2 -setup -from [get_pins {console/u_console/M68K/Ir_*/Q}] -to [get_pins {console/u_console/M68K/microAddr*/D console/u_console/M68K/nanoAddr*/D console/u_console/M68K/nanoAddr*/AD*}]
set_multicycle_path 1 -hold -from [get_pins {console/u_console/M68K/Ir_*/Q}] -to [get_pins {console/u_console/M68K/microAddr*/D console/u_console/M68K/nanoAddr*/D console/u_console/M68K/nanoAddr*/AD*}]
// ALU operation is latched on enT4; CCR captures on the subsequent enT3.
// With TURBO=0, even adjacent phi2/phi1 enables are at least 3 MCLKs apart.
set_multicycle_path 2 -setup -from [get_pins {console/u_console/M68K/excUnit/alu/oper_*/Q}] -to [get_pins {console/u_console/M68K/excUnit/alu/pswCcr*/D console/u_console/M68K/excUnit/alu/ccrCore*/D}]
set_multicycle_path 1 -hold -from [get_pins {console/u_console/M68K/excUnit/alu/oper_*/Q}] -to [get_pins {console/u_console/M68K/excUnit/alu/pswCcr*/D console/u_console/M68K/excUnit/alu/ccrCore*/D}]
// Z80 output shadows load only after the T80 outputs have been stable for
// at least two MCLKs (see z80_shadow_hold in system.sv).
set_multicycle_path 2 -setup -from [get_clocks {clk_z80}] -to [get_pins {console/u_console/Z80_BUSAK_N*/D console/u_console/Z80_MREQ_N*/D console/u_console/Z80_RD_N*/D console/u_console/Z80_WR_N*/D console/u_console/Z80_A_*/D console/u_console/MBUS_DO_*/D console/u_console/ZBUS_DO_*/D}]
set_multicycle_path 1 -hold -from [get_clocks {clk_z80}] -to [get_pins {console/u_console/Z80_BUSAK_N*/D console/u_console/Z80_MREQ_N*/D console/u_console/Z80_RD_N*/D console/u_console/Z80_WR_N*/D console/u_console/Z80_A_*/D console/u_console/MBUS_DO_*/D console/u_console/ZBUS_DO_*/D}]
// Asynchronous assertion; release propagates through both serial-clock stages.
set_false_path -from [get_pins {hdmi_reset_2_s0/Q}] -to [get_clocks {clk_serial}]
report_timing -setup -max_paths 50 -max_common_paths 1
report_timing -hold -max_paths 25 -max_common_paths 1
// Retrocade: the OSER10 reset comes from a flop in the same clock, changes only at PLL lock and is released synchronously;
// the half-cycle (R to F) check to the OSER10 RESET pins is not a data path. Added after build 01 (see CHANGES.md).
set_false_path -from [get_pins {video/g_serial_reset.reset_sync_s1/Q}] -to [get_pins {video/ser0/RESET video/ser1/RESET video/ser2/RESET}]
