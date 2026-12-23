// 16-bit single-word SDRAM engine for the Papilio Retrocade (W9825G6KH, 4 banks x 8192 rows x 512 columns x 16 bit).
//
// Derived from nand2mario's sdram.v (Tang Nano 20K, GPL-3, via sipeed/TangNano-20K-example and
// dsayphen/PCEGT_TangNano rtl/tang/sdram.v at a95afb3), which is distributed under the GNU General Public License v3.
//
// Changes for the Retrocade:
//   * 16-bit data bus, 13-bit row, 9-bit column, word addressing; the 32-bit paths (wr32/din32/wstrb/dout32) are gone
//   * timing for 53.7 MHz (18.6 ns): tRCD 2, tRP implicit through auto-precharge, tRC 4 clocks
//   * DQM is the active-low inverse of the byte enables
//
// Same protocol as the original: a command pulse on rd/wr/refresh while busy is low, busy goes high next clock,
// data_ready pulses once when read data is on the DQ pins, and all accesses use auto-precharge. clk_sdram is the
// SDRAM pin clock, the same frequency as clk and shifted by the PLL (180 degrees).

module sdram16
#(
    parameter         FREQ = 53_740_000,
    parameter         ROW_WIDTH = 13,
    parameter         COL_WIDTH = 9,
    parameter         BANK_WIDTH = 2,
    parameter [3:0]   CAS   = 4'd2,
    parameter [3:0]   T_WR  = 4'd2,
    parameter [3:0]   T_MRD = 4'd2,
    parameter [3:0]   T_RP  = 4'd2,
    parameter [3:0]   T_RCD = 4'd2,
    parameter [3:0]   T_RC  = 4'd4
)
(
    // SDRAM side
    inout  [15:0]               SDRAM_DQ,
    // Phase 1: ask for the pin's IO flip-flop, so the register sits at the pin (SDRAM_A_5 missed by 0.74 ns at 180 deg).
    (* syn_useioff = 1 *) output reg [ROW_WIDTH-1:0]  SDRAM_A,
    output reg [BANK_WIDTH-1:0] SDRAM_BA,
    output                      SDRAM_nCS,
    output reg                  SDRAM_nWE,
    output reg                  SDRAM_nRAS,
    output reg                  SDRAM_nCAS,
    output                      SDRAM_CLK,
    output                      SDRAM_CKE,
    output reg [1:0]            SDRAM_DQM,

    // logic side
    input                       clk,
    input                       clk_sdram,
    input                       resetn,
    input                       rd,          // command: read one word
    input                       wr,          // command: write one word, masked by be
    input                       refresh,     // command: auto refresh, once per 7.8 us at most
    input  [BANK_WIDTH+ROW_WIDTH+COL_WIDTH-1:0] addr,   // word address {bank, row, column}
    input  [15:0]               din,
    input  [1:0]                be,          // byte enables for wr, 1 = write that byte
    output [15:0]               dout,
    output reg                  data_ready,
    output reg                  busy
);

reg dq_oen;
reg [15:0] dq_out;
assign SDRAM_DQ = dq_oen ? 16'bzzzz_zzzz_zzzz_zzzz : dq_out;
assign dout = SDRAM_DQ;
assign SDRAM_CLK = clk_sdram;
assign SDRAM_CKE = 1'b1;
assign SDRAM_nCS = 1'b0;

reg [2:0] state;
localparam INIT = 3'd0, CONFIG = 3'd1, IDLE = 3'd2, READ = 3'd3, WRITE = 3'd4, REFRESH = 3'd5;

// RAS# CAS# WE#
localparam CMD_SetModeReg   = 3'b000;
localparam CMD_AutoRefresh  = 3'b001;
localparam CMD_PreCharge    = 3'b010;
localparam CMD_BankActivate = 3'b011;
localparam CMD_Write        = 3'b100;
localparam CMD_Read         = 3'b101;
localparam CMD_NOP          = 3'b111;

