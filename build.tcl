# Papilio Retrocade Mega Drive fit check build. Run from the repo root:
#   powershell -File tools/build.ps1 -Name <label>      (keeps the reports of each try under logs/)
# Variants, as environment variables: SDRAM_PHASE=225 (PCEGT's 225 degree SDRAM clock), PLACE_OPTION=2
set_device GW2A-LV18PG256C8/I7 -device_version C

set vdir "rtl/mdtang/src"
foreach dir {common fx68k jt12 jt12/adpcm jt12/mixer jt89 peripherals t80 vdp} {
    foreach f [lsort [glob -nocomplain $vdir/$dir/*.v $vdir/$dir/*.sv]] {
        add_file -type verilog $f
    }
}
add_file -type verilog "$vdir/system.sv"

foreach f {megadrive_video.sv dvi_tx.v tmds_encoder.v hdmi_audio_packetizer.sv audio_tone.v audio_sampler_48k.sv} {
    add_file -type verilog rtl/pcegt/$f
}
set ddr3fit [expr {[info exists ::env(DDR3_FIT)] && $::env(DDR3_FIT) == 1}]
if {$ddr3fit} {
    # Fit test: module DDR3 in place of the carrier SDRAM (rtl/ddr3fit/, not a working core)
    add_file -type verilog rtl/retrocade/md_loader.sv
    foreach f {megadrive_sdram16.sv megadrive_console.sv sdram16_ddr3.v ddr3_controller.v ddr3_rpll.v ddr3_fit_placeholder.v} {
        add_file -type verilog rtl/ddr3fit/$f
    }
} else {
foreach f {sdram16.v megadrive_sdram16.sv md_loader.sv megadrive_console.sv} {
    add_file -type verilog rtl/retrocade/$f
}
}
foreach f {companion_md.v mcu_spi.v sysctrl.v hid.v osd_u8g2.v sd_card.v sd_rw.v sdcmd_ctrl.v} {
    add_file -type verilog src/mistle/$f
}
add_file -type verilog src/retrocade/sector_dpram.v
add_file src/mistle/md_xml.hex
if {$ddr3fit} {
    if {[info exists ::env(DDR3_TOP)]} { add_file -type verilog $::env(DDR3_TOP) } else { add_file -type verilog rtl/ddr3fit/megadrive_top.sv }
    add_file -type cst rtl/ddr3fit/megadrive.cst
} else {
add_file -type verilog src/megadrive_top.sv
add_file -type cst src/retrocade/megadrive.cst
}
set phase225 [expr {[info exists ::env(SDRAM_PHASE)] && $::env(SDRAM_PHASE) == 225}]
if {!$phase225} { add_file -type verilog rtl/pcegt/megadrive_pll.v }
if {$phase225} {
    # PCEGT's 225 degree SDRAM pin clock: PLL phase PSDA 1010 and a 11.630 ns edge shift in the SDC
    set fh [open rtl/pcegt/megadrive_pll.v r]; set pll [read $fh]; close $fh
    file mkdir impl
    set fh [open impl/megadrive_pll_225.v w]; puts $fh [string map {{.PSDA_SEL("1000")} {.PSDA_SEL("1010")}} $pll]; close $fh
    add_file -type verilog impl/megadrive_pll_225.v
    set fh [open src/retrocade/megadrive.sdc r]; set sdc [read $fh]; close $fh
    file mkdir impl
    set fh [open impl/megadrive_225.sdc w]; puts $fh [string map {9.304 11.630} $sdc]; close $fh
    add_file -type sdc impl/megadrive_225.sdc
} else {
    if {$ddr3fit} { add_file -type sdc rtl/ddr3fit/megadrive.sdc } else { add_file -type sdc src/retrocade/megadrive.sdc }
}

set_option -output_base_name megadrive_retrocade
set_option -synthesis_tool gowinsynthesis
set_option -top_module megadrive_top
set_option -verilog_std sysv2017
set_option -rw_check_on_ram 1
# Variants for the fit check, from the environment (default = the brief: 180 degree SDRAM clock, place option 1)
set place 1
if {[info exists ::env(PLACE_OPTION)]} { set place $::env(PLACE_OPTION) }
set_option -place_option $place
set_option -use_mspi_as_gpio 1
set_option -use_sspi_as_gpio 1
set_option -use_ready_as_gpio 0
set_option -use_done_as_gpio 0
set_option -use_i2c_as_gpio 1
set_option -use_cpu_as_gpio 1
set_option -multi_boot 1
set_option -gen_text_timing_rpt 1
set_option -gen_io_cst 1

run all

# Fail the build if any port was left without an IO_LOC (tools/check_pins.py, from papilio-works main 60bcb19).
if {[info exists ::env(CHECK_PINS)]} {
    set check_pins $::env(CHECK_PINS)
} else {
    set check_pins "tools/check_pins.py"
}
if {[catch {exec python -I $check_pins [pwd]} pins_out]} {
    puts $pins_out
    puts "ERROR: check_pins.py failed: unplaced pins"
    exit 1
}
puts $pins_out
