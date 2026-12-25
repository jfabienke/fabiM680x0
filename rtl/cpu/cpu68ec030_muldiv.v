module cpu68ec030_muldiv (
	clk,
	reset_n,
	start,
	is_div,
	is_signed,
	is_word,
	is_64bit,
	op_a_lo,
	op_a_hi,
	op_b,
	done,
	div_by_zero,
	overflow,
	res_lo,
	res_hi,
	flag_n,
	flag_z
);
	input wire clk;
	input wire reset_n;
	input wire start;
	input wire is_div;
	input wire is_signed;
	input wire is_word;
	input wire is_64bit;
	input wire [31:0] op_a_lo;
	input wire [31:0] op_a_hi;
	input wire [31:0] op_b;
	output reg done;
	output reg div_by_zero;
	output reg overflow;
	output reg [31:0] res_lo;
	output reg [31:0] res_hi;
	output reg flag_n;
	output reg flag_z;

	reg [1:0] state;
	reg [6:0] step_cnt;
	reg lat_div;
	reg lat_signed;
	reg lat_word;
	reg lat_64;
	reg neg_a;
	reg neg_b;
	reg [31:0] abs_b;
	reg [63:0] acc;
	reg [32:0] rem_acc;
	reg [63:0] quot_acc;
    reg leading_zeroes;

	wire [31:0] eff_a_lo = (is_word ? (is_div ? op_a_lo : (is_signed ? {{16 {op_a_lo[15]}}, op_a_lo[15:0]} : {16'd0, op_a_lo[15:0]})) : op_a_lo);
	wire [31:0] eff_b = (is_word ? (is_signed ? {{16 {op_b[15]}}, op_b[15:0]} : {16'd0, op_b[15:0]}) : op_b);
	wire [63:0] div_full_a = (!is_word && is_64bit ? {op_a_hi, op_a_lo} : (is_signed ? {{32 {eff_a_lo[31]}}, eff_a_lo} : {32'd0, eff_a_lo}));
	wire start_neg_a = is_signed && (is_div ? div_full_a[63] : eff_a_lo[31]);
	wire start_neg_b = is_signed && eff_b[31];

	// Single shared 64-bit adder/negator across state 0 (abs_a64/32), state 1 (dsp_prod64), state 3 (signed_prod/quot)!
	wire [31:0] p_ll, p_lh, p_hl, p_hh;
	wire [32:0] dsp_mid_sum = {1'b0, p_lh} + {1'b0, p_hl};
	wire prod_neg = lat_signed && (neg_a ^ neg_b);
	wire quot_neg = prod_neg;

	reg [63:0] add64_a, add64_b;
	reg        add64_cin;
	always @(*) begin
		if (state == 2'd1) begin
			add64_a   = {p_hh, p_ll};
			add64_b   = {15'd0, dsp_mid_sum, 16'd0};
			add64_cin = 1'b0;
		end else if (state == 2'd0) begin
			add64_a   = 64'd0;
			add64_b   = start_neg_a ? ~div_full_a : div_full_a;
			add64_cin = start_neg_a;
		end else begin
			add64_a   = 64'd0;
			add64_b   = prod_neg ? ~(lat_div ? quot_acc : acc) : (lat_div ? quot_acc : acc);
			add64_cin = prod_neg;
		end
	end
	wire [63:0] add64_out = add64_a + add64_b + {63'd0, add64_cin};
	wire [63:0] start_abs_a64 = add64_out;
	wire [31:0] start_abs_a32 = add64_out[31:0];
	wire [63:0] dsp_prod64    = add64_out;
	wire [63:0] signed_prod   = add64_out;
	wire [63:0] signed_quot   = add64_out;

	// Single shared 32-bit negator across state 0 (abs_b) and state 3 (signed_rem)!
	wire        neg32_do  = (state == 2'd0) ? start_neg_b : (lat_signed && neg_a);
	wire [31:0] neg32_in  = (state == 2'd0) ? eff_b : rem_acc[31:0];
	wire [31:0] neg32_out = neg32_do ? (32'd0 - neg32_in) : neg32_in;
	wire [31:0] start_abs_b32 = neg32_out;
	wire [31:0] signed_rem    = neg32_out;

	// 4x parallel DSP 16x16 unsigned partial products (32x32 -> 64b in 3 pipeline cycles!)
	wire dsp_launch = (state == 2'd0) && start && !is_div;
	m68k_dsp_mul16 u_dsp_ll (.clk(clk), .ce_in(dsp_launch), .a(start_abs_a32[15:0]),  .b(start_abs_b32[15:0]),  .p(p_ll));
	m68k_dsp_mul16 u_dsp_lh (.clk(clk), .ce_in(dsp_launch), .a(start_abs_a32[15:0]),  .b(start_abs_b32[31:16]), .p(p_lh));
	m68k_dsp_mul16 u_dsp_hl (.clk(clk), .ce_in(dsp_launch), .a(start_abs_a32[31:16]), .b(start_abs_b32[15:0]),  .p(p_hl));
	m68k_dsp_mul16 u_dsp_hh (.clk(clk), .ce_in(dsp_launch), .a(start_abs_a32[31:16]), .b(start_abs_b32[31:16]), .p(p_hh));

	wire [32:0] div_shifted = {rem_acc[31:0], acc[63]};
	wire [33:0] div_sub = {1'b0, div_shifted} - {2'b00, abs_b};
	wire div_ge = ~div_sub[33];

	// Zero-carry OR-reduction quotient overflow detection (replaces 4x 64-bit comparators!)
	wire q_hi48_nz = |quot_acc[63:16];
	wire q_hi32_nz = |quot_acc[63:32];
	wire q_ovf_sw  = q_hi48_nz || (quot_acc[15] && (!quot_neg || (|quot_acc[14:0])));
	wire q_ovf_sl  = q_hi32_nz || (quot_acc[31] && (!quot_neg || (|quot_acc[30:0])));

	always @(posedge clk or negedge reset_n)
		if (!reset_n) begin
			state <= 2'd0;
			step_cnt <= 7'd0;
			done <= 1'b0;
			div_by_zero <= 1'b0;
			overflow <= 1'b0;
			res_lo <= 32'd0;
			res_hi <= 32'd0;
			flag_n <= 1'b0;
			flag_z <= 1'b0;
			lat_div <= 1'b0;
			lat_signed <= 1'b0;
			lat_word <= 1'b0;
			lat_64 <= 1'b0;
			neg_a <= 1'b0;
			neg_b <= 1'b0;
			abs_b <= 32'd0;
			acc <= 64'd0;
			rem_acc <= 33'd0;
			quot_acc <= 64'd0;
		end
		else begin
			done <= 1'b0;
			div_by_zero <= 1'b0;
			case (state)
				2'd0:
					if (start) begin
						lat_div <= is_div;
						lat_signed <= is_signed;
						lat_word <= is_word;
						lat_64 <= is_64bit;
						neg_a <= start_neg_a;
						neg_b <= start_neg_b;
						abs_b <= start_abs_b32;
						overflow <= 1'b0;
						if (is_div && (eff_b == 32'd0)) begin
							done <= 1'b1;
							div_by_zero <= 1'b1;
						end
						else if (is_div) begin
							leading_zeroes <= 1'b1;
                            acc <= start_abs_a64;
							rem_acc <= 33'd0;
							quot_acc <= 64'd0;
							step_cnt <= 7'd0;
							state <= 2'd2;
						end
						else begin
							step_cnt <= 7'd0;
							state <= 2'd1;
						end
					end
				2'd1: begin
					if (step_cnt == 7'd2) begin
						acc <= dsp_prod64;
						state <= 2'd3;
					end else
						step_cnt <= step_cnt + 7'd1;
				end
				2'd2: if (leading_zeroes && step_cnt < 48 && acc[63:48] == 0) begin
                    // The divisor is nonzero. While the prefix is zero,
                    // each skipped step leaves quotient and remainder zero.
                    acc <= {acc[47:0], 16'd0};
                    step_cnt <= step_cnt + 7'd16;
                end else if (leading_zeroes && step_cnt == 48 && acc[63:52] < abs_b) begin
                    // The preceding 48 dividend bits were zero. No prefix
                    // of this next group can produce a quotient bit.
                    rem_acc <= {21'd0, acc[63:52]};
                    acc <= {acc[51:48], 60'd0};
                    step_cnt <= 7'd60;
                    leading_zeroes <= 1'b0;
                end else begin
                    leading_zeroes <= 1'b0;
                    acc <= {acc[62:0], 1'b0};
					rem_acc <= (div_ge ? div_sub[32:0] : div_shifted);
					quot_acc <= {quot_acc[62:0], div_ge};
					if (step_cnt == 7'd63)
						state <= 2'd3;
					else
						step_cnt <= step_cnt + 7'd1;
				end
				2'd3: begin
					done <= 1'b1;
					state <= 2'd0;
					if (!lat_div) begin
						res_lo <= signed_prod[31:0];
						res_hi <= signed_prod[63:32];
						if (lat_word) begin
							overflow <= 1'b0;
							flag_n <= signed_prod[31];
							flag_z <= signed_prod[31:0] == 32'd0;
						end
						else if (lat_64) begin
							overflow <= 1'b0;
							flag_n <= signed_prod[63];
							flag_z <= signed_prod == 64'd0;
						end
						else begin
							flag_n <= signed_prod[31];
							flag_z <= signed_prod[31:0] == 32'd0;
							if (lat_signed)
								overflow <= signed_prod[63:32] != {32 {signed_prod[31]}};
							else
								overflow <= signed_prod[63:32] != 32'd0;
						end
					end
					else if (lat_word) begin
						if (!lat_signed ? q_hi48_nz : q_ovf_sw)
							overflow <= 1'b1;
						else begin
							overflow <= 1'b0;
							res_lo <= {signed_rem[15:0], signed_quot[15:0]};
							flag_n <= signed_quot[15];
							flag_z <= signed_quot[15:0] == 16'd0;
						end
					end
					else begin
						if (!lat_signed ? q_hi32_nz : q_ovf_sl)
							overflow <= 1'b1;
						else begin
							overflow <= 1'b0;
							res_lo <= signed_quot[31:0];
							res_hi <= signed_rem;
							flag_n <= signed_quot[31];
							flag_z <= signed_quot[31:0] == 32'd0;
						end
					end
				end
			endcase
		end
endmodule


// ===========================================================================
// 0-Cycle-Latency DP16KD EBR 16x32-bit Register File (D0..D7, A0..A6)
// 1 sync write port (3-lane byte/word/long WE -> native DP16KD BE[3:0])
// + 4 synchronous read ports driven by next-cycle register addresses (`r*_nxt`).
// Single 2:1 write-through bypass reuses existing `rf_we_q/be_q/wa_q/wd_q` FFs.
//   - ECP5:        4 x DP16KD (0 TRELLIS_DPR16X4, 0 array LUT4s!)
//   - UltraScale+: 4 x RAMB18E2 (0 SLICEMs!)
// ===========================================================================
