module cpu68ec030_alu (
	sh_cnt,
	op,
	sz,
	dst_in,
	src_in,
	ccr_in,
	result,
	ccr_out
);
	input wire [5:0] op;
	input wire [1:0] sz;
	input wire [31:0] dst_in;
	input wire [31:0] src_in;
	input wire [4:0] ccr_in;
	output reg [31:0] result;
	output wire [4:0] ccr_out;

	localparam [5:0] ALU_MOVE   = 6'd0;
	localparam [5:0] ALU_ADD    = 6'd1;
	localparam [5:0] ALU_SUB    = 6'd2;
	localparam [5:0] ALU_CMP    = 6'd3;
	localparam [5:0] ALU_ADDX   = 6'd4;
	localparam [5:0] ALU_SUBX   = 6'd5;
	localparam [5:0] ALU_NEG    = 6'd6;
	localparam [5:0] ALU_NEGX   = 6'd7;
	localparam [5:0] ALU_CLR    = 6'd8;
	localparam [5:0] ALU_TST    = 6'd9;
	localparam [5:0] ALU_NOT    = 6'd10;
	localparam [5:0] ALU_AND    = 6'd11;
	localparam [5:0] ALU_OR     = 6'd12;
	localparam [5:0] ALU_EOR    = 6'd13;
	localparam [5:0] ALU_EXT_W  = 6'd14;
	localparam [5:0] ALU_EXT_L  = 6'd15;
	localparam [5:0] ALU_EXTB_L = 6'd16;
	localparam [5:0] ALU_SWAP   = 6'd17;
	localparam [5:0] ALU_ABCD   = 6'd18;
	localparam [5:0] ALU_SBCD   = 6'd19;
	localparam [5:0] ALU_NBCD   = 6'd20;
	localparam [5:0] ALU_ASL    = 6'd21;
	localparam [5:0] ALU_ASR    = 6'd22;
	localparam [5:0] ALU_LSL    = 6'd23;
	localparam [5:0] ALU_LSR    = 6'd24;
	localparam [5:0] ALU_ROL    = 6'd25;
	localparam [5:0] ALU_ROR    = 6'd26;
	localparam [5:0] ALU_ROXL   = 6'd27;
	localparam [5:0] ALU_ROXR   = 6'd28;
	localparam [5:0] ALU_BTST   = 6'd29;
	localparam [5:0] ALU_BCHG   = 6'd30;
	localparam [5:0] ALU_BCLR   = 6'd31;
	localparam [5:0] ALU_BSET   = 6'd32;
	localparam [5:0] ALU_TAS    = 6'd33;

	localparam [1:0] SZ_BYTE = 2'b00;
	localparam [1:0] SZ_WORD = 2'b01;

	wire x_in = ccr_in[4];
	wire n_in = ccr_in[3];
	wire z_in = ccr_in[2];
	wire v_in = ccr_in[1];
	wire c_in = ccr_in[0];

	wire [7:0]  d8  = dst_in[7:0];
	wire [15:0] d16 = dst_in[15:0];
	wire [31:0] d32 = dst_in;
	wire [7:0]  s8  = src_in[7:0];
	wire [31:0] s32 = src_in;
	input wire [5:0] sh_cnt;

	wire is_byte = (sz == SZ_BYTE);
	wire is_word = (sz == SZ_WORD);

	// =========================================================================
	// 1. SINGLE UNIFIED 32-BIT ADD/SUB CORE (tapped at bits 4, 8, 16, 32)
	//    Shared by ADD, ADDX, SUB, CMP, SUBX, NEG, NEGX, ABCD, SBCD, NBCD
	// =========================================================================
	wire is_neg_op = (op == ALU_NEG) || (op == ALU_NEGX) || (op == ALU_NBCD);
	wire is_sub_op = (op == ALU_SUB) || (op == ALU_CMP) || (op == ALU_SUBX) ||
	                 (op == ALU_NEG) || (op == ALU_NEGX) ||
	                 (op == ALU_SBCD) || (op == ALU_NBCD);
	wire use_x_op  = (op == ALU_ADDX) || (op == ALU_SUBX) || (op == ALU_NEGX) ||
	                 (op == ALU_ABCD) || (op == ALU_SBCD) || (op == ALU_NBCD);

	wire [31:0] au_a   = is_neg_op ? 32'd0 : d32;
	wire [31:0] au_b   = is_neg_op ? d32   : s32;
	wire [31:0] au_bx  = is_sub_op ? ~au_b : au_b;
	wire        au_cin = is_sub_op ? ~(use_x_op ? x_in : 1'b0) : (use_x_op ? x_in : 1'b0);

	// Single unbroken 32-bit carry chain (tapped at bits 4, 8, 16 via XOR identity!)
	wire [32:0] au_full = {1'b0, au_a} + {1'b0, au_bx} + {32'd0, au_cin};
	wire [31:0] au_res  = au_full[31:0];
	wire        au_c4   = au_a[4]  ^ au_bx[4]  ^ au_res[4];
	wire        au_c8   = au_a[8]  ^ au_bx[8]  ^ au_res[8];
	wire        au_c16  = au_a[16] ^ au_bx[16] ^ au_res[16];
	wire        au_c32  = au_full[32];

	wire au_cout_sz = is_byte ? au_c8 : (is_word ? au_c16 : au_c32);
	wire au_cf      = is_sub_op ? ~au_cout_sz : au_cout_sz;

	wire au_a_msb = is_byte ? au_a[7]   : (is_word ? au_a[15]   : au_a[31]);
	wire au_b_msb = is_byte ? au_b[7]   : (is_word ? au_b[15]   : au_b[31]);
	wire au_r_msb = is_byte ? au_res[7] : (is_word ? au_res[15] : au_res[31]);
	wire au_vf    = is_sub_op
	                ? ((au_a_msb ^ au_b_msb) & (au_a_msb ^ au_r_msb))
	                : ((~(au_a_msb ^ au_b_msb)) & (au_a_msb ^ au_r_msb));

	// Zero-extra-carry BCD detection + single 8-bit add/sub correction
	wire        lo_ge10    = au_res[3] & (au_res[2] | au_res[1]);
	wire        hi_ge10    = au_res[7] & (au_res[6] | au_res[5]);
	wire        hi_eq9     = au_res[7] & ~au_res[6] & ~au_res[5] & au_res[4];
	wire        abcd_lo_gt = au_c4 | lo_ge10;
	wire        abcd_hi_gt = au_c8 ? ~((&au_res[7:4]) & lo_ge10) : (hi_ge10 | (lo_ge10 & hi_eq9));
	wire [7:0]  bcd_corr   = (op == ALU_ABCD)
	                         ? ((abcd_lo_gt ? 8'h06 : 8'h00) | (abcd_hi_gt ? 8'h60 : 8'h00))
	                         : (((~au_c4) ? 8'h06 : 8'h00) | ((~au_c8) ? 8'h60 : 8'h00));
	wire [7:0]  bcd_bx     = is_sub_op ? ~bcd_corr : bcd_corr;
	wire [8:0]  bcd_adj    = {1'b0, au_res[7:0]} + {1'b0, bcd_bx} + {8'd0, is_sub_op};
	wire [7:0]  bcd_res    = bcd_adj[7:0];
	wire        bcd_cf     = (op == ALU_ABCD)
	                         ? (au_c8 | bcd_adj[8] | abcd_hi_gt)
	                         : ((~au_c8) | (~bcd_adj[8]));
	wire        bcd_vf     = (op == ALU_ABCD)
	                         ? ((~au_res[7]) & bcd_res[7])
	                         : (au_res[7] & (~bcd_res[7]));

	// =========================================================================
	// 2. SINGLE UNIFIED 66->33-BIT RIGHT FUNNEL SHIFTER
	//    Shared by ALL 8 ops (ASL/ASR/LSL/LSR/ROL/ROR/ROXL/ROXR) x 3 sizes!
	// =========================================================================
	reg [3:0] roxl_m9;
	reg [4:0] roxl_m17;
	reg [5:0] roxl_m33;
	always @(*) begin
		case (sh_cnt)
			6'd0: roxl_m9 = 4'd0;
			6'd1: roxl_m9 = 4'd1;
			6'd2: roxl_m9 = 4'd2;
			6'd3: roxl_m9 = 4'd3;
			6'd4: roxl_m9 = 4'd4;
			6'd5: roxl_m9 = 4'd5;
			6'd6: roxl_m9 = 4'd6;
			6'd7: roxl_m9 = 4'd7;
			6'd8: roxl_m9 = 4'd8;
			6'd9: roxl_m9 = 4'd0;
			6'd10: roxl_m9 = 4'd1;
			6'd11: roxl_m9 = 4'd2;
			6'd12: roxl_m9 = 4'd3;
			6'd13: roxl_m9 = 4'd4;
			6'd14: roxl_m9 = 4'd5;
			6'd15: roxl_m9 = 4'd6;
			6'd16: roxl_m9 = 4'd7;
			6'd17: roxl_m9 = 4'd8;
			6'd18: roxl_m9 = 4'd0;
			6'd19: roxl_m9 = 4'd1;
			6'd20: roxl_m9 = 4'd2;
			6'd21: roxl_m9 = 4'd3;
			6'd22: roxl_m9 = 4'd4;
			6'd23: roxl_m9 = 4'd5;
			6'd24: roxl_m9 = 4'd6;
			6'd25: roxl_m9 = 4'd7;
			6'd26: roxl_m9 = 4'd8;
			6'd27: roxl_m9 = 4'd0;
			6'd28: roxl_m9 = 4'd1;
			6'd29: roxl_m9 = 4'd2;
			6'd30: roxl_m9 = 4'd3;
			6'd31: roxl_m9 = 4'd4;
			6'd32: roxl_m9 = 4'd5;
			6'd33: roxl_m9 = 4'd6;
			6'd34: roxl_m9 = 4'd7;
			6'd35: roxl_m9 = 4'd8;
			6'd36: roxl_m9 = 4'd0;
			6'd37: roxl_m9 = 4'd1;
			6'd38: roxl_m9 = 4'd2;
			6'd39: roxl_m9 = 4'd3;
			6'd40: roxl_m9 = 4'd4;
			6'd41: roxl_m9 = 4'd5;
			6'd42: roxl_m9 = 4'd6;
			6'd43: roxl_m9 = 4'd7;
			6'd44: roxl_m9 = 4'd8;
			6'd45: roxl_m9 = 4'd0;
			6'd46: roxl_m9 = 4'd1;
			6'd47: roxl_m9 = 4'd2;
			6'd48: roxl_m9 = 4'd3;
			6'd49: roxl_m9 = 4'd4;
			6'd50: roxl_m9 = 4'd5;
			6'd51: roxl_m9 = 4'd6;
			6'd52: roxl_m9 = 4'd7;
			6'd53: roxl_m9 = 4'd8;
			6'd54: roxl_m9 = 4'd0;
			6'd55: roxl_m9 = 4'd1;
			6'd56: roxl_m9 = 4'd2;
			6'd57: roxl_m9 = 4'd3;
			6'd58: roxl_m9 = 4'd4;
			6'd59: roxl_m9 = 4'd5;
			6'd60: roxl_m9 = 4'd6;
			6'd61: roxl_m9 = 4'd7;
			6'd62: roxl_m9 = 4'd8;
			6'd63: roxl_m9 = 4'd0;
		endcase
		case (sh_cnt)
			6'd0: roxl_m17 = 5'd0;
			6'd1: roxl_m17 = 5'd1;
			6'd2: roxl_m17 = 5'd2;
			6'd3: roxl_m17 = 5'd3;
			6'd4: roxl_m17 = 5'd4;
			6'd5: roxl_m17 = 5'd5;
			6'd6: roxl_m17 = 5'd6;
			6'd7: roxl_m17 = 5'd7;
			6'd8: roxl_m17 = 5'd8;
			6'd9: roxl_m17 = 5'd9;
			6'd10: roxl_m17 = 5'd10;
			6'd11: roxl_m17 = 5'd11;
			6'd12: roxl_m17 = 5'd12;
			6'd13: roxl_m17 = 5'd13;
			6'd14: roxl_m17 = 5'd14;
			6'd15: roxl_m17 = 5'd15;
			6'd16: roxl_m17 = 5'd16;
			6'd17: roxl_m17 = 5'd0;
			6'd18: roxl_m17 = 5'd1;
			6'd19: roxl_m17 = 5'd2;
			6'd20: roxl_m17 = 5'd3;
			6'd21: roxl_m17 = 5'd4;
			6'd22: roxl_m17 = 5'd5;
			6'd23: roxl_m17 = 5'd6;
			6'd24: roxl_m17 = 5'd7;
			6'd25: roxl_m17 = 5'd8;
			6'd26: roxl_m17 = 5'd9;
			6'd27: roxl_m17 = 5'd10;
			6'd28: roxl_m17 = 5'd11;
			6'd29: roxl_m17 = 5'd12;
			6'd30: roxl_m17 = 5'd13;
			6'd31: roxl_m17 = 5'd14;
			6'd32: roxl_m17 = 5'd15;
			6'd33: roxl_m17 = 5'd16;
			6'd34: roxl_m17 = 5'd0;
			6'd35: roxl_m17 = 5'd1;
			6'd36: roxl_m17 = 5'd2;
			6'd37: roxl_m17 = 5'd3;
			6'd38: roxl_m17 = 5'd4;
			6'd39: roxl_m17 = 5'd5;
			6'd40: roxl_m17 = 5'd6;
			6'd41: roxl_m17 = 5'd7;
			6'd42: roxl_m17 = 5'd8;
			6'd43: roxl_m17 = 5'd9;
			6'd44: roxl_m17 = 5'd10;
			6'd45: roxl_m17 = 5'd11;
			6'd46: roxl_m17 = 5'd12;
			6'd47: roxl_m17 = 5'd13;
			6'd48: roxl_m17 = 5'd14;
			6'd49: roxl_m17 = 5'd15;
			6'd50: roxl_m17 = 5'd16;
			6'd51: roxl_m17 = 5'd0;
			6'd52: roxl_m17 = 5'd1;
			6'd53: roxl_m17 = 5'd2;
			6'd54: roxl_m17 = 5'd3;
			6'd55: roxl_m17 = 5'd4;
			6'd56: roxl_m17 = 5'd5;
			6'd57: roxl_m17 = 5'd6;
			6'd58: roxl_m17 = 5'd7;
			6'd59: roxl_m17 = 5'd8;
			6'd60: roxl_m17 = 5'd9;
			6'd61: roxl_m17 = 5'd10;
			6'd62: roxl_m17 = 5'd11;
			6'd63: roxl_m17 = 5'd12;
		endcase
		case (sh_cnt)
			6'd0: roxl_m33 = 6'd0;
			6'd1: roxl_m33 = 6'd1;
			6'd2: roxl_m33 = 6'd2;
			6'd3: roxl_m33 = 6'd3;
			6'd4: roxl_m33 = 6'd4;
			6'd5: roxl_m33 = 6'd5;
			6'd6: roxl_m33 = 6'd6;
			6'd7: roxl_m33 = 6'd7;
			6'd8: roxl_m33 = 6'd8;
			6'd9: roxl_m33 = 6'd9;
			6'd10: roxl_m33 = 6'd10;
			6'd11: roxl_m33 = 6'd11;
			6'd12: roxl_m33 = 6'd12;
			6'd13: roxl_m33 = 6'd13;
			6'd14: roxl_m33 = 6'd14;
			6'd15: roxl_m33 = 6'd15;
			6'd16: roxl_m33 = 6'd16;
			6'd17: roxl_m33 = 6'd17;
			6'd18: roxl_m33 = 6'd18;
			6'd19: roxl_m33 = 6'd19;
			6'd20: roxl_m33 = 6'd20;
			6'd21: roxl_m33 = 6'd21;
			6'd22: roxl_m33 = 6'd22;
			6'd23: roxl_m33 = 6'd23;
			6'd24: roxl_m33 = 6'd24;
			6'd25: roxl_m33 = 6'd25;
			6'd26: roxl_m33 = 6'd26;
			6'd27: roxl_m33 = 6'd27;
			6'd28: roxl_m33 = 6'd28;
			6'd29: roxl_m33 = 6'd29;
			6'd30: roxl_m33 = 6'd30;
			6'd31: roxl_m33 = 6'd31;
			6'd32: roxl_m33 = 6'd32;
			6'd33: roxl_m33 = 6'd0;
			6'd34: roxl_m33 = 6'd1;
			6'd35: roxl_m33 = 6'd2;
			6'd36: roxl_m33 = 6'd3;
			6'd37: roxl_m33 = 6'd4;
			6'd38: roxl_m33 = 6'd5;
			6'd39: roxl_m33 = 6'd6;
			6'd40: roxl_m33 = 6'd7;
			6'd41: roxl_m33 = 6'd8;
			6'd42: roxl_m33 = 6'd9;
			6'd43: roxl_m33 = 6'd10;
			6'd44: roxl_m33 = 6'd11;
			6'd45: roxl_m33 = 6'd12;
			6'd46: roxl_m33 = 6'd13;
			6'd47: roxl_m33 = 6'd14;
			6'd48: roxl_m33 = 6'd15;
			6'd49: roxl_m33 = 6'd16;
			6'd50: roxl_m33 = 6'd17;
			6'd51: roxl_m33 = 6'd18;
			6'd52: roxl_m33 = 6'd19;
			6'd53: roxl_m33 = 6'd20;
			6'd54: roxl_m33 = 6'd21;
			6'd55: roxl_m33 = 6'd22;
			6'd56: roxl_m33 = 6'd23;
			6'd57: roxl_m33 = 6'd24;
			6'd58: roxl_m33 = 6'd25;
			6'd59: roxl_m33 = 6'd26;
			6'd60: roxl_m33 = 6'd27;
			6'd61: roxl_m33 = 6'd28;
			6'd62: roxl_m33 = 6'd29;
			6'd63: roxl_m33 = 6'd30;
		endcase
	end

	wire [5:0] rox_m = is_byte ? {2'b00, roxl_m9} : (is_word ? {1'b0, roxl_m17} : roxl_m33);
	wire [4:0] rot_m = is_byte ? {2'b00, sh_cnt[2:0]} : (is_word ? {1'b0, sh_cnt[3:0]} : sh_cnt[4:0]);

	wire sh_is_left  = (op == ALU_ASL) || (op == ALU_LSL);
	wire sh_is_right = (op == ALU_ASR) || (op == ALU_LSR);
	wire sh_is_rol   = (op == ALU_ROL);
	wire sh_is_ror   = (op == ALU_ROR);
	wire sh_is_roxl  = (op == ALU_ROXL);
	wire sh_is_roxr  = (op == ALU_ROXR);

	wire d_sign = is_byte ? d8[7] : (is_word ? d16[15] : d32[31]);
	wire rfill  = (op == ALU_ASR) ? d_sign : 1'b0;

	wire [5:0] w_bits = is_byte ? 6'd8 : (is_word ? 6'd16 : 6'd32);
	wire       sh_gt_w = (sh_cnt > w_bits);
	wire       sh_ge_w = (sh_cnt >= w_bits);

	reg [65:0] funnel_in;
	reg [5:0]  funnel_sh;

	always @(*) begin
		funnel_in = 66'd0;
		funnel_sh = 6'd0;
		if (sh_is_right) begin
			// Place d_w at [W:1], rfill above [65:W+1], dummy 0 at [0].
			// Shift right by min(sh_cnt, W+1): out[W:1] = result, out[0] = exact C/X!
			if (is_byte) begin
				funnel_in = {{57{rfill}}, d8, 1'b0};
				funnel_sh = (sh_cnt > 6'd8) ? 6'd9 : sh_cnt;
			end else if (is_word) begin
				funnel_in = {{49{rfill}}, d16, 1'b0};
				funnel_sh = (sh_cnt > 6'd16) ? 6'd17 : sh_cnt;
			end else begin
				funnel_in = {{33{rfill}}, d32, 1'b0};
				funnel_sh = (sh_cnt > 6'd32) ? 6'd33 : sh_cnt;
			end
		end else if (sh_is_left) begin
			// Place d_w at [32+W-1 : 32], zeros elsewhere.
			// For 1 <= sh_cnt <= W: shift right by (32 - sh_cnt) -> out[W-1:0] = d_w << c, out[W] = exact C/X!
			if (is_byte)
				funnel_in = {26'd0, d8, 32'd0};
			else if (is_word)
				funnel_in = {18'd0, d16, 32'd0};
			else
				funnel_in = {2'd0, d32, 32'd0};
			funnel_sh = sh_gt_w ? 6'd0 : (6'd32 - sh_cnt);
		end else if (sh_is_rol || sh_is_ror) begin
			// {d_w, d_w} at [2W-1 : 0]: ROR shifts right by rot_m; ROL by (W - rot_m) mod W.
			if (is_byte)
				funnel_in = {50'd0, d8, d8};
			else if (is_word)
				funnel_in = {34'd0, d16, d16};
			else
				funnel_in = {2'd0, d32, d32};
			funnel_sh = sh_is_ror
			            ? {1'b0, rot_m}
			            : ((rot_m == 5'd0) ? 6'd0 : (w_bits - {1'b0, rot_m}));
		end else if (sh_is_roxl) begin
			// ring_l = {x_in, d_w} (W+1 bits) duplicated at [2W+1 : 0]; shift right by (W+1 - rox_m) mod (W+1)
			// -> out[W-1:0] = result, out[W] = exact new X/C!
			if (is_byte)
				funnel_in = {48'd0, x_in, d8, x_in, d8};
			else if (is_word)
				funnel_in = {32'd0, x_in, d16, x_in, d16};
			else
				funnel_in = {x_in, d32, x_in, d32};
			funnel_sh = (rox_m == 6'd0) ? 6'd0 : ((w_bits + 6'd1) - rox_m);
		end else begin
			// ROXR: ring_r = {d_w, x_in} (W+1 bits) duplicated at [2W+1 : 0]; shift right by rox_m
			// -> out[W:1] = result, out[0] = exact new X/C!
			if (is_byte)
				funnel_in = {48'd0, d8, x_in, d8, x_in};
			else if (is_word)
				funnel_in = {32'd0, d16, x_in, d16, x_in};
			else
				funnel_in = {d32, x_in, d32, x_in};
			funnel_sh = rox_m;
		end
	end

	// Explicit 6-stage right barrel shifter (0..33 -> bit 5 shifts by 32)
	wire [65:0] fs5 = funnel_sh[5] ? {32'd0, funnel_in[65:32]} : funnel_in;
	wire [49:0] fs4 = funnel_sh[4] ? fs5[65:16] : fs5[49:0];
	wire [41:0] fs3 = funnel_sh[3] ? fs4[49:8]  : fs4[41:0];
	wire [37:0] fs2 = funnel_sh[2] ? fs3[41:4]  : fs3[37:0];
	wire [35:0] fs1 = funnel_sh[1] ? fs2[37:2]  : fs2[35:0];
	wire [33:0] fout = funnel_sh[0] ? fs1[34:1] : fs1[33:0];

	wire [31:0] sh_res_raw = (sh_is_right || sh_is_roxr) ? fout[32:1] :
	                         (sh_is_left && sh_ge_w)     ? 32'd0      : fout[31:0];
	wire        sh_cf_raw  = (sh_is_right || sh_is_roxr) ? fout[0] :
	                         (sh_is_left && sh_gt_w)     ? 1'b0    :
	                         (sh_is_left || sh_is_roxl)  ? (is_byte ? fout[8] : (is_word ? fout[16] : fout[32])) :
	                         sh_is_rol                   ? fout[0] :
	                                                       (is_byte ? fout[7] : (is_word ? fout[15] : fout[31]));

	// Zero-shifter ASL overflow via 32-bit sign-run CLZ on (d_w ^ {W{sign}})
	wire [31:0] asl_diff = is_byte ? {d8  ^ {8{d8[7]}},   24'd0} :
	                       is_word ? {d16 ^ {16{d16[15]}}, 16'd0} :
	                                 (d32 ^ {32{d32[31]}});
	// Leading zeros of asl_diff[31:0] (in 0..32; asl_diff[31] is always 0, so in 1..32)
	wire [15:0] cz_hi16 = asl_diff[31:16];
	wire        cz_b4   = (cz_hi16 == 16'd0);
	wire [15:0] cz_v16  = cz_b4 ? asl_diff[15:0] : cz_hi16;
	wire        cz_b3   = (cz_v16[15:8] == 8'd0);
	wire [7:0]  cz_v8   = cz_b3 ? cz_v16[7:0] : cz_v16[15:8];
	wire        cz_b2   = (cz_v8[7:4] == 4'd0);
	wire [3:0]  cz_v4   = cz_b2 ? cz_v8[3:0] : cz_v8[7:4];
	wire        cz_b1   = (cz_v4[3:2] == 2'd0);
	wire [1:0]  cz_v2   = cz_b1 ? cz_v4[1:0] : cz_v4[3:2];
	wire        cz_b0   = ~cz_v2[1];
	wire [5:0]  asl_lz  = (asl_diff == 32'd0) ? 6'd32 : {1'b0, cz_b4, cz_b3, cz_b2, cz_b1, cz_b0};

	wire d_nz = is_byte ? (d8 != 8'd0) : (is_word ? (d16 != 16'd0) : (d32 != 32'd0));
	wire asl_ovf = (sh_cnt == 6'd0) ? 1'b0 :
	               sh_ge_w          ? d_nz :
	                                  (asl_lz <= sh_cnt);

	// =========================================================================
	// 3. SINGLE 5->32 ONE-HOT DECODER FOR BIT OPS (BTST/BCHG/BCLR/BSET)
	// =========================================================================
	wire [4:0]  bit_pos  = is_byte ? {2'b00, src_in[2:0]} : src_in[4:0];
	wire [31:0] bit_mask = 32'd1 << bit_pos;
	wire        bit_val  = |(d32 & bit_mask);

	// Shared 32-bit bitwise unit for NOT/AND/OR/EOR/BCHG/BCLR/BSET (1 LUT/bit!)
	wire        logic_use_mask = (op == ALU_BCHG) || (op == ALU_BCLR) || (op == ALU_BSET);
	wire [31:0] logic_b   = logic_use_mask ? bit_mask : s32;
	wire [31:0] logic_res =
		(op == ALU_AND)  ? (d32 &  logic_b) :
		(op == ALU_BCLR) ? (d32 & ~logic_b) :
		(op == ALU_OR || op == ALU_BSET) ? (d32 | logic_b) :
		(op == ALU_NOT)  ? (~d32) :
		                   (d32 ^  logic_b);

	// =========================================================================
	// 4. SHARED RESULT MERGE + SHARED SIZE-AWARE N/Z FLAGS
	// =========================================================================
	reg [31:0] core_res;
	reg        keep_dst;
	reg        full32_res;
	reg        x_o, n_o, z_o, v_o, c_o;
	reg        use_std_nz;
	reg        sticky_z;
	reg [1:0]  nz_sz;

	wire [31:0] merged_res = keep_dst   ? dst_in :
	                         full32_res ? core_res :
	                         is_byte    ? {dst_in[31:8],  core_res[7:0]} :
	                         is_word    ? {dst_in[31:16], core_res[15:0]} :
	                                      core_res;

	// Active bits for N/Z are ALWAYS in core_res directly (no 32-bit nz_val mux needed!)
	wire [31:0] nz_val = core_res;
	wire        nz_b_z = (nz_val[7:0]  == 8'd0);
	wire        nz_w_z = nz_b_z & (nz_val[15:8]  == 8'd0);
	wire        nz_l_z = nz_w_z & (nz_val[31:16] == 16'd0);
	wire        std_n  = (nz_sz == SZ_BYTE) ? nz_val[7]  : (nz_sz == SZ_WORD) ? nz_val[15] : nz_val[31];
	wire        std_z0 = (nz_sz == SZ_BYTE) ? nz_b_z     : (nz_sz == SZ_WORD) ? nz_w_z     : nz_l_z;
	wire        std_z  = sticky_z ? (std_z0 ? z_in : 1'b0) : std_z0;

	always @(*) begin
		core_res   = d32;
		keep_dst   = 1'b0;
		full32_res = 1'b0;
		x_o        = x_in;
		n_o        = n_in;
		z_o        = z_in;
		v_o        = v_in;
		c_o        = c_in;
		use_std_nz = 1'b1;
		sticky_z   = 1'b0;
		nz_sz      = sz;

		case (op)
			ALU_MOVE: begin
				core_res = s32;
				v_o = 1'b0; c_o = 1'b0;
			end
			ALU_CLR: begin
				core_res = 32'd0;
				use_std_nz = 1'b0;
				n_o = 1'b0; z_o = 1'b1; v_o = 1'b0; c_o = 1'b0;
			end
			ALU_TST: begin
				core_res = d32;
				keep_dst = 1'b1;
				v_o = 1'b0; c_o = 1'b0;
			end
			ALU_NOT, ALU_AND, ALU_OR, ALU_EOR: begin
				core_res = logic_res;
				v_o = 1'b0; c_o = 1'b0;
			end
			ALU_ADD, ALU_ADDX: begin
				core_res = au_res;
				c_o = au_cf; x_o = au_cf; v_o = au_vf;
				sticky_z = (op == ALU_ADDX);
			end
			ALU_SUB, ALU_CMP, ALU_SUBX, ALU_NEG, ALU_NEGX: begin
				core_res = au_res;
				keep_dst = (op == ALU_CMP);
				c_o = au_cf;
				if (op != ALU_CMP) x_o = au_cf;
				v_o = au_vf;
				sticky_z = (op == ALU_SUBX) || (op == ALU_NEGX);
			end
			ALU_EXT_W: begin
				core_res = {dst_in[31:16], {8{d8[7]}}, d8};
				full32_res = 1'b1;
				nz_sz = SZ_BYTE;
				v_o = 1'b0; c_o = 1'b0;
			end
			ALU_EXT_L: begin
				core_res = {{16{d16[15]}}, d16};
				full32_res = 1'b1;
				nz_sz = SZ_WORD;
				v_o = 1'b0; c_o = 1'b0;
			end
			ALU_EXTB_L: begin
				core_res = {{24{d8[7]}}, d8};
				full32_res = 1'b1;
				nz_sz = SZ_BYTE;
				v_o = 1'b0; c_o = 1'b0;
			end
			ALU_SWAP: begin
				core_res = {dst_in[15:0], dst_in[31:16]};
				full32_res = 1'b1;
				nz_sz = 2'b10;
				v_o = 1'b0; c_o = 1'b0;
			end
			ALU_ABCD, ALU_SBCD, ALU_NBCD: begin
				core_res = {dst_in[31:8], bcd_res};
				full32_res = 1'b1;
				nz_sz = SZ_BYTE;
				sticky_z = 1'b1;
				c_o = bcd_cf; x_o = bcd_cf; v_o = bcd_vf;
			end
			ALU_ASL, ALU_ASR, ALU_LSL, ALU_LSR, ALU_ROL, ALU_ROR, ALU_ROXL, ALU_ROXR: begin
				if (sh_cnt == 6'd0) begin
					core_res = d32;
					keep_dst = 1'b1;
					v_o = 1'b0;
					c_o = (sh_is_roxl || sh_is_roxr) ? x_in : 1'b0;
				end else begin
					core_res = sh_res_raw;
					c_o = sh_cf_raw;
					if (!sh_is_rol && !sh_is_ror) x_o = sh_cf_raw;
					v_o = (op == ALU_ASL) ? asl_ovf : 1'b0;
				end
			end
			ALU_BTST, ALU_BCHG, ALU_BCLR, ALU_BSET: begin
				use_std_nz = 1'b0;
				full32_res = !is_byte;
				z_o = ~bit_val;
				keep_dst = (op == ALU_BTST);
				core_res = logic_res;
			end
			ALU_TAS: begin
				core_res = d32; // flags from pre-set d8!
				nz_sz = SZ_BYTE;
				v_o = 1'b0; c_o = 1'b0;
			end
			default: begin
				keep_dst = 1'b1;
				use_std_nz = 1'b0;
			end
		endcase

		result = (op == ALU_TAS) ? {dst_in[31:8], (d8 | 8'h80)} : merged_res;
		if (use_std_nz) begin
			n_o = std_n;
			z_o = std_z;
		end
	end

	assign ccr_out = {x_o, n_o, z_o, v_o, c_o};
endmodule
// ===========================================================================
// Silicon-proven 3-stage pipelined 16x16 unsigned -> 32-bit DSP48E2 multiplier
// (AREG=1, BREG=1, MREG=1, PREG=1, OPMODE=9'b000000101, zero cascade)
// ===========================================================================
