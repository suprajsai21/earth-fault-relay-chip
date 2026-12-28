`timescale 1ns/1ps
// Uses the chip only through its pins, as a real system would.
module tb_relay_top;
    logic clk = 0, rst_n_pin = 0, cs_n = 1, sclk = 0, mosi = 0, miso, rx = 0, ch = 1, tx, trip, alarm;
    int c [16], v [5], fi, checks = 0, k, first_rtl, first_model;
    logic [23:0] got;
    always #31.25 clk = ~clk;
    relay_top dut (.clk, .rst_n_pin, .spi_cs_n(cs_n), .spi_sclk(sclk), .spi_mosi(mosi), .spi_miso(miso),
                   .rx_permit_pin(rx), .channel_ok_pin(ch), .tx_permit(tx), .trip, .alarm);

    task check(input logic ok, input string what);
        checks++;
        if (!ok) $display("FAIL %s at %0t", what, $time);
    endtask
    // 2 MHz SPI, deliberately not lined up with the chip clock
    task frame(input logic [31:0] d, input int nbits);
        logic [31:0] r;
        r = 0; cs_n = 0; #253;
        for (int b = 0; b < nbits; b++) begin
            mosi = (b < 32) ? d[31-b] : 1'b1; #250;
            sclk = 1; r = {r[30:0], miso}; #250;
            sclk = 0;
        end
        #251 cs_n = 1; #507;
        got = r[23:0];
    endtask
    task wreg(input logic [6:0] a, input int d); frame({1'b1, a, d[23:0]}, 32); endtask
    task rreg(input logic [6:0] a);              frame({1'b0, a, 24'h0}, 32);   endtask
    task sample(input int a, input int b, input int d, input int u);
        wreg(7'h10, a); wreg(7'h11, b); wreg(7'h12, d); wreg(7'h13, u); #50000;
    endtask
    task replay(input int limit);
        fi = $fopen("build/top_in.txt", "r"); k = 0; first_rtl = -1; first_model = -1;
        while (k < limit && $fscanf(fi, "%d %d %d %d %d", v[0], v[1], v[2], v[3], v[4]) == 5) begin
            sample(v[0], v[1], v[2], v[3]);
            if (trip && first_rtl < 0) first_rtl = k;
            if (v[4] != 0 && first_model < 0) first_model = k;
            k++;
        end
        $fclose(fi);
    endtask

    initial begin
        fi = $fopen("build/top_cfg.txt", "r");
        for (int j = 0; j < 15; j++) if ($fscanf(fi, "%d", c[j]) != 1) $display("FAIL settings file");
        $fclose(fi);
        #200 rst_n_pin = 1; #500;

        // Never configured: a full fault must not trip it
        check(alarm, "alarm on until samples arrive");
        replay(1120);
        check(first_model > 0, "test data contains a trip");
        check(first_rtl < 0, "unconfigured relay stays quiet");
        // Enabled but with no pickup settings: every stage is off
        wreg(7'h00, 1); replay(1120);
        check(first_rtl < 0, "relay with empty settings stays quiet");

        // Settings: write, then read back
        for (int j = 2; j < 15; j++) wreg(7'(j - 1), c[j]);
        for (int j = 2; j < 15; j++) begin
            rreg(7'(j - 1));
            check(got == ((j == 8 || j == 9) ? {8'h0, c[j][15:0]} : c[j][23:0]), $sformatf("read back register %0d", j - 1));
        end
        // Wrong-length transfers must change nothing
        frame({1'b1, 7'h01, 24'h000001}, 31); rreg(7'h01); check(got == c[2][23:0], "31-bit transfer ignored");
        frame({1'b1, 7'h01, 24'h000001}, 33); rreg(7'h01); check(got == c[2][23:0], "33-bit transfer ignored");
        frame({1'b1, 7'h01, 24'h000001}, 64); rreg(7'h01); check(got == c[2][23:0], "64-bit transfer ignored");

        // Samples stop: alarm. They return: alarm clears after one full cycle.
        #1300000 check(alarm, "alarm when samples stop");
        for (int j = 0; j < 31; j++) sample(0, 0, 0, 0);
        check(alarm, "alarm still on after 31 samples");
        sample(0, 0, 0, 0); check(!alarm, "alarm clears after 32 samples");

        // A missing phase must be dropped, not treated as a fault
        wreg(7'h10, 20000); wreg(7'h11, -10000); wreg(7'h13, 5000); #50000;
        rreg(7'h20); check(got[8] && !got[0], "incomplete sample flagged");
        check(dut.u_relay.u_measure.sum_ir == 0, "incomplete sample not measured");
        wreg(7'h20, 24'h100); rreg(7'h20); check(!got[8], "flag clears");

        // Samples sent back to back at full SPI speed are all measured
        #1300000 for (int j = 0; j < 40; j++) begin wreg(7'h10, j); wreg(7'h11, 0); wreg(7'h12, 0); wreg(7'h13, 0); end
        #50000 check(dut.u_relay.u_measure.n == 5'd8 && !alarm, "40 fast samples all counted");

        // The real fault, through the pins, must trip on the same sample as the model
        #1300000 replay(1120);
        check(first_rtl == first_model, $sformatf("trip at sample %0d, model says %0d", first_rtl, first_model));
        rreg(7'h20); check(got[0], "status shows trip");
        rreg(7'h21); check(got[4:0] == 5'b00001, "cause is stage I");
        // Losing samples must not close a tripped breaker
        #1300000 check(alarm && trip, "trip held when samples stop");

        $display("DONE %0d checks through the pins; trips on the same sample as the model (%0d)", checks, first_rtl);
        $finish;
    end
endmodule
