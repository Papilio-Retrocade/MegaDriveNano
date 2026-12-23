// Mega Drive byte addresses onto the Retrocade's 32 MiB x16 SDRAM (W9825G6KH).
// Adapted from dsayphen/PCEGT_TangNano rtl/tang/megadrive_sdram.sv (a95afb3, GPL-3), which maps onto the Tang Nano 20K's
// 8 MiB x32 SDRAM. Both toggle-handshake clients and the SDRAM engine run on clk.
//
// Changes for the Retrocade 16-bit engine (sdram16.v):
//   * Console accesses stay 16-bit: one engine access per request, bytes swapped as in PCEGT (the ROM is stored in file
//     order, byte 0 in the low lane; the console wants byte 0 in the high half).
//   * Host (loader) accesses keep PCEGT's 32-bit write port, with little-endian lanes; each is split into two 16-bit
//     engine writes, and a half whose byte enables are all zero is skipped.
//   * The host port is write-only: the loader never reads, and PCEGT's only host reader (the RISC-V menu) is gone.
//   * ROM at SDRAM 0, work RAM and cart RAM in a reserved area above the 6 MiB ROM window, still in bank 0.
module megadrive_sdram16 #(
    parameter FREQ = 53_740_000,
    parameter [22:0] WORK_RAM_BASE = 23'h600000,
    parameter [22:0] CART_RAM_BASE = 23'h620000
) (
    input  wire        clk,
    input  wire        clk_sdram,
    input  wire        resetn,
    input  wire        core_enable,
    input  wire [24:1] mem_addr,
    input  wire [15:0] mem_wdata,
    input  wire [1:0]  mem_be,
    input  wire        mem_we,
    input  wire        mem_req,
    output reg  [15:0] mem_rdata,
    output reg         mem_ack,
    // Host writes are physical, aligned x32 words, with little-endian lanes.
    input  wire [22:2] host_addr,
    input  wire [31:0] host_wdata,
    input  wire [3:0]  host_be,
    input  wire        host_req,
    output reg         host_ack,
    output reg         init_done,
    output reg         address_fault,
    inout  wire [15:0] SDRAM_DQ,
    output wire [12:0] SDRAM_A,
    output wire [1:0]  SDRAM_BA,
    output wire [1:0]  SDRAM_DQM,
    output wire        SDRAM_nCS,
    output wire        SDRAM_nRAS,
    output wire        SDRAM_nCAS,
    output wire        SDRAM_nWE,
    output wire        SDRAM_CLK,
    output wire        SDRAM_CKE
);
    wire [24:0] core_byte_addr = {mem_addr, 1'b0};
    wire is_rom = core_byte_addr < 25'h0600000;
    wire is_wram = core_byte_addr[24:16] == 9'h080;
    wire is_sram = core_byte_addr[24:17] == 8'h41;
    wire valid_addr = is_rom || is_wram || is_sram;
    wire [22:0] physical_addr = is_wram ? WORK_RAM_BASE | {7'b0, core_byte_addr[15:0]} :
                               is_sram ? CART_RAM_BASE | {6'b0, core_byte_addr[16:0]} :
                                         core_byte_addr[22:0];
    wire [15:0] swapped_data = {mem_wdata[7:0], mem_wdata[15:8]};
    wire [1:0] swapped_be = {mem_be[0], mem_be[1]};

    localparam IDLE = 3'd0, START = 3'd1, WAIT_DONE = 3'd2, HOST_HI = 3'd3;
    // 7.14 us nominal leaves room for an in-flight access before the 7.8 us limit.
    localparam REFRESH_CYCLES = FREQ / 140_000;
    localparam REFRESH_BITS = $clog2(REFRESH_CYCLES + 1);
    reg [REFRESH_BITS-1:0] refresh_count;
    reg [2:0] state;
    reg prefer_host, active_host, active_refresh, active_write, active_req;
    reg host_second;               // the high half of a split host write is still to do
    reg rd, wr, refresh;
    reg [23:0] addr;               // engine word address {bank, row, column}; everything used lives in bank 0
    reg [15:0] wdata;
    reg [1:0] wstrb;
    wire [15:0] rdata;
    wire data_ready, busy;
    (* syn_preserve = 1 *) reg [15:0] read_pins;
    reg read_ready;
    always @(posedge clk) begin
        read_pins <= rdata;
        read_ready <= resetn && data_ready;
    end

    // Latched copy of the host request, so the split does not depend on the loader holding its data.
    reg [22:2] h_addr;
    reg [31:0] h_data;
    reg [3:0] h_be;

    sdram16 #(.FREQ(FREQ)) engine (
        .clk(clk), .clk_sdram(clk_sdram), .resetn(resetn),
        .rd(rd), .wr(wr), .refresh(refresh),
        .addr(addr), .din(wdata), .be(wstrb),
        .dout(rdata), .data_ready(data_ready), .busy(busy),
        .SDRAM_DQ(SDRAM_DQ), .SDRAM_A(SDRAM_A), .SDRAM_BA(SDRAM_BA),
        .SDRAM_DQM(SDRAM_DQM), .SDRAM_nCS(SDRAM_nCS),
        .SDRAM_nRAS(SDRAM_nRAS), .SDRAM_nCAS(SDRAM_nCAS), .SDRAM_nWE(SDRAM_nWE),
        .SDRAM_CLK(SDRAM_CLK), .SDRAM_CKE(SDRAM_CKE)
    );

    always @(posedge clk) begin
        rd <= 0;
        wr <= 0;
        refresh <= 0;
        if (!resetn) begin
            state <= IDLE;
            mem_ack <= 0;
            host_ack <= 0;
            mem_rdata <= 0;
            init_done <= 0;
            address_fault <= 0;
            refresh_count <= 0;
            prefer_host <= 0;
            active_host <= 0;
            active_refresh <= 0;
            active_write <= 0;
            active_req <= 0;
            host_second <= 0;
            addr <= 0;
            wdata <= 0;
            wstrb <= 0;
            h_addr <= 0;
            h_data <= 0;
            h_be <= 0;
        end else begin
            if (!busy) init_done <= 1;
            if (init_done && refresh_count < REFRESH_CYCLES)
                refresh_count <= refresh_count + 1'b1;
            case (state)
                IDLE: if (!busy) begin
                    if (refresh_count == REFRESH_CYCLES) begin
                        refresh <= 1;
                        refresh_count <= 0;
                        active_refresh <= 1;
                        state <= START;
                    end else if (host_req != host_ack &&
                                 (prefer_host || !core_enable || mem_req == mem_ack)) begin
                        h_addr <= host_addr;
                        h_data <= host_wdata;
                        h_be <= host_be;
                        active_req <= host_req;
                        active_host <= 1;
                        active_refresh <= 0;
                        active_write <= 1;
                        prefer_host <= 0;
                        if (|host_be[1:0]) begin
                            addr <= {2'b00, host_addr, 1'b0};
                            wdata <= host_wdata[15:0];
                            wstrb <= host_be[1:0];
                            wr <= 1;
                            host_second <= |host_be[3:2];
                            state <= START;
                        end else if (|host_be[3:2]) begin
                            addr <= {2'b00, host_addr, 1'b1};
                            wdata <= host_wdata[31:16];
                            wstrb <= host_be[3:2];
                            wr <= 1;
                            host_second <= 0;
                            state <= START;
                        end else begin
                            host_ack <= host_req;        // nothing enabled
                        end
                    end else if (core_enable && mem_req != mem_ack) begin
                        if (!valid_addr) begin
                            // Never alias an unsupported ROM bank onto console/host RAM.
                            address_fault <= 1;
                            mem_rdata <= 16'hffff;
                            mem_ack <= mem_req;
                        end else begin
                            addr <= {2'b00, physical_addr[22:1]};
                            wdata <= swapped_data;
                            wstrb <= swapped_be;
                            rd <= !mem_we;
                            wr <= mem_we;
                            active_write <= mem_we;
                            active_req <= mem_req;
                            active_host <= 0;
                            active_refresh <= 0;
                            host_second <= 0;
                            state <= START;
                        end
                        prefer_host <= 1;
                    end
                end
                // The registered command is accepted by the engine on this edge.
                START: state <= WAIT_DONE;
                WAIT_DONE: begin
                    if (!active_refresh && !active_write && read_ready)
                        mem_rdata <= {read_pins[7:0], read_pins[15:8]};
                    if (!busy) begin
                        if (active_host && host_second) begin
                            // high half of a split host write
                            addr <= {2'b00, h_addr, 1'b1};
                            wdata <= h_data[31:16];
                            wstrb <= h_be[3:2];
                            wr <= 1;
                            host_second <= 0;
                            state <= START;
                        end else begin
                            if (!active_refresh) begin
                                if (active_host) host_ack <= active_req;
                                else mem_ack <= active_req;
                            end
                            state <= IDLE;
                        end
                    end
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
