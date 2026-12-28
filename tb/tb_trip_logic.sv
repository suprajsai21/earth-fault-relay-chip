`timescale 1ns/1ps
// Drives random conditions from a file and writes out every decision. run.py compares it with the model.
module tb_trip_logic;
    logic clk = 0, rst_n = 0, tick = 0, trip, tx_permit;
    logic [4:0] cause;
    logic [3:0] start;
    int c [16], v [11];
    int fi, fo, n;
    always #31.25 clk = ~clk;

    trip_logic dut (.clk, .rst_n, .tick, .ready(v[1][0]), .over({v[5][0], v[4][0], v[3][0], v[2][0]}),
        .polar(v[6][0]), .pos(v[7][0]), .neg(v[8][0]), .rx_permit(v[9][0]), .channel_ok(v[10][0]),
        .cfg_enable(v[0][0]), .cfg_pott(c[1][0]), .cfg_delay({c[13][15:0], c[12][15:0], c[11][15:0], c[10][15:0]}),
        .cfg_reclose(c[14][15:0]), .trip, .tx_permit, .cause, .start);

    initial begin
        for (int k = 0; k < 11; k++) v[k] = 0;
        fi = $fopen("build/trip_cfg.txt", "r");
        for (int k = 0; k < 15; k++) if ($fscanf(fi, "%d", c[k]) != 1) $display("FAIL settings file");
        $fclose(fi);
        fi = $fopen("build/trip_in.txt", "r"); fo = $fopen("build/trip_out.txt", "w");
        repeat (3) @(negedge clk);
        rst_n = 1;
        while (1) begin
            n = $fscanf(fi, "%d %d %d %d %d %d %d %d %d %d %d", v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7], v[8], v[9], v[10]);
            if (n != 11) break;
            tick = 1; @(negedge clk);
            tick = 0; @(negedge clk);
            $fdisplay(fo, "%0d %0d %0d %0d %0d %0d %0d", trip, cause, start[0], start[1], start[2], start[3], tx_permit);
        end
        $fclose(fo); $display("DONE"); $finish;
    end
endmodule
