`ifdef FABIM68K_KEEP_BARRIERS
`define FABI_KEEP (* keep = "true" *)
`else
`define FABI_KEEP
`endif

module m68k_cache_subsys (
	clk,
	ext_por_n,
	cpu_reset_n,
	slave_reset,
	passive_mode,
	ovl_state,
	z2_fast_mb,
	z2_slot_mode,
	z2_slot_mask,
	local_rom_en,
	cacr_i,
	caar_i,
	icache_clear_all,
	icache_clear_entry,
	dcache_clear_all,
	dcache_clear_entry,
	cpu_req_valid,
	cpu_req_ready,
	cpu_req_write,
	cpu_req_rmw,
	cpu_req_size,
	cpu_req_addr,
	cpu_req_wdata,
	cpu_req_fc,
	cpu_req_iack_level,
	cpu_resp_valid,
	cpu_resp_rdata,
	cpu_resp_berr,
	cpu_resp_tas_trap,
	cpu_resp_iack_vector,
	fast_req_valid,
	fast_req_ready,
	fast_req_write,
	fast_req_burst4,
	fast_req_addr,
	fast_req_ben,
	fast_req_wdata,
	fast_resp_valid,
	fast_resp_rdata,
	fast_resp_rdata_lo,
	br_req_valid,
	br_req_ready,
	br_req_write,
	br_req_rmw,
	br_req_size,
	br_req_addr,
	br_req_wdata,
	br_req_fc,
	br_req_iack_level,
	br_resp_valid,
	br_resp_rdata,
	br_resp_berr,
	br_resp_tas_trap,
	br_resp_iack_vector,
	local_active,
	ic_hit_cnt,
	ic_miss_cnt,
	dc_hit_cnt,
	dc_miss_cnt,
	smc_snoop_cnt,
	if_pc_i,
	if_hit_consume_i,
	if_w_hit_o,
	if_l_hit_o,
	if_word_o,
	if_long_o,
	dlb_fast_hit_o,
	dlb_fast_rdata_o,
	if_set_nxt_i,
	req_set_nxt_i,
	req_valid_nxt_i
);
	parameter [31:0] EPOCH_MAX = 13'h1fff;
	input wire clk;
	input wire ext_por_n;
	input wire cpu_reset_n;
	input wire slave_reset;
	input wire passive_mode;
	input wire ovl_state;
	input wire [3:0] z2_fast_mb;
	input wire z2_slot_mode;
	input wire [7:0] z2_slot_mask;
	input wire local_rom_en;
	input wire [31:0] cacr_i;
	input wire [31:0] caar_i;
	input wire icache_clear_all;
	input wire icache_clear_entry;
	input wire dcache_clear_all;
	input wire dcache_clear_entry;
	input wire cpu_req_valid;
	output wire cpu_req_ready;
	input wire cpu_req_write;
	input wire cpu_req_rmw;
	input wire [1:0] cpu_req_size;
	input wire [31:0] cpu_req_addr;
	input wire [31:0] cpu_req_wdata;
	input wire [2:0] cpu_req_fc;
	input wire [2:0] cpu_req_iack_level;
	output reg cpu_resp_valid;
	output reg [31:0] cpu_resp_rdata;
	output reg cpu_resp_berr;
	output reg cpu_resp_tas_trap;
	output reg [7:0] cpu_resp_iack_vector;
	output reg fast_req_valid;
	input wire fast_req_ready;
	output reg fast_req_write;
	output reg fast_req_burst4;
	output reg [24:0] fast_req_addr;
	output reg [3:0] fast_req_ben;
	output reg [31:0] fast_req_wdata;
	input wire fast_resp_valid;
	input wire [31:0] fast_resp_rdata;
	input wire [31:0] fast_resp_rdata_lo;
	output reg br_req_valid;
	input wire br_req_ready;
	output reg br_req_write;
	output reg br_req_rmw;
	output reg [1:0] br_req_size;
	output reg [31:0] br_req_addr;
	output reg [31:0] br_req_wdata;
	output reg [2:0] br_req_fc;
	output reg [2:0] br_req_iack_level;
	input wire br_resp_valid;
	input wire [31:0] br_resp_rdata;
	input wire br_resp_berr;
	input wire br_resp_tas_trap;
	input wire [7:0] br_resp_iack_vector;
	output wire local_active;
	output reg [31:0] ic_hit_cnt;
	output reg [31:0] ic_miss_cnt;
	output reg [31:0] dc_hit_cnt;
	output reg [31:0] dc_miss_cnt;
	output reg [31:0] smc_snoop_cnt;
	input  wire [31:0] if_pc_i;
	input  wire        if_hit_consume_i;
	output wire        if_w_hit_o;
	output wire        if_l_hit_o;
	output wire [15:0] if_word_o;
	output wire [66:0] if_long_o;
	output wire        dlb_fast_hit_o;
	output wire [31:0] dlb_fast_rdata_o;
	input  wire [8:0]  if_set_nxt_i;
	input  wire [8:0]  req_set_nxt_i;
	input  wire        req_valid_nxt_i;
	wire cacr_ei = cacr_i[0];
	wire cacr_fi = cacr_i[1];
	wire cacr_ibe = cacr_i[4];
	wire cacr_ed = cacr_i[8];
	wire cacr_fd = cacr_i[9];
	wire cacr_dbe = cacr_i[12];
	wire [31:0] req_dw0_addr = {cpu_req_addr[31:2], 2'b00};
	wire [31:0] req_dw1_addr = req_dw0_addr + 32'd4;
	wire [3:0] dec0_space;
	wire [3:0] dec1_space;
	wire dec0_is_mb;
	wire dec1_is_mb;
	wire dec0_is_fast;
	wire dec1_is_fast;
	wire dec0_is_rom;
	wire dec1_is_rom;
	wire dec0_is_unmap32;
	wire dec1_is_unmap32;
	wire dec0_cache_i;
	wire dec1_cache_i;
	wire dec0_cache_d;
	wire dec1_cache_d;
	wire dec0_serial;
	wire dec1_serial;
	wire dec0_cia_pra;
	wire dec1_cia_pra;
	wire [24:0] dec0_sdram_addr;
	wire [24:0] dec1_sdram_addr;
	amiga_addr_decode u_dec0(
		.addr(cpu_req_addr),
		.is_write(cpu_req_write),
		.fc(cpu_req_fc),
		.ovl(ovl_state),
		.z2_fast_mb(z2_fast_mb),
		.z2_slot_mode(z2_slot_mode),
		.z2_slot_mask(z2_slot_mask),
		.local_rom_en(local_rom_en),
		.space(dec0_space),
		.is_motherboard(dec0_is_mb),
		.is_local_fast(dec0_is_fast),
		.is_local_rom(dec0_is_rom),
		.is_unmapped_32(dec0_is_unmap32),
		.cacheable_i(dec0_cache_i),
		.cacheable_d(dec0_cache_d),
		.serialized(dec0_serial),
		.is_cia_a_pra_Sel(dec0_cia_pra),
		.sdram_addr(dec0_sdram_addr)
	);
	amiga_addr_decode u_dec1(
		.addr(req_dw1_addr),
		.is_write(cpu_req_write),
		.fc(cpu_req_fc),
		.ovl(ovl_state),
		.z2_fast_mb(z2_fast_mb),
		.z2_slot_mode(z2_slot_mode),
		.z2_slot_mask(z2_slot_mask),
		.local_rom_en(local_rom_en),
		.space(dec1_space),
		.is_motherboard(dec1_is_mb),
		.is_local_fast(dec1_is_fast),
		.is_local_rom(dec1_is_rom),
		.is_unmapped_32(dec1_is_unmap32),
		.cacheable_i(dec1_cache_i),
		.cacheable_d(dec1_cache_d),
		.serialized(dec1_serial),
		.is_cia_a_pra_Sel(dec1_cia_pra),
		.sdram_addr(dec1_sdram_addr)
	);
	wire unused_dec = &{1'b0, dec0_space, dec1_space, dec0_is_mb, dec1_is_mb, dec0_is_rom, dec1_is_rom, dec0_is_unmap32, dec1_is_unmap32, dec0_cache_d, dec1_cache_d, dec0_serial, dec1_serial, dec0_cia_pra, dec1_cia_pra};
	wire req_crosses_dw = ((cpu_req_size == 2'b01) && (cpu_req_addr[1:0] == 2'd3)) || ((cpu_req_size == 2'b10) && (cpu_req_addr[1:0] != 2'd0));
	wire req_is_prog_rd = (!cpu_req_write && !cpu_req_rmw) && (cpu_req_fc[1:0] == 2'b10);
	wire req_is_data_rd = (!cpu_req_write && !cpu_req_rmw) && (cpu_req_fc[1:0] == 2'b01);
	(* no_rw_check *) 	reg [35:0] ic_tag_ram [0:511];
	(* no_rw_check *) 	reg [31:0] ic_data0 [0:511];
	(* no_rw_check *) 	reg [31:0] ic_data1 [0:511];
	(* no_rw_check *) 	reg [31:0] ic_data2 [0:511];
	(* no_rw_check *) 	reg [31:0] ic_data3 [0:511];
	(* no_rw_check *) (* ram_style = "block" *) reg [35:0] if_tag_ram [0:511];
	(* no_rw_check *) (* ram_style = "block" *) reg [31:0] if_data0 [0:511];
	(* no_rw_check *) (* ram_style = "block" *) reg [31:0] if_data1 [0:511];
	(* no_rw_check *) (* ram_style = "block" *) reg [31:0] if_data2 [0:511];
	(* no_rw_check *) (* ram_style = "block" *) reg [31:0] if_data3 [0:511];
	(* no_rw_check *) 	reg [35:0] dc_tag_ram [0:511];
	(* no_rw_check *) 	reg [31:0] dc_data0 [0:511];
	(* no_rw_check *) 	reg [31:0] dc_data1 [0:511];
	(* no_rw_check *) 	reg [31:0] dc_data2 [0:511];
	(* no_rw_check *) 	reg [31:0] dc_data3 [0:511];
	integer init_i;
	initial for (init_i = 0; init_i < 512; init_i = init_i + 1)
		begin
			ic_tag_ram[init_i] = 36'd0;
			ic_data0[init_i] = 32'd0;
			ic_data1[init_i] = 32'd0;
			ic_data2[init_i] = 32'd0;
			ic_data3[init_i] = 32'd0;
			if_tag_ram[init_i] = 36'd0;
			if_data0[init_i] = 32'd0;
			if_data1[init_i] = 32'd0;
			if_data2[init_i] = 32'd0;
			if_data3[init_i] = 32'd0;
			dc_tag_ram[init_i] = 36'd0;
			dc_data0[init_i] = 32'd0;
			dc_data1[init_i] = 32'd0;
			dc_data2[init_i] = 32'd0;
			dc_data3[init_i] = 32'd0;
		end
	reg [8:0] ebr_raddr = 9'd0;
	reg [35:0] ic_tag_q;
	reg [31:0] ic_d0_q;
	reg [31:0] ic_d1_q;
	reg [31:0] ic_d2_q;
	reg [31:0] ic_d3_q;
	reg [35:0] if_tag_q;
	reg [31:0] if_d0_q;
	reg [31:0] if_d1_q;
	reg [31:0] if_d2_q;
	reg [31:0] if_d3_q;
	reg [8:0]  if_raddr_q = 9'd0;
	reg        if_ebr_clean_q = 1'b0;
	reg [8:0]  ebr_raddr_q = 9'd0;
	reg [8:0] dc_written_row = 9'd0;
    reg dc_wrote = 1'b1;
    wire ebr_dc_clean_q = !dc_wrote || dc_written_row != ebr_raddr_q;
	reg [35:0] dc_tag_q;
	reg [31:0] dc_d0_q;
	reg [31:0] dc_d1_q;
	reg [31:0] dc_d2_q;
	reg [31:0] dc_d3_q;
	reg ic_tag_we;
	reg [8:0] cache_waddr;
	reg [35:0] cache_tag_wdata;
	reg [3:0] ic_d_we;
	reg dc_tag_we;
	reg [3:0] dc_d_we;
	reg [3:0] dc_bwe;
	reg [31:0] cache_wd_even;
	reg [31:0] cache_wd_odd;
	wire [8:0] ebr_raddr_mux;
	always @(posedge clk) begin
		ic_tag_q <= ic_tag_ram[ebr_raddr_mux];
		ic_d0_q <= ic_data0[ebr_raddr_mux];
		ic_d1_q <= ic_data1[ebr_raddr_mux];
		ic_d2_q <= ic_data2[ebr_raddr_mux];
		ic_d3_q <= ic_data3[ebr_raddr_mux];
		if_tag_q <= if_tag_ram[if_set_nxt_i];
		if_d0_q  <= if_data0[if_set_nxt_i];
		if_d1_q  <= if_data1[if_set_nxt_i];
		if_d2_q  <= if_data2[if_set_nxt_i];
		if_d3_q  <= if_data3[if_set_nxt_i];
		if_raddr_q     <= if_set_nxt_i;
		if_ebr_clean_q <= !(ic_tag_we || (|ic_d_we));
		ebr_raddr_q    <= ebr_raddr_mux;
		
        // A write to a different EBR row cannot affect the captured data.
        dc_wrote <= dc_tag_we || (|dc_d_we);
        dc_written_row <= cache_waddr;
		if (ic_tag_we) begin
			ic_tag_ram[cache_waddr] <= cache_tag_wdata;
			if_tag_ram[cache_waddr] <= cache_tag_wdata;
		end
		if (ic_d_we[0]) begin
			ic_data0[cache_waddr] <= cache_wd_even;
			if_data0[cache_waddr] <= cache_wd_even;
		end
		if (ic_d_we[1]) begin
			ic_data1[cache_waddr] <= cache_wd_odd;
			if_data1[cache_waddr] <= cache_wd_odd;
		end
		if (ic_d_we[2]) begin
			ic_data2[cache_waddr] <= cache_wd_even;
			if_data2[cache_waddr] <= cache_wd_even;
		end
		if (ic_d_we[3]) begin
			ic_data3[cache_waddr] <= cache_wd_odd;
			if_data3[cache_waddr] <= cache_wd_odd;
		end
	end
	always @(posedge clk) begin
		dc_tag_q <= dc_tag_ram[ebr_raddr_mux];
		dc_d0_q <= dc_data0[ebr_raddr_mux];
		dc_d1_q <= dc_data1[ebr_raddr_mux];
		dc_d2_q <= dc_data2[ebr_raddr_mux];
		dc_d3_q <= dc_data3[ebr_raddr_mux];
		if (dc_tag_we)
			dc_tag_ram[cache_waddr] <= cache_tag_wdata;
		if (dc_d_we[0]) begin
			if (dc_bwe[0]) dc_data0[cache_waddr][7:0]   <= cache_wd_even[7:0];
			if (dc_bwe[1]) dc_data0[cache_waddr][15:8]  <= cache_wd_even[15:8];
			if (dc_bwe[2]) dc_data0[cache_waddr][23:16] <= cache_wd_even[23:16];
			if (dc_bwe[3]) dc_data0[cache_waddr][31:24] <= cache_wd_even[31:24];
		end
		if (dc_d_we[1]) begin
			if (dc_bwe[0]) dc_data1[cache_waddr][7:0]   <= cache_wd_odd[7:0];
			if (dc_bwe[1]) dc_data1[cache_waddr][15:8]  <= cache_wd_odd[15:8];
			if (dc_bwe[2]) dc_data1[cache_waddr][23:16] <= cache_wd_odd[23:16];
			if (dc_bwe[3]) dc_data1[cache_waddr][31:24] <= cache_wd_odd[31:24];
		end
		if (dc_d_we[2]) begin
			if (dc_bwe[0]) dc_data2[cache_waddr][7:0]   <= cache_wd_even[7:0];
			if (dc_bwe[1]) dc_data2[cache_waddr][15:8]  <= cache_wd_even[15:8];
			if (dc_bwe[2]) dc_data2[cache_waddr][23:16] <= cache_wd_even[23:16];
			if (dc_bwe[3]) dc_data2[cache_waddr][31:24] <= cache_wd_even[31:24];
		end
		if (dc_d_we[3]) begin
			if (dc_bwe[0]) dc_data3[cache_waddr][7:0]   <= cache_wd_odd[7:0];
			if (dc_bwe[1]) dc_data3[cache_waddr][15:8]  <= cache_wd_odd[15:8];
			if (dc_bwe[2]) dc_data3[cache_waddr][23:16] <= cache_wd_odd[23:16];
			if (dc_bwe[3]) dc_data3[cache_waddr][31:24] <= cache_wd_odd[31:24];
		end
	end
	// Reclamation Step 2: 0-LUTRAM 8 KB EBR direct L0 fast-data extractor (reuses dc_d0..3_q!)
	wire [1:0]  req_dw_idx  = cpu_req_addr[3:2];
	wire [1:0]  req_lo2     = cpu_req_addr[1:0];
	reg        dc_fast_v1;
	reg [15:0] dc_fast_w1_hi;
	reg        dlb_can_serve;
	reg [31:0] dlb_rdata;
	function automatic [3:0] calc_dw_ben;
		input reg [1:0] sz;
		input reg [1:0] lo2;
		input reg s_idx;
		case (sz)
			2'b00:
				case (lo2)
					2'd0: calc_dw_ben = 4'b1000;
					2'd1: calc_dw_ben = 4'b0100;
					2'd2: calc_dw_ben = 4'b0010;
					2'd3: calc_dw_ben = 4'b0001;
				endcase
			2'b01:
				case (lo2)
					2'd0: calc_dw_ben = 4'b1100;
					2'd1: calc_dw_ben = 4'b0110;
					2'd2: calc_dw_ben = 4'b0011;
					2'd3: calc_dw_ben = (!s_idx ? 4'b0001 : 4'b1000);
				endcase
			default:
				case (lo2)
					2'd0: calc_dw_ben = 4'b1111;
					2'd1: calc_dw_ben = (!s_idx ? 4'b0111 : 4'b1000);
					2'd2: calc_dw_ben = (!s_idx ? 4'b0011 : 4'b1100);
					2'd3: calc_dw_ben = (!s_idx ? 4'b0001 : 4'b1110);
				endcase
		endcase
	endfunction
	function automatic [31:0] calc_dw_wdata;
		input reg [1:0] sz;
		input reg [1:0] lo2;
		input reg s_idx;
		input reg [31:0] wd;
		case (sz)
			2'b00: calc_dw_wdata = {4 {wd[7:0]}};
			2'b01:
				case (lo2)
					2'd0: calc_dw_wdata = {wd[15:0], 16'd0};
					2'd1: calc_dw_wdata = {8'd0, wd[15:0], 8'd0};
					2'd2: calc_dw_wdata = {16'd0, wd[15:0]};
					2'd3: calc_dw_wdata = (!s_idx ? {24'd0, wd[15:8]} : {wd[7:0], 24'd0});
				endcase
			default:
				case (lo2)
					2'd0: calc_dw_wdata = wd;
					2'd1: calc_dw_wdata = (!s_idx ? {8'd0, wd[31:8]} : {wd[7:0], 24'd0});
					2'd2: calc_dw_wdata = (!s_idx ? {16'd0, wd[31:16]} : {wd[15:0], 16'd0});
					2'd3: calc_dw_wdata = (!s_idx ? {24'd0, wd[31:24]} : {wd[23:0], 8'd0});
				endcase
		endcase
	endfunction
	function automatic [31:0] merge_dw_rdata;
		input reg [31:0] prev;
		input reg [1:0] sz;
		input reg [1:0] lo2;
		input reg s_idx;
		input reg [31:0] mem_d;
		reg [31:0] res;
		begin
			res = prev;
			case (sz)
				2'b00:
					case (lo2)
						2'd0: res = {24'd0, mem_d[31:24]};
						2'd1: res = {24'd0, mem_d[23:16]};
						2'd2: res = {24'd0, mem_d[15:8]};
						2'd3: res = {24'd0, mem_d[7:0]};
					endcase
				2'b01:
					case (lo2)
						2'd0: res = {16'd0, mem_d[31:16]};
						2'd1: res = {16'd0, mem_d[23:8]};
						2'd2: res = {16'd0, mem_d[15:0]};
						2'd3:
							if (!s_idx)
								res = {16'd0, mem_d[7:0], 8'd0};
							else
								res[7:0] = mem_d[31:24];
					endcase
				default:
					case (lo2)
						2'd0: res = mem_d;
						2'd1:
							if (!s_idx)
								res[31:8] = mem_d[23:0];
							else
								res[7:0] = mem_d[31:24];
						2'd2:
							if (!s_idx)
								res[31:16] = mem_d[15:0];
							else
								res[15:0] = mem_d[31:16];
						2'd3:
							if (!s_idx)
								res[31:24] = mem_d[7:0];
							else
								res[23:0] = mem_d[31:8];
					endcase
			endcase
			merge_dw_rdata = res;
		end
	endfunction
	reg [3:0] c_state = 4'd3;
	reg [12:0] ic_epoch = 13'd1;
	reg [12:0] dc_epoch = 13'd1;
	reg ovl_prev = 1'b1;
	reg cpu_rst_prev = 1'b0;
	reg slave_rst_prev = 1'b1;
	reg pend_ci = 1'b0;
	reg pend_cd = 1'b0;
	reg pend_cei = 1'b0;
	reg pend_ced = 1'b0;
	reg [8:0] pend_caar_set = 9'd0;
	reg [1:0] pend_caar_dw = 2'd0;
	reg scrub_do_i = 1'b1;
	reg scrub_do_d = 1'b1;
	reg [8:0] wrap_scrub_idx = 9'd0;
	reg [8:0] bg_scrub_idx = 9'd0;
	reg [1:0] bg_scrub_phase = 2'd0;
	reg lat_write = 1'b0;
	reg lat_posted = 1'b0;
	reg lat_fast_launched = 1'b0;
	reg lat_rmw = 1'b0;
	reg [1:0] lat_size = 2'b01;
	reg [31:0] lat_addr = 32'd0;
	reg [31:0] lat_wdata = 32'd0;
	reg [2:0] lat_fc = 3'd0;
	reg lat_is_prog = 1'b0;
	reg lat_is_data = 1'b0;
	reg lat_crosses_dw = 1'b0;
	reg sub_idx = 1'b0;
	reg [31:0] accum_rdata = 32'd0;
	reg [31:0] cur_dw_addr = 32'd0;
	reg [24:0] cur_sdram_dw = 25'd0;
	reg [24:0] lat_sdram_dw1 = 25'd0;
	reg refill_alloc = 1'b0;
	reg refill_burst = 1'b0;
	reg burst_half_cnt = 1'b0;
	reg [3:0] miss_prev_val = 4'b0000;
	reg [31:0] crit_dword = 32'd0;
	wire [12:0] ic_q_epoch = ic_tag_q[35:23];
	wire [3:0] ic_q_val = ic_tag_q[22:19];
	wire [18:0] ic_q_tag = ic_tag_q[18:0];
	wire [12:0] dc_q_epoch = dc_tag_q[35:23];
	wire [3:0] dc_q_val = dc_tag_q[22:19];
	wire [18:0] dc_q_tag = dc_tag_q[18:0];
	wire [18:0] cur_tag = cur_dw_addr[31:13];
	wire [8:0] cur_set = cur_dw_addr[12:4];
	wire [1:0] cur_dw = cur_dw_addr[3:2];
	wire [1:0] lat_lo2 = lat_addr[1:0];
	wire [31:0] lat_dw1_addr = {lat_addr[31:2], 2'b00} + 32'd4;
	`FABI_KEEP reg [31:0] ic_sel_dw;
	`FABI_KEEP reg [31:0] dc_sel_dw;
	reg ic_dw_valid_bit;
	reg dc_dw_valid_bit;
	wire [1:0] dc_dw_mux_sel = (c_state == 4'd0) ? req_dw_idx : cur_dw;
	always @(*) begin
		case (cur_dw)
			2'd0: begin ic_sel_dw = ic_d0_q; ic_dw_valid_bit = ic_q_val[0]; end
			2'd1: begin ic_sel_dw = ic_d1_q; ic_dw_valid_bit = ic_q_val[1]; end
			2'd2: begin ic_sel_dw = ic_d2_q; ic_dw_valid_bit = ic_q_val[2]; end
			default: begin ic_sel_dw = ic_d3_q; ic_dw_valid_bit = ic_q_val[3]; end
		endcase
		case (dc_dw_mux_sel)
			2'd0: begin dc_sel_dw = dc_d0_q; dc_dw_valid_bit = dc_q_val[0]; end
			2'd1: begin dc_sel_dw = dc_d1_q; dc_dw_valid_bit = dc_q_val[1]; end
			2'd2: begin dc_sel_dw = dc_d2_q; dc_dw_valid_bit = dc_q_val[2]; end
			default: begin dc_sel_dw = dc_d3_q; dc_dw_valid_bit = dc_q_val[3]; end
		endcase
	end
	wire ic_tag_match = (ic_q_epoch == ic_epoch) && (ic_q_tag == cur_tag);
	wire dc_tag_match = (dc_q_epoch == dc_epoch) && (dc_q_tag == cur_tag);
	wire ic_hit = ic_tag_match && ic_dw_valid_bit;
	wire dc_hit = dc_tag_match && dc_dw_valid_bit;
	wire rst_or_ovl_event = ((!cpu_reset_n && cpu_rst_prev) || (slave_reset && !slave_rst_prev)) || (ovl_state != ovl_prev);
	wire any_maint_pending = (((((((pend_ci || pend_cd) || pend_cei) || pend_ced) || icache_clear_all) || dcache_clear_all) || icache_clear_entry) || dcache_clear_entry) || rst_or_ovl_event;
	assign cpu_req_ready = ((((c_state == 4'd0) && cpu_reset_n) && !slave_reset) && !passive_mode) && !any_maint_pending;
	// Reclamation Step 2: Zero-wait 8 KB EBR D$ prefetch + 8 KB EBR I-fetch mirror (0 LUTRAMs!)
	wire c_ret_to_0 = (c_state == 6 || (c_state == 5 && lat_fast_launched)) &&
                           lat_write && (!lat_crosses_dw || sub_idx);
	wire dc_prefetch_now = (c_state == 0 || c_ret_to_0) && !any_maint_pending && !cpu_req_valid;
	// For a split write, present the second set while sending
    // the first beat. Same-set tag invalidations require the original
    // wait state. The two data beats never write the same word.
    wire split_set = (c_state == 6 || (c_state == 5 && lat_fast_launched)) && lat_write && lat_crosses_dw && !sub_idx &&
                     !ic_tag_we && !dc_tag_we;
    assign ebr_raddr_mux =
        split_set ? lat_dw1_addr[12:4] :
		((c_state == 4'd0) && cpu_req_valid && cpu_req_ready) ? req_dw0_addr[12:4] :
		(c_ret_to_0 && cpu_req_valid)                         ? req_dw0_addr[12:4] :
		dc_prefetch_now                                       ? req_set_nxt_i :
		                                                        ebr_raddr;

	// Direct 1-cycle 8 KB D$ fast read check (uses dc_tag_q + dc_d0..3_q directly!)
	wire dlb_line_ok = ebr_dc_clean_q && (!(dc_tag_we || (|dc_d_we)) || cache_waddr != ebr_raddr_q)
	                   && (ebr_raddr_q == req_dw0_addr[12:4])
	                   && (dc_q_epoch == dc_epoch) && (dc_q_tag == cpu_req_addr[31:13]);
	always @(*) begin
		case (req_dw_idx)
			2'd0: begin dc_fast_v1 = dc_q_val[1]; dc_fast_w1_hi = dc_d1_q[31:16]; end
			2'd1: begin dc_fast_v1 = dc_q_val[2]; dc_fast_w1_hi = dc_d2_q[31:16]; end
			2'd2: begin dc_fast_v1 = dc_q_val[3]; dc_fast_w1_hi = dc_d3_q[31:16]; end
			default: begin dc_fast_v1 = 1'b0; dc_fast_w1_hi = 16'd0; end
		endcase
		dlb_can_serve = 1'b0;
		if (dlb_line_ok)
			case (cpu_req_size)
				2'b00: dlb_can_serve = dc_dw_valid_bit;
				2'b01: dlb_can_serve = (req_lo2 != 2'd3) && dc_dw_valid_bit;
				default:
					if (req_lo2 == 2'd0)
						dlb_can_serve = dc_dw_valid_bit;
					else if ((req_lo2 == 2'd2) && (req_dw_idx != 2'd3))
						dlb_can_serve = dc_dw_valid_bit && dc_fast_v1;
			endcase
	end

	// Direct 0-bubble 8 KB EBR I-fetch port (uses if_tag_q + if_d0..3_q!)
	wire [12:0] if_q_epoch = if_tag_q[35:23];
	wire [3:0]  if_q_val   = if_tag_q[22:19];
	wire [18:0] if_q_tag   = if_tag_q[18:0];
	
    wire if_wr_hazard =
        (cpu_req_valid && cpu_req_write && (cpu_req_addr[12:4] == if_pc_i[12:4] ||
            (req_crosses_dw && req_dw1_addr[12:4] == if_pc_i[12:4]))) ||
        (c_state != 0 && lat_write && (lat_addr[12:4] == if_pc_i[12:4] ||
            (lat_crosses_dw && lat_dw1_addr[12:4] == if_pc_i[12:4])));
`ifndef SYNTHESIS
    wire full_hazard =
		(cpu_req_valid && cpu_req_write && ((req_dw0_addr[31:4] == if_pc_i[31:4]) || (req_crosses_dw && (req_dw1_addr[31:4] == if_pc_i[31:4])))) ||
		((c_state != 4'd0) && lat_write && ((cur_dw_addr[31:4] == if_pc_i[31:4]) || (lat_crosses_dw && (lat_dw1_addr[31:4] == if_pc_i[31:4]))));
	always @(posedge clk)
        if (cpu_reset_n && full_hazard && !if_wr_hazard)
            $fatal(1, "Store missed instruction snoop at %h", if_pc_i);
`endif
    wire if_line_ok = if_ebr_clean_q && !(ic_tag_we || (|ic_d_we))
	                  && (if_raddr_q == if_pc_i[12:4])
	                  && cacr_ei && cpu_reset_n && !slave_reset && !passive_mode
	                  && !any_maint_pending && !if_wr_hazard
	                  && !if_pc_i[0]
	                  && (if_q_epoch == ic_epoch) && (if_q_tag == if_pc_i[31:13]);
	wire [1:0]  if_dw_idx  = if_pc_i[3:2];
	wire if_dw0_v = if_q_val[if_dw_idx];
	wire if_dw1_v = (if_dw_idx == 2'd0) ? if_q_val[1] :
	                (if_dw_idx == 2'd1) ? if_q_val[2] :
	                (if_dw_idx == 2'd2) ? if_q_val[3] : 1'b0;
	assign if_w_hit_o = if_line_ok && if_dw0_v;
	assign if_l_hit_o = if_w_hit_o && (!if_pc_i[1] || ((if_dw_idx != 2'd3) && if_dw1_v));
	`FABI_KEEP wire [31:0] if_dw0 = (if_dw_idx == 2'd0) ? if_d0_q :
	                                         (if_dw_idx == 2'd1) ? if_d1_q :
	                                         (if_dw_idx == 2'd2) ? if_d2_q : if_d3_q;
	`FABI_KEEP wire [31:0] if_dw1 = (if_dw_idx == 2'd0) ? if_d1_q :
	                                         (if_dw_idx == 2'd1) ? if_d2_q : if_d3_q;
	assign if_word_o = if_pc_i[1] ? if_dw0[15:0] : if_dw0[31:16];
	// A queued displacement was fetched in the same line as the
    // opcode on the preceding edge. Reject the preview on any store
    // to the line, maintenance, reset, invalidation or port redirect.
    assign if_long_o[49] = if_ebr_clean_q && !(ic_tag_we || (|ic_d_we)) &&
                           if_raddr_q == if_pc_i[12:4] && !if_wr_hazard &&
                           cacr_ei && cpu_reset_n && !slave_reset && !passive_mode &&
                           !any_maint_pending && !if_pc_i[0];
    assign if_long_o[48] = if_w_hit_o && if_dw_idx != 3 && if_dw1_v;
    // Second-word coverage only. Does not authorize a fetch.
    assign if_long_o[66] = !if_pc_i[1] || (if_dw_idx != 3 && if_dw1_v);
    // Bit 50 permits a speculative operand read only.
    assign if_long_o[65:50] = {15'd0, if_dw_idx != 3 && if_dw1_v};
    assign if_long_o[47:32] = if_pc_i[1] ? if_dw1[15:0] : if_dw1[31:16];
    assign if_long_o[31:0] = if_pc_i[1] ? {if_dw0[15:0], if_dw1[31:16]} : if_dw0;

	wire c0_dlb_hit   = cpu_req_valid && cpu_req_ready && req_is_data_rd && !cpu_req_rmw && cacr_ed && dec0_is_fast && dlb_can_serve;
	wire c0_posted_wr = cpu_req_valid && cpu_req_ready && cpu_req_write && !cpu_req_rmw && dec0_is_fast && (!req_crosses_dw || dec1_is_fast);
	// Unified write-data & byte-enable aligner shared between c_state 0 and c_state 5
	wire        wr_is_c0     = (c_state == 4'd0);
	wire [1:0]  wr_sz_in     = wr_is_c0 ? cpu_req_size : lat_size;
	wire [1:0]  wr_lo2_in    = wr_is_c0 ? req_lo2      : lat_lo2;
	wire        wr_sub_in    = wr_is_c0 ? 1'b0         : sub_idx;
	wire [31:0] wr_data_in   = wr_is_c0 ? cpu_req_wdata: lat_wdata;
	`FABI_KEEP wire [3:0]  wr_ben_shared = calc_dw_ben(wr_sz_in, wr_lo2_in, wr_sub_in);
	`FABI_KEEP wire [31:0] wr_wd_shared  = calc_dw_wdata(wr_sz_in, wr_lo2_in, wr_sub_in, wr_data_in);
	wire [3:0]  c0_wr_ben = wr_ben_shared;
	wire [31:0] c0_wr_wd  = wr_wd_shared;
	wire [3:0]  c5_wr_ben = wr_ben_shared;
	wire [31:0] c5_wr_wd  = wr_wd_shared;
	assign dlb_fast_hit_o   = c0_dlb_hit || c0_posted_wr;

	wire c0_accept    = (c_state == 4'd0) && cpu_reset_n && !(pend_ci || pend_cd || pend_cei || pend_ced) && cpu_req_valid && cpu_req_ready;
	wire c0_miss_path = c0_accept && !(req_is_data_rd && !cpu_req_rmw && cacr_ed && dec0_is_fast && dlb_can_serve);
	wire c0_br_path   = c0_miss_path && !(dec0_is_fast && (!req_crosses_dw || dec1_is_fast))
	                    && !(((req_is_prog_rd && cacr_ei) && dec0_cache_i) && (!req_crosses_dw || dec1_cache_i));

	// Kept 1-bit CEs for the 5 32-bit perf counters (stripped automatically in fabim68k_top)
	reg ic_hit_inc_c, ic_miss_inc_c, dc_hit_inc_c, dc_miss_inc_c, smc_inc_c;
	always @(*) begin
		ic_hit_inc_c  = if_hit_consume_i;
		ic_miss_inc_c = 1'b0;
		dc_hit_inc_c  = 1'b0;
		dc_miss_inc_c = 1'b0;
		smc_inc_c     = 1'b0;
		if (ext_por_n && cpu_reset_n) begin
			case (c_state)
				4'd0: begin
					if (!(pend_ci || pend_cd || pend_cei || pend_ced) && cpu_req_valid && cpu_req_ready) begin
						if (req_is_data_rd && !cpu_req_rmw && cacr_ed && dec0_is_fast && dlb_can_serve)
							dc_hit_inc_c = 1'b1;
						else if (c0_br_path && cpu_req_write && (cpu_req_addr[23:16] >= 8'hf8))
							smc_inc_c = 1'b1;
					end
				end
				4'd5: begin
					if (lat_write) begin
						if (ic_tag_match) smc_inc_c = 1'b1;
						if (dc_tag_match && cacr_ed && dc_dw_valid_bit) dc_hit_inc_c = 1'b1;
						else if (cacr_ed) dc_miss_inc_c = 1'b1;
					end else if (lat_is_prog) begin
						if (ic_hit) ic_hit_inc_c = 1'b1;
						else ic_miss_inc_c = 1'b1;
					end else if (dc_hit) begin
						dc_hit_inc_c = 1'b1;
					end else begin
						dc_miss_inc_c = 1'b1;
					end
				end
				4'd10: begin
					if (ic_hit) ic_hit_inc_c = 1'b1;
					else ic_miss_inc_c = 1'b1;
				end
				default: ;
			endcase
		end
	end
	assign local_active = (((((((((c_state == 4'd4) || (c_state == 4'd5)) || (c_state == 4'd6)) || (c_state == 4'd7)) || (c_state == 4'd8)) || (c_state == 4'd9)) || (c_state == 4'd10)) || (c_state == 4'd13)) || fast_req_valid) || fast_resp_valid;
	`FABI_KEEP wire [31:0] merge_in_dw =
		
		((c_state == 4'd5) || (c_state == 4'd10)) ? (lat_is_prog ? ic_sel_dw : dc_sel_dw) :
		(c_state == 4'd7)                        ? (refill_burst ? crit_dword : fast_resp_rdata) :
		                                           br_resp_rdata;
	wire [31:0] shared_merged_rdata = merge_dw_rdata(
        accum_rdata, lat_size, lat_lo2, sub_idx, merge_in_dw);
    assign dlb_fast_rdata_o = merge_dw_rdata(
        {16'd0, dc_fast_w1_hi}, cpu_req_size, req_lo2, 1'b0, dc_sel_dw);
`ifndef SYNTHESIS
    always @(posedge clk)
        if (cpu_reset_n && c_state != 0 && dlb_fast_hit_o)
            $fatal(1, "Data hit outside idle cache state");
`endif
	reg [31:0] nxt_accum;
	reg [3:0] nxt_val_mask;
	reg [3:0] cur_ben_v;
	reg [31:0] cur_wd_v;
	always @(posedge clk or negedge ext_por_n)
		if (!ext_por_n) begin
			c_state <= 4'd3;
			ebr_raddr <= 9'd0;
			ic_epoch <= 13'd1;
			dc_epoch <= 13'd1;
			ovl_prev <= 1'b1;
			cpu_rst_prev <= 1'b0;
			slave_rst_prev <= 1'b1;
			pend_ci <= 1'b0;
			pend_cd <= 1'b0;
			pend_cei <= 1'b0;
			pend_ced <= 1'b0;
			pend_caar_set <= 9'd0;
			pend_caar_dw <= 2'd0;
			scrub_do_i <= 1'b1;
			scrub_do_d <= 1'b1;
			wrap_scrub_idx <= 9'd0;
			bg_scrub_idx <= 9'd0;
			bg_scrub_phase <= 2'd0;
			ic_tag_we <= 1'b0;
			cache_waddr <= 9'd0;
			cache_tag_wdata <= 36'd0;
			ic_d_we <= 4'b0000;
			cache_wd_even <= 32'd0;
			cache_wd_odd <= 32'd0;
			dc_tag_we <= 1'b0;
			dc_d_we <= 4'b0000;
			dc_bwe <= 4'b0000;
			cpu_resp_valid <= 1'b0;
			cpu_resp_rdata <= 32'd0;
			cpu_resp_berr <= 1'b0;
			cpu_resp_tas_trap <= 1'b0;
			cpu_resp_iack_vector <= 8'h00;
			fast_req_valid <= 1'b0;
			fast_req_write <= 1'b0;
			fast_req_burst4 <= 1'b0;
			fast_req_addr <= 25'd0;
			fast_req_ben <= 4'b0000;
			fast_req_wdata <= 32'd0;
			br_req_valid <= 1'b0;
			br_req_write <= 1'b0;
			br_req_rmw <= 1'b0;
			br_req_size <= 2'b01;
			br_req_addr <= 32'd0;
			br_req_wdata <= 32'd0;
			br_req_fc <= 3'd0;
			br_req_iack_level <= 3'd0;
			lat_write <= 1'b0;
			lat_posted <= 1'b0;
			lat_fast_launched <= 1'b0;
			lat_rmw <= 1'b0;
			lat_size <= 2'b01;
			lat_addr <= 32'd0;
			lat_wdata <= 32'd0;
			lat_fc <= 3'd0;
			lat_is_prog <= 1'b0;
			lat_is_data <= 1'b0;
			lat_crosses_dw <= 1'b0;
			sub_idx <= 1'b0;
			accum_rdata <= 32'd0;
			cur_dw_addr <= 32'd0;
			cur_sdram_dw <= 25'd0;
			lat_sdram_dw1 <= 25'd0;
			refill_alloc <= 1'b0;
			refill_burst <= 1'b0;
			burst_half_cnt <= 1'b0;
			miss_prev_val <= 4'b0000;
			crit_dword <= 32'd0;
			ic_hit_cnt <= 32'd0;
			ic_miss_cnt <= 32'd0;
			dc_hit_cnt <= 32'd0;
			dc_miss_cnt <= 32'd0;
			smc_snoop_cnt <= 32'd0;
		end
		else begin
			cpu_resp_valid <= 1'b0;
			if (ic_hit_inc_c)  ic_hit_cnt    <= ic_hit_cnt    + 32'd1;
			if (ic_miss_inc_c) ic_miss_cnt   <= ic_miss_cnt   + 32'd1;
			if (dc_hit_inc_c)  dc_hit_cnt    <= dc_hit_cnt    + 32'd1;
			if (dc_miss_inc_c) dc_miss_cnt   <= dc_miss_cnt   + 32'd1;
			if (smc_inc_c)     smc_snoop_cnt <= smc_snoop_cnt + 32'd1;
			cpu_resp_berr <= 1'b0;
			cpu_resp_tas_trap <= 1'b0;
			ic_tag_we <= 1'b0;
			ic_d_we <= 4'b0000;
			dc_tag_we <= 1'b0;
			dc_d_we <= 4'b0000;
			case (c_state)
				4'd0:    cache_waddr <= bg_scrub_idx;
				4'd2:    cache_waddr <= pend_caar_set;
				4'd3:    cache_waddr <= wrap_scrub_idx;
				default: cache_waddr <= cur_set;
			endcase
			dc_bwe <= (c_state == 4'd5) ? c5_wr_ben : 4'b1111;
			cache_wd_even <= (c_state == 4'd5)  ? c5_wr_wd :
			                 (c_state == 4'd12) ? br_resp_rdata :
			                                      fast_resp_rdata;
			cache_wd_odd  <= (c_state == 4'd5)  ? c5_wr_wd :
			                 (c_state == 4'd12) ? br_resp_rdata :
			                 (refill_burst      ? fast_resp_rdata_lo : fast_resp_rdata);
			cpu_resp_rdata <= (c_state == 4'd15) ? br_resp_rdata :
			                  ((c_state == 4'd6) || ((c_state == 4'd7) && lat_write) || ((c_state == 4'd12) && br_resp_berr)) ? 32'd0 :
			                  shared_merged_rdata;
			cpu_rst_prev <= cpu_reset_n;
			slave_rst_prev <= slave_reset;
			ovl_prev <= ovl_state;
			if ((!cpu_reset_n && cpu_rst_prev) || (slave_reset && !slave_rst_prev)) begin
				pend_ci <= 1'b1;
				pend_cd <= 1'b1;
			end
			else if (ovl_state != ovl_prev) begin
				pend_ci <= 1'b1;
			end
			if (icache_clear_all) begin
				pend_ci <= 1'b1;
			end
			if (dcache_clear_all) begin
				pend_cd <= 1'b1;
			end
			if (icache_clear_entry) begin
				pend_cei <= 1'b1;
				pend_caar_set <= caar_i[12:4];
				pend_caar_dw <= caar_i[3:2];
			end
			if (dcache_clear_entry) begin
				pend_ced <= 1'b1;
				pend_caar_set <= caar_i[12:4];
				pend_caar_dw <= caar_i[3:2];
			end
			if (!cpu_reset_n) begin
				if ((c_state != 4'd0) && (c_state != 4'd3)) begin
					c_state <= 4'd0;
					fast_req_valid <= 1'b0;
					br_req_valid <= 1'b0;
				end
			end
			else
				case (c_state)
					4'd0:
						if (pend_ci || pend_cd) begin
							bg_scrub_phase <= 2'd0;
							if (pend_ci) begin
								pend_ci <= 1'b0;
								pend_cei <= 1'b0;
								if ({19'd0, ic_epoch} >= EPOCH_MAX) begin
									scrub_do_i <= 1'b1;
									wrap_scrub_idx <= 9'd0;
									c_state <= 4'd3;
								end
								else
									ic_epoch <= ic_epoch + 13'd1;
							end
							if (pend_cd) begin
								pend_cd <= 1'b0;
								pend_ced <= 1'b0;
								if ({19'd0, dc_epoch} >= EPOCH_MAX) begin
									scrub_do_d <= 1'b1;
									wrap_scrub_idx <= 9'd0;
									c_state <= 4'd3;
								end
								else
									dc_epoch <= dc_epoch + 13'd1;
							end
						end
						else if (pend_cei || pend_ced) begin
							bg_scrub_phase <= 2'd0;
							ebr_raddr <= pend_caar_set;
							c_state <= 4'd1;
						end
						else if (cpu_req_valid && cpu_req_ready) begin
							bg_scrub_phase <= 2'd0;
							if (((req_is_data_rd && !cpu_req_rmw && cacr_ed) && dec0_is_fast) && dlb_can_serve) begin
								;
							end
							else begin
								lat_write <= cpu_req_write;
								lat_posted <= 1'b0;
								lat_fast_launched <= 1'b0;
								lat_rmw <= cpu_req_rmw;
								lat_size <= cpu_req_size;
								lat_addr <= cpu_req_addr;
								lat_wdata <= cpu_req_wdata;
								lat_fc <= cpu_req_fc;
								lat_is_prog <= req_is_prog_rd;
								lat_is_data <= req_is_data_rd;
								lat_crosses_dw <= req_crosses_dw;
								sub_idx <= 1'b0;
								accum_rdata <= 32'd0;
								cur_dw_addr <= req_dw0_addr;
								cur_sdram_dw <= {dec0_sdram_addr[24:2], 2'b00};
								lat_sdram_dw1 <= {dec1_sdram_addr[24:2], 2'b00};
								if (dec0_is_fast && (!req_crosses_dw || dec1_is_fast)) begin
									if (cpu_req_write) begin
										lat_posted <= c0_posted_wr;
										ebr_raddr <= req_dw0_addr[12:4];
										if (ic_tag_we || dc_tag_we) begin
											lat_fast_launched <= 1'b0;
											c_state <= 4'd4;
										end else begin
											if (c0_posted_wr) begin
												lat_fast_launched <= 1'b1;
												fast_req_valid <= 1'b1;
												fast_req_write <= 1'b1;
												fast_req_burst4 <= 1'b0;
												fast_req_addr <= {dec0_sdram_addr[24:2], 2'b00};
												fast_req_ben <= c0_wr_ben;
												fast_req_wdata <= c0_wr_wd;
											end else
												lat_fast_launched <= 1'b0;
											c_state <= 4'd5;
										end
									end
									else if ((req_is_prog_rd && cacr_ei) || (req_is_data_rd && cacr_ed)) begin
										ebr_raddr <= req_dw0_addr[12:4];
										c_state <= (ic_tag_we || dc_tag_we || (|ic_d_we) || (|dc_d_we)) && cache_waddr == req_dw0_addr[12:4] ? 4'd4 : 4'd5;
									end
									else begin
										refill_alloc <= 1'b0;
										refill_burst <= 1'b0;
										fast_req_valid <= 1'b1;
										fast_req_write <= 1'b0;
										fast_req_burst4 <= 1'b0;
										fast_req_addr <= {dec0_sdram_addr[24:2], 2'b00};
										fast_req_ben <= 4'b1111;
										c_state <= 4'd6;
									end
								end
								else if (((req_is_prog_rd && cacr_ei) && dec0_cache_i) && (!req_crosses_dw || dec1_cache_i)) begin
									ebr_raddr <= req_dw0_addr[12:4];
									c_state <= (ic_tag_we || dc_tag_we || (|ic_d_we) || (|dc_d_we)) ? 4'd9 : 4'd10;
								end
								else begin
									if (cpu_req_write && (cpu_req_addr[23:16] >= 8'hf8)) begin
										pend_ci <= 1'b1;
									end
									br_req_valid <= 1'b1;
									br_req_write <= cpu_req_write;
									br_req_rmw <= cpu_req_rmw;
									br_req_size <= cpu_req_size;
									br_req_addr <= cpu_req_addr;
									br_req_wdata <= cpu_req_wdata;
									br_req_fc <= cpu_req_fc;
									br_req_iack_level <= cpu_req_iack_level;
									c_state <= 4'd14;
								end
							end
						end
						else if (dc_prefetch_now)
							bg_scrub_phase <= 2'd0;
						else
							case (bg_scrub_phase)
								2'd0: begin
									ebr_raddr <= bg_scrub_idx;
									bg_scrub_phase <= 2'd1;
								end
								2'd1: bg_scrub_phase <= 2'd2;
								default: begin
									if ((ic_q_epoch != 13'd0) && (ic_q_epoch != ic_epoch)) begin
										ic_tag_we <= 1'b1;
										cache_tag_wdata <= 36'd0;
									end
									if ((dc_q_epoch != 13'd0) && (dc_q_epoch != dc_epoch)) begin
										dc_tag_we <= 1'b1;
										cache_tag_wdata <= 36'd0;
									end
									bg_scrub_idx <= bg_scrub_idx + 9'd1;
									bg_scrub_phase <= 2'd0;
								end
							endcase
					4'd1: c_state <= 4'd2;
					4'd2: begin
						if (pend_cei) begin
							pend_cei <= 1'b0;
							ic_tag_we <= 1'b1;
							if (ic_q_epoch == ic_epoch) begin
								nxt_val_mask = ic_q_val & ~(4'b0001 << pend_caar_dw);
								cache_tag_wdata <= (nxt_val_mask == 4'b0000 ? 36'd0 : {ic_epoch, nxt_val_mask, ic_q_tag});
							end
							else
								cache_tag_wdata <= 36'd0;
						end
						if (pend_ced) begin
							pend_ced <= 1'b0;
							dc_tag_we <= 1'b1;
							if (dc_q_epoch == dc_epoch) begin
								nxt_val_mask = dc_q_val & ~(4'b0001 << pend_caar_dw);
								cache_tag_wdata <= (nxt_val_mask == 4'b0000 ? 36'd0 : {dc_epoch, nxt_val_mask, dc_q_tag});
							end
							else
								cache_tag_wdata <= 36'd0;
						end
						c_state <= 4'd0;
					end
					4'd3: begin
						if (scrub_do_i) begin
							ic_tag_we <= 1'b1;
							cache_tag_wdata <= 36'd0;
						end
						if (scrub_do_d) begin
							dc_tag_we <= 1'b1;
							cache_tag_wdata <= 36'd0;
						end
						if (wrap_scrub_idx == 9'd511) begin
							if (scrub_do_i)
								ic_epoch <= 13'd1;
							if (scrub_do_d)
								dc_epoch <= 13'd1;
							scrub_do_i <= 1'b0;
							scrub_do_d <= 1'b0;
							wrap_scrub_idx <= 9'd0;
							c_state <= 4'd0;
						end
						else
							wrap_scrub_idx <= wrap_scrub_idx + 9'd1;
					end
					4'd4: c_state <= 4'd5;
					4'd5:
						if (lat_write) begin
							cur_ben_v = c5_wr_ben;
							cur_wd_v = c5_wr_wd;
							if (ic_tag_match) begin
								ic_tag_we <= 1'b1;
								cache_tag_wdata <= 36'd0;
							end
							if (dc_tag_match) begin
								if (cacr_ed && dc_dw_valid_bit) begin
									dc_d_we <= 4'b0001 << cur_dw;
								end
								else if (!cacr_ed) begin
									dc_tag_we <= 1'b1;
									cache_tag_wdata <= 36'd0;
								end
							end
							if (lat_fast_launched) begin
                                lat_fast_launched <= 1'b0;
								if (fast_req_ready) begin
									fast_req_valid <= 1'b0;
									if (lat_crosses_dw && !sub_idx) begin
                                        sub_idx <= 1'b1;
                                        cur_dw_addr <= lat_dw1_addr;
                                        cur_sdram_dw <= lat_sdram_dw1;
                                        ebr_raddr <= lat_dw1_addr[12:4];
                                        // Wait for any simultaneous invalidation.
                                        c_state <= split_set && !ic_tag_match && cacr_ed ? 4'd5 : 4'd4;
                                    end else
                                        c_state <= 4'd0;
								end else
									c_state <= 4'd6;
							end else begin
								fast_req_valid <= 1'b1;
								fast_req_write <= 1'b1;
								fast_req_burst4 <= 1'b0;
								fast_req_addr <= cur_sdram_dw;
								fast_req_ben <= cur_ben_v;
								fast_req_wdata <= cur_wd_v;
								c_state <= 4'd6;
							end
						end
						else if (lat_is_prog) begin
							if (ic_hit) begin
								nxt_accum = shared_merged_rdata;
								accum_rdata <= nxt_accum;
								if (!lat_crosses_dw || sub_idx) begin
									cpu_resp_valid <= 1'b1;
									cpu_resp_iack_vector <= 8'h00;
									c_state <= 4'd0;
								end
								else begin
									sub_idx <= 1'b1;
									cur_dw_addr <= lat_dw1_addr;
									cur_sdram_dw <= lat_sdram_dw1;
									ebr_raddr <= lat_dw1_addr[12:4];
									c_state <= 4'd4;
								end
							end
							else begin
								miss_prev_val <= (ic_tag_match ? ic_q_val : 4'b0000);
								fast_req_valid <= 1'b1;
								fast_req_write <= 1'b0;
								fast_req_ben <= 4'b1111;
								if (cacr_fi) begin
									refill_alloc <= 1'b0;
									refill_burst <= 1'b0;
									fast_req_burst4 <= 1'b0;
									fast_req_addr <= cur_sdram_dw;
								end
								else if (cacr_ibe) begin
									refill_alloc <= 1'b1;
									refill_burst <= 1'b1;
									burst_half_cnt <= 1'b0;
									fast_req_burst4 <= 1'b1;
									fast_req_addr <= {cur_sdram_dw[24:3], 3'b000};
								end
								else begin
									refill_alloc <= 1'b1;
									refill_burst <= 1'b0;
									fast_req_burst4 <= 1'b0;
									fast_req_addr <= cur_sdram_dw;
								end
								c_state <= 4'd6;
							end
						end
						else if (dc_hit) begin
							nxt_accum = shared_merged_rdata;
							accum_rdata <= nxt_accum;
							if (!lat_crosses_dw || sub_idx) begin
								cpu_resp_valid <= 1'b1;
								cpu_resp_iack_vector <= 8'h00;
								c_state <= 4'd0;
							end
							else begin
								sub_idx <= 1'b1;
								cur_dw_addr <= lat_dw1_addr;
								cur_sdram_dw <= lat_sdram_dw1;
								ebr_raddr <= lat_dw1_addr[12:4];
								c_state <= 4'd4;
							end
						end
						else begin
							miss_prev_val <= (dc_tag_match ? dc_q_val : 4'b0000);
							fast_req_valid <= 1'b1;
							fast_req_write <= 1'b0;
							fast_req_ben <= 4'b1111;
							if (cacr_fd) begin
								refill_alloc <= 1'b0;
								refill_burst <= 1'b0;
								fast_req_burst4 <= 1'b0;
								fast_req_addr <= cur_sdram_dw;
							end
							else if (cacr_dbe) begin
								refill_alloc <= 1'b1;
								refill_burst <= 1'b1;
								burst_half_cnt <= 1'b0;
								fast_req_burst4 <= 1'b1;
								fast_req_addr <= {cur_sdram_dw[24:3], 3'b000};
							end
							else begin
								refill_alloc <= 1'b1;
								refill_burst <= 1'b0;
								fast_req_burst4 <= 1'b0;
								fast_req_addr <= cur_sdram_dw;
							end
							c_state <= 4'd6;
						end
					4'd6:
						if (fast_req_ready) begin
							fast_req_valid <= 1'b0;
							if (lat_write) begin
								if (!lat_crosses_dw || sub_idx) begin
									if (!lat_posted) begin
										cpu_resp_valid <= 1'b1;
										cpu_resp_iack_vector <= 8'h00;
									end
									c_state <= 4'd0;
								end else begin
									sub_idx <= 1'b1;
									cur_dw_addr <= lat_dw1_addr;
									cur_sdram_dw <= lat_sdram_dw1;
									ebr_raddr <= lat_dw1_addr[12:4];
									c_state <= split_set ? 4'd5 : 4'd4;
								end
							end else
								c_state <= 4'd7;
						end
					4'd7:
						if (fast_resp_valid) begin
							if (lat_write) begin
								if (!lat_crosses_dw || sub_idx) begin
									cpu_resp_valid <= 1'b1;
									cpu_resp_iack_vector <= 8'h00;
									c_state <= 4'd0;
								end
								else begin
									sub_idx <= 1'b1;
									cur_dw_addr <= lat_dw1_addr;
									cur_sdram_dw <= lat_sdram_dw1;
									ebr_raddr <= lat_dw1_addr[12:4];
									c_state <= 4'd4;
								end
							end
							else if (refill_burst) begin
								if (!burst_half_cnt) begin
									crit_dword <= (cur_dw[0] ? fast_resp_rdata_lo : fast_resp_rdata);
									if (!cur_sdram_dw[3]) begin
										if (lat_is_prog) begin
											ic_d_we <= 4'b0011;
										end
										else begin
											dc_d_we <= 4'b0011;
										end
									end
									else begin
										if (lat_is_prog) begin
											ic_d_we <= 4'b1100;
										end
										else begin
											dc_d_we <= 4'b1100;
										end
									end
									burst_half_cnt <= 1'b1;
									fast_req_valid <= 1'b1;
									fast_req_write <= 1'b0;
									fast_req_burst4 <= 1'b1;
									fast_req_addr <= {cur_sdram_dw[24:4], ~cur_sdram_dw[3], 3'b000};
									fast_req_ben <= 4'b1111;
									c_state <= 4'd6;
								end
								else begin
									if (!cur_sdram_dw[3]) begin
										if (lat_is_prog) begin
											ic_d_we <= 4'b1100;
											ic_tag_we <= 1'b1;
											cache_tag_wdata <= {ic_epoch, 4'b1111, cur_tag};
										end
										else begin
											dc_d_we <= 4'b1100;
											dc_tag_we <= 1'b1;
											cache_tag_wdata <= {dc_epoch, 4'b1111, cur_tag};
										end
									end
									else if (lat_is_prog) begin
										ic_d_we <= 4'b0011;
										ic_tag_we <= 1'b1;
										cache_tag_wdata <= {ic_epoch, 4'b1111, cur_tag};
									end
									else begin
										dc_d_we <= 4'b0011;
										dc_tag_we <= 1'b1;
										cache_tag_wdata <= {dc_epoch, 4'b1111, cur_tag};
									end
									nxt_accum = shared_merged_rdata;
									accum_rdata <= nxt_accum;
									if (!lat_crosses_dw || sub_idx) begin
										cpu_resp_valid <= 1'b1;
										cpu_resp_iack_vector <= 8'h00;
										c_state <= 4'd0;
									end
									else begin
										sub_idx <= 1'b1;
										cur_dw_addr <= lat_dw1_addr;
										cur_sdram_dw <= lat_sdram_dw1;
										ebr_raddr <= lat_dw1_addr[12:4];
										c_state <= 4'd8;
									end
								end
							end
							else begin
								if (refill_alloc) begin
									nxt_val_mask = miss_prev_val | (4'b0001 << cur_dw);
									if (lat_is_prog) begin
										ic_d_we <= 4'b0001 << cur_dw;
										ic_tag_we <= 1'b1;
										cache_tag_wdata <= {ic_epoch, nxt_val_mask, cur_tag};
									end
									else begin
										dc_d_we <= 4'b0001 << cur_dw;
										dc_tag_we <= 1'b1;
										cache_tag_wdata <= {dc_epoch, nxt_val_mask, cur_tag};
									end
								end
								nxt_accum = shared_merged_rdata;
								accum_rdata <= nxt_accum;
								if (!lat_crosses_dw || sub_idx) begin
									cpu_resp_valid <= 1'b1;
									cpu_resp_iack_vector <= 8'h00;
									c_state <= 4'd0;
								end
								else begin
									sub_idx <= 1'b1;
									cur_dw_addr <= lat_dw1_addr;
									cur_sdram_dw <= lat_sdram_dw1;
									if ((lat_is_prog && cacr_ei) || (lat_is_data && cacr_ed)) begin
										ebr_raddr <= lat_dw1_addr[12:4];
										if (refill_alloc)
											c_state <= 4'd8;
										else
											c_state <= 4'd4;
									end
									else begin
										refill_alloc <= 1'b0;
										refill_burst <= 1'b0;
										fast_req_valid <= 1'b1;
										fast_req_write <= 1'b0;
										fast_req_burst4 <= 1'b0;
										fast_req_addr <= lat_sdram_dw1;
										fast_req_ben <= 4'b1111;
										c_state <= 4'd6;
									end
								end
							end
						end
					4'd8: c_state <= 4'd4;
					4'd9: c_state <= 4'd10;
					4'd10:
						if (ic_hit) begin
							nxt_accum = shared_merged_rdata;
							accum_rdata <= nxt_accum;
							if (!lat_crosses_dw || sub_idx) begin
								cpu_resp_valid <= 1'b1;
								cpu_resp_iack_vector <= 8'h00;
								c_state <= 4'd0;
							end
							else begin
								sub_idx <= 1'b1;
								cur_dw_addr <= lat_dw1_addr;
								ebr_raddr <= lat_dw1_addr[12:4];
								c_state <= 4'd9;
							end
						end
						else begin
							miss_prev_val <= (ic_tag_match ? ic_q_val : 4'b0000);
							br_req_valid <= 1'b1;
							br_req_write <= 1'b0;
							br_req_rmw <= 1'b0;
							br_req_size <= 2'b10;
							br_req_addr <= cur_dw_addr;
							br_req_wdata <= 32'd0;
							br_req_fc <= lat_fc;
							br_req_iack_level <= 3'd0;
							c_state <= 4'd11;
						end
					4'd11:
						if (br_req_ready) begin
							br_req_valid <= 1'b0;
							c_state <= 4'd12;
						end
					4'd12:
						if (br_resp_valid) begin
							if (br_resp_berr) begin
								cpu_resp_valid <= 1'b1;
								cpu_resp_berr <= 1'b1;
								cpu_resp_iack_vector <= 8'h00;
								c_state <= 4'd0;
							end
							else begin
								if (!cacr_fi) begin
									nxt_val_mask = miss_prev_val | (4'b0001 << cur_dw);
									ic_d_we <= 4'b0001 << cur_dw;
									ic_tag_we <= 1'b1;
									cache_tag_wdata <= {ic_epoch, nxt_val_mask, cur_tag};
								end
								nxt_accum = shared_merged_rdata;
								accum_rdata <= nxt_accum;
								if (!lat_crosses_dw || sub_idx) begin
									cpu_resp_valid <= 1'b1;
									cpu_resp_iack_vector <= 8'h00;
									c_state <= 4'd0;
								end
								else begin
									sub_idx <= 1'b1;
									cur_dw_addr <= lat_dw1_addr;
									ebr_raddr <= lat_dw1_addr[12:4];
									if (!cacr_fi)
										c_state <= 4'd13;
									else
										c_state <= 4'd9;
								end
							end
						end
					4'd13: c_state <= 4'd9;
					4'd14:
						if (br_req_ready) begin
							br_req_valid <= 1'b0;
							c_state <= 4'd15;
						end
					4'd15:
						if (br_resp_valid) begin
							cpu_resp_valid <= 1'b1;
							cpu_resp_berr <= br_resp_berr;
							cpu_resp_tas_trap <= br_resp_tas_trap;
							cpu_resp_iack_vector <= br_resp_iack_vector;
							c_state <= 4'd0;
						end
					default: c_state <= 4'd0;
				endcase
		end
endmodule

// Loadable 128 KB Fast RAM System Wrapper + BAR0 Host Loader for fabim68k on Alveo U50C
// Plain Verilog-2005 (appended directly to flattened fabim68k core+cache lines 1..4700).

// ===========================================================================
// 128 KB (16384 x 64-bit) Fast RAM built from 4 x UltraScale+ URAM288_BASE
// Replaces 32 x RAMB36E2 (8x fewer memory blocks, 0 init needed for BAR0 RAM!)
// ===========================================================================
