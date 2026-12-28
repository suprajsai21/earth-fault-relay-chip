// Signed multiplier that adds one partial product per clock: small, but takes W clocks.
// The relay has 10,000 clocks between samples, so there is plenty of time.
module mul_seq #(parameter W = 27) (
    input  logic                  clk, rst_n,
    input  logic                  start,
    input  logic signed [W-1:0]   a, b,
    output logic signed [2*W-1:0] p,
    output logic                  done      // high for one clock when p is ready
);
    logic signed [W-1:0]    a_r;
    logic signed [W:0]      hi, addend, sum;
    logic        [W-1:0]    lo;             // starts as b, fills with result bits from the left
    logic [$clog2(W+1)-1:0] left;

    assign addend = lo[0] ? {a_r[W-1], a_r} : '0;
    // The top bit of a signed number has negative weight, so the last step subtracts.
    assign sum    = (left == 1) ? hi - addend : hi + addend;
    assign p      = {hi[W-1:0], lo};

    always_ff @(posedge clk or negedge rst_n)
        if (!rst_n) begin
            a_r <= '0; hi <= '0; lo <= '0; left <= '0; done <= 1'b0;
        end else begin
            done <= (left == 1);
            if (start) begin
                a_r <= a; lo <= b; hi <= '0; left <= ($clog2(W+1))'(W);
            end else if (left != 0) begin
                {hi, lo} <= {sum[W], sum, lo[W-1:1]};
                left <= left - 1'b1;
            end
        end
endmodule
