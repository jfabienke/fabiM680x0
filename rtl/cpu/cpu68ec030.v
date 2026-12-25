`ifdef FABIM68K_KEEP_BARRIERS
`define FABI_KEEP (* keep = "true" *)
`else
`define FABI_KEEP
`endif

module cpu68ec030 (
	clk,
	cpu_reset_n,
	slave_reset_i,
	compat_68000_frame,
	cpu_ipl_level,
	req_valid,
	req_ready,
	req_write,
	req_rmw,
	req_size,
	req_addr,
	req_wdata,
	req_fc,
	req_iack_level,
	resp_valid,
	resp_rdata,
	resp_berr,
	resp_tas_trap,
	resp_iack_vector,
	cpu_double_bus_fault,
	cpu_reset_instr,
	halted_o,
	cacr_o,
	caar_o,
	icache_clear_all,
	icache_clear_entry,
	dcache_clear_all,
	dcache_clear_entry,
	if_pc_o,
	if_w_hit_i,
	if_l_hit_i,
	if_word_i,
	if_long_i,
	if_hit_consume_o,
	if_hit_pc_o,
	dlb_fast_hit_i,
	dlb_fast_rdata_i,
	if_set_nxt_o,
	req_set_nxt_o,
	req_valid_nxt_o,
	ext_hit_o,
	dbg_pc_o
);
	output wire ext_hit_o;
	output wire [31:0] dbg_pc_o;
	output wire [2:0] req_fc;
	output wire [31:0] req_wdata;
	output wire [31:0] req_addr;
	output wire [1:0] req_size;
	output wire req_rmw;
	output wire req_write;
	input wire req_ready;
	output wire req_valid;
	reg _sv2v_0;
	parameter [31:0] RESET_OP_WAIT_CYCLES = 16;
	input wire clk;
	input wire cpu_reset_n;
	input wire slave_reset_i;
	input wire compat_68000_frame;
	input wire [2:0] cpu_ipl_level;
	reg core_valid;
	wire core_ready;
	reg core_write;
	reg core_rmw;
	reg [1:0] core_size;
	reg [31:0] core_addr;
	reg [31:0] core_wdata;
	reg [2:0] core_fc;
	output reg [2:0] req_iack_level;
	input wire resp_valid;
	input wire [31:0] resp_rdata;
	input wire resp_berr;
	input wire resp_tas_trap;
	input wire [7:0] resp_iack_vector;
	output reg cpu_double_bus_fault;
	output reg cpu_reset_instr;
	output wire halted_o;
	output wire [31:0] cacr_o;
	output wire [31:0] caar_o;
	output reg icache_clear_all;
	output reg icache_clear_entry;
	output reg dcache_clear_all;
	output reg dcache_clear_entry;
	output wire [31:0] if_pc_o;
	input  wire        if_w_hit_i;
	input  wire        if_l_hit_i;
	input  wire [15:0] if_word_i;
	input  wire [66:0] if_long_i;
	output reg         if_hit_consume_o;
	output reg  [31:0] if_hit_pc_o;
	input  wire        dlb_fast_hit_i;
	input  wire [31:0] dlb_fast_rdata_i;
	output wire [8:0]  if_set_nxt_o;
	output wire [8:0]  req_set_nxt_o;
	output wire        req_valid_nxt_o;
	reg [6:0] state;
	reg [6:0] bus_ret_state;
	reg [6:0] ea_ret_state;
	// Architectural D0..D7 & A0..A6 stored in UltraScale+ SLICEM RAM32M16 LUT RAM
	reg        rf_wb2_pending;
	reg [3:0]  rf_wb2_addr;
	reg [2:0]  rf_wb2_be;
	reg [31:0] rf_wb2_data;
	reg [3:0]  rf_rst_cnt;
	reg        rf_we_q;
	reg [2:0]  rf_be_q;
	reg [3:0]  rf_wa_q;
	reg [31:0] rf_wd_q;
	wire [31:0] rf_da, rf_db, rf_dc, rf_dd;
	reg [31:0] usp;
	reg [31:0] isp;
	reg [31:0] msp;
	reg [31:0] pc;
	reg predicted;
    reg [31:0] predicted_pc;
    wire predict_now;
    assign if_pc_o = predicted ? predicted_pc : pc;
	reg [31:0] op_pc;
	reg sr_t1;
	reg sr_t0;
	reg sr_s;
	reg sr_m;
	wire [31:0] sp_cur = (!sr_s ? usp : (sr_m ? msp : isp));
	reg [2:0] sr_ipl;
	reg [4:0] ccr;
	reg [31:0] vbr;
	reg [31:0] cacr;
	reg [31:0] caar;
	reg [2:0] sfc;
	reg [2:0] dfc;
	wire [15:0] sr_word = {sr_t1, sr_t0, sr_s, sr_m, 1'b0, sr_ipl, 3'b000, ccr};
	wire [2:0] fc_prog = {sr_s, 2'b10};
	wire [2:0] fc_data = {sr_s, 2'b01};
	assign cacr_o = cacr;
	assign caar_o = caar;
	assign halted_o = state == 7'd95;
	reg [2:0] ipl_prev;
	reg nmi_pending;
	reg [2:0] irq_ack_lvl;
	wire irq_take = nmi_pending || ((cpu_ipl_level > sr_ipl) && (cpu_ipl_level != 3'd0));
	reg trace_t1_start;
	reg trace_t0_start;
	reg flow_changed;
	reg [15:0] ir;
	reg [31:0] bus_rdata;
	reg [7:0] bus_iack_vec;
	reg [2:0] ea_mode;
	reg [2:0] ea_reg;
	reg [1:0] ea_sz;
	reg ea_do_read;
	reg ea_rmw;
	reg ea_use_sfc;
	reg ea_defer_an;
	reg ea_is_mem;
	reg ea_is_pcrel;
	reg [31:0] ea_addr;
	reg [31:0] ea_val;
	reg [31:0] ea_ext_pc;
	reg [31:0] f_base;
	reg [31:0] f_idx;
	reg [31:0] f_bd;
	reg [31:0] f_od;
	reg [1:0] f_bd_sz;
	reg [2:0] f_iis;
	reg f_is;
	reg [5:0] exec_alu_op;
	reg [1:0] exec_sz;
	reg [31:0] src_val;
	reg [31:0] dst_val;
	reg [31:0] aux_val;
	reg [15:0] ext_w0;
	reg alu_to_dn;
	reg alu_no_wb;
	reg alu_src_sext16;
	reg alu_keep_ccr;
	reg [2:0] op_rx;
	reg [2:0] op_ry;
	reg [4:0] step_idx;
	reg [15:0] movem_mask;
	reg [31:0] movem_init_an;
	reg [9:0] rst_wait_cnt;
	reg [11:0] exc_vec_off;
	reg [3:0] exc_fmt;
	reg [15:0] exc_saved_sr;
	reg [15:0] exc_ssw;
	reg [31:0] exc_pc_val;
	reg [31:0] exc_extra_addr;
	reg exc_is_irq;
	reg in_berr_or_rst_frame;
	reg [5:0] alu_op_in;
	reg [1:0] alu_sz_in;
	reg [31:0] alu_dst_in;
	reg [31:0] alu_src_in;
	wire [31:0] alu_res_out;
	wire [4:0] alu_ccr_out;
    // State 62 uses CMP on ea_val and src_val. Keep the ALU for all architectural flags.
    wire cas_match = (exec_sz == 2'b00) ? (ea_val[7:0] == src_val[7:0]) :
                     (exec_sz == 2'b01) ? (ea_val[15:0] == src_val[15:0]) :
                                          (ea_val == src_val);
	    // The issue states isolate the EBR output selectors from the integer ALU.
    // Only the corresponding execute states can publish results or issue writes.
    localparam [6:0] EX_DN = 101, EX_EA = 102, CAS_ISSUE = 103, EX_MEM = 104;
    // Only instructions with Dn destinations and no memory side effects may
    // enter EX together. The original decode handles all other instructions.
    localparam [6:0] EX_DRAIN = 105;
    function hot_opcode(input [15:0] op);
        begin
            case (op[15:12])
                4'h1, 4'h2, 4'h3: hot_opcode = op[8:6] == 0 && op[5:3] == 0; // MOVE Dn,Dm
                4'h4: hot_opcode = op[5:3] == 0 &&
                    ((op[7:6] != 3 && (op[11:8] == 2 || op[11:8] == 4 || op[11:8] == 6)) ||
                     (op[11:8] == 8 && op[7:6] != 0) || op[11:6] == 6'b100111);
                4'h7: hot_opcode = !op[8];  // MOVEQ
                4'h5, 4'hb: hot_opcode = op[7:6] != 3 && op[5:3] == 0; // quick, CMP, EOR
                4'h8, 4'h9, 4'hc, 4'hd:
                    hot_opcode = !op[8] && op[7:6] != 3 && op[5:3] == 0;
                4'he: hot_opcode = op[7:6] != 3; // register shifts and rotates
                default: hot_opcode = 0;
            endcase
        end
    endfunction

    reg ex_pending, ex_cmp;
    reg [2:0] ex_reg;
    reg pending_load;
    reg [15:0] mem_word;
    wire mem_issue;
    wire fast_miss = state == 6 && core_ready && !dlb_fast_hit_i;
    wire [15:0] id_word = pending_load ? mem_word : bus_rdata[15:0];
    wire [8:0] opcode_hints;
    wire [3:0] id_class = id_word[15:12];
    wire id_moveq = id_class == 7;
    wire id_move = id_class < 4;
    wire id_quick = id_class == 5;
    wire id_unary = id_class == 4;
    wire [5:0] unary_op = id_word[11:8] == 2 ? 6'd8 :
                          id_word[11:8] == 4 ? 6'd6 :
                          id_word[11:8] == 6 ? 6'd10 :
                          id_word[8] ? 6'd16 : id_word[7:6] == 1 ? 6'd17 :
                          id_word[7:6] == 2 ? 6'd14 : 6'd15;
    wire id_cmp = id_class == 4'hb && !id_word[8];
    wire id_eor = id_class == 4'hb && id_word[8];
    wire id_shift = id_class == 4'he;
    wire [2:0] id_reg = (id_unary || id_quick || id_shift || id_eor) ? id_word[2:0] : id_word[11:9];
    wire [1:0] id_size = id_unary && id_word[11] ?
                         (id_word[7:6] == 2 ? 2'd1 : 2'd2) : id_moveq ? 2'd2 :
                         id_move ? (id_class == 1 ? 2'd0 : id_class == 3 ? 2'd1 : 2'd2) :
                         id_word[7:6];
    wire [31:0] id_imm = id_moveq ? {{24{id_word[7]}}, id_word[7:0]} :
                         id_word[11:9] == 0 ? 32'd8 : {29'd0, id_word[11:9]};
    wire [5:0] shift_op = (id_word[4:3] == 0 ? 6'd21 : id_word[4:3] == 1 ? 6'd23 :
                           id_word[4:3] == 2 ? 6'd27 : 6'd25) + {5'd0, !id_word[8]};
    wire [5:0] id_op = id_moveq || id_move ? 6'd0 :
                       id_unary ? unary_op : id_shift ? shift_op : id_eor ? 6'd13 :
                       id_quick ? (id_word[8] ? 6'd2 : 6'd1) :
                       id_class == 4'h8 ? 6'd12 : id_class == 4'h9 ? 6'd2 :
                       id_cmp ? 6'd3 : id_class == 4'hc ? 6'd11 : 6'd1;
    // The aligned I-cache longword already contains the following opcode.
    // A hit on just the first word remains usable, but cannot form a pair.
    reg [15:0] ahead_word, second_word;
    reg ahead_pair, ahead_valid, second_valid, ahead_address;
    // Neither (An) reads nor d16 LEA uses a Dn operand or writes a
    // register on entry. They can start while EX commits its Dn and flags.
    function address_only(input [15:0] op);
        begin
            address_only = op == 16'h4e75 ||
                           (op[5:3] == 0 && op[7:6] != 3 &&
                            (op[15:8] == 8'h00 || op[15:8] == 8'h02 || op[15:8] == 8'h04 ||
                             op[15:8] == 8'h06 || op[15:8] == 8'h0a || op[15:8] == 8'h0c)) ||
                           ((op[15:12] == 1 || op[15:12] == 2 || op[15:12] == 3) &&
                            (op[5:3] == 2 || op[5:3] == 5) && (op[8:6] == 0 || (op[8:6] == 1 && op[15:12] != 1))) ||
                           ((op & 16'hf1f8) == 16'h41e8);
        end
    endfunction
    always @(posedge clk) begin
        ahead_address <= address_only(if_long_i[15:0]);
        second_word <= if_long_i[47:32];
        second_valid <= if_long_i[48];
    end
    wire pair_address = ahead_valid && ahead_address;
    wire [31:0] extension_long = ahead_valid && second_valid ?
                                 {ahead_word, second_word} : if_long_i[31:0];
`ifndef SYNTHESIS
    always @(posedge clk) begin
        if (cpu_reset_n && ahead_valid && second_valid && if_l_hit_i &&
            extension_long !== if_long_i[31:0])
            $fatal(1, "Stale queued extension at PC %h", pc);
        if (cpu_reset_n && ex_pending && state == 4 && !hot_opcode(id_word) && !address_only(id_word))
            $fatal(1, "Invalid address overlap at PC %h", pc);
    end
