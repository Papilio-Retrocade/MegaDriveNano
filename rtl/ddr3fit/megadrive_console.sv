// Mega Drive console (mdtang system.sv) and its Retrocade SDRAM adapter in one block.
// Port wiring of the console follows PCEGT_TangNano rtl/tang/megadrive_probe.sv and megadrive_sdram_probe.sv (a95afb3).
module megadrive_console #(
    parameter FREQ = 53_740_000
) (
    input wire mclk, clk_z80, clk_sdram, reset_n, loading, pause, console_reset, j3but,
    input wire [1:0] console_region,
    input wire [11:0] joy1, joy2,
    input wire [24:1] rom_size,
    input wire [22:2] host_addr,
    input wire [31:0] host_wdata,
    input wire [3:0] host_be,
    input wire host_req,
    output wire host_ack, init_done, address_fault,
    input wire clk27,
    inout  wire [15:0] DDR3_DQ,
    inout  wire [1:0]  DDR3_DQS,
    output wire [13:0] DDR3_A,
    output wire [2:0]  DDR3_BA,
    output wire        DDR3_nWE, DDR3_nRAS, DDR3_nCAS, DDR3_CK, DDR3_nRESET, DDR3_CKE, DDR3_ODT,
    output wire [1:0]  DDR3_DM,
    output wire [3:0] red, green, blue,
    output wire hs, vs, hblank, vblank, ce_pix, interlace, field,
    output wire [1:0] resolution,
    output wire [15:0] audio_left, audio_right
);
    wire [24:1] mem_addr;
    wire [15:0] mem_rdata, mem_wdata;
    wire [1:0] mem_be;
    wire mem_we, mem_req, mem_ack, memory_fault;
    wire rom_too_large = rom_size > 24'h300000;
    reg core_enable = 0;
    // Keep the ROM-size comparator off the console-wide reset fanout.
    always @(posedge mclk)
        core_enable <= reset_n && init_done && !loading && !rom_too_large && !console_reset;
    assign address_fault = memory_fault || rom_too_large;

    system u_console (
        .RESET_N(reset_n && core_enable), .MCLK(mclk), .CLK_Z80(clk_z80),
        .LPF_MODE(2'b11), .ENABLE_FM(1'b1), .ENABLE_PSG(1'b1),
        .DAC_LDATA(audio_left), .DAC_RDATA(audio_right),
        .LOADING(loading), .PAL(console_region[1]), .EXPORT(!console_region[0]),
        .FAST_FIFO(1'b0), .SRAM_QUIRK(1'b0), .SRAM00_QUIRK(1'b0),
        .EEPROM_QUIRK(1'b0), .NORAM_QUIRK(1'b0), .PIER_QUIRK(1'b0),
        .SVP_QUIRK(1'b0), .FMBUSY_QUIRK(1'b0), .SCHAN_QUIRK(1'b0),
        .TURBO(2'b00),
        .GG_RESET(1'b0), .GG_EN(1'b0), .GG_CODE(129'b0), .GG_AVAILABLE(),
        .BRAM_A(15'b0), .BRAM_DI(16'b0), .BRAM_DO(),
        .BRAM_WE(1'b0), .BRAM_CHANGE(),
        .RED(red), .GREEN(green), .BLUE(blue),
        .VS(vs), .HS(hs), .HBL(hblank), .VBL(vblank), .CE_PIX(ce_pix),
        .BORDER(1'b0), .CRAM_DOTS(1'b0), .INTERLACE(interlace),
        .FIELD(field), .RESOLUTION(resolution),
        .J3BUT(j3but), .JOY_1(joy1), .JOY_2(joy2),
        .JOY_3(12'b0), .JOY_4(12'b0), .JOY_5(12'b0), .MULTITAP(3'b0),
        .MOUSE(25'b0), .MOUSE_OPT(3'b0),
        .GUN_OPT(1'b0), .GUN_TYPE(1'b0), .GUN_SENSOR(1'b0),
        .GUN_A(1'b0), .GUN_B(1'b0), .GUN_C(1'b0), .GUN_START(1'b0),
        .SERJOYSTICK_IN(8'b0), .SERJOYSTICK_OUT(), .SER_OPT(2'b0),
        .ROMSZ(rom_size), .MEM_ADDR(mem_addr), .MEM_DATA(mem_rdata),
        .MEM_WDATA(mem_wdata), .MEM_WE(mem_we), .MEM_BE(mem_be),
        .MEM_REQ(mem_req), .MEM_ACK(mem_ack),
        .EN_HIFI_PCM(1'b0), .LADDER(1'b0), .OBJ_LIMIT_HIGH(1'b0),
        .TRANSP_DETECT(), .PAUSE_EN(pause),
        .BGA_EN(1'b1), .BGB_EN(1'b1), .SPR_EN(1'b1),
        .DBG_M68K_A(), .DBG_VBUS_A()
    );
    megadrive_sdram16 #(.FREQ(FREQ)) memory (
        .clk(mclk), .clk_sdram(clk_sdram), .resetn(reset_n), .core_enable(core_enable),
        .mem_addr(mem_addr), .mem_rdata(mem_rdata), .mem_wdata(mem_wdata),
        .mem_we(mem_we), .mem_be(mem_be), .mem_req(mem_req), .mem_ack(mem_ack),
        .host_addr(host_addr), .host_wdata(host_wdata), .host_be(host_be),
        .host_req(host_req), .host_ack(host_ack),
        .init_done(init_done), .address_fault(memory_fault),
        .clk27(clk27),
        .DDR3_DQ(DDR3_DQ), .DDR3_DQS(DDR3_DQS), .DDR3_A(DDR3_A), .DDR3_BA(DDR3_BA),
        .DDR3_nWE(DDR3_nWE), .DDR3_nRAS(DDR3_nRAS), .DDR3_nCAS(DDR3_nCAS), .DDR3_CK(DDR3_CK),
        .DDR3_nRESET(DDR3_nRESET), .DDR3_CKE(DDR3_CKE), .DDR3_ODT(DDR3_ODT), .DDR3_DM(DDR3_DM)
    );
endmodule
