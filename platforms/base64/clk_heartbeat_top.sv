// Step 1 top. Binds only the three clocks and the heartbeat LED.
//
// Socket, SDRAM, and SD pins are in fpga/base64_revc.lpf so the constraint
// file is complete, and they are not ports of this module. A heartbeat
// bitstream must not drive the 68000 socket. Programming still happens
// with the module out of the Amiga. See docs/02-hardware.md.

module clk_heartbeat_top (
    input  logic clk_7m_revc,
    input  logic clk_12x_revc,
    input  logic clk_i,
    output logic led
);

    logic lock;
    logic phase_err;
    logic [7:0] ratio;

    clk_heartbeat u_hb (
        .clk_7m_revc (clk_7m_revc),
        .clk_12x_revc (clk_12x_revc),
        .clk_i (clk_i),
        .led (led),
        .lock (lock),
        .phase_err (phase_err),
        .ratio (ratio)
    );

endmodule
