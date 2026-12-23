// Companion loader byte stream -> the SDRAM adapter's 32-bit host write port (toggle request/ack).
// Written for the Retrocade fit check; the byte-wise little-endian lanes follow PCEGT_TangNano's
// megadrive_host_bridge.sv (a95afb3). Bytes are packed four to a word; a partial last word is written with
// only its valid lanes enabled when loading ends.
module md_loader (
    input  wire        clk, resetn,
    input  wire        loading,
    input  wire [7:0]  ld_data,
    input  wire        ld_valid,
    output reg  [22:2] host_addr,
    output reg  [31:0] host_wdata,
    output reg  [3:0]  host_be,
    output reg         host_req,
    input  wire        host_ack,
    output reg  [24:1] rom_words,     // image size in 16-bit words, rounded up
    output reg         loaded,        // a complete image is in SDRAM
    output reg         protocol_fault
);
    reg [22:0] byte_addr;
    reg [31:0] word;
    reg loading_d;
    wire idle = host_req == host_ack;
    wire [1:0] lane = byte_addr[1:0];

    always @(posedge clk) begin
        if (!resetn) begin
            byte_addr <= 0;
            word <= 0;
            loading_d <= 0;
            host_addr <= 0;
            host_wdata <= 0;
            host_be <= 0;
            host_req <= 0;
            rom_words <= 0;
            loaded <= 0;
            protocol_fault <= 0;
        end else begin
            loading_d <= loading;
            if (loading && !loading_d) begin
                byte_addr <= 0;
                loaded <= 0;
                rom_words <= 0;
            end
            if (ld_valid && loading) begin
                word[8*lane +: 8] <= ld_data;
                byte_addr <= byte_addr + 1'b1;
                rom_words <= (byte_addr + 24'd2) >> 1;
                if (lane == 2'd3) begin
                    if (!idle || byte_addr >= 23'h600000) protocol_fault <= 1;
                    else begin
                        host_addr <= byte_addr[22:2];
                        host_wdata <= {ld_data, word[23:0]};
                        host_be <= 4'b1111;
                        host_req <= ~host_req;
                    end
                end
            end
            // end of image: flush a partial word, then declare the image loaded
            if (!loading && loading_d) begin
                if (lane != 0) begin
                    if (!idle) protocol_fault <= 1;
                    else begin
                        host_addr <= byte_addr[22:2];
                        host_wdata <= word;
                        host_be <= (4'b0001 << lane) - 4'b0001;
                        host_req <= ~host_req;
                    end
                end
                loaded <= byte_addr != 0;
            end
        end
    end
endmodule
