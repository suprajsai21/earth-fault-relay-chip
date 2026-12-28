// One complete relay: samples in, trip out.
module relay_core #(
    parameter int STALE_CYCLES = 20000          // two sample periods at 16 MHz
) (
    input  logic               clk, rst_n,
    input  logic               sample_valid,
    input  logic signed [15:0] ia, ib, ic, u0,
    input  logic               rx_permit, channel_ok,
    input  logic               cfg_enable, cfg_pott,
    input  logic        [95:0] cfg_pickup,
    input  logic        [23:0] cfg_min_i, cfg_min_u,
    input  logic signed [15:0] cfg_dir_cos, cfg_dir_sin,
    input  logic        [63:0] cfg_delay,
    input  logic        [15:0] cfg_reclose,
    output logic               busy, alarm, trip, tx_permit,
    output logic         [4:0] cause,
    output logic         [3:0] start
);
    logic               done, ready, polar, pos, neg, restart;
    logic         [3:0] over;
    logic signed [17:0] i0;
    logic [$clog2(STALE_CYCLES+1)-1:0] age;     // clocks since the last sample

    assign i0    = 18'(ia) + 18'(ib) + 18'(ic); // healthy line: the three phases cancel
    assign alarm = !ready;                      // no trustworthy measurement, so no tripping

    // If samples stop, throw the old ones away. Tripping stays blocked until a full new cycle arrives.
    always_ff @(posedge clk or negedge rst_n)
        if (!rst_n)                                                  begin age <= '0; restart <= 1'b0; end
        else if (sample_valid)                                       begin age <= '0; restart <= 1'b0; end
        else if (age != ($clog2(STALE_CYCLES+1))'(STALE_CYCLES))     begin age <= age + 1'b1; restart <= 1'b0; end
        else                                                         restart <= ready || busy;

    measure u_measure (.clk, .rst_n, .restart, .sample_valid, .i0, .u0, .cfg_pickup, .cfg_min_i, .cfg_min_u,
        .cfg_dir_cos, .cfg_dir_sin, .busy, .done, .ready, .over, .polar, .pos, .neg);

    trip_logic u_trip (.clk, .rst_n, .tick(done), .ready, .over, .polar, .pos, .neg, .rx_permit, .channel_ok,
        .cfg_enable, .cfg_pott, .cfg_delay, .cfg_reclose, .trip, .tx_permit, .cause, .start);
endmodule
