// Self-check for rtl/clk_heartbeat.sv.
//
// Cases:
//   1. 12x over 7 MHz reaches lock and the LED blinks (active high).
//   2. 10x does not lock, the LED stays dark (0), phase_err sticks.
//   3. After a good lock, dropping to 8x clears lock.
//
// Timescales are real-ish but short: LOCK_CYCLES and BLINK_HALF are
// overridden so the test finishes in milliseconds of simulated time.

`timescale 1ns/1ps

module tb_clk_heartbeat;
    logic clk_7m;
    logic clk_12x;
    logic clk_i;
    logic led;
    logic lock;
    logic phase_err;
    logic [7:0] ratio;

    int unsigned ratio_div;
    int unsigned errors;

    clk_heartbeat #(
        .LOCK_CYCLES (64),
        .BLINK_HALF  (32)
    ) dut (
        .clk_7m_revc (clk_7m),
        .clk_12x_revc (clk_12x),
        .clk_i (clk_i),
        .led (led),
        .lock (lock),
        .phase_err (phase_err),
        .ratio (ratio)
    );

    // 25 MHz. Independent of the carrier clocks on purpose.
    initial clk_i = 1'b0;
    always #20 clk_i = ~clk_i;

    // 7 MHz-ish. Period 140 ns. The exact PAL period is 140.96 ns.
    // The check is the ratio, not the absolute frequency.
    initial clk_7m = 1'b0;
    always #70 clk_7m = ~clk_7m;

    // 12x of the 7 MHz toggle. Parameterized so a test can break it.
    initial clk_12x = 1'b0;
    initial ratio_div = 12;
    always begin
        #(70.0 / ratio_div) clk_12x = ~clk_12x;
    end

    task automatic wait_clki(input int n);
        repeat (n) @(posedge clk_i);
    endtask

    task automatic expect_lock(input logic want, input string what);
        if (lock !== want) begin
            $display("FAIL %s: lock=%b want=%b ratio=%0d led=%b phase_err=%b",
                     what, lock, want, ratio, led, phase_err);
            errors += 1;
        end else begin
            $display("PASS %s: lock=%b ratio=%0d led=%b", what, lock, ratio, led);
        end
    endtask

    initial begin
        errors = 0;
        ratio_div = 12;

        // Let two 7 MHz edges capture a ratio, then the lock counter.
        wait_clki(200);
        expect_lock(1'b1, "12x locks");
        if (led !== 1'b0 && led !== 1'b1) begin
            $display("FAIL led is x");
            errors += 1;
        end
        if (ratio === 8'bxxxxxxxx || ratio < 8'd11 || ratio > 8'd13) begin
            $display("FAIL ratio %0d not in 11..13", ratio);
            errors += 1;
        end else begin
            $display("PASS ratio %0d in 11..13", ratio);
        end

        // LED must be blinking, so it must assert (1) and also toggle (0).
        begin
            logic saw_high, saw_low;
            saw_high = 1'b0;
            saw_low  = 1'b0;
            repeat (80) begin
                @(posedge clk_i);
                if (led == 1'b1) saw_high = 1'b1;
                if (led == 1'b0) saw_low  = 1'b1;
            end
            if (!saw_high || !saw_low) begin
                $display("FAIL LED did not blink while locked (saw_high=%b saw_low=%b)", saw_high, saw_low);
                errors += 1;
            end else $display("PASS LED asserted and toggled while locked");
        end

        // Break the ratio. 10x is outside 11..13.
        ratio_div = 10;
        wait_clki(200);
        expect_lock(1'b0, "10x does not lock");
        if (led != 1'b0) begin
            $display("FAIL LED not dark when unlocked");
            errors += 1;
        end else $display("PASS LED dark when unlocked");
        if (phase_err != 1'b1) begin
            $display("FAIL phase_err did not stick after a bad period");
            errors += 1;
        end else $display("PASS phase_err sticky");

        // Recover, then drop harder.
        ratio_div = 12;
        wait_clki(400);
        expect_lock(1'b1, "12x re-locks");
        ratio_div = 8;
        wait_clki(200);
        expect_lock(1'b0, "8x drops lock");

        if (errors == 0) begin
            $display("ALL PASS");
            $finish(0);
        end else begin
            $display("%0d FAILURES", errors);
            $fatal(1);
        end
    end

    // 1 ms of sim time is far more than this test needs.
    initial begin
        #1_000_000;
        $display("FAIL timeout");
        $fatal(1);
    end
endmodule
