// Decides when to trip. All times are counted in samples (1600 per second).
module trip_logic (
    input  logic        clk, rst_n,
    input  logic        tick,             // new measurement this clock
    input  logic        ready,            // measurement can be trusted
    input  logic  [3:0] over,             // 3I0 is above stage I, II, III, IV
    input  logic        polar, pos, neg,
    input  logic        rx_permit,        // the other end sees a forward fault
    input  logic        channel_ok,
    input  logic        cfg_enable, cfg_pott,
    input  logic [63:0] cfg_delay,        // stages IV, III, II, I (16 bits each)
    input  logic [15:0] cfg_reclose,
    output logic        trip,
    output logic        tx_permit,        // tell the other end this one sees a forward fault
    output logic  [4:0] cause,            // what started the last trip: teleprotection, IV, III, II, I
    output logic  [3:0] start             // stages now timing
);
    // Teleprotection needs a definite forward reading for 8 samples (5 ms). The timed stages III and IV
    // also accept "not reverse", which can be briefly true just after a fault clears, because the
    // voltage reading fades before the current reading. See docs/findings.md.
    localparam logic [3:0] TELE_HOLD = 4'd8;

    logic        live, forward, reverse, pott;
    logic  [3:0] allowed, start_now, timeout_now, hold, hold_now;
    logic [15:0] cnt [0:3];
    logic [15:0] recl;
    logic  [4:0] demand;

    assign live      = ready && cfg_enable;
    assign forward   = polar && pos;
    assign reverse   = polar && neg;
    assign allowed   = {forward || !reverse, forward || !reverse, forward, forward};
    assign start_now = over & allowed & {4{live}};

    always_comb
        for (int k = 0; k < 4; k++)
            timeout_now[k] = start_now[k] && (cnt[k] >= cfg_delay[16*k +: 16]);

    always_comb
        if (!(start_now[3] && forward))  hold_now = '0;
        else if (hold == TELE_HOLD)      hold_now = TELE_HOLD;
        else                             hold_now = hold + 1'b1;

    assign pott   = (hold_now == TELE_HOLD) && cfg_pott && rx_permit && channel_ok;
    assign demand = {pott, timeout_now};
    assign tx_permit = (hold == TELE_HOLD);

    always_ff @(posedge clk or negedge rst_n)
        if (!rst_n) begin
            for (int k = 0; k < 4; k++) cnt[k] <= '0;
            start <= '0; hold <= '0; recl <= '0; trip <= 1'b0; cause <= '0;
        end else if (!live) begin
            // Samples lost or relay disabled: forget all timing. A breaker already tripped stays open.
            for (int k = 0; k < 4; k++) cnt[k] <= '0;
            start <= '0; hold <= '0;
        end else if (tick) begin
            start <= start_now; hold <= hold_now;
            for (int k = 0; k < 4; k++)
                if (!start_now[k])        cnt[k] <= '0;
                else if (!timeout_now[k]) cnt[k] <= cnt[k] + 1'b1;

            if (demand != 0) begin
                if (!trip) cause <= demand;
                trip <= 1'b1; recl <= '0;
            end else if (trip) begin
                // Reclose once nothing has asked for a trip for the set time
                if (17'(recl) + 17'd1 >= 17'(cfg_reclose)) begin trip <= 1'b0; recl <= '0; end
                else recl <= recl + 1'b1;
            end
        end

`ifdef FORMAL
    `include "trip_logic_props.svh"
`endif
endmodule
