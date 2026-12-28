// SPI slave, mode 0, up to 2 MHz with a 16 MHz clock. Every transfer is exactly 32 bits, first bit first:
//   [31] 1 = write, 0 = read    [30:24] register    [23:0] data
// Read data comes back during the last 24 bits. A transfer of any other length changes nothing.
module spi_port (
    input  logic        clk, rst_n,
    input  logic        cs_n, sclk, mosi,
    output logic        miso,
    output logic        wr,           // one clock: write wdata to addr
    output logic  [6:0] addr,
    output logic [23:0] wdata,
    input  logic [23:0] rdata         // current value of register addr
);
    logic [2:0]  cs_s, ck_s;          // bring the outside signals safely into this clock
    logic [1:0]  mo_s;
    logic [5:0]  bits;
    logic [31:0] sh;
    logic [23:0] tx;
    logic [6:0]  addr_r;
    wire selected = !cs_s[1];
    wire ck_rise  = ck_s[1] && !ck_s[2];
    wire ck_fall  = !ck_s[1] && ck_s[2];

    assign miso  = tx[23];
    assign wdata = sh[23:0];
    assign addr  = wr ? sh[30:24] : addr_r;

    always_ff @(posedge clk or negedge rst_n)
        if (!rst_n) begin
            cs_s <= '1; ck_s <= '0; mo_s <= '0; bits <= '0; sh <= '0; tx <= '0; addr_r <= '0; wr <= 1'b0;
        end else begin
            cs_s <= {cs_s[1:0], cs_n}; ck_s <= {ck_s[1:0], sclk}; mo_s <= {mo_s[0], mosi};
            wr <= cs_s[1] && !cs_s[2] && bits == 6'd32 && sh[31];     // act only when the transfer ends
            if (!selected) begin
                if (cs_s[2]) bits <= '0;                              // one clock later, so wr sees the count
            end else if (ck_rise) begin
                sh <= {sh[30:0], mo_s[1]};
                if (bits != 6'd33) bits <= bits + 1'b1;               // 33 means too long
                if (bits == 6'd7) addr_r <= {sh[5:0], mo_s[1]};
            end else if (ck_fall)
                tx <= (bits == 6'd8) ? rdata : {tx[22:0], 1'b0};
        end
endmodule
