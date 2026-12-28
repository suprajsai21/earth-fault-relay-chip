// Measures 3I0 and 3U0 once per sample, then compares size and direction with the settings.
//
// 1. Sliding one-cycle Fourier filter. Each new sample replaces the one from 32 samples ago:
//      sum += (new - old) * cos,   sum += (new - old) * -sin
//    All integers, so what was added is later removed exactly and no error builds up.
// 2. Size: compare re^2 + im^2 with setting^2. No square root needed.
// 3. Direction: turn 3U0 back by the relay angle (263 deg), then take the dot product with 3I0.
//    Positive means within +/-90 deg, so "forward". Negative means "reverse".
//
// One shared multiplier does all 20 products in turn.
module measure (
    input  logic               clk, rst_n,
    input  logic               restart,        // forget old samples and refill the window
    input  logic               sample_valid,
    input  logic signed [17:0] i0,             // 3I0 sample
    input  logic signed [15:0] u0,             // 3U0 sample
    input  logic        [95:0] cfg_pickup,     // stages IV, III, II, I (24 bits each). 0 = stage off
    input  logic        [23:0] cfg_min_i, cfg_min_u,
    input  logic signed [15:0] cfg_dir_cos, cfg_dir_sin,
    output logic               busy,
    output logic               done,           // one clock: results below are new
    output logic               ready,          // window is full
    output logic         [3:0] over,
    output logic               polar, pos, neg // polar: 3I0 and 3U0 both large enough to trust direction
);
    // cos(2*pi*k/32) * 2^14
    function automatic logic signed [15:0] cos_rom(input logic [4:0] k);
        logic [3:0]  m;
        logic [15:0] v;
        m = k[4] ? 4'(5'd16 - {1'b0, k[3:0]}) : k[3:0];   // cos(360 - x) = cos(x)
        case ({k == 5'd16, m})
            5'd0:  v = 16'd16384;
            5'd1:  v = 16'd16069;
            5'd2:  v = 16'd15137;
            5'd3:  v = 16'd13623;
            5'd4:  v = 16'd11585;
            5'd5:  v = 16'd9102;
            5'd6:  v = 16'd6270;
            5'd7:  v = 16'd3196;
            5'd8:  v = 16'd0;
            5'd9:  v = -16'd3196;
            5'd10: v = -16'd6270;
            5'd11: v = -16'd9102;
            5'd12: v = -16'd11585;
            5'd13: v = -16'd13623;
            5'd14: v = -16'd15137;
            5'd15: v = -16'd16069;
            default: v = -16'd16384;                       // k = 16
        endcase
        cos_rom = v;
    endfunction

    typedef enum logic [2:0] {IDLE, READ_I, READ_U, DIFF_U, START, WAIT} state_t;
    state_t             state;
    logic [4:0]         n, op;
    logic [5:0]         filled;                 // samples in the window, 0 to 32
    logic signed [17:0] x_i, mem_q, old;
    logic signed [15:0] x_u;
    logic signed [18:0] d_i, d_u;
    logic signed [37:0] sum_ir, sum_ii, sum_ur, sum_ui;
    logic signed [25:0] ir, ii, ur, ui;
    logic signed [26:0] rot_r, rot_i, ma, mb;
    logic signed [53:0] p, t;
    logic signed [54:0] t_add, t_sub;
    logic        [53:0] mag_i, mag_u;
    logic               mdone;
    logic [3:0]         over_w;
    logic               ok_i;

    // Last 32 samples of each signal. The old value is read as the new one is written.
    logic signed [17:0] mem [0:63];
    logic [5:0]         mem_a;
    assign mem_a = {state == READ_U, n};
    always_ff @(posedge clk) begin
        if (state == READ_I || state == READ_U) mem[mem_a] <= (state == READ_U) ? 18'(x_u) : x_i;
        mem_q <= mem[mem_a];
    end
    assign old = filled[5] ? mem_q : '0;        // nothing to remove until the window is full

    assign ir = 26'(sum_ir >>> 12);
    assign ii = 26'(sum_ii >>> 12);
    assign ur = 26'(sum_ur >>> 12);
    assign ui = 26'(sum_ui >>> 12);
    assign t_add = 55'(t) + 55'(p);
    assign t_sub = 55'(t) - 55'(p);
    assign busy  = (state != IDLE);

    // What each of the 20 steps multiplies
    always_comb begin
        ma = '0; mb = '0;
        case (op)
            5'd0:  begin ma = 27'(d_i);   mb = 27'(cos_rom(n)); end
            5'd1:  begin ma = 27'(d_i);   mb = 27'(cos_rom(n + 5'd8)); end   // -sin(x) = cos(x + 90)
            5'd2:  begin ma = 27'(d_u);   mb = 27'(cos_rom(n)); end
            5'd3:  begin ma = 27'(d_u);   mb = 27'(cos_rom(n + 5'd8)); end
            5'd4:  begin ma = 27'(ir);    mb = 27'(ir); end
            5'd5:  begin ma = 27'(ii);    mb = 27'(ii); end
            5'd6:  begin ma = 27'(ur);    mb = 27'(ur); end
            5'd7:  begin ma = 27'(ui);    mb = 27'(ui); end
            5'd8:  begin ma = 27'(ur);    mb = 27'(cfg_dir_cos); end
            5'd9:  begin ma = 27'(ui);    mb = 27'(cfg_dir_sin); end
            5'd10: begin ma = 27'(ui);    mb = 27'(cfg_dir_cos); end
            5'd11: begin ma = 27'(ur);    mb = 27'(cfg_dir_sin); end
            5'd12: begin ma = rot_r;      mb = 27'(ir); end
            5'd13: begin ma = rot_i;      mb = 27'(ii); end
            5'd14: begin ma = {3'b0, cfg_pickup[23:0]};  mb = ma; end
            5'd15: begin ma = {3'b0, cfg_pickup[47:24]}; mb = ma; end
            5'd16: begin ma = {3'b0, cfg_pickup[71:48]}; mb = ma; end
            5'd17: begin ma = {3'b0, cfg_pickup[95:72]}; mb = ma; end
            5'd18: begin ma = {3'b0, cfg_min_i};         mb = ma; end
            5'd19: begin ma = {3'b0, cfg_min_u};         mb = ma; end
            default: ;
        endcase
    end

    mul_seq #(.W(27)) mul (.clk, .rst_n, .start(state == START), .a(ma), .b(mb), .p, .done(mdone));

    always_ff @(posedge clk or negedge rst_n)
        if (!rst_n) begin
            state <= IDLE; n <= '0; op <= '0; filled <= '0;
            x_i <= '0; x_u <= '0; d_i <= '0; d_u <= '0;
            sum_ir <= '0; sum_ii <= '0; sum_ur <= '0; sum_ui <= '0;
            rot_r <= '0; rot_i <= '0; t <= '0; mag_i <= '0; mag_u <= '0;
            over_w <= '0; ok_i <= 1'b0;
            done <= 1'b0; ready <= 1'b0; over <= '0; polar <= 1'b0; pos <= 1'b0; neg <= 1'b0;
        end else if (restart) begin
            state <= IDLE; n <= '0; op <= '0; filled <= '0;
            sum_ir <= '0; sum_ii <= '0; sum_ur <= '0; sum_ui <= '0;
            done <= 1'b0; ready <= 1'b0; over <= '0; polar <= 1'b0; pos <= 1'b0; neg <= 1'b0;
        end else begin
            done <= 1'b0;
            case (state)
                IDLE:   if (sample_valid) begin x_i <= i0; x_u <= u0; op <= '0; state <= READ_I; end
                READ_I: state <= READ_U;
                READ_U: begin d_i <= 19'(x_i) - 19'(old); state <= DIFF_U; end
                DIFF_U: begin d_u <= 19'(x_u) - 19'(old); state <= START; end
                START:  state <= WAIT;
                default: if (mdone) begin
                    op <= op + 1'b1; state <= START;
                    case (op)
                        5'd0:  sum_ir <= sum_ir + 38'(p);
                        5'd1:  sum_ii <= sum_ii + 38'(p);
                        5'd2:  sum_ur <= sum_ur + 38'(p);
                        5'd3:  sum_ui <= sum_ui + 38'(p);
                        5'd4, 5'd6, 5'd8, 5'd10, 5'd12: t <= p;
                        5'd5:  mag_i <= 54'(t_add);
                        5'd7:  mag_u <= 54'(t_add);
                        5'd9:  rot_r <= 27'(t_add >>> 14);
                        5'd11: rot_i <= 27'(t_sub >>> 14);
                        5'd13: t <= 54'(t_add);
                        5'd14: over_w[0] <= (ma != 0) && (mag_i >= $unsigned(p));
                        5'd15: over_w[1] <= (ma != 0) && (mag_i >= $unsigned(p));
                        5'd16: over_w[2] <= (ma != 0) && (mag_i >= $unsigned(p));
                        5'd17: over_w[3] <= (ma != 0) && (mag_i >= $unsigned(p));
                        5'd18: ok_i <= (mag_i >= $unsigned(p));
                        default: begin
                            over  <= over_w;
                            polar <= ok_i && (mag_u >= $unsigned(p));
                            neg   <= t[53];
                            pos   <= !t[53] && (t != 0);
                            n     <= n + 1'b1;
                            if (!filled[5]) filled <= filled + 1'b1;
                            ready <= filled[5] || (filled == 6'd31);
                            done  <= 1'b1;
                            state <= IDLE;
                        end
                    endcase
                end
            endcase
        end
endmodule
