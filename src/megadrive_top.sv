// Papilio Retrocade Mega Drive core, fit-check top (Phase 0).
// Papilio Retrocade shell (Tang Primer 20K module GW2A-LV18PG256C8/I7, ESP32-S3 FPGA-Companion, 16-bit SDRAM, HDMI),
// pin names from snescore origin/retrocade 455bb69 (src/retrocade/snestang.cst) so every port has an IO_LOC.
// Console from nand2mario/mdtang via dsayphen/PCEGT_TangNano a95afb3; board glue derived from PCEGT's
// top_tang_nano20k_megadrive.sv. GPL-3.
module megadrive_top (
    input  wire        sys_clk,
    input  wire        s0_n,                  // Key1, active low

    // HDMI TX
    output wire        tmds_clk_p, tmds_clk_n,
    output wire [2:0]  tmds_d_p, tmds_d_n,

    // microSD
    output wire        sdclk,
    inout  wire        sdcmd,
    inout  wire [3:0]  sddat,

    // ESP32-S3 FPGA-Companion
    input  wire        mcu_din,
    output wire        mcu_dout,
    input  wire        mcu_clk,
    input  wire        mcu_ss,
    output wire        mcu_intn,

    // SDRAM, 16 bit
    output wire        O_sdram_clk, O_sdram_cke, O_sdram_cs_n, O_sdram_cas_n, O_sdram_ras_n, O_sdram_wen_n,
    inout  wire [15:0] IO_sdram_dq,
    output wire [12:0] O_sdram_addr,
    output wire [1:0]  O_sdram_dqm,
    output wire [1:0]  O_sdram_ba
);
    localparam MCLK_HZ = 53_740_385;

    // ---------------------------------------------------------------- clocks and resets
    wire mclk, clk_sdram, clk_z80, clk_pixel, clk_serial, locked, video_locked;
    megadrive_pll clocks (.*, .clkin(sys_clk));

    wire osd_reset;                       // Companion "reset", also high until the Companion releases it
    reg [15:0] reset_count = 16'hffff;
    reg resetn = 0;
    reg [2:0] button_sync = 0;
    always @(posedge mclk) button_sync <= {button_sync[1:0], ~s0_n};
    wire button_reset = button_sync[2];
    always @(posedge mclk) begin
        if (!locked || button_reset) begin
            reset_count <= 16'hffff;
            resetn <= 0;
        end else if (reset_count != 0) reset_count <= reset_count - 1'b1;
        else resetn <= 1;
    end
    reg [2:0] pix_reset = 0, hdmi_reset = 0;
    always @(posedge clk_pixel) pix_reset <= {pix_reset[1:0], resetn && locked};
    // HDMI raster depends only on the video PLL, so it keeps a signal through console resets.
    always @(posedge clk_pixel) hdmi_reset <= {hdmi_reset[1:0], video_locked};

    // ---------------------------------------------------------------- Companion (menu, SD card, pads)
    wire [11:0] joy1_btns, joy2_btns;
    wire [7:0] ld_data;
    wire ld_valid, loading;
    wire osd_enable;
    wire [14:0] osd_color;
    wire [10:0] vid_x;
    wire [9:0] vid_y;
    // The Companion's 128x64 OSD sits at 64..191 x 64..127 in a 256-wide space; draw it doubled in the middle of 640x480.
    wire [10:0] ox = vid_x - 11'd256;
    wire [10:0] oy = vid_y - 11'd176;
    wire [7:0] osd_px = 8'd64 + {1'b0, ox[7:1]};
    wire [7:0] osd_py = 8'd64 + {2'b0, oy[6:1]};
    // osd_px/osd_py wrap, so the Companion's window test is true everywhere: only show the OSD inside its real 256x128 box
    // (without this the menu repeats 3 across and 4 down).
    wire osd_in_box = vid_x >= 11'd256 && vid_x < 11'd512 && vid_y >= 10'd176 && vid_y < 10'd304;

    companion_md companion (
        .clk(mclk), .resetn(locked),
        .sd_clk(sdclk), .sd_cmd(sdcmd), .sd_dat(sddat),
        .mcu_din(mcu_din), .mcu_dout(mcu_dout), .mcu_clk(mcu_clk), .mcu_ss(mcu_ss),
        .mcu_intn(mcu_intn), .mcu_spare(1'b0),
        .osd_clk(clk_pixel), .osd_enable(osd_enable), .osd_color(osd_color),
        .osd_x(osd_px), .osd_y(osd_py),
        .buttons({1'b0, ~s0_n}),
        .system_reset(osd_reset),
        .joy1_btns(joy1_btns), .joy2_btns(joy2_btns),
        .dout(ld_data), .dout_valid(ld_valid), .dout_ready(1'b1), .loading(loading)
    );

    // SNES {R,L,X,A,Right,Left,Down,Up,Start,Select,Y,B} to MD {Z,Y,X,Mode,Start,C,B,A,U,D,L,R}
    // (PCEGT megadrive_menu_probe.sv md_map, non-SF2 layout).
    function automatic [11:0] md_map(input [11:0] j);
        // Start is also Select: the Companion keeps the Xbox Menu button for the OSD and never sends Start for Xbox BLE pads,
        // so View (Select) is the only way to start a game from one.
        md_map = {j[11:9], j[2], j[3] | j[2], j[8], j[0], j[1], j[4], j[5], j[6], j[7]};
    endfunction

    // ---------------------------------------------------------------- loader and console
    wire [22:2] host_addr;
    wire [31:0] host_wdata;
    wire [3:0] host_be;
    wire host_req, host_ack, loaded, loader_fault, console_fault, init_done;
    wire [24:1] rom_words;
    md_loader loader (
        .clk(mclk), .resetn(resetn), .loading(loading), .ld_data(ld_data), .ld_valid(ld_valid),
        .host_addr(host_addr), .host_wdata(host_wdata), .host_be(host_be),
        .host_req(host_req), .host_ack(host_ack),
        .rom_words(rom_words), .loaded(loaded), .protocol_fault(loader_fault)
    );

    wire [3:0] red, green, blue;
    wire hs, vs, hblank, vblank, ce_pix, interlace, field;
    wire [1:0] resolution;
    wire [15:0] audio_left, audio_right;
    megadrive_console #(.FREQ(MCLK_HZ)) console (
        .mclk(mclk), .clk_z80(clk_z80), .clk_sdram(clk_sdram), .reset_n(resetn),
        .loading(loading || !loaded || loader_fault),
        .pause(1'b0), .console_reset(osd_reset), .j3but(1'b0), .console_region(2'b00),
        .joy1(md_map(joy1_btns)), .joy2(md_map(joy2_btns)), .rom_size(rom_words),
        .host_addr(host_addr), .host_wdata(host_wdata), .host_be(host_be),
        .host_req(host_req), .host_ack(host_ack),
        .init_done(init_done), .address_fault(console_fault),
        .SDRAM_DQ(IO_sdram_dq), .SDRAM_A(O_sdram_addr), .SDRAM_BA(O_sdram_ba), .SDRAM_DQM(O_sdram_dqm),
        .SDRAM_nCS(O_sdram_cs_n), .SDRAM_nRAS(O_sdram_ras_n), .SDRAM_nCAS(O_sdram_cas_n),
        .SDRAM_nWE(O_sdram_wen_n), .SDRAM_CLK(O_sdram_clk), .SDRAM_CKE(O_sdram_cke),
        .red(red), .green(green), .blue(blue), .hs(hs), .vs(vs), .hblank(hblank), .vblank(vblank),
        .ce_pix(ce_pix), .interlace(interlace), .field(field), .resolution(resolution),
        .audio_left(audio_left), .audio_right(audio_right)
    );
    wire fault = loader_fault || console_fault;

    // ---------------------------------------------------------------- video: PCEGT line doubler
    wire [23:0] rgb;
    wire out_hs, out_vs, out_de;
    wire [10:0] pixel_x;
    wire [9:0] pixel_y, frame_height;
    wire [23:0] osd_rgb = {osd_color[4:0], 3'b0, osd_color[9:5], 3'b0, osd_color[14:10], 3'b0};   // BGR5 to RGB8
    // Phase 1 debug indicators (remove when the audio question is closed): four 16x16 boxes at the top left, left to right
    // init_done, loaded, loader_fault, console_fault. Yellow = 1, dark grey = 0. Rows 2 and 3 show the pad bits (see below).
    reg [3:0] dbg_a = 0, dbg_b = 0;
    always @(posedge clk_pixel) begin
        dbg_a <= {console_fault, loader_fault, loaded, init_done};
        dbg_b <= dbg_a;
    end
    wire [10:0] dbg_xo = vid_x - 11'd8;
    wire [1:0] dbg_idx = dbg_xo[5:4];
    wire dbg_row1 = vid_x >= 11'd8 && vid_x < 11'd72 && vid_y >= 10'd8 && vid_y < 10'd24;
    // Rows 2 and 3 (12 boxes each, bit 0 at the left): the Companion's joy1_btns, and the Mega Drive bits after md_map.
    reg [11:0] dj_a = 0, dj_b = 0, dm_a = 0, dm_b = 0;
    always @(posedge clk_pixel) begin
        dj_a <= joy1_btns;           dj_b <= dj_a;
        dm_a <= md_map(joy1_btns);   dm_b <= dm_a;
    end
    wire [3:0] dbg_jidx = dbg_xo[7:4];
    wire dbg_cols = vid_x >= 11'd8 && vid_x < 11'd200 && dbg_xo[3:0] < 4'd14 && dbg_jidx < 4'd12;
    wire dbg_row2 = dbg_cols && vid_y >= 10'd28 && vid_y < 10'd44;
    wire dbg_row3 = dbg_cols && vid_y >= 10'd48 && vid_y < 10'd64;
    wire dbg_on = dbg_row1 || dbg_row2 || dbg_row3;
    wire dbg_bit = dbg_row1 ? dbg_b[dbg_idx] : dbg_row2 ? dj_b[dbg_jidx] : dm_b[dbg_jidx];
    wire [23:0] dbg_rgb = dbg_bit ? 24'hFFD000 : 24'h303030;
    megadrive_video scaler (
        .clk(mclk), .resetn(resetn), .ce(ce_pix), .hblank(hblank), .vblank(vblank),
        .rgb({red, green, blue}), .clk_pixel(clk_pixel), .pixel_resetn(hdmi_reset[2]),
        .active_top(resolution[1] ? 6'd0 : 6'd16), .pal(1'b0),
        .zoom(2'b00), .scanline(2'b00), .overlay((osd_enable && osd_in_box) || dbg_on), .overlay_rgb(dbg_on ? dbg_rgb : osd_rgb),
        .osd_x(vid_x), .osd_y(vid_y), .osd_de(),
        .out_rgb(rgb), .hs(out_hs), .vs(out_vs), .de(out_de), .pixel_x(pixel_x), .pixel_y(pixel_y),
        .frame_height(frame_height)
    );

    // ---------------------------------------------------------------- audio and HDMI
    wire clk_audio;
    wire [15:0] hdmi_left, hdmi_right;
    wire [19:0] gained_left, gained_right;
    audio_tone #(.TONE_ENABLE(0)) volume (
        .clk(mclk), .resetn(resetn), .volume(4'd10), .bass(4'd5), .treble(4'd5),
        .in_l({audio_left, 4'b0}), .in_r({audio_right, 4'b0}),
        .out_l(gained_left), .out_r(gained_right)
    );
    wire [15:0] sample_left = fault ? 16'b0 : gained_left[19:4];
    wire [15:0] sample_right = fault ? 16'b0 : gained_right[19:4];
    audio_sampler_48k #(.CLOCK_HZ(MCLK_HZ)) hdmi_sampler (
        .clk_sys(mclk), .resetn(resetn && init_done),
        .audio_left({sample_left, 4'b0}), .audio_right({sample_right, 4'b0}),
        .clk_audio(clk_audio), .sample_left(hdmi_left), .sample_right(hdmi_right)
    );
    dvi_tx #(.HDMI_AUDIO(1), .SERIAL_RESET_SYNC(1), .H_TOTAL(988),
             .ACTIVE_X(0), .ACTIVE_Y(0), .AUDIO_SAMPLES_PER_PACKET(1),
             .PREAMBLE_NEXT_LINE(1), .AUDIO_ACR_COUNTER_BITS(15)) video (
        .clk_pix(clk_pixel), .clk_pix5(clk_serial), .resetn(hdmi_reset[2]),
        .r(rgb[23:16]), .g(rgb[15:8]), .b(rgb[7:0]), .de(out_de),
        .hsync(out_hs), .vsync(out_vs), .pix_x(pixel_x), .pix_y(pixel_y),
        .frame_height(frame_height),
        .audio_enable(1'b1), .clk_audio(clk_audio), .audio_left(hdmi_left), .audio_right(hdmi_right),
        .tmds_clk_p(tmds_clk_p), .tmds_clk_n(tmds_clk_n), .tmds_d_p(tmds_d_p), .tmds_d_n(tmds_d_n)
    );
endmodule
