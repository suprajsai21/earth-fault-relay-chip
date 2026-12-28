// Chip top level: SPI port, setting registers and one relay. The relay starts disabled.
// A sample takes four SPI transfers (64 us at 2 MHz). Measuring takes about 37 us, so it always keeps up.
//
//  00 control: [0] enable, [1] teleprotection may trip
//  01-04 pickup current, stages I-IV (0 = stage off)     05 smallest 3I0    06 smallest 3U0
//  07 cos, 08 sin of the relay angle, times 2^14         09-0C delay, stages I-IV, in samples
//  0D reclose time, in samples
//  10 Ia, 11 Ib, 12 Ic, 13 3U0. Writing 13 completes the sample.
//  20 status: [0] trip [1] alarm [2] forward signal sent [7:4] stages timing
//             [8] a sample was incomplete (write 1 to clear)
//  21 cause of the last trip: [4] teleprotection, [3:0] stages IV-I
module relay_top #(parameter int STALE_CYCLES = 20000) (
    input  logic clk, rst_n_pin,
    input  logic spi_cs_n, spi_sclk, spi_mosi,
    output logic spi_miso,
    input  logic rx_permit_pin, channel_ok_pin,
    output logic tx_permit, trip, alarm
);
    logic        rst_n, wr, sample_valid, lost;
    logic  [1:0] rst_s, rx_s, ch_s;
    logic  [6:0] addr;
    logic [23:0] wdata, rdata;
    logic  [1:0] control;
    logic [23:0] pickup [0:3];
    logic [15:0] delay [0:3];
    logic [23:0] min_i, min_u;
    logic signed [15:0] dir_cos, dir_sin, ia, ib, ic, u0;
    logic [15:0] reclose;
    logic  [2:0] got;                            // which currents have arrived for this sample
    logic  [4:0] cause;
    logic  [3:0] start;

    // Reset starts at once and ends in step with the clock
    always_ff @(posedge clk or negedge rst_n_pin)
        if (!rst_n_pin) rst_s <= '0; else rst_s <= {rst_s[0], 1'b1};
    assign rst_n = rst_s[1];

    spi_port u_spi (.clk, .rst_n, .cs_n(spi_cs_n), .sclk(spi_sclk), .mosi(spi_mosi), .miso(spi_miso),
                    .wr, .addr, .wdata, .rdata);

    always_ff @(posedge clk or negedge rst_n)
        if (!rst_n) begin
            rx_s <= '0; ch_s <= '0;
            control <= '0; min_i <= '0; min_u <= '0; dir_cos <= '0; dir_sin <= '0; reclose <= '0;
            for (int k = 0; k < 4; k++) begin pickup[k] <= '0; delay[k] <= '0; end
            ia <= '0; ib <= '0; ic <= '0; u0 <= '0; got <= '0; sample_valid <= 1'b0; lost <= 1'b0;
        end else begin
            rx_s <= {rx_s[0], rx_permit_pin}; ch_s <= {ch_s[0], channel_ok_pin};
            sample_valid <= 1'b0;
            if (wr) case (addr)
                7'h00: control <= wdata[1:0];
                7'h01, 7'h02, 7'h03, 7'h04: pickup[2'(addr - 7'h01)] <= wdata;
                7'h05: min_i   <= wdata;
                7'h06: min_u   <= wdata;
                7'h07: dir_cos <= wdata[15:0];
                7'h08: dir_sin <= wdata[15:0];
                7'h09, 7'h0A, 7'h0B, 7'h0C: delay[2'(addr - 7'h09)] <= wdata[15:0];
                7'h0D: reclose <= wdata[15:0];
                7'h10: begin ia <= wdata[15:0]; got[0] <= 1'b1; end
                7'h11: begin ib <= wdata[15:0]; got[1] <= 1'b1; end
                7'h12: begin ic <= wdata[15:0]; got[2] <= 1'b1; end
                7'h13: begin
                    // A missing phase would look like an earth fault, so drop the whole sample
                    u0 <= wdata[15:0]; got <= '0;
                    if (got != 3'b111) lost <= 1'b1;
                    else sample_valid <= 1'b1;
                end
                7'h20: if (wdata[8]) lost <= 1'b0;
                default: ;
            endcase
        end

    always_comb
        case (addr)
            7'h00: rdata = 24'(control);
            7'h01, 7'h02, 7'h03, 7'h04: rdata = pickup[2'(addr - 7'h01)];
            7'h05: rdata = min_i;
            7'h06: rdata = min_u;
            7'h07: rdata = {8'b0, dir_cos};
            7'h08: rdata = {8'b0, dir_sin};
            7'h09, 7'h0A, 7'h0B, 7'h0C: rdata = 24'(delay[2'(addr - 7'h09)]);
            7'h0D: rdata = 24'(reclose);
            7'h20: rdata = {15'b0, lost, start, 1'b0, tx_permit, alarm, trip};
            7'h21: rdata = 24'(cause);
            default: rdata = '0;
        endcase

    relay_core #(.STALE_CYCLES(STALE_CYCLES)) u_relay (.clk, .rst_n, .sample_valid,
        .ia, .ib, .ic, .u0,
        .rx_permit(rx_s[1]), .channel_ok(ch_s[1]), .cfg_enable(control[0]), .cfg_pott(control[1]),
        .cfg_pickup({pickup[3], pickup[2], pickup[1], pickup[0]}), .cfg_min_i(min_i), .cfg_min_u(min_u),
        .cfg_dir_cos(dir_cos), .cfg_dir_sin(dir_sin),
        .cfg_delay({delay[3], delay[2], delay[1], delay[0]}), .cfg_reclose(reclose),
        .busy(), .alarm, .trip, .tx_permit, .cause, .start);
endmodule
