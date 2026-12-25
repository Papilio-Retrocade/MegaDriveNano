// Fit test: the sdram16 interface (rtl/retrocade/sdram16.v) on top of nand2mario's DDR3 controller.
// Not a working replacement yet:
//  - the controller has no byte mask (DM tied low), so a masked write stores the whole word
//  - mclk (53.7 MHz) and the DDR3 clock (99.56 MHz) are asynchronous; commands and completions cross with
//    toggles and two-flop synchronizers, address/data are sampled while stable
//  - refresh commands from the caller are passed to the controller (it does not refresh by itself)
//  - ready/busy: busy stays high until the controller has finished init and calibration
`timescale 1ps / 1ps
module sdram16_ddr3 (
    input  clk,                 // mclk
    input  clk27,
    input  resetn,
    input  rd, wr, refresh,
    input  [23:0] addr,         // {bank[1:0], row[12:0], col[8:0]}
    input  [15:0] din,
    input  [1:0]  be,
    output [15:0] dout,
    output reg    data_ready,
    output reg    busy,

    inout  [15:0] DDR3_DQ,
    inout  [1:0]  DDR3_DQS,
    output [13:0] DDR3_A,
    output [2:0]  DDR3_BA,
    output DDR3_nWE, DDR3_nRAS, DDR3_nCAS, DDR3_CK, DDR3_nRESET, DDR3_CKE, DDR3_ODT,
    output [1:0] DDR3_DM
);
wire pclk, fclk4, ckp, pll_lock;
Gowin_rPLL_ddr3 pll (.clkin(clk27), .clkout(fclk4), .clkoutp(ckp), .clkoutd(pclk), .lock(pll_lock));

reg [15:0] rstcnt = 16'd0;
always @(posedge pclk or negedge pll_lock) begin
    if (!pll_lock) rstcnt <= 16'd0;
    else if (rstcnt != 16'hFFFF) rstcnt <= rstcnt + 16'd1;
end
wire ddr_resetn = (rstcnt == 16'hFFFF);

reg c_rd, c_wr, c_ref;
reg [25:0] c_addr;
reg [15:0] c_din;
wire [127:0] dout128;
wire [15:0] c_dout;
wire c_ready, c_busy, wl_done, rc_done;
wire [7:0] wstep; wire [1:0] rclkpos; wire [2:0] rclksel; wire [63:0] ddr_debug;
wire [12:0] a13;
assign DDR3_A = {1'b0, a13};

ddr3_controller #(.ROW_WIDTH(13), .COL_WIDTH(10)) u_ddr3 (
    .pclk(pclk), .fclk(fclk4), .ck(ckp), .resetn(ddr_resetn & resetn),
    .addr(c_addr), .rd(c_rd), .wr(c_wr), .refresh(c_ref),
    .din(c_din), .dout128(dout128), .dout(c_dout), .data_ready(c_ready), .busy(c_busy),
    .write_level_done(wl_done), .wstep(wstep),
    .read_calib_done(rc_done), .rclkpos(rclkpos), .rclksel(rclksel), .debug(ddr_debug),
    .DDR3_nRESET(DDR3_nRESET), .DDR3_DQ(DDR3_DQ), .DDR3_DQS(DDR3_DQS), .DDR3_A(a13),
    .DDR3_BA(DDR3_BA), .DDR3_nCS(), .DDR3_nWE(DDR3_nWE), .DDR3_nRAS(DDR3_nRAS),
    .DDR3_nCAS(DDR3_nCAS), .DDR3_CK(DDR3_CK), .DDR3_CKE(DDR3_CKE), .DDR3_ODT(DDR3_ODT),
    .DDR3_DM(DDR3_DM)
);

// ---------------- mclk side ----------------
reg        cmd_tgl;
reg [1:0]  cmd_kind;            // 0 read, 1 write, 2 refresh
reg [23:0] cmd_addr;
reg [15:0] cmd_din;
reg [1:0]  cmd_be;
reg [1:0]  done_s;
reg        done_seen;
reg        fin;
reg        cmd_pending = 1'b0;
wire       ph_hit;
reg        ddr_up_a, ddr_up_b;  // controller initialised, synchronised to mclk
wire       done_tgl;            // from the DDR3 domain
reg [15:0] rdat_x;              // DDR3 domain, stable until the next command
reg [15:0] dout_r;
assign dout = dout_r;
always @(posedge clk) begin
    done_s <= {done_s[0], done_tgl};
    ddr_up_a <= wl_done & rc_done & ~c_busy; ddr_up_b <= ddr_up_a;
    data_ready <= 1'b0;
    if (!resetn) begin
        busy <= 1'b1; cmd_tgl <= 1'b0; done_seen <= done_s[1]; fin <= 1'b0; dout_r <= 16'd0;
    end else begin
        if (busy && !fin && ddr_up_b && cmd_pending == 1'b0) busy <= 1'b0;   // init finished
        if ((rd | wr | refresh) && !busy) begin
            cmd_addr <= addr; cmd_din <= din; cmd_be <= be;
            cmd_kind <= rd ? 2'd0 : wr ? 2'd1 : 2'd2;
            cmd_tgl <= ~cmd_tgl; busy <= 1'b1; cmd_pending <= 1'b1;
        end
        if (done_s[1] != done_seen) begin
            done_seen <= done_s[1];
            cmd_pending <= 1'b0;
            if (cmd_kind == 2'd0) begin dout_r <= rdat_x ^ {16{ph_hit}}; data_ready <= 1'b1; end
            fin <= 1'b1;
        end
        if (fin) begin fin <= 1'b0; busy <= 1'b0; end
    end
end

// ---------------- DDR3 side ----------------
reg [1:0] cmd_s_a, cmd_s_b;
reg       cmd_seen = 1'b0;
reg       d_tgl = 1'b0;
reg       is_rd, is_ref, got;
reg [7:0] age;
reg [1:0] dst = 2'd0;           // 0 idle, 1 issue, 2 run
assign done_tgl = d_tgl;
always @(posedge pclk) begin
    cmd_s_a <= {cmd_s_a[0], cmd_tgl}; cmd_s_b <= cmd_s_a;
    c_rd <= 1'b0; c_wr <= 1'b0; c_ref <= 1'b0;
    if (!ddr_resetn) begin
        dst <= 2'd0; cmd_seen <= cmd_s_a[1];
    end else case (dst)
        2'd0: if (cmd_s_a[1] != cmd_seen && !c_busy && wl_done && rc_done) begin
            cmd_seen <= cmd_s_a[1];
            c_addr <= {2'b00, cmd_addr}; c_din <= cmd_din;
            is_rd <= (cmd_kind == 2'd0); is_ref <= (cmd_kind == 2'd2);
            dst <= 2'd1;
        end
        2'd1: begin
            if (is_ref) c_ref <= 1'b1; else if (is_rd) c_rd <= 1'b1; else c_wr <= 1'b1;
            age <= 8'd0; got <= 1'b0; dst <= 2'd2;
        end
        default: begin
            age <= age + 8'd1;
            if (is_rd && c_ready) begin got <= 1'b1; rdat_x <= c_dout; end
            if (age >= 8'd1 && !c_busy && (!is_rd || got)) begin d_tgl <= ~d_tgl; dst <= 2'd0; end
        end
    endcase
end

// ---------------- placeholder for the multi-port controller ----------------
reg [23:0] n_ref = 24'd0;
always @(posedge clk) if (!busy && refresh) n_ref <= n_ref + 24'd1;
wire ph_out;
wire [214:0] port_bits = {rd, wr, refresh, addr, din, be, c_dout, dout128[63:0], wstep, rclkpos, rclksel,
                          ddr_debug[31:0], c_rd, c_wr, c_ref, c_addr, c_din};
ddr3_fit_placeholder #(.N(1500), .W(215)) placeholder (.clk(pclk), .port_bits(port_bits), .out(ph_out));
// ph_out reaches the read data only after the refresh counter wraps (minutes), so synthesis keeps it
assign ph_hit = ph_out & (n_ref == 24'hFFFFFF);
endmodule
