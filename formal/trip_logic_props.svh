// Safety rules, proved for every possible input sequence by SymbiYosys.
// Settings may take any value but stay fixed during a run.
logic f_past = 1'b0;
always_ff @(posedge clk) f_past <= 1'b1;
always_comb if (!f_past) assume (!rst_n);
always_ff @(posedge clk) if (f_past) begin
    assume ($stable(cfg_delay)); assume ($stable(cfg_reclose));
end

// Independent record of how many measurements in a row each stage's condition has held
logic [16:0] f_run [0:3];
logic  [4:0] f_fwd;
logic [16:0] f_quiet;
logic        f_ok = 1'b0, f_trip = 1'b0;    // previous clock: out of reset, and tripped
always_ff @(posedge clk) begin f_ok <= rst_n; f_trip <= trip; end
wire         f_raise = f_ok && rst_n && trip && !f_trip;
wire         f_drop  = f_ok && rst_n && !trip && f_trip;

always_ff @(posedge clk or negedge rst_n)
    if (!rst_n) begin
        for (int k = 0; k < 4; k++) f_run[k] <= '0;
        f_fwd <= '0; f_quiet <= '0;
    end else begin
        if (!(ready && cfg_enable)) begin
            for (int k = 0; k < 4; k++) f_run[k] <= '0;
            f_fwd <= '0;
        end else if (tick) begin
            for (int k = 0; k < 4; k++)
                if (!over[k])                             f_run[k] <= '0;
                else if (k < 2 && !(polar && pos))        f_run[k] <= '0;
                else if (polar && neg && !(polar && pos)) f_run[k] <= '0;
                else if (!f_run[k][16])                   f_run[k] <= f_run[k] + 1'b1;
            if (!(over[3] && polar && pos)) f_fwd <= '0;
            else if (f_fwd != 5'd16)        f_fwd <= f_fwd + 1'b1;
            if (trip && demand == 0)        f_quiet <= f_quiet + !f_quiet[16];
            else                            f_quiet <= '0;
        end
    end

always_ff @(posedge clk) if (f_past && $past(rst_n) && rst_n) begin
    // 1. A trip can only begin on a trusted measurement with the relay enabled
    if (f_raise) assert ($past(tick && ready && cfg_enable));
    // 2. Every trip has a recorded reason
    if (f_raise) assert (cause != 0);
    // 3. A stage can only cause a trip after its condition held for more than its full delay
    for (int k = 0; k < 4; k++)
        if (f_raise && cause[k]) assert (f_run[k] > 17'(cfg_delay[16*k +: 16]));
    // 4. Teleprotection can only cause a trip if switched on, the channel is healthy, the other end
    //    agrees, and this end has seen a definite forward fault for 8 measurements
    if (f_raise && cause[4]) begin
        assert ($past(cfg_pott && channel_ok && rx_permit));
        assert (f_fwd >= 5'd8);
    end
    // 5. A definite reverse fault never begins a trip
    if (f_raise) assert (!$past(polar && neg && !pos));
    // 6. The breaker is never reclosed before the set time has passed with no reason to trip
    if (f_drop) assert ($past(17'(f_quiet)) + 17'd1 >= 17'($past(cfg_reclose)));
end

// Links between the design's counters and the independent record, needed for the induction proof
always_comb if (rst_n) begin
    for (int k = 0; k < 4; k++) begin
        assert (17'(cnt[k]) <= f_run[k]);
        assert (cnt[k] <= cfg_delay[16*k +: 16]);
    end
    assert (hold <= 4'd8);
    assert (f_fwd <= 5'd16);
    assert (5'(hold) <= f_fwd);
    assert (f_quiet <= 17'h10000);
    assert (17'(recl) <= f_quiet);
    assert (trip || recl == 0);
end

// Show that each kind of trip, and a reclose, can really happen
always_ff @(posedge clk) begin
    for (int k = 0; k < 4; k++) cover (f_raise && cause == 5'(1 << k) && cfg_delay[16*k +: 16] == 16'd2);
    cover (f_raise && cause == 5'b10000);
    cover (f_drop && cfg_reclose == 16'd3);
end