localparam [2:0] BURST_LEN = 3'b0;      // burst length 1
localparam BURST_MODE = 1'b0;           // sequential
localparam [ROW_WIDTH-1:0] MODE_REG = {{(ROW_WIDTH-10){1'b0}}, 3'b0, CAS[2:0], BURST_MODE, BURST_LEN};

reg cfg_now;
reg [3:0] cycle;
reg [1:0] be_r;

wire [COL_WIDTH-1:0] col_addr = addr[COL_WIDTH-1:0];
wire [ROW_WIDTH-1:0] row_addr = addr[ROW_WIDTH+COL_WIDTH-1:COL_WIDTH];
wire [BANK_WIDTH-1:0] bank_addr = addr[BANK_WIDTH+ROW_WIDTH+COL_WIDTH-1:ROW_WIDTH+COL_WIDTH];

always @(posedge clk) begin
    cycle <= cycle == 4'd15 ? 4'd15 : cycle + 4'd1;
    {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_NOP;
    casex ({state, cycle})
        {INIT, 4'bxxxx} : if (cfg_now) begin
            state <= CONFIG;
            cycle <= 0;
        end

        // configuration: precharge all, two refreshes, mode register
        {CONFIG, 4'd0} : begin
            {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_PreCharge;
            SDRAM_A[10] <= 1'b1;
        end
        {CONFIG, T_RP} : {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_AutoRefresh;
        {CONFIG, T_RP+T_RC} : {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_AutoRefresh;
        {CONFIG, T_RP+T_RC+T_RC} : begin
            {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_SetModeReg;
            SDRAM_A <= MODE_REG;
            SDRAM_BA <= 0;
        end
        {CONFIG, T_RP+T_RC+T_RC+T_MRD} : begin
            state <= IDLE;
            busy <= 1'b0;
        end

        {IDLE, 4'bxxxx}: if (rd | wr) begin
            {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_BankActivate;
            SDRAM_BA <= bank_addr;
            SDRAM_A <= row_addr;
            state <= rd ? READ : WRITE;
            be_r <= be;
            cycle <= 4'd1;
            busy <= 1'b1;
        end else if (refresh) begin
            {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_AutoRefresh;
            state <= REFRESH;
            cycle <= 4'd1;
            busy <= 1'b1;
        end

        // read: ACT, READ after T_RCD, data CAS clocks later
        {READ, T_RCD}: begin
            {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_Read;
            SDRAM_A <= {{(ROW_WIDTH-11){1'b0}}, 1'b1, 1'b0, col_addr};   // A10 = auto precharge
            SDRAM_DQM <= 2'b00;
        end
        {READ, T_RCD+CAS}: data_ready <= 1'b1;
        {READ, T_RCD+CAS+4'd1}: begin
            data_ready <= 1'b0;
            busy <= 0;
            state <= IDLE;
        end

        // write: ACT, WRITE after T_RCD with data in the same clock
        {WRITE, T_RCD}: begin
            {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_Write;
            SDRAM_A <= {{(ROW_WIDTH-11){1'b0}}, 1'b1, 1'b0, col_addr};
            SDRAM_DQM <= ~be_r;
            dq_out <= din;
            dq_oen <= 1'b0;
        end
        {WRITE, T_RCD+4'd1}: dq_oen <= 1'b1;
        {WRITE, T_RCD+T_WR+T_RP}: begin
            busy <= 0;
            state <= IDLE;
        end

        {REFRESH, T_RC}: begin
            state <= IDLE;
            busy <= 0;
        end
    endcase

    if (~resetn) begin
        busy <= 1'b1;
        dq_oen <= 1'b1;
        SDRAM_DQM <= 2'b0;
        state <= INIT;
        data_ready <= 1'b0;
    end
end

// 200 us power-on wait, then one cfg_now pulse
reg [14:0] rst_cnt;
reg rst_done, rst_done_p1;

always @(posedge clk) begin
    rst_done_p1 <= rst_done;
    cfg_now     <= rst_done & ~rst_done_p1;
    if (rst_cnt != FREQ / 1000 * 200 / 1000) begin
        rst_cnt  <= rst_cnt + 15'd1;
        rst_done <= 1'b0;
    end else
        rst_done <= 1'b1;
    if (~resetn) begin
        rst_cnt  <= 15'd0;
        rst_done <= 1'b0;
    end
end

endmodule
