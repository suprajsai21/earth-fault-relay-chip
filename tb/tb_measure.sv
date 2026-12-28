`timescale 1ns/1ps
// Feeds samples from a file and writes out everything the block measured. run.py compares it with the model.
module tb_measure;
    logic clk = 0, rst_n = 0, sample_valid = 0, busy, done, ready, polar, pos, neg;
    logic signed [17:0] i0 = 0;
    logic signed [15:0] u0 = 0;
    logic [3:0] over;
    int c [16];
    int fi, fo, a, b;
    always #31.25 clk = ~clk;

    measure dut (.clk, .rst_n, .restart(1'b0), .sample_valid, .i0, .u0,
        .cfg_pickup({c[5][23:0], c[4][23:0], c[3][23:0], c[2][23:0]}), .cfg_min_i(c[6][23:0]), .cfg_min_u(c[7][23:0]),
        .cfg_dir_cos(c[8][15:0]), .cfg_dir_sin(c[9][15:0]), .busy, .done, .ready, .over, .polar, .pos, .neg);

    initial begin
        fi = $fopen("build/measure_cfg.txt", "r");
        for (int k = 0; k < 15; k++) if ($fscanf(fi, "%d", c[k]) != 1) $display("FAIL settings file");
        $fclose(fi);
        fi = $fopen("build/measure_in.txt", "r"); fo = $fopen("build/measure_out.txt", "w");
        repeat (3) @(negedge clk);
        rst_n = 1;
        while ($fscanf(fi, "%d %d", a, b) == 2) begin
            @(negedge clk); i0 = a[17:0]; u0 = b[15:0]; sample_valid = 1;
            @(negedge clk); sample_valid = 0;
            while (!done) @(negedge clk);
            $fdisplay(fo, "%0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d", dut.sum_ir, dut.sum_ii, dut.sum_ur, dut.sum_ui,
                      ready, over[0], over[1], over[2], over[3], polar, pos, neg);
        end
        $fclose(fo); $display("DONE"); $finish;
    end
endmodule