`endif

    always @(posedge clk) begin
        ahead_word <= if_long_i[15:0];
        ahead_pair <= hot_opcode(if_long_i[15:0]);
    end
    // The token lasts one cycle. The cache's live hit check still gates
    // consumption and covers SMC snoops, fills, and invalidation. Redirects
    // and exceptions cannot reuse a word from an earlier fetch.
    wire issue_pair = ahead_valid && ahead_pair;
    wire [15:0] fetch_word = ahead_valid ? ahead_word : if_word_i;
    reg [15:0] third_word;
    reg third_valid;
    always @(posedge clk) begin
        third_word <= 16'd0;
        third_valid <= 1'b0;
    end
    wire ext_cmpi = opcode_hints[5];
    wire ext_cmpa = opcode_hints[6];
    wire ext_lea = (id_word & 16'hf1f8) == 16'h41e8;
    wire wide_ext = opcode_hints[7];
    wire cc_bus_ok;
    // Exclude BRA, BSR, short and long branches, and a pending load.
    wire fallthrough = !pending_load && id_word[15:12] == 6 && |id_word[11:9] &&
                       id_word[7:0] == 0 && !cc_bus_ok;
    wire can_dispatch = state == 4 && !predicted && !ex_pending && !irq_take &&
                    !trace_t1_start && !trace_t0_start &&
                    (ext_cmpi || ext_cmpa || ext_lea || fallthrough);
    // The queue and ROM outputs are registered. Cache permission
    // controls commit only. A preview never authorizes a request or write.
    wire short_preview = can_dispatch && !wide_ext && ahead_valid && second_valid;
    wire short_dispatch = short_preview && if_long_i[49];
    wire long_dispatch = can_dispatch && wide_ext && if_long_i[48];
    wire wide_preview = can_dispatch && wide_ext && if_long_i[50];
    wire dispatch = short_dispatch || long_dispatch;
    // Every consumed word is in the line validated on the previous edge.
    // The live snoop and maintenance check is still mandatory.
    wire test_reply;
    wire reply_preview, stale_reply;
    wire [15:0] following_op = reply_preview ? if_long_i[15:0] : !can_dispatch ? fetch_word : wide_ext ? if_long_i[47:32] : second_word;
    wire [31:0] following_pc = reply_preview ? pc + 32'd2 : !can_dispatch ? if_pc_o :
        {pc[31:4], pc[3:1] + (wide_ext ? 3'd2 : 3'd1), 1'b0};


    // Keep an isolated MOVE on the single-cycle path. Eligibility does not
    // depend on the next cache hit or its instruction bits.
    wire id_eligible = opcode_hints[0];
    // Keep EX pairs on their byte forwarding path. An isolated CMP, CMPA
    // or TST can update flags in ID with no register write or EX drain.
    wire test_reg = opcode_hints[1];
    wire cmp_addr = opcode_hints[2];
    wire cmp_data = opcode_hints[3];
    wire direct_flags = state == 4 && !ex_pending && (test_reg || cmp_addr || cmp_data);
    wire [31:0] flag_rhs = id_word[3] ? rf_dc : rf_db;
    wire [31:0] immediate_rhs = wide_ext ? if_long_i[31:0] :
                                {{16{ahead_word[15]}}, ahead_word};
    wire [31:0] cmp_rhs = (ext_cmpi || ext_cmpa) ? immediate_rhs : cmp_addr && !id_word[8] ? {{16{flag_rhs[15]}}, flag_rhs[15:0]} : flag_rhs;
    wire [31:0] cmp_lhs = ext_cmpi ? rf_db : (cmp_addr || ext_cmpa) ? rf_dd : rf_da;
    wire [32:0] difference = {1'b0, cmp_lhs} - {1'b0, cmp_rhs};
    wire [31:0] flag_result = test_reg ? flag_rhs : difference[31:0];
    wire narrow8 = id_word[7:6] == 0;
    wire narrow16 = id_word[7:6] == 1;
    wire flag_n = narrow8 ? flag_result[7] : narrow16 ? flag_result[15] : flag_result[31];
    wire flag_z = narrow8 ? !(|flag_result[7:0]) :
                  narrow16 ? !(|flag_result[15:0]) : !(|flag_result);
    wire lhs_n = narrow8 ? cmp_lhs[7] : narrow16 ? cmp_lhs[15] : cmp_lhs[31];
    wire rhs_n = narrow8 ? cmp_rhs[7] : narrow16 ? cmp_rhs[15] : cmp_rhs[31];
    wire flag_v = !test_reg && (lhs_n != rhs_n) && (lhs_n != flag_n);
    wire flag_c = !test_reg && ((lhs_n == rhs_n) ? flag_n : rhs_n);
    wire [4:0] compared = {ccr[4], flag_n, flag_z, flag_v, flag_c};
    wire direct_sum = state == 4 && !ex_pending && opcode_hints[4];
    wire [32:0] dn_sum = {1'b0, rf_da} + {1'b0, rf_db};
    wire sum_overflow = (rf_da[31] == rf_db[31]) && (rf_da[31] != dn_sum[31]);
    wire [4:0] sum_flags = {dn_sum[32], dn_sum[31], dn_sum[31:0] == 0, sum_overflow, dn_sum[32]};
    wire solo_hot = opcode_hints[8];
    wire id_hot = state == 4 && (ex_pending ? id_eligible : solo_hot);
    always @(posedge clk or negedge cpu_reset_n) begin
        if (!cpu_reset_n)
            ex_pending <= 1'b0;
        else
            ex_pending <= id_hot || mem_issue;
    end
    always @(posedge clk) begin
        ex_reg <= id_reg;
        ex_cmp <= id_cmp;
    end
    reg [5:0] ex_op;
    reg [1:0] ex_size;
    reg [31:0] ex_dst, ex_src;
    reg [4:0] ex_ccr;
    // The RF handles older writes. Only overlay the bytes produced by EX.
    wire fwd_a = ex_pending && !ex_cmp && ex_reg == id_word[11:9];
    wire fwd_b = ex_pending && !ex_cmp && ex_reg == id_word[2:0];
    wire [31:0] id_a = {fwd_a && ex_size == 2 ? alu_res_out[31:16] : rf_da[31:16],
                        fwd_a && ex_size != 0 ? alu_res_out[15:8] : rf_da[15:8],
                        fwd_a ? alu_res_out[7:0] : rf_da[7:0]};
    wire [31:0] id_b = {fwd_b && ex_size == 2 ? alu_res_out[31:16] : rf_db[31:16],
                        fwd_b && ex_size != 0 ? alu_res_out[15:8] : rf_db[15:8],
                        fwd_b ? alu_res_out[7:0] : rf_db[7:0]};
    wire [31:0] id_dst = id_unary || id_quick || id_eor || id_shift ? id_b : id_a;
    wire [31:0] id_src = id_quick || id_moveq || (id_shift && !id_word[5]) ? id_imm :
                         id_eor || id_shift ? id_a : id_b;
    // MOVE need not visit the ALU. X is preserved and V/C cleared.
    wire move_n = alu_sz_in == 0 ? alu_src_in[7] :
                  alu_sz_in == 1 ? alu_src_in[15] : alu_src_in[31];
    wire move_z = alu_sz_in == 0 ? !(|alu_src_in[7:0]) :
                  alu_sz_in == 1 ? !(|alu_src_in[15:0]) : !(|alu_src_in);
    wire [4:0] move_ccr = {ccr[4], move_n, move_z, 2'b00};
    // Register shifts always issue in decode. Memory shifts use one bit.
    // id_a includes the preceding instruction's forwarded low byte.
    reg [31:0] bf_offset;
    reg [5:0]  bf_width;
    reg [5:0] ex_shift_count;
    always @(posedge clk)
        ex_shift_count <= state == 73 ? {1'b0, bf_offset[4:0]} :
                          state == 76 ? 6'd32 - bf_width :
                          !(id_hot || pending_load) ? 6'd1 : id_word[5] ? id_a[5:0] :
                          id_word[11:9] == 0 ? 6'd8 : {3'd0, id_word[11:9]};
    cpu68ec030_alu u_alu(
        .sh_cnt(ex_shift_count),
		.op(ex_op),
		.sz(ex_size),
		.dst_in(ex_dst),
		.src_in(ex_src),
		.ccr_in(ex_ccr),
		.result(alu_res_out),
		.ccr_out(alu_ccr_out)
	);
	reg md_start;
    wire md_launch = state == 7'd54 && ir[15:12] != 4'hc;
    wire md_long = ir[15:12] == 4'h4;
	reg md_is_div;
	reg md_is_signed;
	reg md_is_word;
	reg md_is_64bit;
	reg [31:0] md_op_a_lo;
	reg [31:0] md_op_a_hi;
	reg [31:0] md_op_b;
	wire md_done;
	wire md_div_zero;
	wire md_ovf;
	wire md_n;
	wire md_z;
	wire [31:0] md_res_lo;
	wire [31:0] md_res_hi;
	cpu68ec030_muldiv u_muldiv(
		.clk(clk),
		.reset_n(cpu_reset_n),
		.start(md_start),
		.is_div(md_is_div),
		.is_signed(md_is_signed),
		.is_word(md_is_word),
		.is_64bit(md_is_64bit),
		.op_a_lo(md_op_a_lo),
		.op_a_hi(md_op_a_hi),
		.op_b(md_op_b),
		.done(md_done),
		.div_by_zero(md_div_zero),
		.overflow(md_ovf),
		.res_lo(md_res_lo),
		.res_hi(md_res_hi),
		.flag_n(md_n),
		.flag_z(md_z)
	);
	wire [35:0] st_ctrl_q;
	wire [1:0]  alu_dst_sel = st_ctrl_q[1:0];
	wire [2:0]  alu_src_sel =
		(st_ctrl_q[4:2] == 3'd6) ? ((bus_rdata[5:3] == 3'd0) ? 3'd1 : 3'd2) :
		(st_ctrl_q[4:2] == 3'd7) ? (alu_src_sext16 ? 3'd4 : 3'd3) :
		(st_ctrl_q[4:2] == 3'd4) ? 3'd3 : 3'd0;
	always @(*) begin
		alu_op_in = (st_ctrl_q[6:5] == 2'd1) ? 6'd0 : (st_ctrl_q[6:5] == 2'd2) ? 6'd3 : exec_alu_op;
		alu_sz_in = st_ctrl_q[7] ? ((bus_rdata[13:12] == 2'b01) ? 2'b00 : (bus_rdata[13:12] == 2'b11) ? 2'b01 : 2'b10) : exec_sz;
		case (alu_dst_sel)
			2'd0:    alu_dst_in = dst_val;
			2'd1:    alu_dst_in = 32'd0;
			2'd2:    alu_dst_in = ea_val;
			default: alu_dst_in = bus_rdata;
		endcase
		case (alu_src_sel)
			3'd0:    alu_src_in = src_val;
			3'd1:    alu_src_in = rf_db;
			3'd2:    alu_src_in = rf_dc;
			3'd3:    alu_src_in = ea_val;
			default: alu_src_in = {{16{ea_val[15]}}, ea_val[15:0]};
		endcase
	end
	reg [39:0] bf_buf;
	
	
	reg [2:0]  bf_dn_idx;
	reg [2:0]  bf_op_kind;
	reg [2:0]  bf_num_bytes;
	reg [5:0]  bf_ffo_k;
	reg        bf_ffo_found;
	reg [4:0]  bf_pre_cnt;
	reg [4:0]  bf_ins_cnt;
	reg [6:0]  bf_run_cnt;
	reg [6:0]  bf_run_lim;
	reg        bf_msb_q;
	reg        bf_nz_q;
	reg        bf_ins_msb_q;
	reg        bf_ins_nz_q;
	wire [4:0] bf_bit_pos5 = ea_is_mem ? {2'b00, bf_offset[2:0]} : bf_offset[4:0];
	wire       bf_in_bit   = ea_is_mem ? bf_buf[39] : ea_val[31];
	wire       bf_in_field = (bf_run_cnt < {1'b0, bf_width});
	wire       bf_out_bit  = !bf_in_field         ? bf_in_bit :
	                         (bf_op_kind == 3'b010) ? ~bf_in_bit :
	                         (bf_op_kind == 3'b100) ? 1'b0 :
	                         (bf_op_kind == 3'b110) ? 1'b1 :
	                         (bf_op_kind == 3'b111) ? src_val[31] : bf_in_bit;
	wire [3:0] bf_in4      = ea_is_mem ? bf_buf[39:36] : ea_val[31:28];
	wire [3:0] bf_out4     = !bf_in_field         ? bf_in4 :
	                         (bf_op_kind == 3'b010) ? ~bf_in4 :
	                         (bf_op_kind == 3'b100) ? 4'b0000 :
	                         (bf_op_kind == 3'b110) ? 4'b1111 :
	                         (bf_op_kind == 3'b111) ? src_val[31:28] : bf_in4;
	wire       bf_op_wr    = (bf_op_kind == 3'b010) || (bf_op_kind == 3'b100) || (bf_op_kind == 3'b110) || (bf_op_kind == 3'b111);
	integer rst_i;
	reg [31:0] tmp_a;
	reg [31:0] tmp_b;
	reg [31:0] tmp_c;
	reg [15:0] tmp_w;
	reg [2:0] tmp_fc;
	reg [1:0] tmp_sz;
	// Share single 30-bit incrementer between pc_p4 and pc_p2!
	wire [29:0] pc_hi_p1 = pc[31:2] + 30'd1;
	wire [31:0] pc_p4    = {pc_hi_p1, pc[1:0]};
	wire [31:0] pc_p2    = {pc[1] ? pc_hi_p1 : pc[31:2], ~pc[1], pc[0]};
	wire [31:0] bus_sext16 = {{16{bus_rdata[15]}}, bus_rdata[15:0]};
	wire [31:0] bus_sext8  = {{24{bus_rdata[7]}},  bus_rdata[7:0]};
	// Shared SP/ISP 32-bit adder driven directly from 0-cycle DP16KD state-control ROM!
	wire       sp_au_a_sel = st_ctrl_q[8];
	wire       sp_au_b_aux = st_ctrl_q[9];
	wire       sp_au_sub   = st_ctrl_q[10];
	wire [3:0] sp_au_imm4  = (st_ctrl_q[15] && (bus_rdata[15:12] == 4'h2)) ? 4'd12 : st_ctrl_q[14:11];
	wire [31:0] sp_au_a = sp_au_a_sel ? isp : sp_cur;
	wire [31:0] sp_au_b = sp_au_b_aux ? aux_val : {28'd0, sp_au_imm4};
	wire [31:0] sp_au = sp_au_a + (sp_au_sub ? ~sp_au_b : sp_au_b) + {31'd0, sp_au_sub};

	wire [2:0] movem_reg_idx = (!ir[10] && (ir[5:3] == 3'd4)) ? (3'd7 - step_idx[2:0]) : step_idx[2:0];
	// rf_dc and rf_dd already fold sp_cur directly inside m68k_regfile_ebr!
	wire [31:0] rf_dc_sp = rf_dc;
	wire [31:0] rf_dd_sp = rf_dd;
	wire [5:0]  exec_step6  = (exec_sz == 2'b00) ? ((op_rx == 3'd7) ? 6'd2 : 6'd1) : (exec_sz == 2'b01 ? 6'd2 : 6'd4);
	wire [5:0]  movem_step6 = (exec_sz == 2'b10) ? 6'd4 : 6'd2;
	wire [31:0] f_bd_cur = f_bd_sz == 0 ? bus_sext8 : (f_bd_sz == 2'b10) ? bus_sext16 : (f_bd_sz == 2'b11 ? bus_rdata : 32'd0);
	wire [31:0] f_od_cur = (f_iis[1:0] == 2'b10) ? bus_sext16 : (f_iis[1:0] == 2'b11 ? bus_rdata : 32'd0);
	wire [5:0]  pack_step_ry6 = (op_ry == 3'd7) ? 6'd2 : 6'd1;
	wire [5:0]  pack_step_rx6 = (op_rx == 3'd7) ? 6'd2 : 6'd1;
	// AU1 controls decoded from DP16KD state-control ROM (tiny overrides only for state 4/12/15/18/48/66/69)
	wire [3:0] st4_au1_a   = ((bus_rdata[15:14] == 2'b00) && (bus_rdata[13:12] != 2'b00)) ? 4'd2 :
	                         (bus_rdata[15:12] == 4'h4) ? 4'd10 :
	                         (bus_rdata[15:12] == 4'h6) ? 4'd11 : 4'd1;
	wire [2:0] st4_au1_b   = (bus_rdata[15:12] == 4'h6) ? 3'd1 : 3'd7;
	wire [5:0] st4_au1_imm = ((bus_rdata[15:14] == 2'b00) && (bus_rdata[13:12] != 2'b00))
	                         ? ((bus_rdata[13:12] == 2'b01) ? ((bus_rdata[11:9] == 3'd7) ? 6'd2 : 6'd1) :
	                            (bus_rdata[13:12] == 2'b11) ? 6'd2 : 6'd4) :
	                         (bus_rdata[15:12] == 4'h4) ? ((bus_rdata[2:0] == 3'd7) ? 6'd2 : 6'd4) :
	                         (bus_rdata[15:12] == 4'h5) ? ((bus_rdata[11:9] == 3'd0) ? 6'd8 : {3'd0, bus_rdata[11:9]}) :
	                         (bus_rdata[15:12] == 4'h6) ? 6'd0 :
	                         (((bus_rdata[15:12] == 4'h8 || bus_rdata[15:12] == 4'hC) || bus_rdata[7:6] == 2'b00)
	                          ? ((bus_rdata[2:0] == 3'd7) ? 6'd2 : 6'd1)
	                          : (bus_rdata[7:6] == 2'b01 ? 6'd2 : 6'd4));
	wire       st4_au1_sub = ((bus_rdata[15:14] == 2'b00) && (bus_rdata[13:12] != 2'b00)) ? (bus_rdata[8:6] == 3'd4) :
	                         (bus_rdata[15:12] == 4'h4 || bus_rdata[15:12] == 4'h6) ? 1'b0 :
	                         (bus_rdata[15:12] == 4'h5) ? bus_rdata[8] : (bus_rdata[15:12] != 4'hB);
	wire [3:0] au1_a_sel   = (st_ctrl_q[26:23] == 4'd12) ? (ea_is_pcrel ? 4'd3 : 4'd1) :
	                         (st_ctrl_q[26:23] == 4'd13) ? ((ir[7:6] == 2'b01) ? 4'd1 : 4'd2) :
	                         (st_ctrl_q[26:23] == 4'd14) ? st4_au1_a : st_ctrl_q[26:23];
	wire [2:0] au1_b_sel   = (st_ctrl_q[33:30] == 4'd15) ? ((!f_is && f_iis[2]) ? 3'd3 : 3'd7) :
	                         (st_ctrl_q[33:30] == 4'd13) ? st4_au1_b : st_ctrl_q[29:27];
	reg  [5:0] au1_b_imm6;
	always @(*) begin
		case (st_ctrl_q[33:30])
			4'd1:    au1_b_imm6 = 6'd4;
			4'd2:    au1_b_imm6 = 6'd8;
			4'd3:    au1_b_imm6 = movem_step6;
			4'd4:    au1_b_imm6 = {step_idx, 1'b0};
			4'd5:    au1_b_imm6 = (exec_sz == 2'b00 ? 6'd1 : (exec_sz == 2'b01 ? 6'd2 : 6'd4));
			4'd6:    au1_b_imm6 = exec_step6;
			4'd7:    au1_b_imm6 = pack_step_ry6;
			4'd8:    au1_b_imm6 = (ir[7:6] == 2'b01) ? pack_step_ry6 : pack_step_rx6;
			4'd9:    au1_b_imm6 = pack_step_rx6;
			4'd10:   au1_b_imm6 = {1'b0, step_idx};
			4'd11:   au1_b_imm6 = bf_ffo_k;
			4'd12:   au1_b_imm6 = (exec_sz == 2'b00) ? ((ir[11:9] == 3'd7) ? 6'd2 : 6'd1) : (exec_sz == 2'b01 ? 6'd2 : 6'd4);
			4'd13:   au1_b_imm6 = st4_au1_imm;
			default: au1_b_imm6 = 6'd0;
		endcase
	end
	wire       au1_sub_cond = (st_ctrl_q[33:30] == 4'd3)  ? (!ir[10] && (ir[5:3] == 3'd4)) :
	                          (st_ctrl_q[33:30] == 4'd6)  ? (exec_alu_op != 6'd3) :
	                          (st_ctrl_q[33:30] == 4'd12) ? (ir[8:6] == 3'd4) : st4_au1_sub;
	wire       au1_sub      = (st_ctrl_q[35:34] == 2'd1) ? 1'b1 :
	                          (st_ctrl_q[35:34] == 2'd2) ? au1_sub_cond : 1'b0;
	reg [31:0] au1_a, au1_b;
	always @(*) begin
		case (au1_a_sel)
			4'd0:    au1_a = ea_addr;
			4'd1:    au1_a = rf_dc_sp;
			4'd2:    au1_a = rf_dd_sp;
			4'd3:    au1_a = ea_ext_pc;
			
			4'd5:    au1_a = aux_val;
			4'd6:    au1_a = sp_cur + 32'd4;
			4'd7:    au1_a = isp;
			4'd8:    au1_a = vbr;
			4'd9:    au1_a = bf_offset;
			4'd10:   au1_a = sp_cur;
			default: au1_a = pc;
		endcase
		case (au1_b_sel)
			3'd0:    au1_b = bus_sext16;
			3'd1:    au1_b = bus_sext8;
			
			
			3'd4:    au1_b = bus_rdata;
			3'd5:    au1_b = {{3{bf_offset[31]}}, bf_offset[31:3]};
			3'd6:    au1_b = {20'd0, exc_vec_off};
			default: au1_b = {26'd0, au1_b_imm6};
		endcase
	end
	wire [31:0] au1 = au1_a + (au1_sub ? ~au1_b : au1_b) + {31'd0, au1_sub};

	wire [31:0] idx_reg_raw = bus_rdata[15] ? rf_dd : rf_da;
	wire [31:0] idx_val_s   = (bus_rdata[11] ? idx_reg_raw : {{16{idx_reg_raw[15]}}, idx_reg_raw[15:0]}) << bus_rdata[10:9];
	wire [31:0] indexed_base = f_base;
    wire [31:0] indexed_delta =
        state == 13 ? f_bd_cur : (!f_is && f_iis[2]) ? f_idx : 32'd0;
    wire [31:0] indexed_partial = indexed_base + indexed_delta;
    wire [31:0] indexed_offset =
        state == 15 ? f_od_cur :
        f_iis == 0 || (!f_is && !f_iis[2]) ? f_idx : 32'd0;
    wire [31:0] au2 = indexed_partial + indexed_offset;
    wire [15:0] digits = state == 68 ?
        (ir[7:6] == 1 ? rf_da[15:0] : {4'd0, rf_da[7:4], 4'd0, rf_da[3:0]}) :
        state == 69 ? {4'd0, bus_rdata[7:4], 4'd0, bus_rdata[3:0]} :
                      {bus_rdata[7:0], aux_val[7:0]};
    wire [15:0] adjusted_word = digits + (state == 68 ? bus_rdata[15:0] : ext_w0);
`ifndef SYNTHESIS
    wire [2:0] au2_a_sel = (st_ctrl_q[18:16] == 3'd7) ? ((ir[7:6] == 2'b01) ? 3'd2 : 3'd3) : st_ctrl_q[18:16];
	wire [2:0] au2_b_sel = (st_ctrl_q[21:19] == 3'd7) ? (((f_iis == 3'b000) || (!f_is && !f_iis[2])) ? 3'd0 : 3'd2) : st_ctrl_q[21:19];
	wire       au2_sub   = st_ctrl_q[22];
	reg [31:0] au2_a, au2_b;
	always @(*) begin
		case (au2_a_sel)
			3'd0:    au2_a = indexed_partial;
			
			3'd2:    au2_a = {16'd0, rf_da[15:0]};
			3'd3:    au2_a = {16'd0, 4'd0, rf_da[7:4], 4'd0, rf_da[3:0]};
			3'd4:    au2_a = {16'd0, 4'd0, bus_rdata[7:4], 4'd0, bus_rdata[3:0]};
			default: au2_a = {16'd0, bus_rdata[7:0], aux_val[7:0]};
		endcase
		case (au2_b_sel)
			3'd0:    au2_b = f_idx;
			3'd1:    au2_b = idx_val_s;
			3'd2:    au2_b = 32'd0;
			3'd3:    au2_b = f_od_cur;
			
			3'd5:    au2_b = {16'd0, bus_rdata[15:0]};
			default: au2_b = {16'd0, ext_w0};
		endcase
	end
	wire [31:0] reference_au2 = au2_a + (au2_sub ? ~au2_b : au2_b) + {31'd0, au2_sub};
	
    always @(posedge clk) begin
        if (cpu_reset_n && (state == 13 || state == 15) &&
            au2 !== reference_au2)
            $fatal(1, "Indexed AU2 mismatch in state %0d at %h", state, op_pc);
        if (cpu_reset_n && (state == 68 || state == 69 || state == 70) &&
            adjusted_word !== reference_au2[15:0])
            $fatal(1, "Adjustment mismatch in state %0d at %h", state, op_pc);
    end
`endif
    wire cc_ir_ok = (ir[11:8]==4'h0 ? 1'b1 : ir[11:8]==4'h1 ? 1'b0 : ir[11:8]==4'h2 ? (!(ccr[0])&&!(ccr[2])) : ir[11:8]==4'h3 ? ((ccr[0])||(ccr[2])) : ir[11:8]==4'h4 ? (!(ccr[0])) : ir[11:8]==4'h5 ? ((ccr[0])) : ir[11:8]==4'h6 ? (!(ccr[2])) : ir[11:8]==4'h7 ? ((ccr[2])) : ir[11:8]==4'h8 ? (!(ccr[1])) : ir[11:8]==4'h9 ? ((ccr[1])) : ir[11:8]==4'ha ? (!(ccr[3])) : ir[11:8]==4'hb ? ((ccr[3])) : ir[11:8]==4'hc ? (!((ccr[3])^(ccr[1]))) : ir[11:8]==4'hd ? ((ccr[3])^(ccr[1])) : ir[11:8]==4'he ? (!(ccr[2])&&!((ccr[3])^(ccr[1]))) : ((ccr[2])||((ccr[3])^(ccr[1]))));
	assign cc_bus_ok = (bus_rdata[11:8]==4'h0 ? 1'b1 : bus_rdata[11:8]==4'h1 ? 1'b0 : bus_rdata[11:8]==4'h2 ? (!(ccr[0])&&!(ccr[2])) : bus_rdata[11:8]==4'h3 ? ((ccr[0])||(ccr[2])) : bus_rdata[11:8]==4'h4 ? (!(ccr[0])) : bus_rdata[11:8]==4'h5 ? ((ccr[0])) : bus_rdata[11:8]==4'h6 ? (!(ccr[2])) : bus_rdata[11:8]==4'h7 ? ((ccr[2])) : bus_rdata[11:8]==4'h8 ? (!(ccr[1])) : bus_rdata[11:8]==4'h9 ? ((ccr[1])) : bus_rdata[11:8]==4'ha ? (!(ccr[3])) : bus_rdata[11:8]==4'hb ? ((ccr[3])) : bus_rdata[11:8]==4'hc ? (!((ccr[3])^(ccr[1]))) : bus_rdata[11:8]==4'hd ? ((ccr[3])^(ccr[1])) : bus_rdata[11:8]==4'he ? (!(ccr[2])&&!((ccr[3])^(ccr[1]))) : ((ccr[2])||((ccr[3])^(ccr[1]))));

	// start_ea read port muxes (zero-conflict across all 40 start_ea call sites!)
	wire [31:0] ea_d_val = (state == 7'd72) ? rf_dd : rf_db;
	wire [31:0] ea_a_raw = (state == 7'd46) ? rf_dd : rf_dc;

	// Step 7: 0-cycle-latency BRAM instruction decoder (state 4)
	// Every transition to state 4 loads bus_rdata[15:0] from dec_op_in on the exact same posedge!
	wire        dec_from_bus = (bus_ret_state == 7'd4);
	wire [15:0] dec_op_in = 
	                        (dec_from_bus && (state == 7'd7)) ? resp_rdata[15:0] :
	                                                            following_op;
	`ifndef SYNTHESIS
    // The D-cache accepts only data reads and posted writes on this
    // port. Program reads always pass through the response state.
    always @(posedge clk)
        if (cpu_reset_n && dec_from_bus && state == 6 && core_ready && dlb_fast_hit_i)
            $fatal(1, "Instruction returned on the data hit port");
`endif
    wire [45:0] dec_q;
	
`ifndef SYNTHESIS
    always @(posedge clk)
        if (cpu_reset_n && state == 4 && id_eligible !== hot_opcode(id_word))
            $fatal(1, "Early issue classification mismatch");
`endif
    m68k_dec_rom u_dec_rom (
		.clk(clk),
		.op_i(dec_op_in),
		.dout_o(dec_q), .hints(opcode_hints)
	);
`ifndef SYNTHESIS
	wire [45:0] _sim_dec_check;
	reg  [15:0] _sim_op_prev;
	// Verify 100% cycle-exact zero-latency alignment on every state 4 entry in simulation
	always @(posedge clk) begin
		_sim_op_prev <= dec_op_in;
		if (cpu_reset_n && state == 7'd4 && _sim_op_prev !== bus_rdata[15:0]) begin
			$display("FATAL DEC_ROM MISALIGN: prev_op=%04x bus_rdata=%04x", _sim_op_prev, bus_rdata[15:0]);
			$fatal(1);
		end
	end
`endif
	wire [31:0] _bd_val = (state == 7'd6) ? dlb_fast_rdata_i : resp_rdata;
    localparam [6:0] WORD_PRODUCT = 106;
    // Both unsigned and signed 16-bit operands fit a signed 17-bit input.
    // Register the inputs separately from the result and condition codes.
    reg signed [16:0] word_left, word_right;
    // On data reads port A follows op_rx throughout states 6 and 7.
    // A speculative miss cannot advance the FSM into WORD_PRODUCT.
    wire product_return = ir[15:12] == 4'hc && bus_ret_state == 17 && ea_ret_state == 54;
    wire [15:0] factor = state == 54 ? rf_dc[15:0] : rf_da[15:0];
    wire [15:0] multiplicand = state == 54 ? ea_val[15:0] : _bd_val[15:0];
    wire [31:0] word_product = word_left * word_right;
    always @(posedge clk) begin
        word_left <= {ir[8] && factor[15], factor};
        word_right <= {ir[8] && multiplicand[15], multiplicand};
    end
    wire load_to_an = bus_ret_state == 17 && ea_ret_state == 20 &&
                      alu_keep_ccr && exec_alu_op == 0;
    wire copy_dest = bus_ret_state == 17 && ea_ret_state == 18 &&
                     (ir[8:6] == 2 || ir[8:6] == 3 || ir[8:6] == 4);
    wire load_to_dn = bus_ret_state == 17 && ea_ret_state == 18 && ir[8:6] == 0;
    wire load_n = exec_sz == 0 ? _bd_val[7] : exec_sz == 1 ? _bd_val[15] : _bd_val[31];
    wire load_z = exec_sz == 0 ? !(|_bd_val[7:0]) :
                  exec_sz == 1 ? !(|_bd_val[15:0]) : !(|_bd_val);
	`FABI_KEEP reg _do_bresp, _do_wea, _do_ea, _do_bus, _bus_wr, _bus_is_pc, _do_done, _pc_mod, _do_exc, _do_lsr;
	reg [1:0] _wea_sel; reg [1:0] _wea_sz;
	`FABI_KEEP reg [2:0] _ea_m, _ea_r;
	`FABI_KEEP reg [1:0] _ea_s;
	reg _ea_rd, _ea_rmw, _ea_sfc, _ea_def; reg [6:0] _ea_ret;
	reg [2:0] _ea_usefc;
	wire [31:0] _ea_anv = ea_a_raw;
	wire [2:0]  _ea_step3 = (_ea_s == 2'b00) ? ((_ea_r == 3'd7) ? 3'd2 : 3'd1) : (_ea_s == 2'b01 ? 3'd2 : 3'd4);
	wire [31:0] displacement = {{16{ahead_word[15]}}, ahead_word};
    wire [31:0] _ea_an_upd = _ea_anv + (_ea_m == 5 ? displacement : ((_ea_m == 3'd4) ? ~{29'd0, _ea_step3} : {29'd0, _ea_step3}) + {31'd0, (_ea_m == 3'd4)});
	reg [1:0] _bus_s; reg [2:0] _bus_fc; reg _bus_rmw; reg [6:0] _bus_ret;
	reg [11:0] _exc_vec; reg _exc_fmt2, _exc_use_pc, _exc_ba; reg [1:0] _exc_ea_sel, _exc_ssw_sel;
	reg [15:0] _lsr_w;
	`FABI_KEEP reg _wr_en, _w2_en;
	reg [3:0] _wr_a, _w2_a;
	reg [2:0] _wr_be, _w2_be;
	wire [31:0] movec_rd_val =
		(bus_rdata[11:0] == 12'h000) ? {29'd0, sfc} :
		(bus_rdata[11:0] == 12'h001) ? {29'd0, dfc} :
		(bus_rdata[11:0] == 12'h002) ? cacr :
		(bus_rdata[11:0] == 12'h800) ? usp :
		(bus_rdata[11:0] == 12'h801) ? vbr :
		(bus_rdata[11:0] == 12'h802) ? caar :
		(bus_rdata[11:0] == 12'h803) ? msp : isp;
	wire movec_rd_ok = (bus_rdata[11:0] == 12'h000) || (bus_rdata[11:0] == 12'h001) || (bus_rdata[11:0] == 12'h002)
	                || (bus_rdata[11:0] == 12'h800) || (bus_rdata[11:0] == 12'h801) || (bus_rdata[11:0] == 12'h802)
	                || (bus_rdata[11:0] == 12'h803) || (bus_rdata[11:0] == 12'h804);
	wire [31:0] movec_wr_val = bus_rdata[15] ? rf_dc_sp : rf_da;
	wire [7:0]  movep_wr_byte = ir[6] ?
		(step_idx[1:0] == 2'd0 ? rf_da[31:24] : step_idx[1:0] == 2'd1 ? rf_da[23:16] : step_idx[1:0] == 2'd2 ? rf_da[15:8] : rf_da[7:0]) :
		(step_idx[0] == 1'b0 ? rf_da[15:8] : rf_da[7:0]);
	// Shared 32-bit sign/zero extenders & comparators for CHK (state 56) & CMP2/CHK2 (state 60)
	wire        chk_is_56   = (state == 7'd56);
	wire        chk_sext    = chk_is_56 || ext_w0[15];
	wire [31:0] chk_raw_a   = chk_is_56 ? rf_da  : (ext_w0[15] ? rf_dc : rf_da);
	wire [31:0] chk_raw_b   = chk_is_56 ? ea_val : aux_val;
	wire [31:0] chk_raw_c   = bus_rdata;
	wire [31:0] chk_val_a   = (!chk_is_56 && ext_w0[15]) ? chk_raw_a :
	                          (exec_sz == 2'b00) ? {{24{chk_sext & chk_raw_a[7]}},  chk_raw_a[7:0]} :
	                          (exec_sz == 2'b01) ? {{16{chk_sext & chk_raw_a[15]}}, chk_raw_a[15:0]} : chk_raw_a;
	wire [31:0] chk_val_b   = (exec_sz == 2'b00) ? {{24{chk_sext & chk_raw_b[7]}},  chk_raw_b[7:0]} :
	                          (exec_sz == 2'b01) ? {{16{chk_sext & chk_raw_b[15]}}, chk_raw_b[15:0]} : chk_raw_b;
	wire [31:0] chk_val_c   = (exec_sz == 2'b00) ? {{24{ext_w0[15] & chk_raw_c[7]}},  chk_raw_c[7:0]} :
	                          (exec_sz == 2'b01) ? {{16{ext_w0[15] & chk_raw_c[15]}}, chk_raw_c[15:0]} : chk_raw_c;
	// Flip MSB for signed CHK comparison so ONE comparator handles both signed state 56 and unsigned state 60!
	wire [31:0] chk_ka      = {chk_val_a[31] ^ chk_is_56, chk_val_a[30:0]};
	wire [31:0] chk_kb      = {chk_val_b[31] ^ chk_is_56, chk_val_b[30:0]};
	wire        chk_a_lt_b  = (chk_ka < chk_kb);
	wire        chk_a_eq_b  = (chk_val_a == chk_val_b);
	wire        chk_a_gt_b  = !chk_a_lt_b && !chk_a_eq_b;
	wire        chk_a_gt_c  = (chk_val_a > chk_val_c);
	wire        chk_c_ge_b  = (chk_val_c >= chk_val_b);
	wire        chk_a_z     = (chk_val_a == 32'd0);
	wire        chk_oob_60  = chk_c_ge_b ? (chk_a_lt_b || chk_a_gt_c) : (chk_a_lt_b && chk_a_gt_c);
	wire        chk_eq_60   = chk_a_eq_b || (chk_val_a == chk_val_c);
	localparam [6:0] CHK_RESULT = 108, CMP2_RESULT = 109;
    reg bound_negative, bound_high, bound_zero, bound_equal, bound_out;
    always @(posedge clk) begin
        bound_negative <= chk_val_a[31];
        bound_high <= chk_a_gt_b;
        bound_zero <= chk_a_z;
        bound_equal <= chk_eq_60;
        bound_out <= chk_oob_60;
    end
    wire [31:0] ea_val_sext = (exec_sz == 2'b00) ? {{24{ea_val[7]}}, ea_val[7:0]} :
	                          (exec_sz == 2'b01) ? {{16{ea_val[15]}}, ea_val[15:0]} : ea_val;
	// --- Step 6: Pure-wire encoded kept selectors & hardware CE enables ---
	`FABI_KEEP reg [3:0] bus_a_sel_k;
	`FABI_KEEP reg [3:0] bus_wd_sel_k;
	`FABI_KEEP reg [15:0] bus_wd_lo16_k;
	`FABI_KEEP reg [4:0] wr_d_sel_k;
	`FABI_KEEP reg [15:0] wr_d_lo16_k;
	`FABI_KEEP reg [2:0] w2_d_sel_k;
	`FABI_KEEP reg pc_we_k;
	`FABI_KEEP reg [2:0] pc_sel_k;
	reg [31:0] pc_din;
    reg [2:0] pc_src;
    wire consume_target = predicted && cc_bus_ok && if_w_hit_i &&
                          !trace_t0_start && !trace_t1_start && !irq_take && !pc[0];
`ifndef SYNTHESIS
    always @(posedge clk)
        if (cpu_reset_n && !fast_miss && pc_we_k && pc_src !== pc_sel_k)
            $fatal(1, "PC source mismatch at %h in state %0d", op_pc, state);
`endif
	`FABI_KEEP reg req_addr_we_k;
	reg [31:0] req_addr_din;
	`FABI_KEEP reg req_wdata_we_k;
	reg [31:0] req_wdata_din;
	`FABI_KEEP reg rf_wd_q_we_k;
	reg [1:0] rf_wd_q_sel_k;
	reg [31:0] rf_wd_q_din;
	`FABI_KEEP reg rf_wb2_data_we_k;
	reg [31:0] rf_wb2_data_din;
	`FABI_KEEP reg usp_we_k;
	reg [1:0] usp_sel_k;
	reg [31:0] usp_din;
	`FABI_KEEP reg isp_we_k;
	reg [2:0] isp_sel_k;
	reg [31:0] isp_din;
	`FABI_KEEP reg msp_we_k;
	reg [1:0] msp_sel_k;
	reg [31:0] msp_din;
	`FABI_KEEP reg ea_addr_we_k;
	`FABI_KEEP reg [2:0] ea_addr_sel_k;
	reg [31:0] ea_addr_din;
	`FABI_KEEP reg dst_val_we_k;
	`FABI_KEEP reg [1:0] dst_val_sel_k;
	reg [31:0] dst_val_din;
	`FABI_KEEP reg src_val_we_k;
	`FABI_KEEP reg [3:0] src_val_sel_k;
	reg [31:0] src_val_din;
	`FABI_KEEP reg ea_val_we_k;
	`FABI_KEEP reg [3:0] ea_val_sel_k;
	reg [31:0] ea_val_din;
	`FABI_KEEP reg aux_val_we_k;
	`FABI_KEEP reg [3:0] aux_val_sel_k;
	reg [31:0] aux_val_din;
	`FABI_KEEP reg bus_rdata_we_k;
	`FABI_KEEP reg [1:0] bus_rdata_sel_k;
	reg [31:0] bus_rdata_din;
	`FABI_KEEP reg op_pc_we_k;
	reg [31:0] nxt_op_pc;
	`FABI_KEEP reg vbr_we_k;
	reg [31:0] nxt_vbr;
	`FABI_KEEP reg cacr_we_k;
	reg [31:0] nxt_cacr;
	`FABI_KEEP reg caar_we_k;
	reg [31:0] nxt_caar;
	`FABI_KEEP reg if_hit_pc_o_we_k;
	reg [31:0] nxt_if_hit_pc_o;
	`FABI_KEEP reg ir_we_k;
	reg [15:0] nxt_ir;
	`FABI_KEEP reg ea_ext_pc_we_k;
	reg [31:0] nxt_ea_ext_pc;
	`FABI_KEEP reg f_base_we_k;
	reg [31:0] nxt_f_base;
	`FABI_KEEP reg f_idx_we_k;
	reg [31:0] nxt_f_idx;
	`FABI_KEEP reg f_bd_we_k;
	reg [31:0] nxt_f_bd;
	`FABI_KEEP reg f_od_we_k;
	reg [31:0] nxt_f_od;
	`FABI_KEEP reg ext_w0_we_k;
	reg [15:0] nxt_ext_w0;
	`FABI_KEEP reg movem_mask_we_k;
	reg [15:0] nxt_movem_mask;
	`FABI_KEEP reg movem_init_an_we_k;
	reg [31:0] nxt_movem_init_an;
	`FABI_KEEP reg exc_saved_sr_we_k;
	reg [15:0] nxt_exc_saved_sr;
	`FABI_KEEP reg exc_ssw_we_k;
	reg [15:0] nxt_exc_ssw;
	`FABI_KEEP reg exc_pc_val_we_k;
	reg [31:0] nxt_exc_pc_val;
	`FABI_KEEP reg exc_extra_addr_we_k;
	reg [31:0] nxt_exc_extra_addr;
	`FABI_KEEP reg bf_offset_we_k;
	reg [31:0] nxt_bf_offset;
	`FABI_KEEP reg [6:0] nxt_state;
	reg [3:0] nxt_rf_rst_cnt;
	reg nxt_rf_wb2_pending;
	reg [3:0] nxt_rf_wb2_addr;
	reg [2:0] nxt_rf_wb2_be;
	reg nxt_rf_we_q;
	reg [2:0] nxt_rf_be_q;
	reg [3:0] nxt_rf_wa_q;
	reg [6:0] nxt_bus_ret_state;
	reg [6:0] nxt_ea_ret_state;
	reg nxt_sr_t1;
	reg nxt_sr_t0;
	reg nxt_sr_s;
	reg nxt_sr_m;
	reg [2:0] nxt_sr_ipl;
	reg [4:0] nxt_ccr;
	reg [2:0] nxt_sfc;
	reg [2:0] nxt_dfc;
	reg [2:0] nxt_ipl_prev;
	reg nxt_nmi_pending;
	reg [2:0] nxt_irq_ack_lvl;
	reg nxt_trace_t1_start;
	reg nxt_trace_t0_start;
	reg nxt_flow_changed;
	reg nxt_req_valid;
	reg nxt_req_write;
	reg nxt_req_rmw;
	reg [1:0] nxt_req_size;
	reg [2:0] nxt_req_fc;
	reg [2:0] nxt_req_iack_level;
	reg nxt_cpu_double_bus_fault;
	reg nxt_cpu_reset_instr;
	reg nxt_icache_clear_all;
	reg nxt_icache_clear_entry;
	reg nxt_dcache_clear_all;
	reg nxt_dcache_clear_entry;
	reg nxt_if_hit_consume_o;
    reg [8:0] fetch_set;
    wire [12:0] branch_low = state == 4 ? pc[12:0] + bus_sext8[12:0] :
                                         aux_val[12:0] + bus_rdata[12:0];
    reg likely_decode;
    reg [6:0] operand_state;
    wire upper_mask = bus_rdata[7:0] == 0;
    wire [15:0] first_mask = upper_mask ? {8'd0, bus_rdata[15:8]} : bus_rdata[15:0];
    wire [2:0] first_skip = first_mask[0] ? 0 : first_mask[1] ? 1 :
                            first_mask[2] ? 2 : first_mask[3] ? 3 : 4;
    reg inline_target;
    wire [31:0] signed_extension = {{16{fetch_word[15]}}, fetch_word};
    reg prepare_src, prepare_ea;
    wire [31:0] after_target = predicted_pc + 32'd2;
	reg [7:0] nxt_bus_iack_vec;
	reg [2:0] nxt_ea_mode;
	reg [2:0] nxt_ea_reg;
	reg [1:0] nxt_ea_sz;
	reg nxt_ea_do_read;
	reg nxt_ea_rmw;
	reg nxt_ea_use_sfc;
	reg nxt_ea_defer_an;
	reg nxt_ea_is_mem;
	reg nxt_ea_is_pcrel;
	reg [1:0] nxt_f_bd_sz;
	reg [2:0] nxt_f_iis;
	reg nxt_f_is;
	reg [5:0] nxt_exec_alu_op;
	reg [1:0] nxt_exec_sz;
	reg nxt_alu_to_dn;
	reg nxt_alu_no_wb;
	reg nxt_alu_src_sext16;
	reg nxt_alu_keep_ccr;
	reg [2:0] nxt_op_rx;
	reg [2:0] nxt_op_ry;
	reg [4:0] nxt_step_idx;
	reg [9:0] nxt_rst_wait_cnt;
	reg [11:0] nxt_exc_vec_off;
	reg [3:0] nxt_exc_fmt;
	reg nxt_exc_is_irq;
	reg nxt_in_berr_or_rst_frame;
	reg [39:0] nxt_bf_buf;
	reg [5:0] nxt_bf_width;
	reg [2:0] nxt_bf_dn_idx;
	reg [2:0] nxt_bf_op_kind;
	reg [2:0] nxt_bf_num_bytes;
	reg [5:0] nxt_bf_ffo_k;
	reg nxt_bf_ffo_found;
	reg [4:0] nxt_bf_pre_cnt;
	reg [4:0] nxt_bf_ins_cnt;
	reg [6:0] nxt_bf_run_cnt;
	reg [6:0] nxt_bf_run_lim;
	reg nxt_bf_msb_q;
	reg nxt_bf_nz_q;
	reg nxt_bf_ins_msb_q;
	reg nxt_bf_ins_nz_q;
	reg [31:0] bus_a_mux, bus_wd_mux;
    // The local 0x08 window always accepts posted data writes. Keep
    // every younger request behind this slot until the cache accepts it.
    // RMW, MMIO, cross-line and same-I-set writes use the original path.
    reg post_valid, post_write;
    // D selects the destination on register-to-memory MOVE. A pending
    // copy or state 18 uses C. Only approve a predecrement if subtracting
    // up to four bytes cannot change the line. An increment uses the old
    // address. These comparisons run in parallel with the address adder.
    function safe_base(input [31:0] base, input [2:0] mode, input byte_write);
        begin
            safe_base = base[31:24] == 8'h08 && base[12:4] != pc[12:4] &&
                (mode == 4 ? base[3:2] != 0 :
                 (mode == 2 || mode == 3) && (base[3:2] != 3 || base[1:0] == 0 || byte_write));
        end
    endfunction
    // Offsets 1..3 straddle a line. Offset zero lands on
    // the previous line, including 0x09000000 -> 0x08fffffc.
    wire push_borrow = sp_cur[3:2] == 0;
    wire [8:0] push_set = sp_cur[12:4] - {8'd0, push_borrow};
    wire push_local = sp_cur[31:25] == 7'h04 && sp_cur[24] == !(|sp_cur[23:2]);
    wire push_safe = push_local && (!push_borrow || sp_cur[1:0] == 0) && push_set != pc[12:4];
    wire call_store = state == 29 && push_set != ea_addr[12:4];
    wire final_store = (state == 19 && safe_base(ea_addr, 3'd2, exec_sz == 0)) ||
                       ((state == 27 || call_store) && push_safe);
    wire direct_store = state == 4 && id_word[15:14] == 0 && id_word[13:12] != 0 &&
                        id_word[5:4] == 0 && safe_base(rf_dd, id_word[8:6], id_class == 1);
    wire copy_store = (state == 18 || (copy_dest && _do_bresp)) &&
                      safe_base(rf_dc, ir[8:6], exec_sz == 0);
`ifndef SYNTHESIS
    always @(posedge clk)
        if (cpu_reset_n && post_write &&
            (bus_a_mux[31:24] != 8'h08 || bus_a_mux[12:4] == pc[12:4] ||
             (bus_a_mux[3:2] == 3 && bus_a_mux[1:0] != 0 && _bus_s != 0)))
            $fatal(1, "Early store qualification disagrees with final address at %h", op_pc);
`endif
    // A successful data reply may also deliver the next opcode.
    // The FSM still owns the register enable, including faults and retries.
    wire reply_posts = copy_dest && !post_valid && safe_base(rf_dc, ir[8:6], exec_sz == 0);
    wire reply_opcode = !stale_reply && (bus_ret_state == 5 || load_to_dn || load_to_an || reply_posts) &&
                        if_w_hit_i && !irq_take && !pc[0] &&
                        !(trace_t1_start || (trace_t0_start && flow_changed));
    wire [1:0] read_src = (state == 6 || state == 7) ? (reply_opcode ? 2'd2 : 2'd1) :
                          _bus_is_pc && !dispatch ? 2'd3 :
                          (state == 12 || state == 14) ? 2'd0 : 2'd2;
`ifndef SYNTHESIS
    always @(posedge clk)
        if (cpu_reset_n && !fast_miss && bus_rdata_we_k && read_src !== bus_rdata_sel_k)
            $fatal(1, "Read source mismatch state=%d ret=%d src=%d expected=%d",
                   state, bus_ret_state, read_src, bus_rdata_sel_k);
`endif
    reg [31:0] post_addr, post_data;
    reg [1:0] post_size;
    reg [2:0] post_fc;
    assign core_ready = !post_valid && req_ready;
    assign req_valid = post_valid || core_valid;
    assign req_write = post_valid || core_write;
    assign req_rmw = !post_valid && core_rmw;
    assign req_size = post_size;
    assign req_addr = post_addr;
    assign req_wdata = post_data;
    // Hold the visible head on backpressure. When a posted write leaves,
    // an already queued CPU request takes priority over new bus data.
    always @(posedge clk)
        if (!req_valid || req_ready)
            post_data <= post_valid && core_valid ? core_wdata : bus_wd_mux;
`ifndef SYNTHESIS
    reg [31:0] original_data, original_base;
    always @(posedge clk) begin
        if (movem_init_an_we_k)
            original_base <= rf_dc;
        if (cpu_reset_n && bus_wd_sel_k == 7 &&
            (state != 48 || bus_wd_mux !== original_base - {26'd0, movem_step6}))
            $fatal(1, "MOVEM base store mismatch at %h", op_pc);
        if (post_valid && req_ready && core_valid)
            original_data <= core_wdata;
        else if (!fast_miss && (!post_valid || req_ready) && (post_write || req_addr_we_k))
            original_data <= bus_wd_mux;
        if (cpu_reset_n && req_valid && req_write && post_data !== original_data)
            $fatal(1, "Buffered write data mismatch at %h", op_pc);
    end
`endif
    assign req_fc = post_fc;
    always @(posedge clk or negedge cpu_reset_n) begin
        if (!cpu_reset_n)
            post_valid <= 1'b0;
        else if (post_valid)
            post_valid <= !req_ready;
        else
            post_valid <= post_write && !fast_miss;
    end
    // A younger access can already be in the CPU bus registers
    // when an older store leaves. Otherwise capture the new request.
    // Neither path is allowed to change a stalled head of the queue.
`ifndef SYNTHESIS
    reg front_check;
    always @(posedge clk) begin
        front_check <= cpu_reset_n;
        if (front_check && cpu_reset_n && !post_valid && core_valid &&
            ({req_addr, req_fc, req_size} !== {core_addr, core_fc, core_size} ||
             (core_write && req_wdata !== core_wdata)))
            $fatal(1, "Request register mismatch at %h", op_pc);
    end
`endif
    always @(posedge clk)
        if (post_valid && req_ready && core_valid) begin
            post_addr <= core_addr;
            post_size <= core_size;
            post_fc <= core_fc;
        end else if (!fast_miss && (!post_valid || req_ready) && (post_write || req_addr_we_k)) begin
            post_addr <= bus_a_mux;
            post_size <= _bus_s;
            post_fc <= _bus_fc;
        end
`ifndef SYNTHESIS
    always @(posedge clk) begin
        if (cpu_reset_n && post_valid && req_ready && !dlb_fast_hit_i)
            $fatal(1, "Local write was not accepted as posted at %h", post_addr);
        if (cpu_reset_n && post_write && (post_valid || nxt_req_valid || _bus_is_pc ||
            _bus_rmw || _bus_fc[1:0] != 1 || _bus_s == 3))
            $fatal(1, "Invalid buffered store at %h", op_pc);
    end
`endif

	`FABI_KEEP reg [31:0] wr_d_mux;
    `ifndef SYNTHESIS
    reg [31:0] shared_d, ref_primary, ref_rf_data;
    always @(posedge clk)
        if (cpu_reset_n && !fast_miss && rf_wd_q_we_k && rf_wd_q_din !== ref_rf_data)
            $fatal(1, "RF data mismatch in state %0d at %h", state, op_pc);
`endif
    // EXG is the only operation with A7 as the secondary destination.
    wire secondary_sp = _wr_en && _wr_a != 15 && _w2_en && _w2_a == 15;
    wire [31:0] bank_data = !secondary_sp ? wr_d_mux :
                            w2_d_sel_k == 1 ? rf_da : rf_dd_sp;
`ifndef SYNTHESIS
    always @(posedge clk) begin
        if (cpu_reset_n && !fast_miss) begin
            if ((usp_we_k && (isp_we_k || msp_we_k)) || (isp_we_k && msp_we_k))
                $fatal(1, "Concurrent SP bank writes at %h", op_pc);
            if ((usp_we_k && bank_data !== usp_din) ||
                (isp_we_k && bank_data !== isp_din) ||
                (msp_we_k && bank_data !== msp_din))
                $fatal(1, "SP bank data mismatch in state %0d at %h", state, op_pc);
            if (secondary_sp && w2_d_sel_k != 1 && w2_d_sel_k != 2)
                $fatal(1, "Unexpected secondary SP source at %h", op_pc);
        end
    end
`endif
	`FABI_KEEP reg [31:0] w2_d_mux;
	always @(*) begin
		// Defaults (0 latches!)
		tmp_a = 32'd0; tmp_b = 32'd0; tmp_c = 32'd0; tmp_w = 16'd0; tmp_fc = 3'd0; tmp_sz = 2'd0;
		_exc_ba = 1'b0;
		bus_a_sel_k = 4'd0; bus_wd_sel_k = 4'd0; wr_d_sel_k = 5'd0; w2_d_sel_k = 3'd0;
		bus_wd_lo16_k = 16'd0;
		wr_d_lo16_k = 16'd0;
		pc_we_k = 1'b0; pc_sel_k = 3'd1;
		req_addr_we_k = 1'b0;
		req_wdata_we_k = 1'b0;
		rf_wd_q_we_k = 1'b0; rf_wd_q_sel_k = 2'd3;
		rf_wb2_data_we_k = 1'b0;
		usp_we_k = 1'b0; usp_sel_k = 2'd0;
		isp_we_k = 1'b0; isp_sel_k = 3'd0;
		msp_we_k = 1'b0; msp_sel_k = 2'd0;
		ea_addr_we_k = 1'b0; ea_addr_sel_k = 3'd0;
		dst_val_we_k = 1'b0; dst_val_sel_k = 2'd0;
		src_val_we_k = 1'b0; src_val_sel_k = 4'd0;
		ea_val_we_k = 1'b0; ea_val_sel_k = 4'd0;
		aux_val_we_k = 1'b0; aux_val_sel_k = 4'd0;
		bus_rdata_we_k = 1'b0; bus_rdata_sel_k = 2'd0;
		op_pc_we_k = 1'b0; nxt_op_pc = 32'd0;
		vbr_we_k = 1'b0; nxt_vbr = 32'd0;
		cacr_we_k = 1'b0; nxt_cacr = 32'd0;
		caar_we_k = 1'b0; nxt_caar = 32'd0;
		if_hit_pc_o_we_k = 1'b0; nxt_if_hit_pc_o = 32'd0;
		ir_we_k = 1'b0; nxt_ir = 16'd0;
		ea_ext_pc_we_k = 1'b0; nxt_ea_ext_pc = 32'd0;
		f_base_we_k = 1'b0; nxt_f_base = 32'd0;
		f_idx_we_k = 1'b0; nxt_f_idx = 32'd0;
		f_bd_we_k = 1'b0; nxt_f_bd = 32'd0;
		f_od_we_k = 1'b0; nxt_f_od = 32'd0;
		ext_w0_we_k = 1'b0; nxt_ext_w0 = 16'd0;
		movem_mask_we_k = 1'b0; nxt_movem_mask = 16'd0;
		movem_init_an_we_k = 1'b0; nxt_movem_init_an = 32'd0;
		exc_saved_sr_we_k = 1'b0; nxt_exc_saved_sr = 16'd0;
		exc_ssw_we_k = 1'b0; nxt_exc_ssw = 16'd0;
		exc_pc_val_we_k = 1'b0; nxt_exc_pc_val = 32'd0;
		exc_extra_addr_we_k = 1'b0; nxt_exc_extra_addr = 32'd0;
		bf_offset_we_k = 1'b0; nxt_bf_offset = 32'd0;
		nxt_state = state;
		nxt_rf_rst_cnt = rf_rst_cnt;
		nxt_rf_wb2_pending = rf_wb2_pending;
		nxt_rf_wb2_addr = rf_wb2_addr;
		nxt_rf_wb2_be = rf_wb2_be;
		nxt_rf_we_q = 1'b0;
		nxt_rf_be_q = rf_be_q;
		nxt_rf_wa_q = rf_wa_q;
		nxt_bus_ret_state = bus_ret_state;
		nxt_ea_ret_state = ea_ret_state;
		nxt_sr_t1 = sr_t1;
		nxt_sr_t0 = sr_t0;
		nxt_sr_s = sr_s;
		nxt_sr_m = sr_m;
		nxt_sr_ipl = sr_ipl;
		nxt_ccr = ccr;
		nxt_sfc = sfc;
		nxt_dfc = dfc;
		nxt_ipl_prev = ipl_prev;
		nxt_nmi_pending = nmi_pending;
		nxt_irq_ack_lvl = irq_ack_lvl;
		nxt_trace_t1_start = trace_t1_start;
		nxt_trace_t0_start = trace_t0_start;
		nxt_flow_changed = flow_changed;
		nxt_req_valid = core_valid;
		nxt_req_write = core_write;
		nxt_req_rmw = core_rmw;
		nxt_req_size = core_size;
		nxt_req_fc = core_fc;
		nxt_req_iack_level = req_iack_level;
		nxt_cpu_double_bus_fault = cpu_double_bus_fault;
		nxt_cpu_reset_instr = 1'b0;
		nxt_icache_clear_all = 1'b0;
		nxt_icache_clear_entry = 1'b0;
		nxt_dcache_clear_all = 1'b0;
		nxt_dcache_clear_entry = 1'b0;
		nxt_if_hit_consume_o = 1'b0;
		nxt_bus_iack_vec = bus_iack_vec;
		nxt_ea_mode = ea_mode;
		nxt_ea_reg = ea_reg;
		nxt_ea_sz = ea_sz;
		nxt_ea_do_read = ea_do_read;
		nxt_ea_rmw = ea_rmw;
		nxt_ea_use_sfc = ea_use_sfc;
		nxt_ea_defer_an = ea_defer_an;
		nxt_ea_is_mem = ea_is_mem;
		nxt_ea_is_pcrel = ea_is_pcrel;
		nxt_f_bd_sz = f_bd_sz;
		nxt_f_iis = f_iis;
		nxt_f_is = f_is;
		nxt_exec_alu_op = exec_alu_op;
		nxt_exec_sz = exec_sz;
		nxt_alu_to_dn = alu_to_dn;
		nxt_alu_no_wb = alu_no_wb;
		nxt_alu_src_sext16 = alu_src_sext16;
		nxt_alu_keep_ccr = alu_keep_ccr;
		nxt_op_rx = op_rx;
		nxt_op_ry = op_ry;
		nxt_step_idx = step_idx;
		nxt_rst_wait_cnt = rst_wait_cnt;
		nxt_exc_vec_off = exc_vec_off;
		nxt_exc_fmt = exc_fmt;
		nxt_exc_is_irq = exc_is_irq;
		nxt_in_berr_or_rst_frame = in_berr_or_rst_frame;
		nxt_bf_buf = bf_buf;
		nxt_bf_width = bf_width;
		nxt_bf_dn_idx = bf_dn_idx;
		nxt_bf_op_kind = bf_op_kind;
		nxt_bf_num_bytes = bf_num_bytes;
		nxt_bf_ffo_k = bf_ffo_k;
		nxt_bf_ffo_found = bf_ffo_found;
		nxt_bf_pre_cnt = bf_pre_cnt;
		nxt_bf_ins_cnt = bf_ins_cnt;
		nxt_bf_run_cnt = bf_run_cnt;
		nxt_bf_run_lim = bf_run_lim;
		nxt_bf_msb_q = bf_msb_q;
		nxt_bf_nz_q = bf_nz_q;
		nxt_bf_ins_msb_q = bf_ins_msb_q;
		nxt_bf_ins_nz_q = bf_ins_nz_q;

			nxt_rf_we_q = 1'b0;
			nxt_if_hit_consume_o = 1'b0;
			_do_bresp = 1'b0; _do_wea = 1'b0; _do_ea = 1'b0; _do_bus = 1'b0; _bus_wr = 1'b0; _bus_is_pc = 1'b0; _do_done = 1'b0; _pc_mod = 1'b0; _do_exc = 1'b0; _do_lsr = 1'b0;
			_wea_sel = 2'd0; _wea_sz = 2'd0;
			_ea_m = 3'd0; _ea_r = 3'd0; _ea_s = 2'd0; _ea_rd = 1'b0; _ea_rmw = 1'b0; _ea_sfc = 1'b0; _ea_def = 1'b0; _ea_ret = 7'd0;
			_ea_usefc = 3'd0;
			_bus_s = 2'd0; _bus_fc = 3'd0; _bus_rmw = 1'b0; _bus_ret = 7'd0;
			_exc_vec = 12'd0; _exc_fmt2 = 1'b0; _exc_use_pc = 1'b0; _exc_ea_sel = 2'd0; _exc_ssw_sel = 2'd0;
			_lsr_w = 16'd0;
			_wr_en = 1'b0; _w2_en = 1'b0; _wr_a = 4'd0; _w2_a = 4'd0; _wr_be = 3'd0; _w2_be = 3'd0;
			nxt_cpu_reset_instr = 1'b0;
			nxt_icache_clear_all = 1'b0;
			nxt_icache_clear_entry = 1'b0;
			nxt_dcache_clear_all = 1'b0;
			nxt_dcache_clear_entry = 1'b0;
			nxt_ipl_prev = cpu_ipl_level;
			if ((cpu_ipl_level == 3'd7) && (ipl_prev != 3'd7))
				nxt_nmi_pending = 1'b1;
			case (state)
				7'd0: begin
					nxt_in_berr_or_rst_frame = 1'b1;
					begin _do_bus = 1'b1; bus_a_sel_k = 4'd0; _bus_s = 2'b10; _bus_fc = 3'b110; _bus_ret = 7'd1; end
				end
				7'd1: begin
					begin isp_we_k = 1'b1; isp_sel_k = 3'd0; wr_d_sel_k = 5'd12; end
					begin _do_bus = 1'b1; bus_a_sel_k = 4'd1; _bus_s = 2'b10; _bus_fc = 3'b110; _bus_ret = 7'd2; end
				end
				7'd2: begin
					begin begin pc_we_k = 1'b1; pc_sel_k = 3'd0; end _pc_mod = 1'b1; end
					nxt_in_berr_or_rst_frame = 1'b0;
					nxt_state = 7'd3;
				end
				7'd6:
					if (core_ready) begin
						nxt_req_valid = 1'b0;
						_do_bresp = 1'b1;
					end
				7'd7:
					if (resp_valid) begin
						nxt_req_rmw = 1'b0;
						if (resp_tas_trap)
							begin _do_exc = 1'b1; _exc_vec = 12'h010; end
						else if (resp_berr) begin
							if (core_fc == 3'b111) begin
								nxt_bus_iack_vec = 8'h60;
								nxt_state = bus_ret_state;
							end
							else if (in_berr_or_rst_frame) begin
								nxt_cpu_double_bus_fault = 1'b1;
								nxt_state = 7'd95;
							end
							else
								begin _do_exc = 1'b1; _exc_vec = 12'h008; _exc_fmt2 = 1'b1; _exc_ea_sel = 2'd3; _exc_ba = 1'b1; _exc_ssw_sel = 2'd1; end
						end
						else begin
							nxt_bus_iack_vec = resp_iack_vector;
							_do_bresp = 1'b1;
						end
					end
				7'd8: begin
					begin ea_addr_we_k = 1'b1; ea_addr_sel_k = 3'd0; end
					tmp_fc = (ea_use_sfc ? sfc : fc_data);
					if (ea_do_read)
						begin _do_bus = 1'b1; bus_a_sel_k = 4'd2; _bus_s = ea_sz; _bus_fc = tmp_fc; _bus_rmw = ea_rmw; _bus_ret = 7'd17; end
					else if (ea_ret_state == 26) begin
                        _wr_en = 1'b1;
                        _wr_a = {1'b1, op_rx};
                        _wr_be = 3'b111;
                        wr_d_sel_k = 5'd3;
                        _do_done = 1'b1;
                    end else
                        nxt_state = ea_ret_state;
				end
				7'd9: begin
					begin ea_addr_we_k = 1'b1; ea_addr_sel_k = 3'd1; end
					tmp_fc = (ea_use_sfc ? sfc : fc_data);
					if (ea_do_read)
						begin _do_bus = 1'b1; bus_a_sel_k = 4'd3; _bus_s = ea_sz; _bus_fc = tmp_fc; _bus_rmw = ea_rmw; _bus_ret = 7'd17; end
					else
						nxt_state = ea_ret_state;
				end
				7'd10: begin
					begin ea_addr_we_k = 1'b1; ea_addr_sel_k = 3'd2; end
					tmp_fc = (ea_use_sfc ? sfc : fc_data);
					if (ea_do_read)
						begin _do_bus = 1'b1; bus_a_sel_k = 4'd4; _bus_s = ea_sz; _bus_fc = tmp_fc; _bus_rmw = ea_rmw; _bus_ret = 7'd17; end
					else
						nxt_state = ea_ret_state;
				end
				7'd11: begin
					begin ea_addr_we_k = 1'b1; ea_addr_sel_k = 3'd0; end
					tmp_fc = (ea_use_sfc ? sfc : fc_prog);
					if (ea_do_read)
						begin _do_bus = 1'b1; bus_a_sel_k = 4'd2; _bus_s = ea_sz; _bus_fc = tmp_fc; _bus_rmw = ea_rmw; _bus_ret = 7'd17; end
					else
						nxt_state = ea_ret_state;
				end
				7'd12: begin
					tmp_w = bus_rdata[15:0];
					tmp_b = idx_val_s;
					tmp_c = (ea_is_pcrel ? ea_ext_pc : rf_dc);
					if (!tmp_w[8]) begin
                        f_base_we_k = 1'b1;
                        nxt_f_base = tmp_c;
                        f_idx_we_k = 1'b1;
                        nxt_f_idx = tmp_b;
                        nxt_f_bd_sz = 0;
                        nxt_f_is = 0;
                        nxt_f_iis = 0;
                        nxt_state = 7'd13;
                    end
                    else if ((((tmp_w[5:4] == 2'b00) || tmp_w[3]) || (tmp_w[2:0] == 3'b100)) || (tmp_w[6] && tmp_w[2]))
						begin _do_exc = 1'b1; _exc_vec = 12'h010; end
					else begin
						begin f_base_we_k = 1'b1; nxt_f_base = (tmp_w[7] ? 32'd0 : tmp_c); end
						begin f_idx_we_k = 1'b1; nxt_f_idx = (tmp_w[6] ? 32'd0 : tmp_b); end
						nxt_f_bd_sz = tmp_w[5:4];
						nxt_f_iis = tmp_w[2:0];
						nxt_f_is = tmp_w[6];
						begin f_bd_we_k = 1'b1; nxt_f_bd = 32'd0; end
						begin f_od_we_k = 1'b1; nxt_f_od = 32'd0; end
						if (tmp_w[5:4] == 2'b10) begin
							begin begin pc_we_k = 1'b1; pc_sel_k = 3'd1; end _pc_mod = 1'b1; end
							begin _do_bus = 1'b1; bus_a_sel_k = 4'd6; _bus_is_pc = 1'b1; _bus_s = 2'b01; _bus_fc = fc_prog; _bus_ret = 7'd13; end
						end
						else if (tmp_w[5:4] == 2'b11) begin
							begin begin pc_we_k = 1'b1; pc_sel_k = 3'd2; end _pc_mod = 1'b1; end
							begin _do_bus = 1'b1; bus_a_sel_k = 4'd6; _bus_is_pc = 1'b1; _bus_s = 2'b10; _bus_fc = fc_prog; _bus_ret = 7'd13; end
						end
						else begin
							begin bus_rdata_we_k = 1'b1; bus_rdata_sel_k = 2'd0; end
							nxt_state = 7'd13;
						end
					end
				end
				7'd13: begin
					tmp_a = (f_bd_sz == 2'b10 ? (((bus_rdata[15:0])&16'h8000)?(32'hFFFF0000|(32'h0000FFFF&(bus_rdata[15:0]))):(32'h0000FFFF&(bus_rdata[15:0]))) : (f_bd_sz == 2'b11 ? bus_rdata : 32'd0));
					begin f_bd_we_k = 1'b1; nxt_f_bd = tmp_a; end
					if (f_iis == 3'b000) begin
						begin ea_addr_we_k = 1'b1; ea_addr_sel_k = 3'd3; end
						tmp_fc = (ea_use_sfc ? sfc : (ea_is_pcrel ? fc_prog : fc_data));
						if (ea_do_read)
							begin _do_bus = 1'b1; bus_a_sel_k = 4'd5; _bus_s = ea_sz; _bus_fc = tmp_fc; _bus_rmw = ea_rmw; _bus_ret = 7'd17; end
						else
							nxt_state = ea_ret_state;
					end
					else begin
						begin _do_bus = 1'b1; bus_a_sel_k = 4'd5; _bus_s = 2'b10; _bus_fc = fc_data; _bus_ret = 7'd14; end
					end
				end
				7'd14: begin
					begin f_base_we_k = 1'b1; nxt_f_base = bus_rdata; end
					if (f_iis[1:0] == 2'b10) begin
						begin begin pc_we_k = 1'b1; pc_sel_k = 3'd1; end _pc_mod = 1'b1; end
						begin _do_bus = 1'b1; bus_a_sel_k = 4'd6; _bus_is_pc = 1'b1; _bus_s = 2'b01; _bus_fc = fc_prog; _bus_ret = 7'd15; end
					end
					else if (f_iis[1:0] == 2'b11) begin
						begin begin pc_we_k = 1'b1; pc_sel_k = 3'd2; end _pc_mod = 1'b1; end
						begin _do_bus = 1'b1; bus_a_sel_k = 4'd6; _bus_is_pc = 1'b1; _bus_s = 2'b10; _bus_fc = fc_prog; _bus_ret = 7'd15; end
					end
					else begin
						begin bus_rdata_we_k = 1'b1; bus_rdata_sel_k = 2'd0; end
						nxt_state = 7'd15;
					end
				end
				7'd15: begin
					tmp_a = (f_iis[1:0] == 2'b10 ? (((bus_rdata[15:0])&16'h8000)?(32'hFFFF0000|(32'h0000FFFF&(bus_rdata[15:0]))):(32'h0000FFFF&(bus_rdata[15:0]))) : (f_iis[1:0] == 2'b11 ? bus_rdata : 32'd0));
					begin ea_addr_we_k = 1'b1; ea_addr_sel_k = 3'd3; end
					tmp_fc = (ea_use_sfc ? sfc : fc_data);
					if (ea_do_read)
						begin _do_bus = 1'b1; bus_a_sel_k = 4'd5; _bus_s = ea_sz; _bus_fc = tmp_fc; _bus_rmw = ea_rmw; _bus_ret = 7'd17; end
					else
						nxt_state = ea_ret_state;
				end
				7'd3: begin
					nxt_in_berr_or_rst_frame = 1'b0;
					if (irq_take)
						nxt_state = 7'd82;
					else if (pc[0])
						begin _do_exc = 1'b1; _exc_vec = 12'h00c; _exc_fmt2 = 1'b1; _exc_use_pc = 1'b1; _exc_ea_sel = 2'd2; _exc_ba = 1'b1; _exc_ssw_sel = 2'd2; end
					else begin
						begin op_pc_we_k = 1'b1; nxt_op_pc = pc; end
						nxt_trace_t1_start = sr_t1;
						nxt_trace_t0_start = sr_t0;
						nxt_flow_changed = 1'b0;
						begin begin pc_we_k = 1'b1; pc_sel_k = 3'd1; end _pc_mod = 1'b1; end
						begin _do_bus = 1'b1; bus_a_sel_k = 4'd6; _bus_is_pc = 1'b1; _bus_s = 2'b01; _bus_fc = fc_prog; _bus_ret = 7'd4; end
					end
				end
				EX_DRAIN: _do_done = 1'b1;
                7'd4: if (direct_flags || direct_sum) begin
                    ir_we_k = 1'b1;
                    nxt_ir = bus_rdata[15:0];
                    _do_done = 1'b1;
                end else if (id_hot) begin
                    // A subsequent fetch fault can stack the previous IR in state 88.
                    ir_we_k = 1'b1;
                    nxt_ir = bus_rdata[15:0];
                    if ((issue_pair || pair_address) && !irq_take && !pc[0] &&
                        !(trace_t1_start || (trace_t0_start && flow_changed)))
                        _do_done = 1'b1;
                    else
                        nxt_state = EX_DRAIN;
                end else begin
                    begin ir_we_k = 1'b1; nxt_ir = bus_rdata[15:0]; end
					tmp_w = bus_rdata[15:0];
					nxt_alu_to_dn = 1'b0;
					nxt_alu_no_wb = 1'b0;
					nxt_alu_src_sext16 = 1'b0;
					nxt_alu_keep_ccr = 1'b0;
					nxt_op_rx = dec_q[38] ? tmp_w[2:0] : tmp_w[11:9];
					nxt_op_ry = tmp_w[2:0];
					nxt_bf_op_kind = tmp_w[10:8];
					if (dec_q[36] && !sr_s) begin
						_do_exc = 1'b1; _exc_vec = 12'h020;
					end else begin
						if (dec_q[25]) nxt_exec_sz = dec_q[24:23];
						if (dec_q[31:26] != 6'd63) nxt_exec_alu_op = dec_q[31:26];
						nxt_alu_to_dn      = dec_q[32];
						nxt_alu_no_wb      = dec_q[33];
						nxt_alu_src_sext16 = dec_q[34];
						nxt_alu_keep_ccr   = dec_q[35];
						if (dec_q[37]) nxt_ccr = move_ccr;
						if (dec_q[39]) nxt_step_idx = 5'd0;
						if (dec_q[40]) begin aux_val_we_k = 1'b1; aux_val_sel_k = 4'd0; end
						case (dec_q[22:20])
							3'd1: begin pc_we_k = 1'b1; pc_sel_k = 3'd1; _pc_mod = 1'b1; end
							3'd2: begin pc_we_k = 1'b1; pc_sel_k = 3'd2; _pc_mod = 1'b1; end
							3'd3: begin pc_we_k = 1'b1; pc_sel_k = 3'd3; _pc_mod = 1'b1; nxt_flow_changed = 1'b1; end
							3'd4: if (cc_bus_ok) begin pc_we_k = 1'b1; pc_sel_k = 3'd3; _pc_mod = 1'b1; nxt_flow_changed = 1'b1; end
							default: ;
						endcase
						case (dec_q[45:41])
							5'd1: begin _wr_en = 1'b1; _wr_a = {1'b0, tmp_w[11:9]}; _wr_be = 3'b001; wr_d_sel_k = 5'd2; end
							5'd2: begin _wr_en = 1'b1; _wr_a = {1'b0, tmp_w[11:9]}; _wr_be = 3'b011; wr_d_sel_k = 5'd2; end
							5'd3: begin _wr_en = 1'b1; _wr_a = {1'b0, tmp_w[11:9]}; _wr_be = 3'b111; wr_d_sel_k = 5'd2; end
							5'd4: begin _wr_en = 1'b1; _wr_a = {1'b0, tmp_w[11:9]}; _wr_be = 3'b111; wr_d_sel_k = 5'd4; _w2_en = 1'b1; _w2_a = {1'b1, tmp_w[2:0]}; _w2_be = 3'b111; w2_d_sel_k = 3'd1; end
							5'd5: begin _wr_en = 1'b1; _wr_a = {1'b0, tmp_w[11:9]}; _wr_be = 3'b111; wr_d_sel_k = 5'd7; _w2_en = 1'b1; _w2_a = {1'b0, tmp_w[2:0]}; _w2_be = 3'b111; w2_d_sel_k = 3'd1; end
							5'd6: begin _wr_en = 1'b1; _wr_a = {1'b1, tmp_w[11:9]}; _wr_be = 3'b111; wr_d_sel_k = 5'd1; end
							5'd7: begin _wr_en = 1'b1; _wr_a = {1'b1, tmp_w[11:9]}; _wr_be = 3'b111; wr_d_sel_k = 5'd2; end
							5'd8: begin _wr_en = 1'b1; _wr_a = {1'b1, tmp_w[11:9]}; _wr_be = 3'b111; wr_d_sel_k = 5'd3; end
							5'd9: begin _wr_en = 1'b1; _wr_a = {1'b1, tmp_w[11:9]}; _wr_be = 3'b111; wr_d_sel_k = 5'd4; if (tmp_w[11:9] != tmp_w[2:0]) begin _w2_en = 1'b1; _w2_a = {1'b1, tmp_w[2:0]}; _w2_be = 3'b111; w2_d_sel_k = 3'd2; end end
							5'd10: begin _wr_en = 1'b1; _wr_a = {1'b1, tmp_w[2:0]}; _wr_be = 3'b111; wr_d_sel_k = 5'd3; end
							5'd11: begin _wr_en = 1'b1; _wr_a = {1'b1, tmp_w[2:0]}; _wr_be = 3'b111; wr_d_sel_k = 5'd5; end
							5'd12: begin _wr_en = 1'b1; _wr_a = 4'd15; _wr_be = 3'b111; wr_d_sel_k = 5'd3; end
							5'd13: begin _wr_en = 1'b1; _wr_a = 4'd15; _wr_be = 3'b111; wr_d_sel_k = 5'd4; end
							5'd14: begin _wr_en = 1'b1; _wr_a = 4'd15; _wr_be = 3'b111; wr_d_sel_k = 5'd6; end
							5'd15: begin ext_w0_we_k = 1'b1; nxt_ext_w0 = {1'b0, tmp_w[11:9], tmp_w[8], 11'd0}; end
							5'd16: begin usp_we_k = 1'b1; usp_sel_k = 2'd0; wr_d_sel_k = 5'd4; end
							5'd17: begin src_val_we_k = 1'b1; src_val_sel_k = 4'd0; end
							5'd18: begin src_val_we_k = 1'b1; src_val_sel_k = 4'd1; end
							5'd19: begin src_val_we_k = 1'b1; src_val_sel_k = 4'd2; end
							5'd20: begin src_val_we_k = 1'b1; src_val_sel_k = 4'd3; end
							5'd21: begin src_val_we_k = 1'b1; src_val_sel_k = 4'd4; end
							5'd22: begin dst_val_we_k = 1'b1; dst_val_sel_k = 2'd0; ea_val_we_k = 1'b1; ea_val_sel_k = 4'd0; end
							5'd23: begin dst_val_we_k = 1'b1; dst_val_sel_k = 2'd0; ea_val_we_k = 1'b1; ea_val_sel_k = 4'd3; end
							5'd24: begin dst_val_we_k = 1'b1; dst_val_sel_k = 2'd1; ea_val_we_k = 1'b1; ea_val_sel_k = 4'd1; end
							5'd25: begin dst_val_we_k = 1'b1; dst_val_sel_k = 2'd2; end
							5'd26: begin dst_val_we_k = 1'b1; dst_val_sel_k = 2'd2; ea_val_we_k = 1'b1; ea_val_sel_k = 4'd2; end
							5'd27: begin dst_val_we_k = 1'b1; dst_val_sel_k = 2'd3; end
							default: ;
						endcase
						case (dec_q[2:0])
							3'd0: begin
								_do_exc = 1'b1;
								case (dec_q[5:3])
									3'd1: _exc_vec = 12'h010;
									3'd2: _exc_vec = 12'h028;
									3'd3: _exc_vec = 12'h02c;
									default: begin _exc_vec = {4'h0, 6'd32 + {2'b00, tmp_w[3:0]}, 2'b00}; _exc_use_pc = 1'b1; end
								endcase
							end
							3'd1: begin
								_do_ea = 1'b1; _ea_m = tmp_w[5:3]; _ea_r = tmp_w[2:0];
								_ea_s = dec_q[4:3]; _ea_rd = dec_q[5]; _ea_rmw = dec_q[6];
								_ea_sfc = 1'b0; _ea_def = 1'b0; _ea_ret = dec_q[13:7];
							end
							3'd2: begin
								_do_bus = 1'b1; _bus_wr = dec_q[3]; _bus_is_pc = dec_q[4];
								_bus_s = dec_q[6:5]; _bus_fc = dec_q[4] ? fc_prog : fc_data;
								_bus_ret = dec_q[13:7]; bus_a_sel_k = dec_q[17:14];
								bus_wd_sel_k = {2'd0, dec_q[19:18]};
							end
							3'd3: begin
								if (dec_q[3] && ccr[1]) begin
									_do_exc = 1'b1; _exc_vec = 12'h01c; _exc_fmt2 = 1'b1; _exc_use_pc = 1'b1; _exc_ea_sel = 2'd1;
								end else begin
									_do_done = 1'b1;
								end
							end
							default: begin
								nxt_state = dec_q[9:3];
								if (dec_q[10]) begin
									nxt_cpu_reset_instr = 1'b1;
									nxt_rst_wait_cnt = RESET_OP_WAIT_CYCLES[9:0];
								end
							end
						endcase
					end
				end
				7'd18: begin
                    nxt_ccr = move_ccr;
					if (ir[8:6] == 3'd0) begin
						_wr_en = 1'b1; _wr_a = {1'b0, ir[11:9]}; _wr_be = (exec_sz == 2'b00 ? 3'b001 : exec_sz == 2'b01 ? 3'b011 : 3'b111); wr_d_sel_k = 5'd8;
						_do_done = 1'b1;
					end else if ((ir[8:6] == 3'd2) || (ir[8:6] == 3'd3) || (ir[8:6] == 3'd4)) begin
						if (ir[8:6] != 3'd2) begin _wr_en = 1'b1; _wr_a = {1'b1, ir[11:9]}; _wr_be = 3'b111; wr_d_sel_k = 5'd3; end
						_do_bus = 1'b1; _bus_wr = 1'b1; if (ir[8:6] == 3'd4) bus_a_sel_k = 4'd2; else bus_a_sel_k = 4'd7; bus_wd_sel_k = 4'd3; _bus_s = exec_sz; _bus_fc = fc_data; _bus_ret = 7'd5;
					end else begin
						begin src_val_we_k = 1'b1; src_val_sel_k = 4'd5; end
						begin _do_ea = 1'b1; _ea_m = ir[8:6]; _ea_r = ir[11:9]; _ea_s = exec_sz; _ea_rd = 1'b0; _ea_rmw = 1'b0; _ea_sfc = 1'b0; _ea_def = 1'b0; _ea_ret = 7'd19; end
					end
				end
				7'd19:
					begin _do_wea = 1'b1; _wea_sel = 2'd1; _wea_sz = exec_sz; end
				7'd20: begin
					if (alu_keep_ccr)
						begin _wr_en = 1'b1; _wr_a = {1'b1, op_rx}; _wr_be = 3'b111; wr_d_sel_k = 5'd9; end
					else begin
						nxt_ccr = alu_ccr_out;
						if (!alu_no_wb)
							begin _wr_en = 1'b1; _wr_a = {1'b0, op_rx}; _wr_be = ((exec_sz) == 2'b00 ? 3'b001 : (exec_sz) == 2'b01 ? 3'b011 : 3'b111); wr_d_sel_k = 5'd9; end
					end
					_do_done = 1'b1;
				end
				7'd21: begin
					nxt_ccr = alu_ccr_out;
					if (alu_no_wb)
						_do_done = 1'b1;
					else
						begin _do_wea = 1'b1; _wea_sel = 2'd2; _wea_sz = exec_sz; end
				end
				7'd22: begin
					if (ir[15:8] == 8'h08)
						begin src_val_we_k = 1'b1; src_val_sel_k = 4'd6; end
					else
						case (exec_sz)
							2'b00: begin src_val_we_k = 1'b1; src_val_sel_k = 4'd6; end
							2'b01: begin src_val_we_k = 1'b1; src_val_sel_k = 4'd7; end
							default: begin src_val_we_k = 1'b1; src_val_sel_k = 4'd8; end
						endcase
					begin _do_ea = 1'b1; _ea_m = ir[5:3]; _ea_r = ir[2:0]; _ea_s = exec_sz; _ea_rd = 1'b1; _ea_rmw = 1'b0; _ea_sfc = 1'b0; _ea_def = 1'b0; _ea_ret = 7'd21; end
				end
				7'd24: begin
					tmp_w = bus_rdata[15:0];
					if (ir[6])
						case (ir[11:9])
							3'b000:
								begin _do_lsr = 1'b1; _lsr_w = sr_word | tmp_w; end
							3'b001:
								begin _do_lsr = 1'b1; _lsr_w = sr_word & tmp_w; end
							default:
								begin _do_lsr = 1'b1; _lsr_w = sr_word ^ tmp_w; end
						endcase
					else
						case (ir[11:9])
							3'b000: nxt_ccr = ccr | tmp_w[4:0];
							3'b001: nxt_ccr = ccr & tmp_w[4:0];
							default: nxt_ccr = ccr ^ tmp_w[4:0];
						endcase
					_do_done = 1'b1;
				end
				7'd25: begin
					if (ir[9])
						begin _do_lsr = 1'b1; _lsr_w = ea_val[15:0]; end
					else
						nxt_ccr = ea_val[4:0];
					_do_done = 1'b1;
				end
				7'd26: begin
					begin _wr_en = 1'b1; _wr_a = {1'b1, op_rx}; _wr_be = 3'b111; wr_d_sel_k = 5'd10; end
					_do_done = 1'b1;
				end
				7'd27: begin
					begin _wr_en = 1'b1; _wr_a = {1'b1, 3'd7}; _wr_be = 3'b111; wr_d_sel_k = 5'd6; end
					begin _do_bus = 1'b1; _bus_wr = 1'b1; bus_a_sel_k = 4'd10; bus_wd_sel_k = 4'd4; _bus_s = 2'b10; _bus_fc = fc_data; _bus_ret = 7'd5; end
				end
				7'd28: begin
					begin begin pc_we_k = 1'b1; pc_sel_k = 3'd4; end _pc_mod = 1'b1; end
					nxt_flow_changed = 1'b1;
					_do_done = 1'b1;
				end
				7'd29: begin
					begin _wr_en = 1'b1; _wr_a = {1'b1, 3'd7}; _wr_be = 3'b111; wr_d_sel_k = 5'd6; end
					begin begin pc_we_k = 1'b1; pc_sel_k = 3'd4; end _pc_mod = 1'b1; end
					nxt_flow_changed = 1'b1;
					begin _do_bus = 1'b1; _bus_wr = 1'b1; bus_a_sel_k = 4'd10; bus_wd_sel_k = 4'd2; _bus_s = 2'b10; _bus_fc = fc_data; _bus_ret = 7'd5; end
				end
				7'd30, 7'd31: begin
					if (ir[11:8] == 4'h1) begin
						begin _wr_en = 1'b1; _wr_a = {1'b1, 3'd7}; _wr_be = 3'b111; wr_d_sel_k = 5'd6; end
						begin begin pc_we_k = 1'b1; pc_sel_k = 3'd3; end _pc_mod = 1'b1; end
						nxt_flow_changed = 1'b1;
						begin _do_bus = 1'b1; _bus_wr = 1'b1; bus_a_sel_k = 4'd10; bus_wd_sel_k = 4'd2; _bus_s = 2'b10; _bus_fc = fc_data; _bus_ret = 7'd5; end
					end
					else if ((ir[11:8] == 4'h0) || cc_ir_ok) begin
						begin begin pc_we_k = 1'b1; pc_sel_k = 3'd3; end _pc_mod = 1'b1; end
						nxt_flow_changed = 1'b1;
						_do_done = 1'b1;
					end
					else
						_do_done = 1'b1;
				end
				7'd32: begin
					if (!cc_ir_ok) begin
						tmp_w = rf_da[15:0] - 16'd1;
						begin _wr_en = 1'b1; _wr_a = {1'b0, op_ry}; _wr_be = 3'b011; begin wr_d_sel_k = 5'd11; wr_d_lo16_k = tmp_w; end end
						if (|rf_da[15:0]) begin
							begin begin pc_we_k = 1'b1; pc_sel_k = 3'd3; end _pc_mod = 1'b1; end
							nxt_flow_changed = 1'b1;
						end
					end
					_do_done = 1'b1;
				end
				7'd33:
					begin _do_wea = 1'b1; _wea_sel = 2'd3; _wea_sz = 2'b00; end
				7'd34:
					if (cc_ir_ok)
						begin _do_exc = 1'b1; _exc_vec = 12'h01c; _exc_fmt2 = 1'b1; _exc_use_pc = 1'b1; _exc_ea_sel = 2'd1; end
					else
						_do_done = 1'b1;
				7'd35: begin
					begin begin pc_we_k = 1'b1; pc_sel_k = 3'd0; end _pc_mod = 1'b1; end
					nxt_flow_changed = 1'b1;
					_do_done = 1'b1;
				end
				7'd36: begin
					begin aux_val_we_k = 1'b1; aux_val_sel_k = 4'd1; end
					begin _wr_en = 1'b1; _wr_a = {1'b1, 3'd7}; _wr_be = 3'b111; wr_d_sel_k = 5'd3; end
					begin _do_bus = 1'b1; bus_a_sel_k = 4'd8; _bus_s = 2'b10; _bus_fc = fc_data; _bus_ret = 7'd35; end
				end
				7'd38: begin
					nxt_ccr = bus_rdata[4:0];
					begin _wr_en = 1'b1; _wr_a = {1'b1, 3'd7}; _wr_be = 3'b111; wr_d_sel_k = 5'd6; end
					begin _do_bus = 1'b1; bus_a_sel_k = 4'd8; _bus_s = 2'b10; _bus_fc = fc_data; _bus_ret = 7'd35; end
				end
				7'd40: begin
					begin ext_w0_we_k = 1'b1; nxt_ext_w0 = bus_rdata[15:0]; end
					begin _do_bus = 1'b1; bus_a_sel_k = 4'd10; _bus_s = 2'b10; _bus_fc = fc_data; _bus_ret = 7'd41; end
				end
				7'd41: begin
					begin aux_val_we_k = 1'b1; aux_val_sel_k = 4'd2; end
					begin _do_bus = 1'b1; bus_a_sel_k = 4'd10; _bus_s = 2'b01; _bus_fc = fc_data; _bus_ret = 7'd42; end
				end
				7'd42:
					case (bus_rdata[15:12])
						4'h0: begin
							begin _wr_en = 1'b1; _wr_a = {1'b1, 3'd7}; _wr_be = 3'b111; wr_d_sel_k = 5'd6; end
							begin _do_lsr = 1'b1; _lsr_w = ext_w0; end
							begin begin pc_we_k = 1'b1; pc_sel_k = 3'd5; end _pc_mod = 1'b1; end
							nxt_flow_changed = 1'b1;
							_do_done = 1'b1;
						end
						4'h1: begin
							begin _wr_en = 1'b1; _wr_a = {1'b1, 3'd7}; _wr_be = 3'b111; wr_d_sel_k = 5'd6; end
							begin _do_lsr = 1'b1; _lsr_w = ext_w0; end
							if (!ext_w0[13]) begin
								begin begin pc_we_k = 1'b1; pc_sel_k = 3'd5; end _pc_mod = 1'b1; end
								nxt_flow_changed = 1'b1;
								_do_done = 1'b1;
							end
							else
								begin _do_bus = 1'b1; if (ext_w0[12]) bus_a_sel_k = 4'd11; else bus_a_sel_k = 4'd2; _bus_s = 2'b01; _bus_fc = 3'b101; _bus_ret = 7'd40; end
						end
						4'h2: begin
							begin _wr_en = 1'b1; _wr_a = {1'b1, 3'd7}; _wr_be = 3'b111; wr_d_sel_k = 5'd6; end
							begin _do_lsr = 1'b1; _lsr_w = ext_w0; end
							begin begin pc_we_k = 1'b1; pc_sel_k = 3'd5; end _pc_mod = 1'b1; end
							nxt_flow_changed = 1'b1;
							_do_done = 1'b1;
						end
						default:
							begin _do_exc = 1'b1; _exc_vec = 12'h038; end
					endcase
				7'd43: begin
					begin aux_val_we_k = 1'b1; aux_val_sel_k = 4'd3; end
					_wr_en = 1'b1; _wr_a = 4'd15; _wr_be = 3'b111; wr_d_sel_k = 5'd6;
					if (op_ry != 3'd7) begin _w2_en = 1'b1; _w2_a = {1'b1, op_ry}; _w2_be = 3'b111; w2_d_sel_k = 3'd3; end
					begin _do_bus = 1'b1; _bus_wr = 1'b1; bus_a_sel_k = 4'd10; if (op_ry == 3'd7) bus_wd_sel_k = 4'd5; else bus_wd_sel_k = 4'd6; _bus_s = 2'b10; _bus_fc = fc_data; _bus_ret = 7'd44; end
				end
				7'd44: begin
					begin _wr_en = 1'b1; _wr_a = {1'b1, 3'd7}; _wr_be = 3'b111; wr_d_sel_k = 5'd6; end
					_do_done = 1'b1;
				end
				7'd45: begin
					if (op_ry == 3'd7) begin _wr_en = 1'b1; _wr_a = 4'd15; _wr_be = 3'b111; wr_d_sel_k = 5'd12; end
					else begin _wr_en = 1'b1; _wr_a = 4'd15; _wr_be = 3'b111; wr_d_sel_k = 5'd6; _w2_en = 1'b1; _w2_a = {1'b1, op_ry}; _w2_be = 3'b111; w2_d_sel_k = 3'd4; end
					_do_done = 1'b1;
				end
				7'd46: begin
					movem_mask_we_k = 1'b1;
                    movem_init_an_we_k = 1'b1;
                    nxt_movem_init_an = _ea_an_upd;
                    nxt_movem_mask = first_mask >> first_skip;
                    nxt_step_idx = {1'b0, upper_mask, first_skip};
                    _do_ea = 1'b1;
                    _ea_m = ir[5:3];
                    _ea_r = ir[2:0];
                    _ea_s = exec_sz;
                    _ea_def = 1'b1;
                    // The empty mask must never update a base register.
                    _ea_ret = bus_rdata[15:0] == 0 ? 7'd47 : 7'd48;
                end
                7'd47: _do_done = 1'b1;
                7'd48: begin
					tmp_b = (exec_sz == 2'b10 ? 32'd4 : 32'd2);
					if ((step_idx == 5'd16) || (movem_mask == 16'd0)) begin
						if (!ir[10] && (ir[5:3] == 3'd4))
							begin _wr_en = 1'b1; _wr_a = {1'b1, op_ry}; _wr_be = 3'b111; wr_d_sel_k = 5'd10; end
						else if (ir[10] && (ir[5:3] == 3'd3))
							begin _wr_en = 1'b1; _wr_a = {1'b1, op_ry}; _wr_be = 3'b111; wr_d_sel_k = 5'd10; end
						_do_done = 1'b1;
					end
					else if (movem_mask[7:0] == 0) begin
                        movem_mask_we_k = 1'b1;
                        nxt_movem_mask = {8'd0, movem_mask[15:8]};
                        nxt_step_idx = step_idx + 5'd8;
                    end else if (movem_mask[3:0] == 0) begin
                        movem_mask_we_k = 1'b1;
                        nxt_movem_mask = {4'd0, movem_mask[15:4]};
                        nxt_step_idx = step_idx + 5'd4;
                    end else if (!movem_mask[0]) begin
						begin movem_mask_we_k = 1'b1; nxt_movem_mask = {1'b0, movem_mask[15:1]}; end
						nxt_step_idx = step_idx + 5'd1;
					end
					else begin
						begin movem_mask_we_k = 1'b1; nxt_movem_mask = {1'b0, movem_mask[15:1]}; end
						if (!ir[10]) begin
							if (ir[5:3] == 3'd4) begin
								begin ea_addr_we_k = 1'b1; ea_addr_sel_k = 3'd0; end
								nxt_step_idx = step_idx + 5'd1;
								_do_bus = 1'b1; _bus_wr = 1'b1; bus_a_sel_k = 4'd2; _bus_s = exec_sz; _bus_fc = fc_data; _bus_ret = 7'd48;
								if (step_idx < 5'd8) begin
									if ((3'd7 - step_idx[2:0]) == op_ry) bus_wd_sel_k = 4'd7;
									else bus_wd_sel_k = 4'd6;
								end else bus_wd_sel_k = 4'd8;
							end
							else begin
								begin ea_addr_we_k = 1'b1; ea_addr_sel_k = 3'd0; end
								nxt_step_idx = step_idx + 5'd1;
								_do_bus = 1'b1; _bus_wr = 1'b1; bus_a_sel_k = 4'd12; _bus_s = exec_sz; _bus_fc = fc_data; _bus_ret = 7'd48;
								if (step_idx < 5'd8) bus_wd_sel_k = 4'd8; else bus_wd_sel_k = 4'd6;
							end
						end
						else begin
							begin ea_addr_we_k = 1'b1; ea_addr_sel_k = 3'd0; end
							begin _do_bus = 1'b1; bus_a_sel_k = 4'd12; _bus_s = exec_sz; _bus_fc = (ea_is_pcrel ? fc_prog : fc_data); _bus_ret = 7'd49; end
						end
					end
				end
				7'd50: begin
					begin ea_addr_we_k = 1'b1; ea_addr_sel_k = 3'd0; end
					begin aux_val_we_k = 1'b1; aux_val_sel_k = 4'd4; end
					nxt_step_idx = 5'd0;
					nxt_state = 7'd51;
				end
				7'd51: begin
					tmp_a = (ir[6] ? 32'd4 : 32'd2);
					if ({27'd0, step_idx} == tmp_a) begin
						if (!ir[7]) begin
							if (ir[6])
								begin _wr_en = 1'b1; _wr_a = {1'b0, op_rx}; _wr_be = 3'b111; wr_d_sel_k = 5'd14; end
							else
								begin _wr_en = 1'b1; _wr_a = {1'b0, op_rx}; _wr_be = 3'b011; begin wr_d_sel_k = 5'd11; wr_d_lo16_k = aux_val[15:0]; end end
						end
						_do_done = 1'b1;
					end
					else if (!ir[7])
						begin _do_bus = 1'b1; bus_a_sel_k = 4'd2; _bus_s = 2'b00; _bus_fc = fc_data; _bus_ret = 7'd52; end
					else begin
						nxt_step_idx = step_idx + 5'd1;
						begin _do_bus = 1'b1; _bus_wr = 1'b1; bus_a_sel_k = 4'd2; begin bus_wd_sel_k = 4'd9; bus_wd_lo16_k = {8'd0, movep_wr_byte}; end _bus_s = 2'b00; _bus_fc = fc_data; _bus_ret = 7'd51; end
					end
				end
				7'd52: begin
					begin aux_val_we_k = 1'b1; aux_val_sel_k = 4'd5; end
					nxt_step_idx = step_idx + 5'd1;
					nxt_state = 7'd51;
				end
				7'd53: begin
					tmp_w = bus_rdata[15:0];
					begin ext_w0_we_k = 1'b1; nxt_ext_w0 = tmp_w; end
					if (tmp_w[15] || (tmp_w[9:3] != 7'd0))
						begin _do_exc = 1'b1; _exc_vec = 12'h010; end
					else
						begin _do_ea = 1'b1; _ea_m = ir[5:3]; _ea_r = ir[2:0]; _ea_s = 2'b10; _ea_rd = 1'b1; _ea_rmw = 1'b0; _ea_sfc = 1'b0; _ea_def = 1'b0; _ea_ret = 7'd54; end
				end
				WORD_PRODUCT: begin
                    nxt_ccr = {ccr[4], word_product[31], word_left == 0 || word_right == 0, 2'b00};
                    _wr_en = 1'b1;
                    _wr_a = {1'b0, op_rx};
                    _wr_be = 3'b111;
                    wr_d_sel_k = 5'd22;
                    _do_done = 1'b1;
                end
                7'd54: nxt_state = md_launch ? 7'd55 : WORD_PRODUCT;
				7'd55:
					if (md_done) begin
						if (md_div_zero) begin
							nxt_ccr = {ccr[4], 4'b0000};
							begin _do_exc = 1'b1; _exc_vec = 12'h014; _exc_fmt2 = 1'b1; _exc_use_pc = 1'b1; _exc_ea_sel = 2'd1; end
						end
						else if (md_is_div && md_ovf) begin
							nxt_ccr = {ccr[4], ccr[3:2], 2'b10};
							_do_done = 1'b1;
						end
						else begin
							nxt_ccr = {ccr[4], md_n, md_z, md_ovf, 1'b0};
							if (md_is_word)
								begin _wr_en = 1'b1; _wr_a = {1'b0, op_rx}; _wr_be = 3'b111; wr_d_sel_k = 5'd15; end
							else if (md_is_div) begin
								_wr_en = 1'b1; _wr_a = {1'b0, ext_w0[2:0]}; _wr_be = 3'b111; wr_d_sel_k = 5'd16;
								_w2_en = 1'b1; _w2_a = {1'b0, ext_w0[14:12]}; _w2_be = 3'b111; w2_d_sel_k = 3'd5;
							end
							else begin
								if (md_is_64bit) begin
									_wr_en = 1'b1; _wr_a = {1'b0, ext_w0[2:0]}; _wr_be = 3'b111; wr_d_sel_k = 5'd16;
									_w2_en = 1'b1; _w2_a = {1'b0, ext_w0[14:12]}; _w2_be = 3'b111; w2_d_sel_k = 3'd5;
								end else begin
									_wr_en = 1'b1; _wr_a = {1'b0, ext_w0[14:12]}; _wr_be = 3'b111; wr_d_sel_k = 5'd15;
								end
							end
							_do_done = 1'b1;
						end
					end
				7'd56: nxt_state = CHK_RESULT;
                CHK_RESULT: begin
					if (bound_negative) begin
						nxt_ccr = {ccr[4], 1'b1, bound_zero, 2'b00};
						begin _do_exc = 1'b1; _exc_vec = 12'h018; _exc_fmt2 = 1'b1; _exc_use_pc = 1'b1; _exc_ea_sel = 2'd1; end
					end
					else if (bound_high) begin
						nxt_ccr = {ccr[4], 1'b0, bound_zero, 2'b00};
						begin _do_exc = 1'b1; _exc_vec = 12'h018; _exc_fmt2 = 1'b1; _exc_use_pc = 1'b1; _exc_ea_sel = 2'd1; end
					end
					else begin
						nxt_ccr = {ccr[4], bound_negative, bound_zero, 2'b00};
						_do_done = 1'b1;
					end
				end
				7'd57: begin
					begin ext_w0_we_k = 1'b1; nxt_ext_w0 = bus_rdata[15:0]; end
					if (bus_rdata[10:0] != 11'd0)
						begin _do_exc = 1'b1; _exc_vec = 12'h010; end
					else
						begin _do_ea = 1'b1; _ea_m = ir[5:3]; _ea_r = ir[2:0]; _ea_s = exec_sz; _ea_rd = 1'b0; _ea_rmw = 1'b0; _ea_sfc = 1'b0; _ea_def = 1'b0; _ea_ret = 7'd58; end
				end
				7'd58:
					begin _do_bus = 1'b1; bus_a_sel_k = 4'd12; _bus_s = exec_sz; _bus_fc = (ea_is_pcrel ? fc_prog : fc_data); _bus_ret = 7'd59; end
				7'd59: begin
					begin aux_val_we_k = 1'b1; aux_val_sel_k = 4'd2; end
					tmp_a = (exec_sz == 2'b00 ? 32'd1 : (exec_sz == 2'b01 ? 32'd2 : 32'd4));
					begin _do_bus = 1'b1; bus_a_sel_k = 4'd2; _bus_s = exec_sz; _bus_fc = (ea_is_pcrel ? fc_prog : fc_data); _bus_ret = 7'd60; end
				end
				7'd60: nxt_state = CMP2_RESULT;
                CMP2_RESULT: begin
					nxt_ccr = {ccr[4], ccr[3], bound_equal, ccr[1], bound_out};
					if (ext_w0[11] && bound_out)
						begin _do_exc = 1'b1; _exc_vec = 12'h018; _exc_fmt2 = 1'b1; _exc_use_pc = 1'b1; _exc_ea_sel = 2'd1; end
					else
						_do_done = 1'b1;
				end
				7'd61: begin
					tmp_w = bus_rdata[15:0];
					begin ext_w0_we_k = 1'b1; nxt_ext_w0 = tmp_w; end
					if ((tmp_w[15:9] != 7'd0) || (tmp_w[5:3] != 3'd0))
						begin _do_exc = 1'b1; _exc_vec = 12'h010; end
					else begin
						nxt_op_ry = tmp_w[2:0];
						nxt_op_rx = tmp_w[8:6];
						begin src_val_we_k = 1'b1; src_val_sel_k = 4'd0; end
						begin _do_ea = 1'b1; _ea_m = ir[5:3]; _ea_r = ir[2:0]; _ea_s = exec_sz; _ea_rd = 1'b1; _ea_rmw = 1'b1; _ea_sfc = 1'b0; _ea_def = 1'b0; _ea_ret = CAS_ISSUE; end
					end
				end
				CAS_ISSUE: nxt_state = 7'd62;
                7'd62: begin
					nxt_ccr = alu_ccr_out;
					if (cas_match)
						begin _do_bus = 1'b1; _bus_wr = 1'b1; bus_a_sel_k = 4'd12; bus_wd_sel_k = 4'd8; _bus_s = exec_sz; _bus_fc = fc_data; _bus_ret = 7'd5; end
					else begin
						begin _wr_en = 1'b1; _wr_a = {1'b0, op_ry}; _wr_be = ((exec_sz) == 2'b00 ? 3'b001 : (exec_sz) == 2'b01 ? 3'b011 : 3'b111); wr_d_sel_k = 5'd8; end
						begin _do_bus = 1'b1; _bus_wr = 1'b1; bus_a_sel_k = 4'd12; bus_wd_sel_k = 4'd3; _bus_s = exec_sz; _bus_fc = fc_data; _bus_ret = 7'd5; end
					end
				end
				7'd63: begin
					tmp_w = bus_rdata[15:0];
					begin ext_w0_we_k = 1'b1; nxt_ext_w0 = tmp_w; end
					if (tmp_w[10:0] != 11'd0)
						begin _do_exc = 1'b1; _exc_vec = 12'h010; end
					else begin
						begin src_val_we_k = 1'b1; src_val_sel_k = 4'd9; end
						if (tmp_w[11])
							begin _do_ea = 1'b1; _ea_m = ir[5:3]; _ea_r = ir[2:0]; _ea_s = exec_sz; _ea_rd = 1'b0; _ea_rmw = 1'b0; _ea_sfc = 1'b0; _ea_def = 1'b0; _ea_ret = 7'd64; end
						else
							begin _do_ea = 1'b1; _ea_m = ir[5:3]; _ea_r = ir[2:0]; _ea_s = exec_sz; _ea_rd = 1'b1; _ea_rmw = 1'b0; _ea_sfc = 1'b1; _ea_def = 1'b0; _ea_ret = 7'd65; end
					end
				end
				7'd64:
					begin _do_bus = 1'b1; _bus_wr = 1'b1; bus_a_sel_k = 4'd12; bus_wd_sel_k = 4'd10; _bus_s = exec_sz; _bus_fc = dfc; _bus_ret = 7'd5; end
				7'd65: begin
					if (ext_w0[15])
						begin _wr_en = 1'b1; _wr_a = {1'b1, ext_w0[14:12]}; _wr_be = 3'b111; wr_d_sel_k = 5'd17; end
					else
						begin _wr_en = 1'b1; _wr_a = {1'b0, ext_w0[14:12]}; _wr_be = ((exec_sz) == 2'b00 ? 3'b001 : (exec_sz) == 2'b01 ? 3'b011 : 3'b111); wr_d_sel_k = 5'd8; end
					_do_done = 1'b1;
				end
				7'd66: begin
					begin src_val_we_k = 1'b1; src_val_sel_k = 4'd8; end
					if (exec_alu_op == 6'd3) begin
						begin ea_addr_we_k = 1'b1; ea_addr_sel_k = 3'd4; end
						begin _wr_en = 1'b1; _wr_a = {1'b1, op_rx}; _wr_be = 3'b111; wr_d_sel_k = 5'd3; end
						begin _do_bus = 1'b1; bus_a_sel_k = 4'd9; _bus_s = exec_sz; _bus_fc = fc_data; _bus_ret = 7'd67; end
					end
					else begin
						begin ea_addr_we_k = 1'b1; ea_addr_sel_k = 3'd0; end
						begin _wr_en = 1'b1; _wr_a = {1'b1, op_rx}; _wr_be = 3'b111; wr_d_sel_k = 5'd3; end
						begin _do_bus = 1'b1; bus_a_sel_k = 4'd2; _bus_s = exec_sz; _bus_fc = fc_data; _bus_ret = 7'd67; end
					end
				end
				7'd67: nxt_state = EX_MEM;
                EX_MEM: begin
					nxt_ccr = alu_ccr_out;
					if (alu_no_wb)
						_do_done = 1'b1;
					else
						begin _do_bus = 1'b1; _bus_wr = 1'b1; bus_a_sel_k = 4'd12; bus_wd_sel_k = 4'd11; _bus_s = exec_sz; _bus_fc = fc_data; _bus_ret = 7'd5; end
				end
				7'd68: begin
					begin ext_w0_we_k = 1'b1; nxt_ext_w0 = bus_rdata[15:0]; end
					if (ir[7:6] == 2'b01) begin
						if (!ir[3]) begin
							tmp_w = adjusted_word;
							begin _wr_en = 1'b1; _wr_a = {1'b0, op_rx}; _wr_be = 3'b001; begin wr_d_sel_k = 5'd11; wr_d_lo16_k = {8'd0, tmp_w[11:8], tmp_w[3:0]}; end end
							_do_done = 1'b1;
						end
						else begin
							begin _wr_en = 1'b1; _wr_a = {1'b1, op_ry}; _wr_be = 3'b111; wr_d_sel_k = 5'd3; end
							begin _do_bus = 1'b1; bus_a_sel_k = 4'd2; _bus_s = 2'b00; _bus_fc = fc_data; _bus_ret = 7'd69; end
						end
					end
					else if (!ir[3]) begin
						tmp_w = adjusted_word;
						begin _wr_en = 1'b1; _wr_a = {1'b0, op_rx}; _wr_be = 3'b011; begin wr_d_sel_k = 5'd11; wr_d_lo16_k = tmp_w; end end
						_do_done = 1'b1;
					end
					else begin
						begin _wr_en = 1'b1; _wr_a = {1'b1, op_ry}; _wr_be = 3'b111; wr_d_sel_k = 5'd3; end
						begin _do_bus = 1'b1; bus_a_sel_k = 4'd2; _bus_s = 2'b00; _bus_fc = fc_data; _bus_ret = 7'd69; end
					end
				end
				7'd69:
					if (ir[7:6] == 2'b01) begin
						begin aux_val_we_k = 1'b1; aux_val_sel_k = 4'd6; end
						begin _wr_en = 1'b1; _wr_a = {1'b1, op_ry}; _wr_be = 3'b111; wr_d_sel_k = 5'd3; end
						begin _do_bus = 1'b1; bus_a_sel_k = 4'd2; _bus_s = 2'b00; _bus_fc = fc_data; _bus_ret = 7'd70; end
					end
					else begin
						tmp_w = adjusted_word;
						begin aux_val_we_k = 1'b1; aux_val_sel_k = 4'd7; end
						begin _wr_en = 1'b1; _wr_a = {1'b1, op_rx}; _wr_be = 3'b111; wr_d_sel_k = 5'd3; end
						begin _do_bus = 1'b1; _bus_wr = 1'b1; bus_a_sel_k = 4'd2; begin bus_wd_sel_k = 4'd9; bus_wd_lo16_k = {8'd0, tmp_w[7:0]}; end _bus_s = 2'b00; _bus_fc = fc_data; _bus_ret = 7'd71; end
					end
				7'd70: begin
					tmp_w = adjusted_word;
					begin _wr_en = 1'b1; _wr_a = {1'b1, op_rx}; _wr_be = 3'b111; wr_d_sel_k = 5'd3; end
					begin _do_bus = 1'b1; _bus_wr = 1'b1; bus_a_sel_k = 4'd2; begin bus_wd_sel_k = 4'd9; bus_wd_lo16_k = {8'd0, tmp_w[11:8], tmp_w[3:0]}; end _bus_s = 2'b00; _bus_fc = fc_data; _bus_ret = 7'd5; end
				end
				7'd71: begin
					begin _wr_en = 1'b1; _wr_a = {1'b1, op_rx}; _wr_be = 3'b111; wr_d_sel_k = 5'd3; end
					begin _do_bus = 1'b1; _bus_wr = 1'b1; bus_a_sel_k = 4'd2; begin bus_wd_sel_k = 4'd9; bus_wd_lo16_k = {8'd0, aux_val[15:8]}; end _bus_s = 2'b00; _bus_fc = fc_data; _bus_ret = 7'd5; end
				end
				7'd72: begin
					tmp_w = bus_rdata[15:0];
					if ((tmp_w[15] || (tmp_w[11] && (tmp_w[10:9] != 2'd0))) || (tmp_w[5] && (tmp_w[4:3] != 2'd0)))
						begin _do_exc = 1'b1; _exc_vec = 12'h010; end
					else begin
						nxt_bf_dn_idx = tmp_w[14:12];
						begin bf_offset_we_k = 1'b1; nxt_bf_offset = (tmp_w[11] ? rf_da : {27'd0, tmp_w[10:6]}); end
						tmp_a = (tmp_w[5] ? {27'd0, rf_db[4:0]} : {27'd0, tmp_w[4:0]});
						nxt_bf_width = (tmp_a[4:0] == 5'd0 ? 6'd32 : {1'b0, tmp_a[4:0]});
						begin _do_ea = 1'b1; _ea_m = ir[5:3]; _ea_r = ir[2:0]; _ea_s = 2'b10; _ea_rd = ir[5:3] == 3'd0; _ea_rmw = 1'b0; _ea_sfc = 1'b0; _ea_def = 1'b0; _ea_ret = 7'd73; end
					end
				end
				7'd73:
					if (!ea_is_mem)
						nxt_state = 7'd76;
					else begin
						begin ea_addr_we_k = 1'b1; ea_addr_sel_k = 3'd0; end
						tmp_b = {28'd0, (({3'd0, bf_offset[2:0]} + bf_width + 6'd7) >> 3)};
						nxt_bf_num_bytes = tmp_b[2:0];
						nxt_bf_buf = 40'd0;
						nxt_step_idx = 5'd0;
						begin _do_bus = 1'b1; bus_a_sel_k = 4'd2; _bus_s = 2'b10; _bus_fc = (ea_is_pcrel ? fc_prog : fc_data); _bus_ret = 7'd74; end
					end
				7'd74: begin
					nxt_bf_buf[39:8] = bus_rdata;
					if (bf_num_bytes == 3'd5)
						begin _do_bus = 1'b1; bus_a_sel_k = 4'd2; _bus_s = 2'b00; _bus_fc = (ea_is_pcrel ? fc_prog : fc_data); _bus_ret = 7'd75; end
					else
						nxt_state = 7'd76;
				end
				7'd75: begin
					nxt_bf_buf[7:0] = bus_rdata[7:0];
					nxt_state = 7'd76;
				end
				7'd110: begin
                    nxt_ccr = {ccr[4], bf_msb_q, alu_ccr_out[2], 2'b00};
                    if (bf_op_kind != 0) begin
                        _wr_en = 1'b1;
                        _wr_a = {1'b0, bf_dn_idx};
                        _wr_be = 3'b111;
                        wr_d_sel_k = 5'd9;
                    end
                    _do_done = 1'b1;
                end
                7'd76: if (!ea_is_mem && (bf_op_kind == 0 || bf_op_kind == 1 || bf_op_kind == 3)) begin
                    nxt_bf_msb_q = alu_res_out[31];
                    nxt_state = 7'd110;
                end else begin
                    begin aux_val_we_k = 1'b1; aux_val_sel_k = 4'd4; end
					begin src_val_we_k = 1'b1; src_val_sel_k = 4'd0; end
					nxt_bf_ffo_k = bf_width;
					nxt_bf_ffo_found = 1'b0;
					nxt_bf_msb_q = 1'b0;
					nxt_bf_nz_q = 1'b0;
					nxt_bf_ins_msb_q = 1'b0;
					nxt_bf_ins_nz_q = 1'b0;
					nxt_bf_pre_cnt = bf_bit_pos5;
					nxt_bf_ins_cnt = (bf_op_kind == 3'b111 && bf_width != 6'd32) ? (5'd0 - bf_width[4:0]) : 5'd0;
					nxt_bf_run_cnt = 7'd0;
					nxt_bf_run_lim = !bf_op_wr ? {1'b0, bf_width} : ea_is_mem ? (7'd40 - {2'b00, bf_bit_pos5}) : ((bf_bit_pos5 == 5'd0) ? 7'd32 : (7'd64 - {2'b00, bf_bit_pos5}));
					if (bf_bit_pos5 == 5'd0 && (bf_op_kind != 3'b111 || bf_width == 6'd32))
						nxt_state = 7'd99;
					else
						nxt_state = 7'd98;
				end
				7'd98: begin
					if (bf_pre_cnt == 5'd0 && bf_ins_cnt == 5'd0)
						nxt_state = 7'd99;
					else begin
						if (bf_pre_cnt >= 5'd4) begin
							nxt_bf_pre_cnt = bf_pre_cnt - 5'd4;
							if (ea_is_mem) nxt_bf_buf = {bf_buf[35:0], bf_buf[39:36]};
							else           begin ea_val_we_k = 1'b1; ea_val_sel_k = 4'd4; end
						end else if (bf_pre_cnt != 5'd0) begin
							nxt_bf_pre_cnt = bf_pre_cnt - 5'd1;
							if (ea_is_mem) nxt_bf_buf = {bf_buf[38:0], bf_buf[39]};
							else           begin ea_val_we_k = 1'b1; ea_val_sel_k = 4'd5; end
						end
						if (bf_ins_cnt >= 5'd4) begin
							nxt_bf_ins_cnt = bf_ins_cnt - 5'd4;
							begin src_val_we_k = 1'b1; src_val_sel_k = 4'd10; end
						end else if (bf_ins_cnt != 5'd0) begin
							nxt_bf_ins_cnt = bf_ins_cnt - 5'd1;
							begin src_val_we_k = 1'b1; src_val_sel_k = 4'd11; end
						end
						if ((bf_pre_cnt == 5'd0 || bf_pre_cnt == 5'd1 || bf_pre_cnt == 5'd4) &&
						    (bf_ins_cnt == 5'd0 || bf_ins_cnt == 5'd1 || bf_ins_cnt == 5'd4))
							nxt_state = 7'd99;
					end
				end
				7'd99: begin
					if ((bf_in_field && ((bf_run_cnt + 7'd4) <= {1'b0, bf_width})) ||
					    (!bf_in_field && ((bf_run_cnt + 7'd4) <= bf_run_lim))) begin
						if (bf_in_field) begin
							if (bf_run_cnt == 7'd0) begin
								nxt_bf_msb_q = bf_in4[3];
								nxt_bf_ins_msb_q = src_val[31];
								begin aux_val_we_k = 1'b1; aux_val_sel_k = 4'd8; end
							end else
								begin aux_val_we_k = 1'b1; aux_val_sel_k = 4'd9; end
							nxt_bf_nz_q = bf_nz_q | (|bf_in4);
							nxt_bf_ins_nz_q = bf_ins_nz_q | (|src_val[31:28]);
							if (!bf_ffo_found && (|bf_in4)) begin
								nxt_bf_ffo_found = 1'b1;
								nxt_bf_ffo_k = bf_run_cnt[5:0] + (bf_in4[3] ? 6'd0 : bf_in4[2] ? 6'd1 : bf_in4[1] ? 6'd2 : 6'd3);
							end
							begin src_val_we_k = 1'b1; src_val_sel_k = 4'd10; end
						end
						if (ea_is_mem) nxt_bf_buf = {bf_buf[35:0], bf_out4};
						else           begin ea_val_we_k = 1'b1; ea_val_sel_k = 4'd6; end
						nxt_bf_run_cnt = bf_run_cnt + 7'd4;
						if ((bf_run_cnt + 7'd4) == bf_run_lim)
							nxt_state = 7'd100;
					end else begin
						if (bf_in_field) begin
							if (bf_run_cnt == 7'd0) begin
								nxt_bf_msb_q = bf_in_bit;
								nxt_bf_ins_msb_q = src_val[31];
								begin aux_val_we_k = 1'b1; aux_val_sel_k = 4'd10; end
							end else
								begin aux_val_we_k = 1'b1; aux_val_sel_k = 4'd11; end
							nxt_bf_nz_q = bf_nz_q | bf_in_bit;
							nxt_bf_ins_nz_q = bf_ins_nz_q | src_val[31];
							if (!bf_ffo_found && bf_in_bit) begin
								nxt_bf_ffo_found = 1'b1;
								nxt_bf_ffo_k = bf_run_cnt[5:0];
							end
							begin src_val_we_k = 1'b1; src_val_sel_k = 4'd11; end
						end
						if (ea_is_mem) nxt_bf_buf = {bf_buf[38:0], bf_out_bit};
						else           begin ea_val_we_k = 1'b1; ea_val_sel_k = 4'd7; end
						nxt_bf_run_cnt = bf_run_cnt + 7'd1;
						if ((bf_run_cnt + 7'd1) == bf_run_lim)
							nxt_state = 7'd100;
					end
				end
				7'd100: begin
					if (bf_op_kind == 3'b111)
						nxt_ccr = {ccr[4], bf_ins_msb_q, ~bf_ins_nz_q, 2'b00};
					else
						nxt_ccr = {ccr[4], bf_msb_q, ~bf_nz_q, 2'b00};
					case (bf_op_kind)
						3'b000: _do_done = 1'b1;
						3'b001, 3'b011: begin
							_wr_en = 1'b1; _wr_a = {1'b0, bf_dn_idx}; _wr_be = 3'b111; wr_d_sel_k = 5'd14;
							_do_done = 1'b1;
						end
						3'b101: begin
							_wr_en = 1'b1; _wr_a = {1'b0, bf_dn_idx}; _wr_be = 3'b111; wr_d_sel_k = 5'd3;
							_do_done = 1'b1;
						end
						default:
							if (!ea_is_mem) begin
								_wr_en = 1'b1; _wr_a = {1'b0, ea_reg}; _wr_be = 3'b111; wr_d_sel_k = 5'd8;
								_do_done = 1'b1;
							end else begin
								nxt_step_idx = 5'd0;
								nxt_state = 7'd77;
							end
					endcase
				end
				7'd77:
					if (step_idx[2:0] == bf_num_bytes)
						_do_done = 1'b1;
					else begin
						nxt_bf_buf = {bf_buf[31:0], 8'd0};
						nxt_step_idx = step_idx + 5'd1;
						begin _do_bus = 1'b1; _bus_wr = 1'b1; bus_a_sel_k = 4'd2; begin bus_wd_sel_k = 4'd9; bus_wd_lo16_k = {8'd0, bf_buf[39:32]}; end _bus_s = 2'b00; _bus_fc = fc_data; _bus_ret = 7'd77; end
					end
				7'd78: begin
					tmp_w = bus_rdata[15:0];
					if (ir[0] == 1'b0) begin
						if (movec_rd_ok) begin
							begin _wr_en = 1'b1; _wr_a = tmp_w[15:12]; _wr_be = 3'b111; wr_d_sel_k = 5'd18; end
							_do_done = 1'b1;
						end else
							begin _do_exc = 1'b1; _exc_vec = 12'h010; end
					end
					else
						case (tmp_w[11:0])
							12'h000: begin nxt_sfc = movec_wr_val[2:0]; _do_done = 1'b1; end
							12'h001: begin nxt_dfc = movec_wr_val[2:0]; _do_done = 1'b1; end
							12'h002: begin
								begin cacr_we_k = 1'b1; nxt_cacr = movec_wr_val & 32'h00003313; end
								nxt_icache_clear_entry = movec_wr_val[2];
								nxt_icache_clear_all = movec_wr_val[3];
								nxt_dcache_clear_entry = movec_wr_val[10];
								nxt_dcache_clear_all = movec_wr_val[11];
								_do_done = 1'b1;
							end
							12'h800: begin begin usp_we_k = 1'b1; usp_sel_k = 2'd1; wr_d_sel_k = 5'd23; end _do_done = 1'b1; end
							12'h801: begin begin vbr_we_k = 1'b1; nxt_vbr = movec_wr_val; end _do_done = 1'b1; end
							12'h802: begin begin caar_we_k = 1'b1; nxt_caar = movec_wr_val; end _do_done = 1'b1; end
							12'h803: begin begin msp_we_k = 1'b1; msp_sel_k = 2'd0; wr_d_sel_k = 5'd23; end _do_done = 1'b1; end
							12'h804: begin begin isp_we_k = 1'b1; isp_sel_k = 3'd1; wr_d_sel_k = 5'd23; end _do_done = 1'b1; end
							default: begin _do_exc = 1'b1; _exc_vec = 12'h010; end
						endcase
				end
				7'd79: begin
					begin _do_lsr = 1'b1; _lsr_w = bus_rdata[15:0]; end
					if (trace_t1_start)
						begin _do_exc = 1'b1; _exc_vec = 12'h024; _exc_fmt2 = 1'b1; _exc_use_pc = 1'b1; _exc_ea_sel = 2'd1; end
					else
						nxt_state = 7'd80;
				end
				7'd80:
					if (irq_take)
						nxt_state = 7'd82;
				7'd81:
					if (rst_wait_cnt != 10'd0)
						nxt_rst_wait_cnt = rst_wait_cnt - 10'd1;
					else if (!slave_reset_i)
						_do_done = 1'b1;
				7'd5: begin
					nxt_in_berr_or_rst_frame = 1'b0;
					if (trace_t1_start || (trace_t0_start && flow_changed))
						begin _do_exc = 1'b1; _exc_vec = 12'h024; _exc_fmt2 = 1'b1; _exc_use_pc = 1'b1; _exc_ea_sel = 2'd1; end
					else if (irq_take)
						nxt_state = 7'd82;
					else if (pc[0])
						begin _do_exc = 1'b1; _exc_vec = 12'h00c; _exc_fmt2 = 1'b1; _exc_use_pc = 1'b1; _exc_ea_sel = 2'd2; _exc_ba = 1'b1; _exc_ssw_sel = 2'd2; end
					else begin
						begin op_pc_we_k = 1'b1; nxt_op_pc = pc; end
						nxt_trace_t1_start = sr_t1;
						nxt_trace_t0_start = sr_t0;
						nxt_flow_changed = 1'b0;
						begin begin pc_we_k = 1'b1; pc_sel_k = 3'd1; end _pc_mod = 1'b1; end
						begin _do_bus = 1'b1; bus_a_sel_k = 4'd6; _bus_is_pc = 1'b1; _bus_s = 2'b01; _bus_fc = fc_prog; _bus_ret = 7'd4; end
					end
				end
				7'd82: begin
					tmp_fc = (nmi_pending ? 3'd7 : cpu_ipl_level);
					if (tmp_fc == 3'd7)
						nxt_nmi_pending = 1'b0;
					nxt_irq_ack_lvl = tmp_fc;
					begin exc_saved_sr_we_k = 1'b1; nxt_exc_saved_sr = sr_word; end
					begin exc_pc_val_we_k = 1'b1; nxt_exc_pc_val = pc; end
					nxt_exc_fmt = 4'h0;
					nxt_exc_is_irq = 1'b1;
					nxt_in_berr_or_rst_frame = 1'b0;
					nxt_sr_s = 1'b1;
					nxt_sr_t1 = 1'b0;
					nxt_sr_t0 = 1'b0;
					nxt_sr_ipl = tmp_fc;
					nxt_req_iack_level = tmp_fc;
					begin _do_bus = 1'b1; bus_a_sel_k = 4'd13; _bus_s = 2'b00; _bus_fc = 3'b111; _bus_ret = 7'd83; end
				end
				7'd83: begin
					nxt_exc_vec_off = {4'h0, bus_iack_vec};
					nxt_state = 7'd85;
				end
				7'd84: begin
					begin _wr_en = 1'b1; _wr_a = {1'b1, 3'd7}; _wr_be = 3'b111; wr_d_sel_k = 5'd6; end
					begin _do_bus = 1'b1; _bus_wr = 1'b1; bus_a_sel_k = 4'd10; bus_wd_sel_k = 4'd12; _bus_s = 2'b10; _bus_fc = 3'b101; _bus_ret = 7'd85; end
				end
				7'd85: begin
					begin _wr_en = 1'b1; _wr_a = {1'b1, 3'd7}; _wr_be = 3'b111; wr_d_sel_k = 5'd6; end
					begin _do_bus = 1'b1; _bus_wr = 1'b1; bus_a_sel_k = 4'd10; begin bus_wd_sel_k = 4'd9; bus_wd_lo16_k = {exc_fmt, exc_vec_off}; end _bus_s = 2'b01; _bus_fc = 3'b101; _bus_ret = 7'd86; end
				end
				7'd86: begin
					begin _wr_en = 1'b1; _wr_a = {1'b1, 3'd7}; _wr_be = 3'b111; wr_d_sel_k = 5'd6; end
					begin _do_bus = 1'b1; _bus_wr = 1'b1; bus_a_sel_k = 4'd10; bus_wd_sel_k = 4'd13; _bus_s = 2'b10; _bus_fc = 3'b101; _bus_ret = 7'd87; end
				end
				7'd87: begin
					begin _wr_en = 1'b1; _wr_a = {1'b1, 3'd7}; _wr_be = 3'b111; wr_d_sel_k = 5'd6; end
					if (in_berr_or_rst_frame && compat_68000_frame)
						begin _do_bus = 1'b1; _bus_wr = 1'b1; bus_a_sel_k = 4'd10; begin bus_wd_sel_k = 4'd9; bus_wd_lo16_k = exc_saved_sr; end _bus_s = 2'b01; _bus_fc = 3'b101; _bus_ret = 7'd88; end
					else if (exc_is_irq && exc_saved_sr[12])
						begin _do_bus = 1'b1; _bus_wr = 1'b1; bus_a_sel_k = 4'd10; begin bus_wd_sel_k = 4'd9; bus_wd_lo16_k = exc_saved_sr; end _bus_s = 2'b01; _bus_fc = 3'b101; _bus_ret = 7'd91; end
					else
						begin _do_bus = 1'b1; _bus_wr = 1'b1; bus_a_sel_k = 4'd10; begin bus_wd_sel_k = 4'd9; bus_wd_lo16_k = exc_saved_sr; end _bus_s = 2'b01; _bus_fc = 3'b101; _bus_ret = 7'd94; end
				end
				7'd88: begin
					begin _wr_en = 1'b1; _wr_a = {1'b1, 3'd7}; _wr_be = 3'b111; wr_d_sel_k = 5'd6; end
					begin _do_bus = 1'b1; _bus_wr = 1'b1; bus_a_sel_k = 4'd10; begin bus_wd_sel_k = 4'd9; bus_wd_lo16_k = ir; end _bus_s = 2'b01; _bus_fc = 3'b101; _bus_ret = 7'd89; end
				end
				7'd89: begin
					begin _wr_en = 1'b1; _wr_a = {1'b1, 3'd7}; _wr_be = 3'b111; wr_d_sel_k = 5'd6; end
					begin _do_bus = 1'b1; _bus_wr = 1'b1; bus_a_sel_k = 4'd10; bus_wd_sel_k = 4'd12; _bus_s = 2'b10; _bus_fc = 3'b101; _bus_ret = 7'd90; end
				end
				7'd90: begin
					begin _wr_en = 1'b1; _wr_a = {1'b1, 3'd7}; _wr_be = 3'b111; wr_d_sel_k = 5'd6; end
					begin _do_bus = 1'b1; _bus_wr = 1'b1; bus_a_sel_k = 4'd10; begin bus_wd_sel_k = 4'd9; bus_wd_lo16_k = exc_ssw; end _bus_s = 2'b01; _bus_fc = 3'b101; _bus_ret = 7'd94; end
				end
				7'd91: begin
					begin exc_saved_sr_we_k = 1'b1; nxt_exc_saved_sr = sr_word; end
					nxt_sr_m = 1'b0;
					begin isp_we_k = 1'b1; isp_sel_k = 3'd2; wr_d_sel_k = 5'd6; end
					begin _do_bus = 1'b1; _bus_wr = 1'b1; bus_a_sel_k = 4'd10; bus_wd_sel_k = 4'd14; _bus_s = 2'b01; _bus_fc = 3'b101; _bus_ret = 7'd92; end
				end
				7'd92: begin
					begin isp_we_k = 1'b1; isp_sel_k = 3'd2; wr_d_sel_k = 5'd6; end
					begin _do_bus = 1'b1; _bus_wr = 1'b1; bus_a_sel_k = 4'd10; bus_wd_sel_k = 4'd13; _bus_s = 2'b10; _bus_fc = 3'b101; _bus_ret = 7'd93; end
				end
				7'd93: begin
					begin isp_we_k = 1'b1; isp_sel_k = 3'd2; wr_d_sel_k = 5'd6; end
					begin _do_bus = 1'b1; _bus_wr = 1'b1; bus_a_sel_k = 4'd10; begin bus_wd_sel_k = 4'd9; bus_wd_lo16_k = exc_saved_sr; end _bus_s = 2'b01; _bus_fc = 3'b101; _bus_ret = 7'd94; end
				end
				7'd94:
					begin _do_bus = 1'b1; bus_a_sel_k = 4'd2; _bus_s = 2'b10; _bus_fc = 3'b101; _bus_ret = 7'd2; end
				7'd95: nxt_req_valid = 1'b0;
				7'd96: begin
					nxt_rf_we_q = 1'b1;
					nxt_rf_be_q = rf_wb2_be;
					nxt_rf_wa_q = rf_wb2_addr;
					begin rf_wd_q_we_k = 1'b1; rf_wd_q_sel_k = 2'd0; wr_d_sel_k = 5'd24; end
					nxt_rf_wb2_pending = 1'b0;
					_do_done = 1'b1;
				end
				7'd97: begin
					nxt_rf_we_q = 1'b1;
					nxt_rf_be_q = 3'b111;
					nxt_rf_wa_q = rf_rst_cnt;
					begin rf_wd_q_we_k = 1'b1; rf_wd_q_sel_k = 2'd1; end
					if (rf_rst_cnt == 4'd15)
						nxt_state = 7'd0;
					else
						nxt_rf_rst_cnt = rf_rst_cnt + 4'd1;
				end
				default: nxt_state = 7'd3;
			endcase
			if (_do_wea) begin
				if (!ea_is_mem) begin
					_wr_en = 1'b1; _wr_a = {1'b0, ea_reg}; _wr_be = ((_wea_sz) == 2'b00 ? 3'b001 : (_wea_sz) == 2'b01 ? 3'b011 : 3'b111);
					case (_wea_sel)
						2'd1: wr_d_sel_k = 5'd19;
						2'd2: wr_d_sel_k = 5'd9;
						2'd3: begin wr_d_sel_k = 5'd11; wr_d_lo16_k = {8'd0, {8{cc_ir_ok}}}; end
						default: wr_d_sel_k = 5'd0;
					endcase
					_do_done = 1'b1;
				end else begin
					_do_bus = 1'b1; _bus_wr = 1'b1; bus_a_sel_k = 4'd12; _bus_s = _wea_sz; _bus_fc = fc_data; _bus_ret = 7'd5;
					case (_wea_sel)
						2'd1: bus_wd_sel_k = 4'd10;
						2'd2: bus_wd_sel_k = 4'd11;
						2'd3: begin bus_wd_sel_k = 4'd9; bus_wd_lo16_k = {8'd0, {8{cc_ir_ok}}}; end
						default: bus_wd_sel_k = 4'd0;
					endcase
				end
			end
			if (_do_ea) begin
				nxt_ea_mode = _ea_m; nxt_ea_reg = _ea_r; nxt_ea_sz = _ea_s; nxt_ea_do_read = _ea_rd;
				nxt_ea_rmw = _ea_rmw; nxt_ea_use_sfc = _ea_sfc; nxt_ea_defer_an = _ea_def;
				nxt_ea_ret_state = _ea_ret; nxt_ea_is_pcrel = 1'b0;
				_ea_usefc = (_ea_sfc ? sfc : fc_data);
				case (_ea_m)
					3'd0: begin nxt_ea_is_mem = 1'b0; begin ea_val_we_k = 1'b1; ea_val_sel_k = 4'd8; end nxt_state = _ea_ret; end
					3'd1: begin nxt_ea_is_mem = 1'b0; begin ea_val_we_k = 1'b1; ea_val_sel_k = 4'd9; end nxt_state = _ea_ret; end
					3'd2: begin
						nxt_ea_is_mem = 1'b1; begin ea_addr_we_k = 1'b1; ea_addr_sel_k = 3'd5; end
						if (_ea_rd) begin _do_bus = 1'b1; bus_a_sel_k = 4'd14; _bus_s = _ea_s; _bus_fc = _ea_usefc; _bus_rmw = _ea_rmw; _bus_ret = 7'd17; end
						else nxt_state = _ea_ret;
					end
					3'd3: begin
						nxt_ea_is_mem = 1'b1; begin ea_addr_we_k = 1'b1; ea_addr_sel_k = 3'd5; end
						if (!_ea_def) begin _wr_en = 1'b1; _wr_a = {1'b1, _ea_r}; _wr_be = 3'b111; wr_d_sel_k = 5'd20; end
						if (_ea_rd) begin _do_bus = 1'b1; bus_a_sel_k = 4'd14; _bus_s = _ea_s; _bus_fc = _ea_usefc; _bus_rmw = _ea_rmw; _bus_ret = 7'd17; end
						else nxt_state = _ea_ret;
					end
					3'd4: begin
						nxt_ea_is_mem = 1'b1;
						if (_ea_def) begin begin ea_addr_we_k = 1'b1; ea_addr_sel_k = 3'd5; end nxt_state = _ea_ret; end
						else begin
							begin ea_addr_we_k = 1'b1; ea_addr_sel_k = 3'd6; end
							begin _wr_en = 1'b1; _wr_a = {1'b1, _ea_r}; _wr_be = 3'b111; wr_d_sel_k = 5'd20; end
							if (_ea_rd) begin _do_bus = 1'b1; bus_a_sel_k = 4'd15; _bus_s = _ea_s; _bus_fc = _ea_usefc; _bus_rmw = _ea_rmw; _bus_ret = 7'd17; end
							else nxt_state = _ea_ret;
						end
					end
					3'd5: if (state == 4 && ahead_valid && if_long_i[49] && _ea_rd && !_ea_rmw && !_ea_sfc) begin
                        // The word port consumes the extension exactly once.
                        // The data request still observes the normal bus handshake.
                        nxt_ea_is_mem = 1'b1;
                        ea_addr_we_k = 1'b1;
                        ea_addr_sel_k = 3'd6;
                        pc_we_k = 1'b1;
                        pc_sel_k = 3'd1;
                        bus_rdata_we_k = 1'b1;
                        bus_rdata_sel_k = 2'd2;
                        nxt_if_hit_consume_o = 1'b1;
                        if_hit_pc_o_we_k = 1'b1;
                        nxt_if_hit_pc_o = pc;
                        _do_bus = 1'b1;
                        bus_a_sel_k = 4'd15;
                        _bus_s = _ea_s;
                        _bus_fc = fc_data;
                        _bus_ret = 7'd17;
                    end else begin nxt_ea_is_mem = 1'b1; begin pc_we_k = 1'b1; pc_sel_k = 3'd1; end _do_bus = 1'b1; bus_a_sel_k = 4'd6; _bus_is_pc = 1'b1; _bus_s = 2'b01; _bus_fc = fc_prog; _bus_ret = 7'd8; end
					3'd6: begin nxt_ea_is_mem = 1'b1; begin ea_ext_pc_we_k = 1'b1; nxt_ea_ext_pc = pc; end begin pc_we_k = 1'b1; pc_sel_k = 3'd1; end _do_bus = 1'b1; bus_a_sel_k = 4'd6; _bus_is_pc = 1'b1; _bus_s = 2'b01; _bus_fc = fc_prog; _bus_ret = 7'd12; end
					default: case (_ea_r)
						3'd0: begin nxt_ea_is_mem = 1'b1; begin pc_we_k = 1'b1; pc_sel_k = 3'd1; end _do_bus = 1'b1; bus_a_sel_k = 4'd6; _bus_is_pc = 1'b1; _bus_s = 2'b01; _bus_fc = fc_prog; _bus_ret = 7'd9; end
						3'd1: begin nxt_ea_is_mem = 1'b1; begin pc_we_k = 1'b1; pc_sel_k = 3'd2; end _do_bus = 1'b1; bus_a_sel_k = 4'd6; _bus_is_pc = 1'b1; _bus_s = 2'b10; _bus_fc = fc_prog; _bus_ret = 7'd10; end
						3'd2: begin nxt_ea_is_mem = 1'b1; nxt_ea_is_pcrel = 1'b1; begin ea_ext_pc_we_k = 1'b1; nxt_ea_ext_pc = pc; end begin pc_we_k = 1'b1; pc_sel_k = 3'd1; end _do_bus = 1'b1; bus_a_sel_k = 4'd6; _bus_is_pc = 1'b1; _bus_s = 2'b01; _bus_fc = fc_prog; _bus_ret = 7'd11; end
						3'd3: begin nxt_ea_is_mem = 1'b1; nxt_ea_is_pcrel = 1'b1; begin ea_ext_pc_we_k = 1'b1; nxt_ea_ext_pc = pc; end begin pc_we_k = 1'b1; pc_sel_k = 3'd1; end _do_bus = 1'b1; bus_a_sel_k = 4'd6; _bus_is_pc = 1'b1; _bus_s = 2'b01; _bus_fc = fc_prog; _bus_ret = 7'd12; end
						3'd4: begin
							nxt_ea_is_mem = 1'b0;
							if (_ea_s == 2'b10) begin begin pc_we_k = 1'b1; pc_sel_k = 3'd2; end _do_bus = 1'b1; bus_a_sel_k = 4'd6; _bus_is_pc = 1'b1; _bus_s = 2'b10; _bus_fc = fc_prog; _bus_ret = 7'd16; end
							else begin begin pc_we_k = 1'b1; pc_sel_k = 3'd1; end _do_bus = 1'b1; bus_a_sel_k = 4'd6; _bus_is_pc = 1'b1; _bus_s = 2'b01; _bus_fc = fc_prog; _bus_ret = 7'd16; end
						end
						default: begin _do_exc = 1'b1; _exc_vec = 12'h010; end
					endcase
				endcase
			end
			if (_do_bresp) begin
				nxt_req_rmw = 1'b0;
				begin bus_rdata_we_k = 1'b1; bus_rdata_sel_k = 2'd1; end
				if (bus_ret_state == 7'd5)
					_do_done = 1'b1;
				else if (load_to_dn)
                    _do_done = 1'b1;
                else if (load_to_an) begin
                    _wr_en = 1'b1;
                    _wr_a = {1'b1, op_rx};
                    _wr_be = 3'b111;
                    wr_d_sel_k = 5'd21;
                    _do_done = 1'b1;
                end else if (bus_ret_state == 49) begin
                    _wr_en = 1'b1;
                    _wr_a = step_idx[3:0];
                    _wr_be = 3'b111;
                    wr_d_sel_k = 5'd21;
                    nxt_step_idx = step_idx + 5'd1;
                    nxt_state = 7'd48;
                    if (movem_mask[0] && step_idx < 15) begin
                        // The previous issue already advanced EA. Keep the
                        // old destination for this write while issuing the next.
                        movem_mask_we_k = 1'b1;
                        nxt_movem_mask = movem_mask >> 1;
                        ea_addr_we_k = 1'b1;
                        ea_addr_sel_k = 3'd0;
                        _do_bus = 1'b1;
                        bus_a_sel_k = 4'd12;
                        _bus_s = exec_sz;
                        _bus_fc = ea_is_pcrel ? fc_prog : fc_data;
                        _bus_ret = 7'd49;
                    end
                end else if (bus_ret_state == 35) begin
                    pc_we_k = 1'b1;
                    pc_sel_k = 3'd6;
                    nxt_flow_changed = 1'b1;
                    nxt_state = 7'd5;
                end else if (product_return) begin
                    nxt_state = WORD_PRODUCT;
                end else if (copy_dest) begin
                    // This is reached only after a successful read. Reuse
                    // the sole request slot for the store and wait normally.
                    if (ir[8:6] != 2) begin
                        _wr_en = 1'b1;
                        _wr_a = {1'b1, ir[11:9]};
                        _wr_be = 3'b111;
                        wr_d_sel_k = 5'd3;
                    end
                    _do_bus = 1'b1;
                    _bus_wr = 1'b1;
                    bus_a_sel_k = ir[8:6] == 4 ? 4'd2 : 4'd7;
                    bus_wd_sel_k = 4'd15;
                    _bus_s = exec_sz;
                    _bus_fc = fc_data;
                    _bus_ret = 7'd5;
                end else if (bus_ret_state == 7'd17) begin
					begin ea_val_we_k = 1'b1; ea_val_sel_k = 4'd10; end
					nxt_state = ea_ret_state;
				end else if (bus_ret_state == 7'd16) begin
					begin ea_val_we_k = 1'b1; ea_val_sel_k = 4'd11; end
					nxt_state = ea_ret_state;
				end else
					nxt_state = bus_ret_state;
			end
			            // A missed extension fetch retries the read on the bus
            // return. Only a data copy consumes port C while waiting.
            inline_target = state == 4 && _do_ea && !_ea_rd && _bus_is_pc &&
                            (_bus_ret == 9 || _bus_ret == 10 || _bus_ret == 11) &&
                            (_ea_ret == 26 || _ea_ret == 27 || _ea_ret == 28 || _ea_ret == 29);
            // Preselect LEA data even on a withdrawn hit. The ordinary
            // extension read and fault paths leave the write disabled.
            if (state == 4 && ext_lea) begin
                _wr_a = {1'b1, id_word[11:9]};
                _wr_be = 3'b111;
                wr_d_sel_k = 5'd20;
            end
            if (short_preview || wide_preview) operand_state = 4;
            else if (inline_target)
                operand_state = _ea_ret;
            else if (id_hot || _do_done || (_do_bus && _bus_wr && _bus_ret == 5))
                operand_state = 4;
            else if (_do_bus && _bus_is_pc)
                operand_state = _bus_ret == 16 ? _ea_ret : _bus_ret;
            else if (_do_bus)
                operand_state = 6;
            else
                operand_state = nxt_state;
            post_write = _do_bus && _bus_wr && !_bus_rmw && _bus_ret == 5 &&
                         _bus_fc == fc_data && !_do_exc && (!_pc_mod || call_store) && !post_valid &&
                         (direct_store || copy_store || final_store);
            if (post_write) begin
                _do_bus = 1'b0;
                _do_done = 1'b1;
            end
            // Snapshot the PC selection before checking the live cache
            // tag. A miss can waste a read but cannot validate a wrong
            // line. The cache compares its registered set with if_pc_o.
            likely_decode = dispatch || state == 3 || state == 5 ||
                            (_do_done && !_pc_mod && !predicted) ||
                            (predicted && cc_bus_ok) ||
                            (id_hot && (issue_pair || pair_address));
            if (predicted)
                fetch_set = cc_bus_ok ? after_target[12:4] : pc[12:4];
            else if (dispatch || test_reply)
                fetch_set = (following_pc[3:1] == 7) ? pc[12:4] + 9'd1 : pc[12:4];
            else if (likely_decode)
                fetch_set = pc_p2[12:4];
            else if (!pc_we_k)
                fetch_set = pc[12:4];
            else case (pc_sel_k)
                3'd0: fetch_set = bus_rdata[12:4];
                3'd1: fetch_set = pc_p2[12:4];
                3'd2: fetch_set = pc_p4[12:4];
                3'd3: fetch_set = branch_low[12:4];
                3'd4: fetch_set = ea_addr[12:4];
                3'd6: fetch_set = _bd_val[12:4];
                default: fetch_set = aux_val[12:4];
            endcase
            pc_src = dispatch ? 3'd1 :
                         consume_target ? 3'd7 : pc_sel_k;
            if (_do_done) begin
				if (!stale_reply && if_w_hit_i && (predicted ? (cc_bus_ok && !trace_t0_start) : !_pc_mod) && !_do_lsr && !_do_bus && !_do_exc && !_do_ea
				    && !(state == 7'd78 || state == 7'd80 || state == 7'd81 || state == 7'd97)
				    && !(trace_t1_start || (trace_t0_start && flow_changed))
				    && !irq_take && !pc[0]
				    && !(_wr_en && _w2_en && (_wr_a != 4'd15) && (_w2_a != 4'd15))) begin
					nxt_in_berr_or_rst_frame = 1'b0;
					begin op_pc_we_k = 1'b1; nxt_op_pc = following_pc; end
					nxt_trace_t1_start = sr_t1;
					nxt_trace_t0_start = sr_t0;
					nxt_flow_changed = 1'b0;
					begin pc_we_k = 1'b1; pc_sel_k = predicted ? 3'd7 : 3'd1; end
					begin bus_rdata_we_k = 1'b1; bus_rdata_sel_k = 2'd2; end
					nxt_if_hit_consume_o = 1'b1;
					begin if_hit_pc_o_we_k = 1'b1; nxt_if_hit_pc_o = following_pc; end
					nxt_state = 7'd4;
				end else begin
					nxt_state = id_hot ? EX_DRAIN : 7'd5;
				end
			end
			if (_do_bus && _bus_is_pc && _bus_ret == 22 && state == 4 && id_word[5:3] == 0) begin
                ea_val_sel_k = 4'd2;
                src_val_sel_k = 4'd12;
            end else if (_do_bus && _bus_is_pc && _bus_ret == 16)
                ea_val_sel_k = 4'd12;
            prepare_src = src_val_we_k || (_do_bus && _bus_is_pc && _bus_ret == 22);
            prepare_ea = ea_val_we_k || (_do_bus && _bus_is_pc && (_bus_ret == 22 || _bus_ret == 16));
            if (_do_bus) begin
				if (_bus_is_pc && ((_bus_s == 2'b01) ? if_w_hit_i : ((_bus_s == 2'b10) && if_l_hit_i))) begin
					begin bus_rdata_we_k = 1'b1; bus_rdata_sel_k = 2'd3; end
					nxt_if_hit_consume_o = 1'b1;
					begin if_hit_pc_o_we_k = 1'b1; nxt_if_hit_pc_o = pc; end
					if (dispatch) begin
                        if (short_dispatch && ext_lea)
                            _wr_en = 1'b1;
                        pc_we_k = 1'b1;
                        nxt_in_berr_or_rst_frame = 1'b0;
                        op_pc_we_k = 1'b1;
                        nxt_op_pc = following_pc;
                        nxt_trace_t1_start = sr_t1;
                        nxt_trace_t0_start = sr_t0;
                        nxt_flow_changed = 1'b0;
                        pc_sel_k = 3'd1;
                        bus_rdata_sel_k = 2'd2;
                        nxt_if_hit_pc_o = following_pc;
                        nxt_state = 4;
                    end else if (inline_target) begin
                        // Only the instruction hit may bypass the address state.
                        // A miss still returns through 9/10/11 and can fault.
                        ea_addr_we_k = 1'b1;
                        ea_addr_sel_k = 3'd7;
                        nxt_state = _ea_ret;
                    end else if (_bus_ret == 7'd22 && state == 4 && id_word[5:3] == 0) begin
                        // The normal state 22 only prepares the Dn and immediate.
                        // Preserve the original EA and fetch path for memory or misses.
                        nxt_ea_reg = id_word[2:0];
                        nxt_ea_is_mem = 1'b0;
                        nxt_ea_rmw = 1'b0;
                        ea_val_we_k = 1'b1;
                        
                        src_val_we_k = 1'b1;
                        
                        nxt_state = 7'd21;
                    end else if (_bus_ret == 7'd16) begin
						begin ea_val_we_k = 1'b1;  end
						nxt_state = _ea_ret;
					end else
						nxt_state = _bus_ret;
				end else begin
					nxt_req_valid = 1'b1; nxt_req_write = _bus_wr; nxt_req_rmw = _bus_rmw; nxt_req_size = _bus_s;
					begin req_addr_we_k = 1'b1; end nxt_req_fc = _bus_fc; nxt_bus_ret_state = _bus_ret; nxt_state = 7'd6;
					if (_bus_wr) begin req_wdata_we_k = 1'b1; end
				end
			end
			if (_do_exc) begin
				nxt_exc_vec_off = _exc_vec; nxt_exc_fmt = (_exc_fmt2 ? 4'h2 : 4'h0); begin exc_saved_sr_we_k = 1'b1; nxt_exc_saved_sr = sr_word; end
				begin exc_pc_val_we_k = 1'b1; nxt_exc_pc_val = (_exc_use_pc ? pc : op_pc); end
				begin exc_extra_addr_we_k = 1'b1; nxt_exc_extra_addr = (_exc_ea_sel == 2'd1) ? op_pc : (_exc_ea_sel == 2'd2) ? pc : (_exc_ea_sel == 2'd3) ? core_addr : 32'd0; end
				begin exc_ssw_we_k = 1'b1; nxt_exc_ssw = (_exc_ssw_sel == 2'd1) ? {11'd0, ~core_write, 1'b0, core_fc} : (_exc_ssw_sel == 2'd2) ? {13'h0003, fc_prog} : 16'd0; end
				nxt_exc_is_irq = 1'b0; nxt_in_berr_or_rst_frame = _exc_ba;
				nxt_sr_s = 1'b1; nxt_sr_t1 = 1'b0; nxt_sr_t0 = 1'b0;
				if (_exc_ba && compat_68000_frame) nxt_state = 7'd86;
				else if (_exc_fmt2) nxt_state = 7'd84;
				else nxt_state = 7'd85;
			end
			if (_do_lsr) begin
				nxt_sr_t1 = _lsr_w[15]; nxt_sr_t0 = _lsr_w[14]; nxt_sr_s = _lsr_w[13];
				nxt_sr_m = _lsr_w[12]; nxt_sr_ipl = _lsr_w[10:8]; nxt_ccr = _lsr_w[4:0];
			end
			// Unified single write channel (_wr_*) + tiny 4-insn secondary channel (_w2_*)
			if (_wr_en) begin
				if (_wr_a == 4'd15) begin
					if (!sr_s) begin usp_we_k = 1'b1; usp_sel_k = 2'd2; end else if (sr_m) begin msp_we_k = 1'b1; msp_sel_k = 2'd1; end else begin isp_we_k = 1'b1; isp_sel_k = 3'd3; end
					if (_w2_en) begin
						nxt_rf_we_q = 1'b1; nxt_rf_be_q = _w2_be; nxt_rf_wa_q = _w2_a; begin rf_wd_q_we_k = 1'b1; rf_wd_q_sel_k = 2'd2; end
					end
				end else begin
					nxt_rf_we_q = 1'b1; nxt_rf_be_q = _wr_be; nxt_rf_wa_q = _wr_a; begin rf_wd_q_we_k = 1'b1; rf_wd_q_sel_k = 2'd3; end
					if (_w2_en) begin
						if (_w2_a == 4'd15) begin
							if (!sr_s) begin usp_we_k = 1'b1; usp_sel_k = 2'd3; end else if (sr_m) begin msp_we_k = 1'b1; msp_sel_k = 2'd2; end else begin isp_we_k = 1'b1; isp_sel_k = 3'd4; end
						end else begin
							nxt_rf_wb2_pending = 1'b1; nxt_rf_wb2_be = _w2_be; nxt_rf_wb2_addr = _w2_a; begin rf_wb2_data_we_k = 1'b1; end
							nxt_state = 7'd96;
						end
					end
				end
			end
	end
	always @(*) begin
		case (bus_a_sel_k)
			4'd0: bus_a_mux = 32'd0;
			4'd1: bus_a_mux = 32'h00000004;
			4'd2: bus_a_mux = au1;
			4'd3: bus_a_mux = bus_sext16;
			4'd4: bus_a_mux = bus_rdata;
			4'd5: bus_a_mux = au2;
			4'd6: bus_a_mux = pc;
			4'd7: bus_a_mux = au1_a;
			4'd8: bus_a_mux = sp_cur;
			4'd9: bus_a_mux = rf_dc_sp;
			4'd10: bus_a_mux = sp_au;
			4'd11: bus_a_mux = msp;
			4'd12: bus_a_mux = ea_addr;
			4'd13: bus_a_mux = {28'hfffffff, tmp_fc, 1'b1};
			4'd14: bus_a_mux = _ea_anv;
			default: bus_a_mux = _ea_an_upd;
		endcase
		case (bus_wd_sel_k)
			4'd0: bus_wd_mux = 32'd0;
			4'd1: bus_wd_mux = alu_src_in;
			4'd2: bus_wd_mux = pc;
			4'd3: bus_wd_mux = ea_val;
			4'd4: bus_wd_mux = ea_addr;
			4'd5: bus_wd_mux = sp_au;
			4'd6: bus_wd_mux = rf_dc_sp;
			4'd7: bus_wd_mux = movem_init_an;
			4'd8: bus_wd_mux = rf_da;
			4'd9: bus_wd_mux = {16'd0, bus_wd_lo16_k};
			4'd10: bus_wd_mux = src_val;
			4'd11: bus_wd_mux = alu_res_out;
			4'd12: bus_wd_mux = exc_extra_addr;
			4'd13: bus_wd_mux = exc_pc_val;
			4'd15: bus_wd_mux = _bd_val;
            default: bus_wd_mux = {20'h00001, exc_vec_off};
		endcase
		`ifndef SYNTHESIS
        case (wr_d_sel_k)
            5'd23: shared_d = movec_wr_val;
			5'd0: shared_d = 32'd0;
			5'd1: shared_d = {{16{alu_src_in[15]}}, alu_src_in[15:0]};
			5'd2: shared_d = alu_src_in;
			5'd3: shared_d = au1;
			5'd4: shared_d = rf_dc_sp;
			5'd5: shared_d = usp;
			5'd6: shared_d = sp_au;


			5'd9: shared_d = alu_res_out;
			5'd10: shared_d = ea_addr;

			5'd12: shared_d = bus_rdata;
			5'd13: shared_d = bus_sext16;



			5'd17: shared_d = ea_val_sext;
			5'd18: shared_d = movec_rd_val;

			5'd21: shared_d = (bus_ret_state == 49 ? exec_sz == 1 : alu_src_sext16) ? {{16{_bd_val[15]}}, _bd_val[15:0]} : _bd_val;

            default: shared_d = _ea_an_upd;
		endcase
        case (wr_d_sel_k)
			5'd7: ref_primary = rf_db;
			5'd8: ref_primary = ea_val;
			5'd11: ref_primary = {16'd0, wr_d_lo16_k};
			5'd14: ref_primary = aux_val;
			5'd15: ref_primary = md_res_lo;
			5'd16: ref_primary = md_res_hi;
			5'd19: ref_primary = src_val;
            5'd22: ref_primary = word_product;
            default: ref_primary = shared_d;
        endcase
`endif
        case (wr_d_sel_k)
            5'd23: wr_d_mux = movec_wr_val;
			5'd0: wr_d_mux = 32'd0;
			5'd1: wr_d_mux = {{16{alu_src_in[15]}}, alu_src_in[15:0]};
			5'd2: wr_d_mux = alu_src_in;
			5'd3: wr_d_mux = au1;
			5'd4: wr_d_mux = rf_dc_sp;
			5'd5: wr_d_mux = usp;
			5'd6: wr_d_mux = sp_au;


			5'd9: wr_d_mux = alu_res_out;
			5'd10: wr_d_mux = ea_addr;

			5'd12: wr_d_mux = bus_rdata;
			5'd13: wr_d_mux = bus_sext16;



			5'd17: wr_d_mux = ea_val_sext;
			5'd18: wr_d_mux = movec_rd_val;

			5'd21: wr_d_mux = (bus_ret_state == 49 ? exec_sz == 1 : alu_src_sext16) ? {{16{_bd_val[15]}}, _bd_val[15:0]} : _bd_val;

            5'd24: wr_d_mux = rf_wb2_data;
		
			5'd7: wr_d_mux = rf_db;
			5'd8: wr_d_mux = ea_val;
			5'd11: wr_d_mux = {16'd0, wr_d_lo16_k};
			5'd14: wr_d_mux = aux_val;
			5'd15: wr_d_mux = md_res_lo;
			5'd16: wr_d_mux = md_res_hi;
			5'd19: wr_d_mux = src_val;
            5'd22: wr_d_mux = word_product;
            default: wr_d_mux = _ea_an_upd;
        endcase
		case (w2_d_sel_k)
			3'd0: w2_d_mux = 32'd0;
			3'd1: w2_d_mux = rf_da;
			3'd2: w2_d_mux = rf_dd_sp;
			3'd3: w2_d_mux = sp_au;
			3'd4: w2_d_mux = bus_rdata;
			default: w2_d_mux = md_res_lo;
		endcase
	end
	always @(*) begin
		case (pc_src)
			3'd0: pc_din = bus_rdata;
			3'd1: pc_din = test_reply ? pc_p4 : !dispatch ? pc_p2 : wide_ext ? pc + 32'd6 : pc_p4;
			3'd2: pc_din = pc_p4;
			3'd3: pc_din = au1;
			3'd4: pc_din = ea_addr;
			3'd6: pc_din = _bd_val;
            3'd7: pc_din = predicted_pc + 32'd2;
            default: pc_din = aux_val;
		endcase
		req_addr_din = bus_a_mux;
		req_wdata_din = bus_wd_mux;
		rf_wd_q_din = _wr_a == 15 ? w2_d_mux : wr_d_mux;
`ifndef SYNTHESIS
        case (rf_wd_q_sel_k)
			2'd0: ref_rf_data = rf_wb2_data;
			2'd1: ref_rf_data = 32'd0;
			2'd2: ref_rf_data = w2_d_mux;
			default: ref_rf_data = ref_primary;
		endcase
`endif
		rf_wb2_data_din = w2_d_mux;
		case (usp_sel_k)
			2'd0: usp_din = rf_dc_sp;
			2'd1: usp_din = movec_wr_val;
			2'd2: usp_din = wr_d_mux;
			default: usp_din = w2_d_mux;
		endcase
		case (isp_sel_k)
			3'd0: isp_din = bus_rdata;
			3'd1: isp_din = movec_wr_val;
			3'd2: isp_din = sp_au;
			3'd3: isp_din = wr_d_mux;
			default: isp_din = w2_d_mux;
		endcase
		case (msp_sel_k)
			2'd0: msp_din = movec_wr_val;
			2'd1: msp_din = wr_d_mux;
			default: msp_din = w2_d_mux;
		endcase
		case (ea_addr_sel_k)
			3'd0: ea_addr_din = au1;
			3'd1: ea_addr_din = bus_sext16;
			3'd2: ea_addr_din = bus_rdata;
			3'd3: ea_addr_din = au2;
			3'd4: ea_addr_din = rf_dc_sp;
			3'd5: ea_addr_din = _ea_anv;
			3'd7: ea_addr_din = _bus_ret == 10 ? extension_long :
                                _bus_ret == 11 ? pc + signed_extension : signed_extension;
            default: ea_addr_din = _ea_an_upd;
		endcase
		case (dst_val_sel_k)
			2'd0: dst_val_din = rf_db;
			2'd1: dst_val_din = 32'd0;
			2'd2: dst_val_din = rf_da;
			default: dst_val_din = rf_dd;
		endcase
		case (src_val_sel_k)
			4'd0: src_val_din = rf_da;
			4'd1: src_val_din = {16'd0, sr_word};
			4'd2: src_val_din = {27'd0, ccr};
			4'd3: src_val_din = (bus_rdata[11:9] == 3'd0 ? 32'd8 : {29'd0, bus_rdata[11:9]});
			4'd4: src_val_din = 32'd1;
			4'd5: src_val_din = ea_val;
			4'd6: src_val_din = {24'd0, bus_rdata[7:0]};
			4'd7: src_val_din = {16'd0, bus_rdata[15:0]};
			4'd8: src_val_din = bus_rdata;
			4'd9: src_val_din = (bus_rdata[15] ? rf_dd : rf_da);
			4'd10: src_val_din = {src_val[27:0], 4'd0};
			4'd12: src_val_din = (id_word[15:8] == 8'h08 || nxt_exec_sz == 0) ?
                                {24'd0, fetch_word[7:0]} :
                                nxt_exec_sz == 1 ? {16'd0, fetch_word} : extension_long;
            default: src_val_din = {src_val[30:0], 1'b0};
		endcase
		case (ea_val_sel_k)
			4'd0: ea_val_din = 32'd0;
			4'd1: ea_val_din = (((bus_rdata[7:0])&8'h80)?(32'hFFFFFF00|(32'h000000FF&(bus_rdata[7:0]))):(32'h000000FF&(bus_rdata[7:0])));
			4'd2: ea_val_din = rf_db;
			4'd3: ea_val_din = (bus_rdata[5] ? {26'd0, rf_da[5:0]} : (bus_rdata[11:9] == 3'd0 ? 32'd8 : {29'd0, bus_rdata[11:9]}));
			4'd4: ea_val_din = {ea_val[27:0], ea_val[31:28]};
			4'd5: ea_val_din = {ea_val[30:0], ea_val[31]};
			4'd6: ea_val_din = {ea_val[27:0], bf_out4};
			4'd7: ea_val_din = {ea_val[30:0], bf_out_bit};
			4'd8: ea_val_din = ea_d_val;
			4'd9: ea_val_din = _ea_anv;
			4'd10: ea_val_din = _bd_val;
			4'd11: ea_val_din = (ea_sz == 2'b00) ? {24'd0, _bd_val[7:0]} : (ea_sz == 2'b01) ? {16'd0, _bd_val[15:0]} : _bd_val;
			default: ea_val_din = (_ea_s == 2'b00) ? {24'd0, fetch_word[7:0]} : (_ea_s == 2'b01) ? {16'd0, fetch_word} : extension_long;
		endcase
		case (aux_val_sel_k)
			4'd0: aux_val_din = pc;
			4'd1: aux_val_din = bus_sext16;
			4'd2: aux_val_din = bus_rdata;
			4'd3: aux_val_din = (exec_sz == 2'b01 ? (((bus_rdata[15:0])&16'h8000)?(32'hFFFF0000|(32'h0000FFFF&(bus_rdata[15:0]))):(32'h0000FFFF&(bus_rdata[15:0]))) : bus_rdata);
			4'd4: aux_val_din = 32'd0;
			4'd5: aux_val_din = {aux_val[23:0], bus_rdata[7:0]};
			4'd6: aux_val_din = {24'd0, bus_rdata[7:0]};
			4'd7: aux_val_din = {16'd0, adjusted_word};
			4'd8: aux_val_din = (bf_op_kind == 3'b011) ? {{28{bf_in4[3]}}, bf_in4} : {28'd0, bf_in4};
			4'd9: aux_val_din = {aux_val[27:0], bf_in4};
			4'd10: aux_val_din = (bf_op_kind == 3'b011) ? {32{bf_in_bit}} : {31'd0, bf_in_bit};
			default: aux_val_din = {aux_val[30:0], bf_in_bit};
		endcase
		case (read_src)
			2'd0: bus_rdata_din = 32'd0;
			2'd1: bus_rdata_din = _bd_val;
			2'd2: bus_rdata_din = {16'd0, following_op};
			default: bus_rdata_din = (_bus_s == 2'b01) ? {16'd0, fetch_word} : extension_long;
		endcase
	end
	// A pending EX instruction can only meet an overlapping issue or
    // a drain. Neither writes the general FSM's register channel.
    // Dn loads and pending ALU results therefore share a dedicated port
    // into the existing two-cycle bypass. Neither can target A7.
    // TST has no writeback. Its flags come from the same unextended
    // longword being written to An. Keep both instructions separate on
    // a trap, trace, interrupt, cache invalidation or line boundary.
    wire good_reply = (state == 6 && core_ready && dlb_fast_hit_i) ||
                      (state == 7 && resp_valid && !resp_tas_trap && !resp_berr);
    wire reply_pair_ok = good_reply && if_w_hit_i && if_l_hit_i && !pc[0] && !predicted &&
                         !irq_take && !trace_t1_start && !trace_t0_start && !sr_t1 && !sr_t0;
    wire tst_an = load_to_an && !alu_src_sext16 && ir[15:12] == 2 && ir[8:6] == 1 &&
                  if_word_i == {13'h951, op_rx};
`ifndef SYNTHESIS
    always @(posedge clk)
        if (cpu_reset_n && test_reply && tst_an &&
            (fast_miss || !_do_bresp || !_wr_en || _wr_a != {1'b1, op_rx} ||
             wr_d_sel_k != 21 || exec_sz != 2 || !nxt_if_hit_consume_o || mem_issue ||
             nxt_state != 4 || pc_din !== pc + 4 || following_pc !== pc + 2 ||
             bus_rdata_din[15:0] !== if_long_i[15:0] || if_long_i[31:16] !== if_word_i))
            $fatal(1, "Invalid MOVEA/TST issue at %h", pc);
`endif
    wire load_commit = !fast_miss && _do_bresp && load_to_dn;
    wire ex_commit = ex_pending && !ex_cmp;
    // The existing request registers hold the one outstanding load. The
    // only speculative work is a following register ALU instruction.
    // Both possible Dn fields must be independent of the loaded bytes.
    wire direct_load = (id_class == 1 || id_class == 2 || id_class == 3) &&
                       id_word[8:6] == 0 && (id_word[5:3] == 2 ||
                       id_word[5:3] == 3 || id_word[5:3] == 4);
    // Prefetch Dm on the decode edge. Only the very next edge
    // can use the operand, and only if both instruction words are live.
    wire cmp_hint = state == 4 && direct_load && id_class == 1 && ahead_valid &&
                    ahead_word[15:12] == 4'hb && ahead_word[8:3] == 0 &&
                    ahead_word[2:0] == id_word[11:9] && ahead_word[11:9] != id_word[11:9];
    reg cmp_ready;
    always @(posedge clk)
        cmp_ready <= cpu_reset_n && cmp_hint;
    wire cmp_byte = cmp_ready && state == 6 && load_to_dn && if_word_i == mem_word;
    wire [8:0] byte_diff = {1'b0, rf_da[7:0]} - {1'b0, _bd_val[7:0]};
    wire byte_v = (rf_da[7] != _bd_val[7]) && (rf_da[7] != byte_diff[7]);
    wire [4:0] byte_ccr = {ccr[4], byte_diff[7], !byte_diff[7:0], byte_v, byte_diff[8]};
    // Keep an address-register test hint through waits and read misses.
    // The byte comparison can use the RF prefetch for only one cycle.
    reg tst_hint;
    always @(posedge clk or negedge cpu_reset_n)
        if (!cpu_reset_n)
            tst_hint <= 0;
        else if (state == 4)
            // Without a second word, predict TST and check the live
            // register number before any flags or PC can change.
            tst_hint <= !ahead_valid || ahead_word == {13'h951, id_word[11:9]};
    wire expect_tst = tst_hint && load_to_an && !alu_src_sext16 &&
                      ir[15:12] == 2 && ir[8:6] == 1;
    wire expect_cmp = cmp_ready && state == 6 && load_to_dn;
    wire live_reply = (expect_tst && tst_an) || (expect_cmp && cmp_byte);
    assign test_reply = reply_pair_ok && live_reply;
    // A changed opcode must retire just the load and refetch at the same PC.
    assign stale_reply = reply_preview && !live_reply;
    assign reply_preview = (state == 6 || state == 7) && (expect_tst || expect_cmp) &&
                           if_long_i[66] && !pc[0] && !predicted && !irq_take &&
                           !trace_t1_start && !trace_t0_start && !sr_t1 && !sr_t0;
`ifndef SYNTHESIS
    always @(posedge clk) begin
        if (cpu_reset_n && if_w_hit_i && if_long_i[66] !== if_l_hit_i &&
            (state == 6 || state == 7) && (tst_an || cmp_byte))
            $fatal(1, "Inconsistent reply window at %h", pc);
        if (cpu_reset_n && reply_preview !== test_reply &&
            (test_reply || (!fast_miss && (nxt_state == 4 || nxt_if_hit_consume_o))))
            $fatal(1, "Invalid preview consumed at %h", pc);
    end
`endif
`ifndef SYNTHESIS
    always @(posedge clk)
        if (cpu_reset_n && cmp_byte && test_reply &&
            (!load_commit || exec_sz != 0 || !nxt_if_hit_consume_o || mem_issue ||
             u_rf.ra_q !== {1'b0, mem_word[11:9]} || mem_word[2:0] != op_rx ||
             nxt_state != 4 || pc_din !== pc + 4 || following_pc !== pc + 2 ||
             bus_rdata_din[15:0] !== if_long_i[15:0] || if_long_i[31:16] !== if_word_i))
            $fatal(1, "Invalid MOVE/CMP.B issue at %h", pc);
`endif
    wire independent = ahead_word[11:9] != id_word[11:9] &&
                       ahead_word[2:0] != id_word[11:9];
    wire preview_load = state == 4 && direct_load && issue_pair && independent &&
                        !ex_pending && !irq_take && !trace_t1_start;
    always @(posedge clk or negedge cpu_reset_n) begin
        if (!cpu_reset_n)
            pending_load <= 1'b0;
        else if (state == 4)
            pending_load <= preview_load && if_w_hit_i && nxt_state == 6;
        else
            pending_load <= pending_load && if_w_hit_i && !irq_take &&
                            (nxt_state == 6 || nxt_state == 7);
    end
    always @(posedge clk)
        if (state == 4)
            mem_word <= ahead_word;

    // No instruction, operand or flag retires ahead of the memory
    // response. The cache keeps posted stores ordered via core_ready.
    // On a miss, snoop or exception the FSM can discard the preview.
    assign mem_issue = pending_load && load_commit && nxt_state == 4;
    wire [6:0] retire_state = mem_issue ? EX_DRAIN : nxt_state;
`ifndef SYNTHESIS
    always @(posedge clk) begin
        if (cpu_reset_n && pending_load &&
            (!(state == 6 || state == 7) || !load_to_dn || core_write || core_rmw ||
             mem_word[11:9] == ir[11:9] || mem_word[2:0] == ir[11:9]))
            $fatal(1, "Invalid pending load at %h", op_pc);
        if (cpu_reset_n && mem_issue && (!if_w_hit_i || mem_word !== if_word_i ||
            !hot_opcode(mem_word) || irq_take || ex_pending))
            $fatal(1, "Invalid younger instruction at %h", pc);
    end
`endif

    reg result_valid_q;
    reg [31:0] result_data_q;
    reg [2:0] result_mask_q, result_reg_q;
    wire [1:0] result_size = ex_pending ? ex_size : exec_sz;
    always @(posedge clk or negedge cpu_reset_n) begin
        if (!cpu_reset_n)
            result_valid_q <= 1'b0;
        else
            result_valid_q <= load_commit || ex_commit || direct_sum;
    end
    always @(posedge clk) begin
        result_data_q <= direct_sum ? dn_sum[31:0] : ex_pending ? alu_res_out : _bd_val;
        result_mask_q <= direct_sum ? 3'b111 : result_size == 0 ? 3'b001 : result_size == 1 ? 3'b011 : 3'b111;
        result_reg_q <= direct_sum ? id_word[11:9] : ex_pending ? ex_reg : ir[11:9];
    end
`ifndef SYNTHESIS
    reg load_valid_q;
    always @(posedge clk) begin
        load_valid_q <= cpu_reset_n && load_commit;
        if (cpu_reset_n && ((load_commit && ex_pending) || (result_valid_q && rf_we_q)))
            $fatal(1, "Overlapping RF writers at PC %h", pc);
    end
`endif
    // On these bus returns either decode consumes the RF output or the
    // following state needs no operand. Stalls, fetch and fault entry can
    // discard the speculative read. Always preserve the actual FSM state.
    wire prefetch_decode = (state == 6 || state == 7) &&
                           (load_to_dn || load_to_an || bus_ret_state == 4 || bus_ret_state == 5);

`ifndef SYNTHESIS
    always @(posedge clk)
        if (cpu_reset_n && wide_preview != long_dispatch &&
            (!wide_preview || nxt_state != 6 || !nxt_req_valid || nxt_req_write ||
             nxt_if_hit_consume_o || op_pc_we_k || _wr_en || _w2_en))
            $fatal(1, "Wide preview escaped an extension miss at %h", pc);
`endif
    wire [6:0] rf_read_state = (prefetch_decode || preview_load || cmp_hint) ? 7'd4 : operand_state;
`ifndef SYNTHESIS
    always @(posedge clk)
        if (cpu_reset_n && !fast_miss && rf_read_state != nxt_state)
            case (nxt_state)
                5, 6, 7, 84, 85, 86, 95, 96, EX_DRAIN: ;
                21: if (rf_read_state != 22) $fatal(1, "Invalid immediate preview");
                default: $fatal(1, "Preselected RF state %d for %d", rf_read_state, nxt_state);
            endcase
`endif
    // Next-cycle RF read addresses (0-cycle DP16KD prefetch; compact kept slices stop ABC9 cone duplication)
	`FABI_KEEP reg [3:0] rf_ra_nxt, rf_rb_nxt, rf_rc_nxt, rf_rd_nxt;
	wire [11:0] _rf_bus_n = bus_rdata_we_k
		? {bus_rdata_din[14:12], bus_rdata_din[11:9], bus_rdata_din[8:6], bus_rdata_din[2:0]}
		: {bus_rdata[14:12],     bus_rdata[11:9],     bus_rdata[8:6],     bus_rdata[2:0]};
	wire [8:0] _rf_ir_n = ir_we_k
		? {nxt_ir[11:9], nxt_ir[5:3], nxt_ir[2:0]}
		: {ir[11:9],     ir[5:3],     ir[2:0]};
	wire [5:0] _rf_ext_n = ext_w0_we_k
		? {nxt_ext_w0[14:12], nxt_ext_w0[2:0]}
		: {ext_w0[14:12],     ext_w0[2:0]};
	wire [2:0] _rf_movem_n = (!_rf_ir_n[7] && (_rf_ir_n[5:3] == 3'd4)) ? (3'd7 - nxt_step_idx[2:0]) : nxt_step_idx[2:0];
	always @(*) begin
		case (rf_read_state)
            7'd4:                    rf_ra_nxt = {1'b0, dec_op_in[11:9]};
			7'd12, 7'd63, 7'd78:     rf_ra_nxt = {1'b0, _rf_bus_n[11:9]};  // bus[14:12]
			7'd32, 7'd68:            rf_ra_nxt = {1'b0, nxt_op_ry};
			7'd48:                   rf_ra_nxt = {1'b0, _rf_movem_n};
			7'd54, 7'd60:            rf_ra_nxt = {1'b0, _rf_ext_n[5:3]};   // ext[14:12]
			7'd61:                   rf_ra_nxt = {1'b0, _rf_bus_n[2:0]};   // bus[2:0]
			7'd72:                   rf_ra_nxt = {1'b0, _rf_bus_n[5:3]};   // bus[8:6]
			7'd76:                   rf_ra_nxt = {1'b0, nxt_bf_dn_idx};
			default:                 rf_ra_nxt = {1'b0, nxt_op_rx};
		endcase
		case (rf_read_state)
			7'd4:                    rf_rb_nxt = {1'b0, dec_op_in[2:0]};
            7'd72:                   rf_rb_nxt = {1'b0, _rf_bus_n[2:0]};   // bus[2:0]
			7'd18:                   rf_rb_nxt = {1'b0, _rf_ir_n[8:6]};    // ir[11:9]
			7'd54:                   rf_rb_nxt = {1'b0, _rf_ext_n[2:0]};   // ext[2:0]
			default:                 rf_rb_nxt = {1'b0, _rf_ir_n[2:0]};    // ir[2:0]
		endcase
		if (fast_miss && copy_dest)
            rf_rc_nxt = {1'b1, ir[11:9]};
        else case (rf_read_state)
            7'd4:                    rf_rc_nxt = {1'b1, dec_op_in[2:0]};
			7'd8, 7'd12:             rf_rc_nxt = {1'b1, nxt_ea_reg};
			7'd6, 7'd7, 7'd18:       rf_rc_nxt = {1'b1, _rf_ir_n[8:6]};    // ir[11:9]
			7'd22, 7'd53, 7'd57, 7'd61, 7'd63, 7'd72: rf_rc_nxt = {1'b1, _rf_ir_n[2:0]};
			7'd43, 7'd46, 7'd50, 7'd68, 7'd69:        rf_rc_nxt = {1'b1, nxt_op_ry};
			7'd48:                   rf_rc_nxt = {1'b1, _rf_movem_n};
			7'd54:                   rf_rc_nxt = {1'b0, nxt_op_rx};
			7'd60:                   rf_rc_nxt = {1'b1, _rf_ext_n[5:3]};   // ext[14:12]
			7'd78:                   rf_rc_nxt = {1'b1, _rf_bus_n[11:9]};  // bus[14:12]
			default:                 rf_rc_nxt = {1'b1, nxt_op_rx};
		endcase
		case (rf_read_state)
            7'd4:                    rf_rd_nxt = {1'b1, dec_op_in[11:9]};
			7'd12, 7'd63:            rf_rd_nxt = {1'b1, _rf_bus_n[11:9]};  // bus[14:12]
			7'd46:                   rf_rd_nxt = {1'b1, _rf_ir_n[2:0]};    // ir[2:0]
			7'd69:                   rf_rd_nxt = {1'b1, nxt_op_rx};
			7'd72:                   rf_rd_nxt = {1'b0, _rf_ir_n[2:0]};    // ir[2:0]
			default:                 rf_rd_nxt = {1'b1, nxt_op_ry};
		endcase
	end
	m68k_regfile_ebr u_rf (
		.clk(clk),
		.we_q(rf_we_q || result_valid_q),
        .be_q(result_valid_q ? result_mask_q : rf_be_q),
        .waddr_q(result_valid_q ? {1'b0, result_reg_q} : rf_wa_q),
        .wdata_q(result_valid_q ? result_data_q : rf_wd_q),
		.sp_cur(sp_cur),
		.ra_nxt(rf_ra_nxt), .rb_nxt(rf_rb_nxt), .rc_nxt(rf_rc_nxt), .rd_nxt(rf_rd_nxt),
		.da(rf_da), .db(rf_db), .dc(rf_dc), .dd(rf_dd)
	);
	// Preselect the microstate together with the RF addresses.
    // A transfer can still stall or fault. Exception entry uses its
    // own stack adjustment. Only a MOVE copy needs AU1 while waiting.
    wire issue_ea_alu;
    wire [6:0] control_address = _do_exc ?
        (_exc_ba && compat_68000_frame ? 7'd86 : _exc_fmt2 ? 7'd84 : 7'd85) :
        issue_ea_alu ? 7'd21 :
        (operand_state == 6 || operand_state == 7) && nxt_bus_ret_state == 49 ? 7'd48 : operand_state;
    m68k_state_ctrl_rom u_st_ctrl_rom (
		.clk(clk),
		.st_nxt(cpu_reset_n ? (fast_miss && copy_dest ? 7'd7 : control_address) : 7'd97),
		.ctrl_q(st_ctrl_q)
	);
	always @(posedge clk or negedge cpu_reset_n) begin
        if (!cpu_reset_n)
            ahead_valid <= 1'b0;
        else
            ahead_valid <= !fast_miss && !predict_now && !mem_issue && if_l_hit_i && nxt_if_hit_consume_o &&
                           !dispatch && !test_reply && nxt_state == 4 && pc_we_k &&
                           (pc_sel_k == 1 || pc_sel_k == 7);
    end
`ifndef SYNTHESIS
    always @(posedge clk)
        if (cpu_reset_n && pc_we_k && pc_sel_k == 7 &&
            (!predicted || !cc_bus_ok || !nxt_if_hit_consume_o ||
             if_pc_o !== predicted_pc || pc_din !== predicted_pc + 2))
            $fatal(1, "Invalid target window at %h", op_pc);
`endif
`ifndef SYNTHESIS
    always @(posedge clk)
        if (cpu_reset_n && ahead_valid && if_long_i[49] && !if_w_hit_i)
            $fatal(1, "Queued instruction lost tag validity at PC %h", pc);
    always @(posedge clk)
        if (cpu_reset_n && ahead_valid && if_w_hit_i &&
            (state !== 4 || ahead_word !== if_word_i || ahead_pair !== hot_opcode(if_word_i)))
            $fatal(1, "Stale instruction preview at PC %h", pc);
`endif
    assign issue_ea_alu = operand_state == 21 ||
                         (operand_state == 22 && state == 4 && id_word[5:3] == 0);
`ifndef SYNTHESIS
    always @(posedge clk)
        if (cpu_reset_n && !fast_miss && ((nxt_state == 20 && operand_state != 20) ||
            (nxt_state == 21 && !issue_ea_alu)))
            $fatal(1, "Incorrect ALU preview at %h", op_pc);
`endif
    `ifndef SYNTHESIS
    always @(posedge clk) begin
        if (cpu_reset_n && !fast_miss &&
            ((prepare_src && (src_val_sel_k == 3 || src_val_sel_k == 9)) ||
             (prepare_ea && (ea_val_sel_k == 1 || ea_val_sel_k == 3))) &&
            tmp_w !== bus_rdata[15:0])
            $fatal(1, "EX input word mismatch in state %0d at %h", state, op_pc);
        if (cpu_reset_n && aux_val_we_k && aux_val_sel_k == 7 && tmp_w !== adjusted_word)
            $fatal(1, "UNPK auxiliary word mismatch in state %0d at %h", state, op_pc);
    end
`endif
    `ifndef SYNTHESIS
    wire [31:0] reference_a = au1_a_sel == 4 ? f_base : au1_a_sel == 6 ? sp_au : au1_a;
    wire [31:0] reference_b = au1_b_sel == 2 ? f_bd_cur : au1_b_sel == 3 ? f_idx : au1_b;
    wire [31:0] reference_sum = au1_sub ? reference_a - reference_b : reference_a + reference_b;
    always @(posedge clk) begin
        if (cpu_reset_n && ((_do_bus && bus_a_sel_k == 2) ||
            (_wr_en && wr_d_sel_k == 3) || (pc_we_k && pc_sel_k == 3) ||
            (ea_addr_we_k && ea_addr_sel_k == 0)) && au1 !== reference_sum)
            $fatal(1, "AU1 result mismatch in state %0d at %h", state, op_pc);
        if (cpu_reset_n && _do_bus && bus_a_sel_k == 7 && au1_a !== reference_a)
            $fatal(1, "AU1 base mismatch at %h", op_pc);
        if (cpu_reset_n && (state == 13 || state == 15) &&
            (au2_a_sel != 0 || indexed_partial !== reference_sum))
            $fatal(1, "Indexed address mismatch in state %0d at %h", state, op_pc);
    end
`endif
    wire [31:0] issue_ea = prepare_ea ? ea_val_din : ea_val;
    wire [31:0] issue_src = prepare_src ? src_val_din : src_val;
`ifndef SYNTHESIS
    always @(posedge clk)
        if (cpu_reset_n && !fast_miss && (nxt_state == 20 || nxt_state == 21) &&
            (prepare_ea != ea_val_we_k || (nxt_state == 21 && prepare_src != src_val_we_k)))
            $fatal(1, "Mismatched extension preparation at %h", op_pc);
`endif
`ifndef SYNTHESIS
    // Compare the old issue values whenever any EX output is consumed.
    reg [7:0] ex_reference;
    always @(posedge clk) begin
        if (state == 73 || state == 76)
            ex_reference <= {state == 73 ? 6'd25 : bf_op_kind == 3 ? 6'd22 : 6'd24, 2'd2};
        else if (id_hot || pending_load)
            ex_reference <= {id_op, id_size};
        else if (operand_state == 20 || issue_ea_alu)
            ex_reference <= {nxt_exec_alu_op, nxt_exec_sz};
        else
            ex_reference <= {state == CAS_ISSUE ? 6'd3 : exec_alu_op, exec_sz};
        if (cpu_reset_n && (ex_pending || state == 20 || state == 21 ||
            state == 62 || state == EX_MEM || state == 76 || state == 110 ||
            (_wr_en && wr_d_sel_k == 9) || (_do_bus && _bus_wr && bus_wd_sel_k == 11)) &&
            {ex_op, ex_size} !== ex_reference)
            $fatal(1, "Incorrect EX controls in state %d at %h", state, op_pc);
    end
`endif
    wire [31:0] issue_dst = dst_val_we_k ? dst_val_din : dst_val;
    // For register and immediate EA sources the current edge supplies
    // the operand. A memory CLR can skip the read and keep the old EA.
    // Replies and state 22 only enter EX with a fresh operand.
    wire data_action = dec_q[45:41] != 0;
    wire fresh_ea = state == 4 ? dec_q[2:0] != 1 || id_word[5:4] == 0 ||
                                   id_word[5:0] == 6'h3c :
                    state == 6 || state == 7 || state == 22;
    wire fresh_src = state == 4 ? data_action || dec_q[2:0] == 2 : state == 22;
    wire [31:0] early_ea = fresh_ea ? ea_val_din : ea_val;
    wire [31:0] early_src = fresh_src ? src_val_din : src_val;
    wire [31:0] early_dst = state == 4 && data_action ? dst_val_din : dst_val;
`ifndef SYNTHESIS
    always @(posedge clk)
        if (cpu_reset_n && !fast_miss && (nxt_state == 20 || nxt_state == 21) &&
            (early_ea !== issue_ea || (nxt_state == 20 ? early_dst !== issue_dst :
                                                        early_src !== issue_src)))
            $fatal(1, "EX input mismatch from %d at %h to %d", state, op_pc, nxt_state);
`endif
    // Decode rows encode a direct state in bits 9:3, or an EA/bus
    // return in 13:7. Immediate state 22 may forward straight to 21.
    // The preview is discarded on any stall, miss or exception.
    wire [6:0] ex_row = dec_q[2:0] == 4 ? dec_q[9:3] : dec_q[13:7];
    // Address-only destinations such as CLR can return via states
    // 8..15 without an operand read. Preserve the existing EA mux.
    wire ex_reply = (state == 6 || state == 7 || state[6:3] == 1);
    wire ex_reg_dst = state == 4 ? ex_row == 20 : ex_reply && ea_ret_state == 20;
    wire ex_ea_dst = state == 4 ? ex_row == 21 || ex_row == 22 :
                     state == 22 || (ex_reply && ea_ret_state == 21);
`ifndef SYNTHESIS
    always @(posedge clk)
        if (cpu_reset_n && !fast_miss && (nxt_state == 20 || nxt_state == 21) &&
            {ex_reg_dst, ex_ea_dst} !== {nxt_state == 20, nxt_state == 21})
            $fatal(1, "EX operand preview from %d at %h to %d", state, op_pc, nxt_state);
`endif
    always @(posedge clk) begin
        // Only state 4 changes the decoded controls. Bit fields and
        // hot operations still override them below. A discarded preview
        // can change these registers but cannot commit the result.
        ex_op <= state == CAS_ISSUE ? 6'd3 :
                 state == 4 && dec_q[31:26] != 63 ? dec_q[31:26] : exec_alu_op;
        ex_size <= state == 4 && dec_q[25] ? dec_q[24:23] : exec_sz;
        ex_ccr  <= ccr;
        if (state == 73 || state == 76) begin
            // Rotate the first field bit into bit 31. Then shift right
            // by 32-width using sign fill only for BFEXTS.
            ex_op <= state == 73 ? 6'd25 : bf_op_kind == 3 ? 6'd22 : 6'd24;
            ex_size <= 2;
            ex_dst <= state == 73 ? ea_val : alu_res_out;
        end else if (id_hot || pending_load) begin
            ex_op <= id_op;
            ex_size <= id_size;
            ex_dst <= id_dst;
            ex_src <= id_src;
            // These operations only consume the previous X bit.
            ex_ccr <= ex_pending ? alu_ccr_out : ccr;
        end else if (ex_reg_dst || ex_ea_dst) begin
            // A register immediate is the only overlapping non-hot
            // instruction that consumes EX bytes or the preceding X bit.
            ex_dst <= ex_pending ? id_b : ex_reg_dst ? early_dst : early_ea;
            ex_ccr <= ex_pending ? alu_ccr_out : ccr;
            ex_src <= ex_ea_dst ? early_src :
                      nxt_alu_src_sext16 ? {{16{early_ea[15]}}, early_ea[15:0]} : early_ea;
        end else begin
            ex_dst <= state == 67 ? bus_rdata : ea_val;
            ex_src <= src_val;
        end
    end

    // Predict only even backward short displacements. Exclude BSR,
    // extension words, and bus returns that did not use this I-cache port.
    wire backward = following_op[15:12] == 6 && following_op[11:8] != 1 &&
                    following_op[7] && !following_op[0];
    assign predict_now = backward && nxt_if_hit_consume_o && retire_state == 4;
    wire [31:0] branch_target = following_pc + {{24{following_op[7]}}, following_op[7:0]} + 32'd2;
    always @(posedge clk or negedge cpu_reset_n) begin
        if (!cpu_reset_n)
            predicted <= 1'b0;
        else
            predicted <= !fast_miss && predict_now;
    end
    always @(posedge clk)
        predicted_pc <= branch_target;

    assign if_set_nxt_o = (likely_decode && backward) ? branch_target[12:4] : fetch_set;
`ifndef SYNTHESIS
    always @(posedge clk) begin
        if (cpu_reset_n && predicted &&
            (state != 4 || predicted_pc !== au1 || ahead_valid || !_do_done ||
             (cc_bus_ok !== _pc_mod) || (!cc_bus_ok && nxt_if_hit_consume_o)))
            $fatal(1, "Invalid short branch or recovery at %h", op_pc);
    end
`endif

	wire [12:0] row_base =
        state == 11 ? ea_ext_pc[12:0] : rf_dc[12:0];
    wire [12:0] row_sum = row_base + bus_rdata[12:0];
    wire [12:0] full_sum =
        f_base[12:0] + f_bd_cur[12:0] + (f_iis[2] ? 13'd0 : f_idx[12:0]);
    wire [12:0] issue_delta =
        bus_rdata[5:3] == 5 ? ahead_word[12:0] :
        bus_rdata[5:3] != 4 ? 13'd0 :
        dec_q[4:3] == 0 && bus_rdata[2:0] != 7 ? -13'd1 :
        dec_q[4] ? -13'd4 : -13'd2;
    wire [12:0] issue_address = rf_dc[12:0] + issue_delta;
    reg [8:0] early_row;
    always @(*) begin
        case (state)
            4: early_row = bus_rdata[15:0] == 16'h4e75 ? sp_cur[12:4] : issue_address[12:4];
            8, 11: early_row = row_sum[12:4];
            9, 10: early_row = bus_rdata[12:4];
            13: early_row = full_sum[12:4];
            36, 38, 40, 41: early_row = sp_cur[12:4];
            default: early_row = ea_addr[12:4];
        endcase
    end
    assign req_set_nxt_o = early_row;
`ifndef SYNTHESIS
    reg brief_pending;
    reg [31:0] brief_address;
    always @(posedge clk) begin
        brief_pending <= cpu_reset_n && state == 12 && !bus_rdata[8];
        brief_address <= (ea_is_pcrel ? ea_ext_pc : rf_dc) + bus_sext8 + idx_val_s;
        if (cpu_reset_n && state == 12 && !bus_rdata[8] &&
            (_do_bus || ea_addr_we_k || pc_we_k || nxt_state != 13))
            $fatal(1, "Early brief address issue at %h", op_pc);
        if (cpu_reset_n && brief_pending &&
            (state !== 13 || au2 !== brief_address || f_iis !== 0 ||
             !ea_addr_we_k || ea_addr_din !== brief_address || _do_bus !== ea_do_read))
            $fatal(1, "Bad brief indexed address at %h", op_pc);
    end
`endif
`ifndef SYNTHESIS
    always @(posedge clk) begin
        if (cpu_reset_n && pc_we_k && pc_sel_k == 3 && branch_low !== au1[12:0])
            $fatal(1, "Branch address mismatch in state %0d at %h", state, op_pc);
        if (cpu_reset_n && req_addr_we_k && !_bus_wr &&
            (state == 8 || state == 11 || state == 13) &&
            early_row !== req_addr_din[12:4])
            $fatal(1, "Displacement set mismatch at %h", op_pc);
    end
`endif
`ifndef SYNTHESIS
    always @(posedge clk)
        if (cpu_reset_n && !core_valid && nxt_req_valid && !req_addr_we_k)
            $fatal(1, "Request without a new prefetch address");
`endif
	assign req_valid_nxt_o = nxt_req_valid;
`ifndef SYNTHESIS
    always @(posedge clk)
        if (cpu_reset_n && can_dispatch && !dispatch && !fast_miss &&
            (op_pc_we_k || (if_hit_pc_o_we_k && nxt_if_hit_pc_o !== pc)))
            $fatal(1, "Unvalidated PC consumed at %h", op_pc);
    always @(posedge clk)
        if (cpu_reset_n && can_dispatch && !dispatch && !fast_miss &&
            (nxt_state == 4 || (bus_rdata_we_k && bus_rdata_sel_k == 2) || predict_now))
            $fatal(1, "Unvalidated next opcode consumed at %h", op_pc);
`endif
`ifndef SYNTHESIS
    always @(posedge clk)
        if (cpu_reset_n && _do_bresp && bus_ret_state == 49 && _do_bus &&
            (au1 !== ea_addr + (exec_sz == 2 ? 4 : 2) ||
             req_addr_din !== ea_addr || _bus_wr || _bus_ret != 49))
            $fatal(1, "Invalid consecutive MOVEM read at %h", op_pc);
`endif
`ifndef SYNTHESIS
    reg [3:0] last_ra;
    always @(posedge clk) begin
        last_ra <= rf_ra_nxt;
        if (cpu_reset_n && _do_bresp && product_return && !fast_miss &&
            (last_ra !== {1'b0, op_rx} || core_write || core_size != 1))
            $fatal(1, "Invalid MUL.W at %h ra=%h rx=%h write=%b size=%b", op_pc,
                   last_ra, op_rx, core_write, core_size);
    end
`endif
`ifndef SYNTHESIS
    always @(negedge clk)
        if (cpu_reset_n && state != 5 && state != 95 && state != 96 && state != EX_DRAIN &&
            (!(state == 6 || state == 7) || copy_dest) &&
            st_ctrl_q !== u_st_ctrl_rom.rom[state])
            $fatal(1, "Wrong control ROM entry in state %d at %h", state, op_pc);
`endif
	always @(posedge clk or negedge cpu_reset_n)
		if (!cpu_reset_n) begin
			state <= 7'd97;
			rf_rst_cnt <= 4'd0;
			rf_wb2_pending <= 1'b0;
			rf_wb2_addr <= 4'd0;
			rf_wb2_be <= 3'd0;
			rf_wb2_data <= 32'd0;
			rf_we_q <= 1'b0;
			rf_be_q <= 3'd0;
			rf_wa_q <= 4'd0;
			rf_wd_q <= 32'd0;
			bus_ret_state <= 7'd0;
			ea_ret_state <= 7'd0;
			// D0..D7 & A0..A6 cleared in S_RST_CLR (7'd97)
			usp <= 32'd0;
			isp <= 32'd0;
			msp <= 32'd0;
			pc <= 32'd0;
			op_pc <= 32'd0;
			sr_t1 <= 1'b0;
			sr_t0 <= 1'b0;
			sr_s <= 1'b1;
			sr_m <= 1'b0;
			sr_ipl <= 3'd7;
			ccr <= 5'd0;
			vbr <= 32'd0;
			cacr <= 32'd0;
			caar <= 32'd0;
			sfc <= 3'd0;
			dfc <= 3'd0;
			ipl_prev <= 3'd0;
			nmi_pending <= 1'b0;
			irq_ack_lvl <= 3'd0;
			trace_t1_start <= 1'b0;
			trace_t0_start <= 1'b0;
			flow_changed <= 1'b0;
			core_valid <= 1'b0;
			core_write <= 1'b0;
			core_rmw <= 1'b0;
			core_size <= 2'b01;
			core_addr <= 32'd0;
			core_wdata <= 32'd0;
			core_fc <= 3'b110;
			req_iack_level <= 3'd0;
			cpu_double_bus_fault <= 1'b0;
			cpu_reset_instr <= 1'b0;
			icache_clear_all <= 1'b0;
			icache_clear_entry <= 1'b0;
			dcache_clear_all <= 1'b0;
			dcache_clear_entry <= 1'b0;
			if_hit_consume_o <= 1'b0;
			if_hit_pc_o <= 32'd0;
			md_start <= 1'b0;
			md_is_div <= 1'b0;
			md_is_signed <= 1'b0;
			md_is_word <= 1'b0;
			md_is_64bit <= 1'b0;
			md_op_a_lo <= 32'd0;
			md_op_a_hi <= 32'd0;
			md_op_b <= 32'd0;
			ir <= 16'd0;
			bus_rdata <= 32'd0;
			bus_iack_vec <= 8'h60;
			ea_mode <= 3'd0;
			ea_reg <= 3'd0;
			ea_sz <= 2'b01;
			ea_do_read <= 1'b0;
			ea_rmw <= 1'b0;
			ea_use_sfc <= 1'b0;
			ea_defer_an <= 1'b0;
			ea_is_mem <= 1'b0;
			ea_is_pcrel <= 1'b0;
			ea_addr <= 32'd0;
			ea_val <= 32'd0;
			ea_ext_pc <= 32'd0;
			f_base <= 32'd0;
			f_idx <= 32'd0;
			f_bd <= 32'd0;
			f_od <= 32'd0;
			f_bd_sz <= 2'd0;
			f_iis <= 3'd0;
			f_is <= 1'b0;
			exec_alu_op <= 6'd0;
			exec_sz <= 2'b01;
			src_val <= 32'd0;
			dst_val <= 32'd0;
			aux_val <= 32'd0;
			ext_w0 <= 16'd0;
			alu_to_dn <= 1'b0;
			alu_no_wb <= 1'b0;
			alu_src_sext16 <= 1'b0;
			alu_keep_ccr <= 1'b0;
			op_rx <= 3'd0;
			op_ry <= 3'd0;
			step_idx <= 5'd0;
			movem_mask <= 16'd0;
			movem_init_an <= 32'd0;
			rst_wait_cnt <= 10'd0;
			exc_vec_off <= 12'd0;
			exc_fmt <= 4'd0;
			exc_saved_sr <= 16'd0;
			exc_ssw <= 16'd0;
			exc_pc_val <= 32'd0;
			exc_extra_addr <= 32'd0;
			exc_is_irq <= 1'b0;
			in_berr_or_rst_frame <= 1'b1;
			bf_buf <= 40'd0;
			bf_offset <= 32'd0;
			bf_width <= 6'd1;
			bf_dn_idx <= 3'd0;
			bf_op_kind <= 3'd0;
			bf_num_bytes <= 3'd1;
			bf_ffo_k <= 6'd0;
			bf_ffo_found <= 1'b0;
			bf_pre_cnt <= 5'd0;
			bf_ins_cnt <= 5'd0;
			bf_run_cnt <= 7'd0;
			bf_run_lim <= 7'd0;
			bf_msb_q <= 1'b0;
			bf_nz_q <= 1'b0;
			bf_ins_msb_q <= 1'b0;
			bf_ins_nz_q <= 1'b0;
		end
		else begin
			state <= fast_miss ? 7'd7 : retire_state;
			rf_rst_cnt <= nxt_rf_rst_cnt;
			rf_wb2_pending <= nxt_rf_wb2_pending;
			rf_wb2_addr <= nxt_rf_wb2_addr;
			rf_wb2_be <= nxt_rf_wb2_be;
			if (rf_wb2_data_we_k) rf_wb2_data <= rf_wb2_data_din;
			rf_we_q <= !fast_miss && nxt_rf_we_q;
			rf_be_q <= nxt_rf_be_q;
			rf_wa_q <= nxt_rf_wa_q;
			if (rf_wd_q_we_k) rf_wd_q <= rf_wd_q_din;
			if (!fast_miss) bus_ret_state <= nxt_bus_ret_state;
			ea_ret_state <= nxt_ea_ret_state;
			if (!fast_miss && usp_we_k) usp <= bank_data;
			if (!fast_miss && isp_we_k) isp <= bank_data;
			if (!fast_miss && msp_we_k) msp <= bank_data;
			if (!fast_miss && pc_we_k) pc <= pc_din;
			if (!fast_miss && op_pc_we_k) op_pc <= nxt_op_pc;
			sr_t1 <= nxt_sr_t1;
			sr_t0 <= nxt_sr_t0;
			sr_s <= nxt_sr_s;
			sr_m <= nxt_sr_m;
			sr_ipl <= nxt_sr_ipl;
			if (!fast_miss) ccr <= test_reply && cmp_byte ? byte_ccr : direct_sum ? sum_flags : (direct_flags || (dispatch && !ext_lea && !fallthrough)) ? compared : ex_pending ? alu_ccr_out : (test_reply || load_commit || (_do_bresp && copy_dest)) ? {ccr[4], load_n, load_z, 2'b00} : nxt_ccr;
			if (vbr_we_k) vbr <= nxt_vbr;
			if (cacr_we_k) cacr <= nxt_cacr;
			if (caar_we_k) caar <= nxt_caar;
			sfc <= nxt_sfc;
			dfc <= nxt_dfc;
			ipl_prev <= nxt_ipl_prev;
			nmi_pending <= nxt_nmi_pending;
			irq_ack_lvl <= nxt_irq_ack_lvl;
			if (!fast_miss) trace_t1_start <= nxt_trace_t1_start;
			if (!fast_miss) trace_t0_start <= nxt_trace_t0_start;
			if (!fast_miss) flow_changed <= nxt_flow_changed;
			core_valid <= !fast_miss && nxt_req_valid;
			if (!fast_miss) core_write <= nxt_req_write;
			if (!fast_miss) core_rmw <= nxt_req_rmw;
			if (!fast_miss) core_size <= nxt_req_size;
			if (!fast_miss && req_addr_we_k) core_addr <= req_addr_din;
			if (!fast_miss && req_wdata_we_k) core_wdata <= req_wdata_din;
			if (!fast_miss) core_fc <= nxt_req_fc;
			req_iack_level <= nxt_req_iack_level;
			cpu_double_bus_fault <= nxt_cpu_double_bus_fault;
			cpu_reset_instr <= nxt_cpu_reset_instr;
			icache_clear_all <= nxt_icache_clear_all;
			icache_clear_entry <= nxt_icache_clear_entry;
			dcache_clear_all <= nxt_dcache_clear_all;
			dcache_clear_entry <= nxt_dcache_clear_entry;
			if_hit_consume_o <= !fast_miss && nxt_if_hit_consume_o;
			if (if_hit_pc_o_we_k) if_hit_pc_o <= nxt_if_hit_pc_o;
			md_start <= md_launch;
            if (md_launch) begin
                md_is_word <= !md_long;
                md_is_div <= md_long ? ir[6] : ir[15:12] == 4'h8;
                md_is_signed <= md_long ? ext_w0[11] : ir[8];
                md_is_64bit <= md_long && ext_w0[10];
                md_op_a_lo <= md_long ? rf_da : rf_dc;
                md_op_a_hi <= md_long ? rf_db : 32'd0;
                md_op_b <= ea_val;
            end
			if (test_reply) ir <= if_word_i; else if (mem_issue) ir <= mem_word; else if (ir_we_k) ir <= nxt_ir;
			if (!fast_miss && bus_rdata_we_k) bus_rdata <= bus_rdata_din;
			bus_iack_vec <= nxt_bus_iack_vec;
			ea_mode <= nxt_ea_mode;
			ea_reg <= nxt_ea_reg;
			ea_sz <= nxt_ea_sz;
			ea_do_read <= nxt_ea_do_read;
			ea_rmw <= nxt_ea_rmw;
			ea_use_sfc <= nxt_ea_use_sfc;
			ea_defer_an <= nxt_ea_defer_an;
			ea_is_mem <= nxt_ea_is_mem;
			ea_is_pcrel <= nxt_ea_is_pcrel;
			if (!fast_miss && ea_addr_we_k) ea_addr <= ea_addr_din;
			if (!fast_miss && ea_val_we_k) ea_val <= ea_val_din;
			if (ea_ext_pc_we_k) ea_ext_pc <= nxt_ea_ext_pc;
			if (f_base_we_k) f_base <= nxt_f_base;
			if (f_idx_we_k) f_idx <= nxt_f_idx;
			if (f_bd_we_k) f_bd <= nxt_f_bd;
			if (f_od_we_k) f_od <= nxt_f_od;
			f_bd_sz <= nxt_f_bd_sz;
			f_iis <= nxt_f_iis;
			f_is <= nxt_f_is;
			exec_alu_op <= nxt_exec_alu_op;
			exec_sz <= nxt_exec_sz;
			if (src_val_we_k) src_val <= src_val_din;
			if (dst_val_we_k) dst_val <= dst_val_din;
			if (aux_val_we_k) aux_val <= aux_val_din;
			if (ext_w0_we_k) ext_w0 <= nxt_ext_w0;
			alu_to_dn <= nxt_alu_to_dn;
			alu_no_wb <= nxt_alu_no_wb;
			alu_src_sext16 <= nxt_alu_src_sext16;
			alu_keep_ccr <= nxt_alu_keep_ccr;
			op_rx <= nxt_op_rx;
			op_ry <= nxt_op_ry;
			if (!fast_miss) step_idx <= nxt_step_idx;
			if (!fast_miss && movem_mask_we_k) movem_mask <= nxt_movem_mask;
			if (movem_init_an_we_k) movem_init_an <= nxt_movem_init_an;
			rst_wait_cnt <= nxt_rst_wait_cnt;
			exc_vec_off <= nxt_exc_vec_off;
			exc_fmt <= nxt_exc_fmt;
			if (exc_saved_sr_we_k) exc_saved_sr <= nxt_exc_saved_sr;
			if (exc_ssw_we_k) exc_ssw <= nxt_exc_ssw;
			if (exc_pc_val_we_k) exc_pc_val <= nxt_exc_pc_val;
			if (exc_extra_addr_we_k) exc_extra_addr <= nxt_exc_extra_addr;
			exc_is_irq <= nxt_exc_is_irq;
			if (!fast_miss) in_berr_or_rst_frame <= nxt_in_berr_or_rst_frame;
			bf_buf <= nxt_bf_buf;
			if (bf_offset_we_k) bf_offset <= nxt_bf_offset;
			bf_width <= nxt_bf_width;
			bf_dn_idx <= nxt_bf_dn_idx;
			bf_op_kind <= nxt_bf_op_kind;
			bf_num_bytes <= nxt_bf_num_bytes;
			bf_ffo_k <= nxt_bf_ffo_k;
			bf_ffo_found <= nxt_bf_ffo_found;
			bf_pre_cnt <= nxt_bf_pre_cnt;
			bf_ins_cnt <= nxt_bf_ins_cnt;
			bf_run_cnt <= nxt_bf_run_cnt;
			bf_run_lim <= nxt_bf_run_lim;
			bf_msb_q <= nxt_bf_msb_q;
			bf_nz_q <= nxt_bf_nz_q;
			bf_ins_msb_q <= nxt_bf_ins_msb_q;
			bf_ins_nz_q <= nxt_bf_ins_nz_q;
		end
	assign ext_hit_o = (dispatch || test_reply) && !fast_miss;
	assign dbg_pc_o = pc;
	initial _sv2v_0 = 0;
`ifndef SYNTHESIS
    always @(posedge clk)
        if (cpu_reset_n && dispatch && (!if_l_hit_i || !nxt_if_hit_consume_o ||
            nxt_state != 4 || following_pc !== pc + (wide_ext ? 4 : 2) ||
            pc_din !== following_pc + 2 || bus_rdata_din[15:0] !== following_op ||
            (wide_ext ? (!if_long_i[48] || following_op !== if_long_i[47:32] || immediate_rhs !== if_long_i[31:0]) :
                        second_word !== if_long_i[15:0])))
            $fatal(1, "Invalid extension dispatch at %h", op_pc);
`endif
endmodule
