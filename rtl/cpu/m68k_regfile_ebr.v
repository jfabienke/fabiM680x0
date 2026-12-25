// ===========================================================================
// 0-Cycle-Latency DP16KD EBR 16x32-bit Register File (D0..D7, A0..A6)
// 1 sync write port (3-lane byte/word/long WE -> native DP16KD BE[3:0])
// + 4 synchronous read ports driven by next-cycle register addresses (`r*_nxt`).
// Single 2:1 write-through bypass reuses existing `rf_we_q/be_q/wa_q/wd_q` FFs.
//   - ECP5:        4 x DP16KD (0 TRELLIS_DPR16X4, 0 array LUT4s!)
//   - UltraScale+: 4 x RAMB18E2 (0 SLICEMs!)
// ===========================================================================
module m68k_regfile_port_ebr (
	input  wire        clk,
	input  wire        we,
	input  wire [2:0]  be,      // be[0]=[7:0], be[1]=[15:8], be[2]=[31:16]
	input  wire [3:0]  waddr,
	input  wire [31:0] wdata,
	input  wire [3:0]  raddr_nxt,
	output reg  [31:0] rdata_q
);
	(* no_rw_check *) (* ram_style = "block" *) reg [31:0] mem [0:511];
	integer mi;
	initial begin
		for (mi = 0; mi < 512; mi = mi + 1) mem[mi] = 32'd0;
		rdata_q = 32'd0;
	end
	always @(posedge clk) begin
		rdata_q <= mem[{5'd0, raddr_nxt}];
		if (we) begin
			if (be[0]) mem[{5'd0, waddr}][7:0]   <= wdata[7:0];
			if (be[1]) mem[{5'd0, waddr}][15:8]  <= wdata[15:8];
			if (be[2]) mem[{5'd0, waddr}][23:16] <= wdata[23:16];
			if (be[2]) mem[{5'd0, waddr}][31:24] <= wdata[31:24];
		end
	end
endmodule

module m68k_regfile_ebr #(
`ifdef FABIM68K_FF_RF
	parameter integer USE_EBR_RF = 0
`else
	parameter integer USE_EBR_RF = 1
`endif
) (
	input  wire        clk,
	input  wire        we_q,
	input  wire [2:0]  be_q,
	input  wire [3:0]  waddr_q,
	input  wire [31:0] wdata_q,
	input  wire [31:0] sp_cur,
	input  wire [3:0]  ra_nxt,
	input  wire [3:0]  rb_nxt,
	input  wire [3:0]  rc_nxt,
	input  wire [3:0]  rd_nxt,
	output wire [31:0] da,
	output wire [31:0] db,
	output wire [31:0] dc,
	output wire [31:0] dd
);
	reg [3:0] ra_q, rb_q, rc_q, rd_q;
	reg       rc_sp_q, rd_sp_q;
	initial begin
		ra_q = 4'd0; rb_q = 4'd0; rc_q = 4'd0; rd_q = 4'd0;
		rc_sp_q = 1'b0; rd_sp_q = 1'b0;
	end
	always @(posedge clk) begin
		ra_q    <= ra_nxt;
		rb_q    <= rb_nxt;
		rc_q    <= rc_nxt;
		rd_q    <= rd_nxt;
		rc_sp_q <= (rc_nxt == 4'd15);
		rd_sp_q <= (rd_nxt == 4'd15);
	end

	generate
		if (USE_EBR_RF != 0) begin : g_ebr
			// All 4 DP16KD write ports driven DIRECTLY from registered FFs (zero comb before EBR write!)
			wire [31:0] raw_a, raw_b, raw_c, raw_d;
			m68k_regfile_port_ebr u_pa (.clk(clk), .we(we_q), .be(be_q), .waddr(waddr_q), .wdata(wdata_q), .raddr_nxt(ra_nxt), .rdata_q(raw_a));
			m68k_regfile_port_ebr u_pb (.clk(clk), .we(we_q), .be(be_q), .waddr(waddr_q), .wdata(wdata_q), .raddr_nxt(rb_nxt), .rdata_q(raw_b));
			m68k_regfile_port_ebr u_pc (.clk(clk), .we(we_q), .be(be_q), .waddr(waddr_q), .wdata(wdata_q), .raddr_nxt(rc_nxt), .rdata_q(raw_c));
			m68k_regfile_port_ebr u_pd (.clk(clk), .we(we_q), .be(be_q), .waddr(waddr_q), .wdata(wdata_q), .raddr_nxt(rd_nxt), .rdata_q(raw_d));

			// Stage-1 bypass (same-edge R/W collision on EBR write of W0)
			reg [31:0] b1_wd;
			reg [2:0]  b1_hit_a_l, b1_hit_b_l, b1_hit_c_l, b1_hit_d_l;
			initial begin
				b1_wd = 32'd0;
				b1_hit_a_l = 3'd0; b1_hit_b_l = 3'd0; b1_hit_c_l = 3'd0; b1_hit_d_l = 3'd0;
			end
			always @(posedge clk) begin
				b1_wd      <= wdata_q;
				b1_hit_a_l <= {3{we_q && (ra_nxt == waddr_q)}} & be_q;
				b1_hit_b_l <= {3{we_q && (rb_nxt == waddr_q)}} & be_q;
				b1_hit_c_l <= {3{we_q && (rc_nxt == waddr_q)}} & be_q;
				b1_hit_d_l <= {3{we_q && (rd_nxt == waddr_q)}} & be_q;
			end

			// Stage-0 bypass (W1 in we_q) + A7/SP fold for ports C & D (still ONLY 1 LUT4 after DP16KD Tco!)
			wire [2:0] hit0_a_l = {3{we_q && (ra_q == waddr_q)}} & be_q;
			wire [2:0] hit0_b_l = {3{we_q && (rb_q == waddr_q)}} & be_q;
			wire [2:0] hit0_c_l = {3{we_q && (rc_q == waddr_q)}} & be_q;
			wire [2:0] hit0_d_l = {3{we_q && (rd_q == waddr_q)}} & be_q;

			wire [2:0] byp_a_l = hit0_a_l | b1_hit_a_l;
			wire [2:0] byp_b_l = hit0_b_l | b1_hit_b_l;
			wire [2:0] byp_c_l = hit0_c_l | b1_hit_c_l | {3{rc_sp_q}};
			wire [2:0] byp_d_l = hit0_d_l | b1_hit_d_l | {3{rd_sp_q}};

			wire [31:0] byp_da = {hit0_a_l[2] ? wdata_q[31:16] : b1_wd[31:16], hit0_a_l[1] ? wdata_q[15:8] : b1_wd[15:8], hit0_a_l[0] ? wdata_q[7:0] : b1_wd[7:0]};
			wire [31:0] byp_db = {hit0_b_l[2] ? wdata_q[31:16] : b1_wd[31:16], hit0_b_l[1] ? wdata_q[15:8] : b1_wd[15:8], hit0_b_l[0] ? wdata_q[7:0] : b1_wd[7:0]};
			wire [31:0] byp_dc = rc_sp_q ? sp_cur : {hit0_c_l[2] ? wdata_q[31:16] : b1_wd[31:16], hit0_c_l[1] ? wdata_q[15:8] : b1_wd[15:8], hit0_c_l[0] ? wdata_q[7:0] : b1_wd[7:0]};
			wire [31:0] byp_dd = rd_sp_q ? sp_cur : {hit0_d_l[2] ? wdata_q[31:16] : b1_wd[31:16], hit0_d_l[1] ? wdata_q[15:8] : b1_wd[15:8], hit0_d_l[0] ? wdata_q[7:0] : b1_wd[7:0]};

			assign da = {byp_a_l[2] ? byp_da[31:16] : raw_a[31:16], byp_a_l[1] ? byp_da[15:8] : raw_a[15:8], byp_a_l[0] ? byp_da[7:0] : raw_a[7:0]};
			assign db = {byp_b_l[2] ? byp_db[31:16] : raw_b[31:16], byp_b_l[1] ? byp_db[15:8] : raw_b[15:8], byp_b_l[0] ? byp_db[7:0] : raw_b[7:0]};
			assign dc = {byp_c_l[2] ? byp_dc[31:16] : raw_c[31:16], byp_c_l[1] ? byp_dc[15:8] : raw_c[15:8], byp_c_l[0] ? byp_dc[7:0] : raw_c[7:0]};
			assign dd = {byp_d_l[2] ? byp_dd[31:16] : raw_d[31:16], byp_d_l[1] ? byp_dd[15:8] : raw_d[15:8], byp_d_l[0] ? byp_dd[7:0] : raw_d[7:0]};
		end else begin : g_ff
			// High-Fmax register-array RF (for UltraScale+ / abundant-FF targets):
			// Eliminates BRAM Tcko (1.65 ns) and BRAM ADDR Tsetup (0.45 ns) while
			// preserving exact cycle-accurate read/bypass semantics.
			(* ram_style = "registers" *) reg [31:0] regs [0:15];
			integer ri;
			initial begin
				for (ri = 0; ri < 16; ri = ri + 1) regs[ri] = 32'd0;
			end
			always @(posedge clk) begin
				if (we_q) begin
					if (be_q[0]) regs[waddr_q][7:0]   <= wdata_q[7:0];
					if (be_q[1]) regs[waddr_q][15:8]  <= wdata_q[15:8];
					if (be_q[2]) regs[waddr_q][31:16] <= wdata_q[31:16];
				end
			end

			wire [31:0] raw_a = regs[ra_q];
			wire [31:0] raw_b = regs[rb_q];
			wire [31:0] raw_c = regs[rc_q];
			wire [31:0] raw_d = regs[rd_q];

			wire [2:0] hit0_a_l = {3{we_q && (ra_q == waddr_q)}} & be_q;
			wire [2:0] hit0_b_l = {3{we_q && (rb_q == waddr_q)}} & be_q;
			wire [2:0] hit0_c_l = {3{we_q && (rc_q == waddr_q)}} & be_q;
			wire [2:0] hit0_d_l = {3{we_q && (rd_q == waddr_q)}} & be_q;

			assign da = {hit0_a_l[2] ? wdata_q[31:16] : raw_a[31:16], hit0_a_l[1] ? wdata_q[15:8] : raw_a[15:8], hit0_a_l[0] ? wdata_q[7:0] : raw_a[7:0]};
			assign db = {hit0_b_l[2] ? wdata_q[31:16] : raw_b[31:16], hit0_b_l[1] ? wdata_q[15:8] : raw_b[15:8], hit0_b_l[0] ? wdata_q[7:0] : raw_b[7:0]};
			assign dc = rc_sp_q ? sp_cur : {hit0_c_l[2] ? wdata_q[31:16] : raw_c[31:16], hit0_c_l[1] ? wdata_q[15:8] : raw_c[15:8], hit0_c_l[0] ? wdata_q[7:0] : raw_c[7:0]};
			assign dd = rd_sp_q ? sp_cur : {hit0_d_l[2] ? wdata_q[31:16] : raw_d[31:16], hit0_d_l[1] ? wdata_q[15:8] : raw_d[15:8], hit0_d_l[0] ? wdata_q[7:0] : raw_d[7:0]};
		end
	endgenerate

`ifndef SYNTHESIS
	reg [31:0] _sim_ref [0:15];
	reg [3:0]  _sim_ra, _sim_rb, _sim_rc, _sim_rd;
	integer _si;
	initial begin
		for (_si = 0; _si < 16; _si = _si + 1) _sim_ref[_si] = 32'd0;
		_sim_ra = 4'd0; _sim_rb = 4'd0; _sim_rc = 4'd0; _sim_rd = 4'd0;
	end
	always @(posedge clk) begin
		_sim_ra <= ra_nxt; _sim_rb <= rb_nxt; _sim_rc <= rc_nxt; _sim_rd <= rd_nxt;
		if (we_q) begin
			if (be_q[0]) _sim_ref[waddr_q][7:0]   <= wdata_q[7:0];
			if (be_q[1]) _sim_ref[waddr_q][15:8]  <= wdata_q[15:8];
			if (be_q[2]) _sim_ref[waddr_q][31:16] <= wdata_q[31:16];
		end
	end
	wire _ea_h = we_q && (_sim_ra == waddr_q);
	wire _eb_h = we_q && (_sim_rb == waddr_q);
	wire _ec_h = we_q && (_sim_rc == waddr_q);
	wire _ed_h = we_q && (_sim_rd == waddr_q);
	wire [31:0] _exp_a = {(_ea_h && be_q[2]) ? wdata_q[31:16] : _sim_ref[_sim_ra][31:16], (_ea_h && be_q[1]) ? wdata_q[15:8] : _sim_ref[_sim_ra][15:8], (_ea_h && be_q[0]) ? wdata_q[7:0] : _sim_ref[_sim_ra][7:0]};
	wire [31:0] _exp_b = {(_eb_h && be_q[2]) ? wdata_q[31:16] : _sim_ref[_sim_rb][31:16], (_eb_h && be_q[1]) ? wdata_q[15:8] : _sim_ref[_sim_rb][15:8], (_eb_h && be_q[0]) ? wdata_q[7:0] : _sim_ref[_sim_rb][7:0]};
	wire [31:0] _exp_c = (_sim_rc == 4'd15) ? sp_cur : {(_ec_h && be_q[2]) ? wdata_q[31:16] : _sim_ref[_sim_rc][31:16], (_ec_h && be_q[1]) ? wdata_q[15:8] : _sim_ref[_sim_rc][15:8], (_ec_h && be_q[0]) ? wdata_q[7:0] : _sim_ref[_sim_rc][7:0]};
	wire [31:0] _exp_d = (_sim_rd == 4'd15) ? sp_cur : {(_ed_h && be_q[2]) ? wdata_q[31:16] : _sim_ref[_sim_rd][31:16], (_ed_h && be_q[1]) ? wdata_q[15:8] : _sim_ref[_sim_rd][15:8], (_ed_h && be_q[0]) ? wdata_q[7:0] : _sim_ref[_sim_rd][7:0]};
	always @(negedge clk) begin
		if ($time > 100 && (da !== _exp_a || db !== _exp_b || dc !== _exp_c || dd !== _exp_d)) begin
			$display("FATAL RF_EBR MISMATCH: A=%08x/%08x B=%08x/%08x C=%08x/%08x D=%08x/%08x",
			         da, _exp_a, db, _exp_b, dc, _exp_c, dd, _exp_d);
			$fatal(1);
		end
	end
`endif
endmodule
