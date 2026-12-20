// Loadable 128 KB Fast RAM System Wrapper + BAR0 Host Loader for fabim68k on Alveo U50C
// Plain Verilog-2005 (appended directly to flattened fabim68k core+cache lines 1..4700).

// ===========================================================================
// 128 KB (16384 x 64-bit) Fast RAM built from 4 x UltraScale+ URAM288_BASE
// Replaces 32 x RAMB36E2 (8x fewer memory blocks, 0 init needed for BAR0 RAM!)
// ===========================================================================
module m68k_fastram_uram128k (
	input  wire        clk,
	input  wire [13:0] idx,
	input  wire [3:0]  be_even,
	input  wire [3:0]  be_odd,
	input  wire [31:0] wdata,
	output wire [31:0] rdata_even,
	output wire [31:0] rdata_odd
);
	wire        is_wr  = (|be_even) | (|be_odd);
	wire [8:0]  bwe_a  = {1'b0, be_odd, be_even};
	wire [71:0] din_a  = {8'd0, wdata, wdata};
	wire [22:0] addr_a = {11'd0, idx[11:0]};
	wire [3:0]  en_vec = 4'b0001 << idx[13:12];

	reg  [1:0]  bank_q;
	initial bank_q = 2'd0;
	always @(posedge clk) bank_q <= idx[13:12];

`ifdef XILINX_XCUP
	wire [71:0] dout_0, dout_1, dout_2, dout_3;
	URAM288_BASE #(
		.BWE_MODE_A("PARITY_INDEPENDENT"), .BWE_MODE_B("PARITY_INDEPENDENT"),
		.OREG_A("FALSE"), .OREG_B("FALSE"),
		.IREG_PRE_A("FALSE"), .IREG_PRE_B("FALSE"),
		.EN_ECC_RD_A("FALSE"), .EN_ECC_RD_B("FALSE"),
		.EN_ECC_WR_A("FALSE"), .EN_ECC_WR_B("FALSE"),
		.OREG_ECC_A("FALSE"), .OREG_ECC_B("FALSE"),
		.RST_MODE_A("SYNC"), .RST_MODE_B("SYNC"),
		.EN_AUTO_SLEEP_MODE("FALSE"), .AUTO_SLEEP_LATENCY(8),
		.USE_EXT_CE_A("FALSE"), .USE_EXT_CE_B("FALSE")
	) u_uram0 (
		.CLK(clk), .SLEEP(1'b0),
		.ADDR_A(addr_a), .DIN_A(din_a), .BWE_A(bwe_a), .EN_A(en_vec[0]), .RDB_WR_A(is_wr),
		.RST_A(1'b0), .OREG_CE_A(1'b1), .OREG_ECC_CE_A(1'b0),
		.INJECT_DBITERR_A(1'b0), .INJECT_SBITERR_A(1'b0), .DOUT_A(dout_0),
		.ADDR_B(23'd0), .DIN_B(72'd0), .BWE_B(9'd0), .EN_B(1'b0), .RDB_WR_B(1'b0),
		.RST_B(1'b0), .OREG_CE_B(1'b0), .OREG_ECC_CE_B(1'b0),
		.INJECT_DBITERR_B(1'b0), .INJECT_SBITERR_B(1'b0)
	);
	URAM288_BASE #(
		.BWE_MODE_A("PARITY_INDEPENDENT"), .BWE_MODE_B("PARITY_INDEPENDENT"),
		.OREG_A("FALSE"), .OREG_B("FALSE"),
		.IREG_PRE_A("FALSE"), .IREG_PRE_B("FALSE"),
		.EN_ECC_RD_A("FALSE"), .EN_ECC_RD_B("FALSE"),
		.EN_ECC_WR_A("FALSE"), .EN_ECC_WR_B("FALSE"),
		.OREG_ECC_A("FALSE"), .OREG_ECC_B("FALSE"),
		.RST_MODE_A("SYNC"), .RST_MODE_B("SYNC"),
		.EN_AUTO_SLEEP_MODE("FALSE"), .AUTO_SLEEP_LATENCY(8),
		.USE_EXT_CE_A("FALSE"), .USE_EXT_CE_B("FALSE")
	) u_uram1 (
		.CLK(clk), .SLEEP(1'b0),
		.ADDR_A(addr_a), .DIN_A(din_a), .BWE_A(bwe_a), .EN_A(en_vec[1]), .RDB_WR_A(is_wr),
		.RST_A(1'b0), .OREG_CE_A(1'b1), .OREG_ECC_CE_A(1'b0),
		.INJECT_DBITERR_A(1'b0), .INJECT_SBITERR_A(1'b0), .DOUT_A(dout_1),
		.ADDR_B(23'd0), .DIN_B(72'd0), .BWE_B(9'd0), .EN_B(1'b0), .RDB_WR_B(1'b0),
		.RST_B(1'b0), .OREG_CE_B(1'b0), .OREG_ECC_CE_B(1'b0),
		.INJECT_DBITERR_B(1'b0), .INJECT_SBITERR_B(1'b0)
	);
	URAM288_BASE #(
		.BWE_MODE_A("PARITY_INDEPENDENT"), .BWE_MODE_B("PARITY_INDEPENDENT"),
		.OREG_A("FALSE"), .OREG_B("FALSE"),
		.IREG_PRE_A("FALSE"), .IREG_PRE_B("FALSE"),
		.EN_ECC_RD_A("FALSE"), .EN_ECC_RD_B("FALSE"),
		.EN_ECC_WR_A("FALSE"), .EN_ECC_WR_B("FALSE"),
		.OREG_ECC_A("FALSE"), .OREG_ECC_B("FALSE"),
		.RST_MODE_A("SYNC"), .RST_MODE_B("SYNC"),
		.EN_AUTO_SLEEP_MODE("FALSE"), .AUTO_SLEEP_LATENCY(8),
		.USE_EXT_CE_A("FALSE"), .USE_EXT_CE_B("FALSE")
	) u_uram2 (
		.CLK(clk), .SLEEP(1'b0),
		.ADDR_A(addr_a), .DIN_A(din_a), .BWE_A(bwe_a), .EN_A(en_vec[2]), .RDB_WR_A(is_wr),
		.RST_A(1'b0), .OREG_CE_A(1'b1), .OREG_ECC_CE_A(1'b0),
		.INJECT_DBITERR_A(1'b0), .INJECT_SBITERR_A(1'b0), .DOUT_A(dout_2),
		.ADDR_B(23'd0), .DIN_B(72'd0), .BWE_B(9'd0), .EN_B(1'b0), .RDB_WR_B(1'b0),
		.RST_B(1'b0), .OREG_CE_B(1'b0), .OREG_ECC_CE_B(1'b0),
		.INJECT_DBITERR_B(1'b0), .INJECT_SBITERR_B(1'b0)
	);
	URAM288_BASE #(
		.BWE_MODE_A("PARITY_INDEPENDENT"), .BWE_MODE_B("PARITY_INDEPENDENT"),
		.OREG_A("FALSE"), .OREG_B("FALSE"),
		.IREG_PRE_A("FALSE"), .IREG_PRE_B("FALSE"),
		.EN_ECC_RD_A("FALSE"), .EN_ECC_RD_B("FALSE"),
		.EN_ECC_WR_A("FALSE"), .EN_ECC_WR_B("FALSE"),
		.OREG_ECC_A("FALSE"), .OREG_ECC_B("FALSE"),
		.RST_MODE_A("SYNC"), .RST_MODE_B("SYNC"),
		.EN_AUTO_SLEEP_MODE("FALSE"), .AUTO_SLEEP_LATENCY(8),
		.USE_EXT_CE_A("FALSE"), .USE_EXT_CE_B("FALSE")
	) u_uram3 (
		.CLK(clk), .SLEEP(1'b0),
		.ADDR_A(addr_a), .DIN_A(din_a), .BWE_A(bwe_a), .EN_A(en_vec[3]), .RDB_WR_A(is_wr),
		.RST_A(1'b0), .OREG_CE_A(1'b1), .OREG_ECC_CE_A(1'b0),
		.INJECT_DBITERR_A(1'b0), .INJECT_SBITERR_A(1'b0), .DOUT_A(dout_3),
		.ADDR_B(23'd0), .DIN_B(72'd0), .BWE_B(9'd0), .EN_B(1'b0), .RDB_WR_B(1'b0),
		.RST_B(1'b0), .OREG_CE_B(1'b0), .OREG_ECC_CE_B(1'b0),
		.INJECT_DBITERR_B(1'b0), .INJECT_SBITERR_B(1'b0)
	);
	wire [63:0] sel_dout = (bank_q == 2'd0) ? dout_0[63:0] :
	                       (bank_q == 2'd1) ? dout_1[63:0] :
	                       (bank_q == 2'd2) ? dout_2[63:0] : dout_3[63:0];
	assign rdata_even = sel_dout[31:0];
	assign rdata_odd  = sel_dout[63:32];
`else
	reg [63:0] mem [0:16383];
	reg [63:0] dout_q;
	integer ui;
	initial begin
		dout_q = 64'd0;
		for (ui = 0; ui < 16384; ui = ui + 1) mem[ui] = 64'd0;
	end
	always @(posedge clk) begin
		if (is_wr) begin
			if (be_even[0]) mem[idx][7:0]   <= wdata[7:0];
			if (be_even[1]) mem[idx][15:8]  <= wdata[15:8];
			if (be_even[2]) mem[idx][23:16] <= wdata[23:16];
			if (be_even[3]) mem[idx][31:24] <= wdata[31:24];
			if (be_odd[0])  mem[idx][39:32] <= wdata[7:0];
			if (be_odd[1])  mem[idx][47:40] <= wdata[15:8];
			if (be_odd[2])  mem[idx][55:48] <= wdata[23:16];
			if (be_odd[3])  mem[idx][63:56] <= wdata[31:24];
		end else begin
			dout_q <= mem[idx];
		end
	end
	assign rdata_even = dout_q[31:0];
	assign rdata_odd  = dout_q[63:32];
`endif
endmodule
