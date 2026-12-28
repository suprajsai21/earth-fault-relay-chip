`timescale 1ns/1ps
// Two relays, one at each end of the line, joined by a teleprotection channel with a 20 ms delay.
module tb_relay_pair;
    logic clk = 0, rst_n = 0, valid = 0, ch_ok = 1;
    int   c [2][16];
    int   s [9];
    logic signed [15:0] x [2][4];
    logic [31:0] line [2] = '{default: '0};      // 32 samples = 20 ms
    logic [1:0] trip, tx, busy, alarm;
    int fi, fo, n, tmp;
    always #31.25 clk = ~clk;

    for (genvar g = 0; g < 2; g++) begin : r
        relay_core dut (.clk, .rst_n, .sample_valid(valid), .ia(x[g][0]), .ib(x[g][1]), .ic(x[g][2]), .u0(x[g][3]),
            .rx_permit(line[1-g][31]), .channel_ok(ch_ok), .cfg_enable(c[g][0][0]), .cfg_pott(c[g][1][0]),
            .cfg_pickup({c[g][5][23:0], c[g][4][23:0], c[g][3][23:0], c[g][2][23:0]}),
            .cfg_min_i(c[g][6][23:0]), .cfg_min_u(c[g][7][23:0]), .cfg_dir_cos(c[g][8][15:0]), .cfg_dir_sin(c[g][9][15:0]),
            .cfg_delay({c[g][13][15:0], c[g][12][15:0], c[g][11][15:0], c[g][10][15:0]}), .cfg_reclose(c[g][14][15:0]),
            .busy(busy[g]), .alarm(alarm[g]), .trip(trip[g]), .tx_permit(tx[g]), .cause(), .start());
    end

    initial begin
        fi = $fopen("build/pair_cfg.txt", "r");
        for (int g = 0; g < 2; g++) for (int k = 0; k < 15; k++) begin
            if ($fscanf(fi, "%d", tmp) != 1) $display("FAIL settings file");
            c[g][k] = tmp;
        end
        $fclose(fi);
        fi = $fopen("build/pair_in.txt", "r"); fo = $fopen("build/pair_out.txt", "w");
        repeat (3) @(negedge clk);
        rst_n = 1;
        while (1) begin
            n = $fscanf(fi, "%d %d %d %d %d %d %d %d %d", s[0], s[1], s[2], s[3], s[4], s[5], s[6], s[7], s[8]);
            if (n != 9) break;
            for (int k = 0; k < 8; k++) x[k/4][k%4] = s[k][15:0];
            ch_ok = s[8][0];
            valid = 1; @(negedge clk); valid = 0;
            while (busy != 0) @(negedge clk);
            repeat (2) @(negedge clk);
            $fdisplay(fo, "%0d %0d %0d %0d", trip[0], tx[0], trip[1], tx[1]);
            for (int g = 0; g < 2; g++) line[g] = {line[g][30:0], tx[g]};
        end
        $fclose(fo); $display("DONE"); $finish;
    end
endmodule
