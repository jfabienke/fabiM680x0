// ===========================================================================
// Silicon-proven 3-stage pipelined 16x16 unsigned -> 32-bit DSP48E2 multiplier
// (AREG=1, BREG=1, MREG=1, PREG=1, OPMODE=9'b000000101, zero cascade)
// ===========================================================================
module m68k_dsp_mul16 (
	input  wire        clk,
	input  wire        ce_in,
	input  wire [15:0] a,
	input  wire [15:0] b,
	output wire [31:0] p
);
`ifdef XILINX_XCUP
	wire [47:0] p48;
	DSP48E2 #(
		.AMULTSEL("A"),
		.BMULTSEL("B"),
		.PREADDINSEL("A"),
		.USE_MULT("MULTIPLY"),
		.USE_SIMD("ONE48"),
		.A_INPUT("DIRECT"),
		.B_INPUT("DIRECT"),
		.AREG(1),
		.ACASCREG(1),
		.BREG(1),
		.BCASCREG(1),
		.MREG(1),
		.PREG(1),
		.CREG(0),
		.DREG(0),
		.ADREG(0),
		.ALUMODEREG(0),
		.INMODEREG(0),
		.OPMODEREG(0),
		.CARRYINREG(0),
		.CARRYINSELREG(0)
	) u_dsp (
		.CLK(clk),
		.A({14'd0, a}),
		.B({2'd0, b}),
		.C(48'd0),
		.D(27'd0),
		.OPMODE(9'b000000101),
		.ALUMODE(4'b0000),
		.INMODE(5'b00000),
		.CARRYINSEL(3'b000),
		.CARRYIN(1'b0),
		.CEA1(1'b1),
		.CEA2(ce_in),
		.CEB1(1'b1),
		.CEB2(ce_in),
		.CEM(1'b1),
		.CEP(1'b1),
		.CEC(1'b0),
		.CED(1'b0),
		.CEAD(1'b0),
		.CEALUMODE(1'b0),
		.CECARRYIN(1'b0),
		.CECTRL(1'b0),
		.CEINMODE(1'b0),
		.RSTA(1'b0),
		.RSTB(1'b0),
		.RSTC(1'b0),
		.RSTD(1'b0),
		.RSTM(1'b0),
		.RSTP(1'b0),
		.RSTALLCARRYIN(1'b0),
		.RSTALUMODE(1'b0),
		.RSTCTRL(1'b0),
		.RSTINMODE(1'b0),
		.P(p48)
	);
	assign p = p48[31:0];
`else
	reg [15:0] a_q, b_q;
	reg [31:0] m_q, p_q;
	initial begin a_q = 16'd0; b_q = 16'd0; m_q = 32'd0; p_q = 32'd0; end
	always @(posedge clk) begin
		if (ce_in) begin
			a_q <= a;
			b_q <= b;
		end
		m_q <= a_q * b_q;
		p_q <= m_q;
	end
	assign p = p_q;
`endif
endmodule
