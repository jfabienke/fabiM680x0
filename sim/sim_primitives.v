// Minimal behavioral simulation models for Lattice ECP5 clock/DDR primitives
// used in platforms/base64/fabim68k_top.v. Functional simulation only — no
// setup, hold, or routing skew is modeled here.

`timescale 1ns/1ps

module DCCA (
    input  wire CLKI,
    input  wire CE,
    output wire CLKO
);
    reg enabled = 1'b0;
    always @(negedge CLKI) enabled <= CE;
    assign CLKO = CLKI && enabled;
endmodule

module ODDRX1F (
    input  wire SCLK,
    input  wire RST,
    input  wire D0,
    input  wire D1,
    output wire Q
);
    always @(posedge SCLK or negedge SCLK) begin
        if ({RST, D0, D1} !== 3'b001)
            $fatal(1, "ODDRX1F: expected inverted SDRAM clock configuration (RST=0, D0=0, D1=1)");
    end
    assign Q = ~SCLK;
endmodule
