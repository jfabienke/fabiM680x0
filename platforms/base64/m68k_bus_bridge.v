module m68k_bus_bridge (
	clk_12x_revc,
	clk_7m_revc,
	ext_por_n,
	sdram_init_done,
	z2_fast_mb,
	z2_slot_mode,
	z2_slot_mask,
	local_rom_en,
	cpu_double_bus_fault,
	cpu_reset_instr,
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
	resp_space,
	resp_cacheable_i,
	resp_cacheable_d,
	resp_serialized,
	cpu_ipl_level,
	cpu_reset_n,
	slave_reset,
	ovl_state,
	reset_retries,
	phase_slip_cnt,
	core_halted,
	passive_mode,
	bus_granted,
	fast_req_valid,
	fast_req_ready,
	fast_req_write,
	fast_req_addr,
	fast_req_ben,
	fast_req_wdata,
	fast_resp_valid,
	fast_resp_rdata,
	rom_req_valid,
	rom_req_addr,
	rom_resp_valid,
	rom_resp_rdata,
	cfgin_n_sync,
	z2_cfgout_en,
	z2_cfgout_n_in,
	z2io_hit,
	z2io_req_valid,
	z2io_req_write,
	z2io_req_uds_n,
	z2io_req_lds_n,
	z2io_req_addr,
	z2io_req_wdata,
	z2io_tx_done,
	z2io_resp_valid,
	z2io_resp_rdata,
	a_out,
	a_oe,
	fc_out,
	ctrl_oe,
	as_n_out,
	uds_n_out,
	lds_n_out,
	rw_out,
	vma_n_out,
	e_clk_out,
	bg_n_out,
	bg_oe,
	d_in,
	d_out,
	d_oe,
	reset_n_in,
	reset_n_oe,
	halt_n_in,
	halt_n_oe,
	dtack_n,
	vpa_n,
	berr_n,
	br_n,
	bgack_n,
	ipl_n,
	cfgin_n,
	cfgout_n,
	d_lo_oe,
	d_hi_oe,
	a_hi_oe,
	a_md_oe,
	a_lo_oe
);
	reg _sv2v_0;
	parameter [31:0] RESET_HOLD_7M_CYCLES = 16;
	parameter [31:0] PASSIVE_WAIT_7M_CYCLES = 64;
	parameter [31:0] RST_INSTR_7M_CYCLES = 132;
	parameter [31:0] DTACK_LAT = 4;
	parameter [31:0] SLIP_TOL = 3;
	parameter [31:0] MAX_RESET_RETRIES = 15;
	parameter [0:0] HAS_LOCAL_FAST = 1'b1;
	parameter [0:0] HAS_LOCAL_ROM = 1'b1;
	input wire clk_12x_revc;
	input wire clk_7m_revc;
	input wire ext_por_n;
	input wire sdram_init_done;
	input wire [3:0] z2_fast_mb;
	input wire z2_slot_mode;
	input wire [7:0] z2_slot_mask;
	input wire local_rom_en;
	input wire cpu_double_bus_fault;
	input wire cpu_reset_instr;
	input wire req_valid;
	output wire req_ready;
	input wire req_write;
	input wire req_rmw;
	input wire [1:0] req_size;
	input wire [31:0] req_addr;
	input wire [31:0] req_wdata;
	input wire [2:0] req_fc;
	input wire [2:0] req_iack_level;
	output reg resp_valid;
	output reg [31:0] resp_rdata;
	output reg resp_berr;
	output reg resp_tas_trap;
	output reg [7:0] resp_iack_vector;
	output reg [3:0] resp_space;
	output reg resp_cacheable_i;
	output reg resp_cacheable_d;
	output reg resp_serialized;
	output wire [2:0] cpu_ipl_level;
	output reg cpu_reset_n;
	output reg slave_reset;
	output wire ovl_state;
	output reg [3:0] reset_retries;
	output reg [15:0] phase_slip_cnt;
	output reg core_halted;
	output reg passive_mode;
	output wire bus_granted;
	output reg fast_req_valid;
	input wire fast_req_ready;
	output reg fast_req_write;
	output reg [24:0] fast_req_addr;
	output reg [3:0] fast_req_ben;
	output reg [31:0] fast_req_wdata;
	input wire fast_resp_valid;
	input wire [31:0] fast_resp_rdata;
	output reg rom_req_valid;
	output reg [18:0] rom_req_addr;
	input wire rom_resp_valid;
	input wire [31:0] rom_resp_rdata;
	output wire cfgin_n_sync;
	input wire z2_cfgout_en;
	input wire z2_cfgout_n_in;
	input wire z2io_hit;
	output reg z2io_req_valid;
	output reg z2io_req_write;
	output reg z2io_req_uds_n;
	output reg z2io_req_lds_n;
	output reg [23:1] z2io_req_addr;
	output reg [15:0] z2io_req_wdata;
	output wire z2io_tx_done;
	input wire z2io_resp_valid;
	input wire [15:0] z2io_resp_rdata;
	output reg [23:1] a_out;
	output wire a_oe;
	output reg [2:0] fc_out;
	output wire ctrl_oe;
	output reg as_n_out;
	output reg uds_n_out;
	output reg lds_n_out;
	output reg rw_out;
	output reg vma_n_out;
	output reg e_clk_out;
	output reg bg_n_out;
	output wire bg_oe;
	input wire [15:0] d_in;
	output reg [15:0] d_out;
	output wire d_oe;
	input wire reset_n_in;
	output reg reset_n_oe;
	input wire halt_n_in;
	output reg halt_n_oe;
	input wire dtack_n;
	input wire vpa_n;
	input wire berr_n;
	input wire br_n;
	input wire bgack_n;
	input wire [2:0] ipl_n;
	input wire cfgin_n;
	output wire cfgout_n;
	output wire d_lo_oe;
	output wire d_hi_oe;
	output wire a_hi_oe;
	output wire a_md_oe;
	output wire a_lo_oe;
	reg clk_7m_neg = 1'b0;
	always @(negedge clk_12x_revc) clk_7m_neg <= clk_7m_revc;
	reg clk_7m_m = 1'b0;
	reg clk_7m_s = 1'b0;
	reg clk_7m_d = 1'b0;
	reg dtack_n_m = 1'b1;
	reg dtack_n_s = 1'b1;
	reg vpa_n_m = 1'b1;
	reg vpa_n_s = 1'b1;
	reg berr_n_m = 1'b1;
	reg berr_n_s = 1'b1;
	reg br_n_m = 1'b1;
	reg br_n_s = 1'b1;
	reg bgack_n_m = 1'b1;
	reg bgack_n_s = 1'b1;
	reg [2:0] ipl_n_m = 3'b111;
	reg [2:0] ipl_n_s = 3'b111;
	reg [2:0] ipl_n_stable = 3'b111;
	reg reset_n_m = 1'b1;
	reg reset_n_s = 1'b1;
	reg halt_n_m = 1'b1;
	reg halt_n_s = 1'b1;
	reg cfgin_n_m = 1'b1;
	reg cfgin_n_s = 1'b1;
	always @(posedge clk_12x_revc) begin
		clk_7m_m <= clk_7m_neg;
		clk_7m_s <= clk_7m_m;
		clk_7m_d <= clk_7m_s;
		dtack_n_m <= dtack_n;
		dtack_n_s <= dtack_n_m;
		vpa_n_m <= vpa_n;
		vpa_n_s <= vpa_n_m;
		berr_n_m <= berr_n;
		berr_n_s <= berr_n_m;
		br_n_m <= br_n;
		br_n_s <= br_n_m;
		bgack_n_m <= bgack_n;
		bgack_n_s <= bgack_n_m;
		ipl_n_m <= ipl_n;
		ipl_n_s <= ipl_n_m;
		if (ipl_n_s == ipl_n_m)
			ipl_n_stable <= ipl_n_s;
		reset_n_m <= reset_n_in;
		reset_n_s <= reset_n_m;
		halt_n_m <= halt_n_in;
		halt_n_s <= halt_n_m;
		cfgin_n_m <= cfgin_n;
		cfgin_n_s <= cfgin_n_m;
	end
	assign cpu_ipl_level = ~ipl_n_stable;
	assign cfgin_n_sync = cfgin_n_s;
	assign cfgout_n = (z2_cfgout_en ? z2_cfgout_n_in : cfgin_n_s);
	reg [1:0] rst_state = 2'd0;
	reg [3:0] phase = 4'd0;
	reg phase_aligned = 1'b0;
	reg [2:0] slip_consec = 3'd0;
	wire clk_7m_rise_s = clk_7m_s && !clk_7m_d;
	always @(posedge clk_12x_revc or negedge ext_por_n)
		if (!ext_por_n) begin
			phase <= 4'd0;
			phase_aligned <= 1'b0;
			slip_consec <= 3'd0;
			phase_slip_cnt <= 16'd0;
		end
		else begin
			phase <= (phase == 4'd11 ? 4'd0 : phase + 4'd1);
			if (clk_7m_rise_s) begin
				if (phase == 4'd2) begin
					slip_consec <= 3'd0;
					if (rst_state == 2'd2)
						phase_aligned <= 1'b1;
				end
				else if (!phase_aligned || (rst_state != 2'd2)) begin
					phase <= 4'd3;
					slip_consec <= 3'd0;
					if (rst_state == 2'd2)
						phase_aligned <= 1'b1;
				end
				else if ((slip_consec + 3'd1) >= SLIP_TOL[2:0]) begin
					phase <= 4'd3;
					slip_consec <= 3'd0;
					phase_slip_cnt <= phase_slip_cnt + 16'd1;
				end
				else
					slip_consec <= slip_consec + 3'd1;
			end
		end
	wire end_even_half = phase == 4'd5;
	wire end_odd_half = phase == 4'd11;
	wire sample_dtack_tick = phase == (4'd5 + DTACK_LAT[3:0]);
	reg [3:0] e_cnt = 4'd0;
	always @(posedge clk_12x_revc or negedge ext_por_n)
		if (!ext_por_n) begin
			e_cnt <= 4'd0;
			e_clk_out <= 1'b0;
		end
		else if (end_odd_half) begin
			if (e_cnt == 4'd9) begin
				e_cnt <= 4'd0;
				e_clk_out <= 1'b0;
			end
			else begin
				e_cnt <= e_cnt + 4'd1;
				e_clk_out <= (e_cnt + 4'd1) >= 4'd6;
			end
		end
	reg [15:0] rst_cnt = 16'd0;
	reg [15:0] br_passive_cnt = 16'd0;
	reg passive_check_done = 1'b0;
	reg rst_instr_active = 1'b0;
	reg [9:0] rst_instr_cnt = 10'd0;
	reg ovl_q = 1'b1;
	reg ovl_clear_we;
	reg ovl_clear_val;
	assign ovl_state = ovl_q;
	always @(posedge clk_12x_revc or negedge ext_por_n)
		if (!ext_por_n)
			slave_reset <= 1'b1;
		else
			slave_reset <= (!cpu_reset_n || !reset_n_s) || rst_instr_active;
	always @(posedge clk_12x_revc or negedge ext_por_n)
		if (!ext_por_n) begin
			rst_state <= 2'd0;
			rst_cnt <= 16'd0;
			reset_n_oe <= 1'b1;
			halt_n_oe <= 1'b1;
			cpu_reset_n <= 1'b0;
			reset_retries <= 4'd0;
			core_halted <= 1'b0;
			passive_mode <= 1'b0;
			passive_check_done <= 1'b0;
			br_passive_cnt <= 16'd0;
			rst_instr_active <= 1'b0;
			rst_instr_cnt <= 10'd0;
			ovl_q <= 1'b1;
		end
		else begin
			if (ovl_clear_we)
				ovl_q <= ovl_clear_val;
			case (rst_state)
				2'd0: begin
					reset_n_oe <= 1'b1;
					halt_n_oe <= 1'b1;
					cpu_reset_n <= 1'b0;
					rst_instr_active <= 1'b0;
					ovl_q <= 1'b1;
					if (end_odd_half) begin
						if (({16'd0, rst_cnt} + 32'd1) >= RESET_HOLD_7M_CYCLES) begin
							if (sdram_init_done) begin
								reset_n_oe <= 1'b0;
								halt_n_oe <= 1'b0;
								rst_cnt <= 16'd0;
								rst_state <= 2'd1;
							end
						end
						else
							rst_cnt <= rst_cnt + 16'd1;
					end
				end
				2'd1: begin
					reset_n_oe <= 1'b0;
					halt_n_oe <= 1'b0;
					ovl_q <= 1'b1;
					if ((end_odd_half && reset_n_s) && halt_n_s) begin
						cpu_reset_n <= 1'b1;
						rst_state <= 2'd2;
					end
				end
				2'd2:
					if (!reset_n_s && !rst_instr_active) begin
						cpu_reset_n <= 1'b0;
						ovl_q <= 1'b1;
						rst_state <= 2'd1;
					end
					else begin
						if (cpu_reset_instr) begin
							rst_instr_active <= 1'b1;
							rst_instr_cnt <= 10'd0;
							reset_n_oe <= 1'b1;
						end
						else if (rst_instr_active) begin
							if (reset_n_oe) begin
								if (end_odd_half) begin
									if ((rst_instr_cnt + 10'd1) >= RST_INSTR_7M_CYCLES[9:0])
										reset_n_oe <= 1'b0;
									else
										rst_instr_cnt <= rst_instr_cnt + 10'd1;
								end
							end
							else if (reset_n_s)
								rst_instr_active <= 1'b0;
						end
						if (!passive_check_done) begin
							if (br_n_s)
								passive_check_done <= 1'b1;
							else if (end_odd_half) begin
								if (({16'd0, br_passive_cnt} + 32'd1) >= PASSIVE_WAIT_7M_CYCLES) begin
									passive_mode <= 1'b1;
									passive_check_done <= 1'b1;
								end
								else
									br_passive_cnt <= br_passive_cnt + 16'd1;
							end
						end
						if (cpu_double_bus_fault) begin
							if (reset_retries < MAX_RESET_RETRIES[3:0]) begin
								reset_retries <= reset_retries + 4'd1;
								reset_n_oe <= 1'b1;
								halt_n_oe <= 1'b1;
								cpu_reset_n <= 1'b0;
								rst_instr_active <= 1'b0;
								ovl_q <= 1'b1;
								rst_cnt <= 16'd0;
								rst_state <= 2'd0;
							end
							else begin
								core_halted <= 1'b1;
								cpu_reset_n <= 1'b0;
								rst_state <= 2'd3;
							end
						end
					end
				2'd3: begin
					core_halted <= 1'b1;
					cpu_reset_n <= 1'b0;
				end
			endcase
		end
	wire [3:0] dec_space;
	wire dec_is_mb;
	wire dec_is_fast;
	wire dec_is_rom;
	wire dec_is_unmapped_32;
	wire dec_cacheable_i;
	wire dec_cacheable_d;
	wire dec_serialized;
	wire dec_is_cia_a_pra;
	wire [24:0] dec_sdram_addr;
	amiga_addr_decode u_decode(
		.addr(req_addr),
		.is_write(req_write),
		.fc(req_fc),
		.ovl(ovl_q),
		.z2_fast_mb(z2_fast_mb),
		.z2_slot_mode(z2_slot_mode),
		.z2_slot_mask(z2_slot_mask),
		.local_rom_en(local_rom_en),
		.space(dec_space),
		.is_motherboard(dec_is_mb),
		.is_local_fast(dec_is_fast),
		.is_local_rom(dec_is_rom),
		.is_unmapped_32(dec_is_unmapped_32),
		.cacheable_i(dec_cacheable_i),
		.cacheable_d(dec_cacheable_d),
		.serialized(dec_serialized),
		.is_cia_a_pra_Sel(dec_is_cia_a_pra),
		.sdram_addr(dec_sdram_addr)
	);
	reg [1:0] arb_state = 2'd0;
	wire socket_cycle_active;
	always @(posedge clk_12x_revc or negedge ext_por_n)
		if (!ext_por_n) begin
			arb_state <= 2'd0;
			bg_n_out <= 1'b1;
		end
		else if ((rst_state != 2'd2) || passive_mode) begin
			arb_state <= 2'd0;
			bg_n_out <= 1'b1;
		end
		else
			case (arb_state)
				2'd0: begin
					bg_n_out <= 1'b1;
					if (!br_n_s && !socket_cycle_active) begin
						arb_state <= 2'd1;
						bg_n_out <= 1'b0;
					end
				end
				2'd1: begin
					bg_n_out <= 1'b0;
					if (!bgack_n_s) begin
						arb_state <= 2'd2;
						bg_n_out <= 1'b1;
					end
					else if (br_n_s) begin
						arb_state <= 2'd0;
						bg_n_out <= 1'b1;
					end
				end
				2'd2: begin
					bg_n_out <= 1'b1;
					if (bgack_n_s && br_n_s)
						arb_state <= 2'd0;
					else if (bgack_n_s && !br_n_s) begin
						arb_state <= 2'd1;
						bg_n_out <= 1'b0;
					end
				end
				default: begin
					arb_state <= 2'd0;
					bg_n_out <= 1'b1;
				end
			endcase
	wire socket_isolated = (((rst_state != 2'd2) || passive_mode) || (!passive_check_done && !br_n_s)) || (arb_state != 2'd0);
	assign bus_granted = (arb_state != 2'd0) || passive_mode;
	reg [4:0] b_state = 5'd0;
	wire local_cycle_active = (((b_state == 5'd1) || (b_state == 5'd2)) || (b_state == 5'd16)) || (b_state == 5'd17);
	assign a_oe = !socket_isolated;
	assign ctrl_oe = !socket_isolated;
	assign bg_oe = (rst_state == 2'd2) && !passive_mode;
	assign a_hi_oe = socket_isolated;
	assign a_md_oe = socket_isolated;
	assign a_lo_oe = socket_isolated;
	assign d_lo_oe = socket_isolated || local_cycle_active;
	assign d_hi_oe = socket_isolated || local_cycle_active;
	reg lat_write = 1'b0;
	reg [1:0] lat_size = 2'b01;
	reg [31:0] lat_addr = 32'd0;
	reg [24:0] lat_sdram_addr = 25'd0;
	reg [31:0] lat_wdata = 32'd0;
	reg [2:0] lat_fc = 3'd0;
	reg [2:0] lat_iack_level = 3'd0;
	reg [3:0] lat_space = 4'd10;
	reg lat_cache_i = 1'b0;
	reg lat_cache_d = 1'b0;
	reg lat_serial = 1'b0;
	reg lat_cia_a_pra = 1'b0;
	reg [1:0] beat_idx = 2'd0;
	reg [1:0] beat_last = 2'd0;
	reg [31:0] accum_rdata = 32'd0;
	reg term_ok = 1'b0;
	reg retry_pending = 1'b0;
	reg berr_pending = 1'b0;
	reg d_oe_q = 1'b0;
	assign d_oe = d_oe_q && !socket_isolated;
	assign socket_cycle_active = ((((((((((b_state == 5'd4) || (b_state == 5'd5)) || (b_state == 5'd6)) || (b_state == 5'd7)) || (b_state == 5'd8)) || (b_state == 5'd9)) || (b_state == 5'd10)) || (b_state == 5'd11)) || (b_state == 5'd12)) || (b_state == 5'd13)) || (b_state == 5'd14);
	assign req_ready = ((rst_state == 2'd2) && !passive_mode) && (b_state == 5'd0);
	reg [23:1] beat_addr;
	reg beat_uds_n;
	reg beat_lds_n;
	reg [15:0] beat_wdata;
	reg beat_touches_cia_pra_odd;
	wire [23:1] lat_addr_w = lat_addr[23:1];
	wire [23:1] lat_addr_w_p1 = lat_addr[23:1] + 23'd1;
	wire [23:1] lat_addr_w_p2 = lat_addr[23:1] + 23'd2;
	wire lat_addr_odd = lat_addr[0];
	wire [1:0] lat_addr_lo2 = lat_addr[1:0];
	wire [7:0] lat_wdata_b0 = lat_wdata[7:0];
	wire [7:0] lat_wdata_b1 = lat_wdata[15:8];
	wire [7:0] lat_wdata_b3 = lat_wdata[31:24];
	wire [15:0] lat_wdata_lo16 = lat_wdata[15:0];
	wire [15:0] lat_wdata_hi16 = lat_wdata[31:16];
	wire [15:0] lat_wdata_mid16 = lat_wdata[23:8];
	always @(*) begin
		if (_sv2v_0)
			;
		beat_addr = lat_addr_w;
		beat_uds_n = 1'b0;
		beat_lds_n = 1'b0;
		beat_wdata = 16'h0000;
		beat_touches_cia_pra_odd = 1'b0;
		if (lat_space == 4'd0) begin
			beat_addr = {20'hfffff, lat_iack_level};
			beat_uds_n = 1'b0;
			beat_lds_n = 1'b0;
		end
		else
			case (lat_size)
				2'b00: begin
					beat_addr = lat_addr_w;
					if (!lat_addr_odd) begin
						beat_uds_n = 1'b0;
						beat_lds_n = 1'b1;
						beat_wdata = {lat_wdata_b0, lat_wdata_b0};
					end
					else begin
						beat_uds_n = 1'b1;
						beat_lds_n = 1'b0;
						beat_wdata = {lat_wdata_b0, lat_wdata_b0};
						beat_touches_cia_pra_odd = lat_cia_a_pra && lat_write;
					end
				end
				2'b01:
					if (!lat_addr_odd) begin
						beat_addr = lat_addr_w;
						beat_uds_n = 1'b0;
						beat_lds_n = 1'b0;
						beat_wdata = lat_wdata_lo16;
						beat_touches_cia_pra_odd = lat_cia_a_pra && lat_write;
					end
					else if (beat_idx == 2'd0) begin
						beat_addr = lat_addr_w;
						beat_uds_n = 1'b1;
						beat_lds_n = 1'b0;
						beat_wdata = {lat_wdata_b1, lat_wdata_b1};
						beat_touches_cia_pra_odd = lat_cia_a_pra && lat_write;
					end
					else begin
						beat_addr = lat_addr_w_p1;
						beat_uds_n = 1'b0;
						beat_lds_n = 1'b1;
						beat_wdata = {lat_wdata_b0, lat_wdata_b0};
					end
				2'b10:
					if (!lat_addr_odd) begin
						if (beat_idx == 2'd0) begin
							beat_addr = lat_addr_w;
							beat_uds_n = 1'b0;
							beat_lds_n = 1'b0;
							beat_wdata = lat_wdata_hi16;
							beat_touches_cia_pra_odd = lat_cia_a_pra && lat_write;
						end
						else begin
							beat_addr = lat_addr_w_p1;
							beat_uds_n = 1'b0;
							beat_lds_n = 1'b0;
							beat_wdata = lat_wdata_lo16;
						end
					end
					else if (beat_idx == 2'd0) begin
						beat_addr = lat_addr_w;
						beat_uds_n = 1'b1;
						beat_lds_n = 1'b0;
						beat_wdata = {lat_wdata_b3, lat_wdata_b3};
					end
					else if (beat_idx == 2'd1) begin
						beat_addr = lat_addr_w_p1;
						beat_uds_n = 1'b0;
						beat_lds_n = 1'b0;
						beat_wdata = lat_wdata_mid16;
					end
					else begin
						beat_addr = lat_addr_w_p2;
						beat_uds_n = 1'b1;
						beat_lds_n = 1'b0;
						beat_wdata = {lat_wdata_b0, lat_wdata_b0};
					end
				default: begin
					beat_addr = lat_addr_w;
					beat_uds_n = 1'b0;
					beat_lds_n = 1'b0;
					beat_wdata = lat_wdata_lo16;
				end
			endcase
	end
	function automatic [3:0] calc_local_ben;
		input reg [1:0] sz;
		input reg [1:0] lo2;
		input reg [1:0] b_idx;
		case (sz)
			2'b00:
				case (lo2)
					2'd0: calc_local_ben = 4'b1000;
					2'd1: calc_local_ben = 4'b0100;
					2'd2: calc_local_ben = 4'b0010;
					2'd3: calc_local_ben = 4'b0001;
				endcase
			2'b01:
				case (lo2)
					2'd0: calc_local_ben = 4'b1100;
					2'd1: calc_local_ben = 4'b0110;
					2'd2: calc_local_ben = 4'b0011;
					2'd3: calc_local_ben = (b_idx == 2'd0 ? 4'b0001 : 4'b1000);
				endcase
			default:
				case (lo2)
					2'd0: calc_local_ben = 4'b1111;
					2'd1: calc_local_ben = (b_idx == 2'd0 ? 4'b0111 : 4'b1000);
					2'd2: calc_local_ben = (b_idx == 2'd0 ? 4'b0011 : 4'b1100);
					2'd3: calc_local_ben = (b_idx == 2'd0 ? 4'b0001 : 4'b1110);
				endcase
		endcase
	endfunction
	function automatic [31:0] calc_local_wdata;
		input reg [1:0] sz;
		input reg [1:0] lo2;
		input reg [1:0] b_idx;
		input reg [31:0] wd;
		case (sz)
			2'b00: calc_local_wdata = {4 {wd[7:0]}};
			2'b01:
				case (lo2)
					2'd0: calc_local_wdata = {wd[15:0], 16'd0};
					2'd1: calc_local_wdata = {8'd0, wd[15:0], 8'd0};
					2'd2: calc_local_wdata = {16'd0, wd[15:0]};
					2'd3: calc_local_wdata = (b_idx == 2'd0 ? {24'd0, wd[15:8]} : {wd[7:0], 24'd0});
				endcase
			default:
				case (lo2)
					2'd0: calc_local_wdata = wd;
					2'd1: calc_local_wdata = (b_idx == 2'd0 ? {8'd0, wd[31:8]} : {wd[7:0], 24'd0});
					2'd2: calc_local_wdata = (b_idx == 2'd0 ? {16'd0, wd[31:16]} : {wd[15:0], 16'd0});
					2'd3: calc_local_wdata = (b_idx == 2'd0 ? {24'd0, wd[31:24]} : {wd[23:0], 8'd0});
				endcase
		endcase
	endfunction
	function automatic [31:0] merge_local_rdata;
		input reg [31:0] prev;
		input reg [1:0] sz;
		input reg [1:0] lo2;
		input reg [1:0] b_idx;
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
							if (b_idx == 2'd0)
								res = {16'd0, mem_d[7:0], 8'd0};
							else
								res[7:0] = mem_d[31:24];
					endcase
				default:
					case (lo2)
						2'd0: res = mem_d;
						2'd1:
							if (b_idx == 2'd0)
								res[31:8] = mem_d[23:0];
							else
								res[7:0] = mem_d[31:24];
						2'd2:
							if (b_idx == 2'd0)
								res[31:16] = mem_d[15:0];
							else
								res[15:0] = mem_d[31:16];
						2'd3:
							if (b_idx == 2'd0)
								res[31:24] = mem_d[7:0];
							else
								res[23:0] = mem_d[31:8];
					endcase
			endcase
			merge_local_rdata = res;
		end
	endfunction
	function automatic [31:0] merge_beat_rdata;
		input reg [31:0] prev;
		input reg [1:0] sz;
		input reg odd_addr;
		input reg [1:0] b_idx;
		input reg [15:0] pin_d;
		reg [31:0] res;
		begin
			res = prev;
			case (sz)
				2'b00: res[7:0] = (odd_addr ? pin_d[7:0] : pin_d[15:8]);
				2'b01:
					if (!odd_addr)
						res[15:0] = pin_d;
					else if (b_idx == 2'd0)
						res[15:8] = pin_d[7:0];
					else
						res[7:0] = pin_d[15:8];
				2'b10:
					if (!odd_addr) begin
						if (b_idx == 2'd0)
							res[31:16] = pin_d;
						else
							res[15:0] = pin_d;
					end
					else if (b_idx == 2'd0)
						res[31:24] = pin_d[7:0];
					else if (b_idx == 2'd1)
						res[23:8] = pin_d;
					else
						res[7:0] = pin_d[7:0];
				default: res[15:0] = pin_d;
			endcase
			merge_beat_rdata = res;
		end
	endfunction
	wire local_crosses_dword = ((req_size == 2'b01) && (req_addr[1:0] == 2'd3)) || ((req_size == 2'b10) && (req_addr[1:0] != 2'd0));
	assign z2io_tx_done = ((b_state == 5'd17) && z2io_resp_valid) && (beat_idx == beat_last);
	wire [15:0] beat_in_d = (b_state == 5'd17) ? z2io_resp_rdata : d_in;
	wire [31:0] shared_beat_merged = merge_beat_rdata(accum_rdata, lat_size, lat_addr_odd, beat_idx, beat_in_d);
	always @(posedge clk_12x_revc or negedge ext_por_n)
		if (!ext_por_n) begin
			b_state <= 5'd0;
			a_out <= 23'd0;
			fc_out <= 3'd0;
			as_n_out <= 1'b1;
			uds_n_out <= 1'b1;
			lds_n_out <= 1'b1;
			rw_out <= 1'b1;
			vma_n_out <= 1'b1;
			d_out <= 16'd0;
			d_oe_q <= 1'b0;
			resp_valid <= 1'b0;
			resp_rdata <= 32'd0;
			resp_berr <= 1'b0;
			resp_tas_trap <= 1'b0;
			resp_iack_vector <= 8'h00;
			resp_space <= 4'd10;
			resp_cacheable_i <= 1'b0;
			resp_cacheable_d <= 1'b0;
			resp_serialized <= 1'b0;
			fast_req_valid <= 1'b0;
			fast_req_write <= 1'b0;
			fast_req_addr <= 25'd0;
			fast_req_ben <= 4'b0000;
			fast_req_wdata <= 32'd0;
			rom_req_valid <= 1'b0;
			rom_req_addr <= 19'd0;
			z2io_req_valid <= 1'b0;
			z2io_req_write <= 1'b0;
			z2io_req_uds_n <= 1'b1;
			z2io_req_lds_n <= 1'b1;
			z2io_req_addr <= 23'd0;
			z2io_req_wdata <= 16'd0;
			ovl_clear_we <= 1'b0;
			ovl_clear_val <= 1'b1;
			beat_idx <= 2'd0;
			beat_last <= 2'd0;
			accum_rdata <= 32'd0;
			term_ok <= 1'b0;
			retry_pending <= 1'b0;
			berr_pending <= 1'b0;
		end
		else if ((rst_state != 2'd2) || passive_mode) begin
			b_state <= 5'd0;
			as_n_out <= 1'b1;
			uds_n_out <= 1'b1;
			lds_n_out <= 1'b1;
			rw_out <= 1'b1;
			vma_n_out <= 1'b1;
			d_oe_q <= 1'b0;
			resp_valid <= 1'b0;
			resp_berr <= 1'b0;
			resp_tas_trap <= 1'b0;
			fast_req_valid <= 1'b0;
			rom_req_valid <= 1'b0;
			z2io_req_valid <= 1'b0;
			ovl_clear_we <= 1'b0;
			term_ok <= 1'b0;
			retry_pending <= 1'b0;
			berr_pending <= 1'b0;
		end
		else begin
			resp_valid <= 1'b0;
			resp_berr <= 1'b0;
			resp_tas_trap <= 1'b0;
			ovl_clear_we <= 1'b0;
			z2io_req_valid <= 1'b0;
			case (b_state)
				5'd0: begin
					as_n_out <= 1'b1;
					uds_n_out <= 1'b1;
					lds_n_out <= 1'b1;
					vma_n_out <= 1'b1;
					rw_out <= 1'b1;
					d_oe_q <= 1'b0;
					if (req_valid) begin
						lat_write <= req_write;
						lat_size <= req_size;
						lat_addr <= req_addr;
						lat_sdram_addr <= dec_sdram_addr;
						lat_wdata <= req_wdata;
						lat_fc <= req_fc;
						lat_iack_level <= req_iack_level;
						lat_space <= dec_space;
						lat_cache_i <= dec_cacheable_i;
						lat_cache_d <= dec_cacheable_d;
						lat_serial <= dec_serialized;
						lat_cia_a_pra <= dec_is_cia_a_pra;
						resp_space <= dec_space;
						resp_cacheable_i <= dec_cacheable_i;
						resp_cacheable_d <= dec_cacheable_d;
						resp_serialized <= dec_serialized;
						accum_rdata <= 32'd0;
						term_ok <= 1'b0;
						retry_pending <= 1'b0;
						berr_pending <= 1'b0;
						beat_idx <= 2'd0;
						if (dec_is_unmapped_32) begin
							resp_valid <= 1'b1;
							resp_berr <= 1'b1;
						end
						else if (req_rmw && (dec_is_mb || z2io_hit)) begin
							resp_valid <= 1'b1;
							resp_tas_trap <= 1'b1;
						end
						else if ((dec_space == 4'd0) && ((req_iack_level == 3'd0) || (cpu_ipl_level == 3'd0))) begin
							resp_valid <= 1'b1;
							resp_iack_vector <= 8'h60;
						end
						else if (HAS_LOCAL_FAST && dec_is_fast) begin
							beat_last <= (local_crosses_dword ? 2'd1 : 2'd0);
							fast_req_valid <= 1'b1;
							fast_req_write <= req_write;
							fast_req_addr <= {dec_sdram_addr[24:2], 2'b00};
							fast_req_ben <= calc_local_ben(req_size, req_addr[1:0], 2'd0);
							fast_req_wdata <= calc_local_wdata(req_size, req_addr[1:0], 2'd0, req_wdata);
							b_state <= 5'd1;
						end
						else if (HAS_LOCAL_ROM && dec_is_rom) begin
							beat_last <= (local_crosses_dword ? 2'd1 : 2'd0);
							rom_req_valid <= 1'b1;
							rom_req_addr <= {req_addr[18:2], 2'b00};
							b_state <= 5'd2;
						end
						else if (z2io_hit) begin
							resp_cacheable_i <= 1'b0;
							resp_cacheable_d <= 1'b0;
							resp_serialized <= 1'b1;
							case (req_size)
								2'b00: beat_last <= 2'd0;
								2'b01: beat_last <= (req_addr[0] ? 2'd1 : 2'd0);
								2'b10: beat_last <= (req_addr[0] ? 2'd2 : 2'd1);
								default: beat_last <= 2'd0;
							endcase
							b_state <= 5'd16;
						end
						else begin
							if (dec_space == 4'd0)
								beat_last <= 2'd0;
							else
								case (req_size)
									2'b00: beat_last <= 2'd0;
									2'b01: beat_last <= (req_addr[0] ? 2'd1 : 2'd0);
									2'b10: beat_last <= (req_addr[0] ? 2'd2 : 2'd1);
									default: beat_last <= 2'd0;
								endcase
							b_state <= 5'd3;
						end
					end
				end
				5'd1: if (HAS_LOCAL_FAST) begin
					if (fast_req_ready)
						fast_req_valid <= 1'b0;
					if (fast_resp_valid) begin
						accum_rdata <= merge_local_rdata(accum_rdata, lat_size, lat_addr_lo2, beat_idx, fast_resp_rdata);
						if (beat_idx < beat_last) begin
							beat_idx <= beat_idx + 2'd1;
							fast_req_valid <= 1'b1;
							fast_req_write <= lat_write;
							fast_req_addr <= {lat_sdram_addr[24:2] + 23'd1, 2'b00};
							fast_req_ben <= calc_local_ben(lat_size, lat_addr_lo2, 2'd1);
							fast_req_wdata <= calc_local_wdata(lat_size, lat_addr_lo2, 2'd1, lat_wdata);
						end
						else begin
							fast_req_valid <= 1'b0;
							resp_valid <= 1'b1;
							resp_rdata <= merge_local_rdata(accum_rdata, lat_size, lat_addr_lo2, beat_idx, fast_resp_rdata);
							b_state <= 5'd0;
						end
					end
				end
				5'd2:
					if (HAS_LOCAL_ROM && rom_resp_valid) begin
						accum_rdata <= merge_local_rdata(accum_rdata, lat_size, lat_addr_lo2, beat_idx, rom_resp_rdata);
						if (beat_idx < beat_last) begin
							beat_idx <= beat_idx + 2'd1;
							rom_req_valid <= 1'b1;
							rom_req_addr <= {lat_addr[18:2] + 17'd1, 2'b00};
						end
						else begin
							rom_req_valid <= 1'b0;
							resp_valid <= 1'b1;
							resp_rdata <= merge_local_rdata(accum_rdata, lat_size, lat_addr_lo2, beat_idx, rom_resp_rdata);
							b_state <= 5'd0;
						end
					end
				5'd16: begin
					z2io_req_valid <= 1'b1;
					z2io_req_write <= lat_write;
					z2io_req_uds_n <= beat_uds_n;
					z2io_req_lds_n <= beat_lds_n;
					z2io_req_addr <= beat_addr;
					z2io_req_wdata <= beat_wdata;
					b_state <= 5'd17;
				end
				5'd17:
					if (z2io_resp_valid) begin
						accum_rdata <= shared_beat_merged;
						if (beat_idx < beat_last) begin
							beat_idx <= beat_idx + 2'd1;
							b_state <= 5'd16;
						end
						else begin
							resp_valid <= 1'b1;
							resp_rdata <= shared_beat_merged;
							b_state <= 5'd0;
						end
					end
				5'd3: begin
					as_n_out <= 1'b1;
					uds_n_out <= 1'b1;
					lds_n_out <= 1'b1;
					vma_n_out <= 1'b1;
					d_oe_q <= 1'b0;
					term_ok <= 1'b0;
					if ((((arb_state == 2'd0) && br_n_s) && bgack_n_s) && end_odd_half)
						b_state <= 5'd4;
				end
				5'd4: begin
					as_n_out <= 1'b1;
					uds_n_out <= 1'b1;
					lds_n_out <= 1'b1;
					vma_n_out <= 1'b1;
					rw_out <= 1'b1;
					d_oe_q <= 1'b0;
					term_ok <= 1'b0;
					if (end_even_half)
						b_state <= 5'd5;
				end
				5'd5: begin
					if ((phase == 4'd6) || (phase == 4'd7)) begin
						a_out <= beat_addr;
						fc_out <= lat_fc;
					end
					if (phase == 4'd8)
						rw_out <= (lat_space == 4'd0 ? 1'b1 : !lat_write);
					if (end_odd_half)
						b_state <= 5'd6;
				end
				5'd6: begin
					if (phase == 4'd0) begin
						if (lat_write && (lat_space != 4'd0)) begin
							d_out <= beat_wdata;
							d_oe_q <= 1'b1;
						end
					end
					if (phase == 4'd1)
						as_n_out <= 1'b0;
					if (phase == 4'd2) begin
						uds_n_out <= beat_uds_n;
						lds_n_out <= beat_lds_n;
					end
					if (end_even_half)
						b_state <= 5'd7;
				end
				5'd7:
					if (end_odd_half)
						b_state <= 5'd8;
				5'd8: begin
					term_ok <= 1'b0;
					if (end_even_half) begin
						if (DTACK_LAT == 0) begin
							if (!halt_n_s) begin
								retry_pending <= 1'b1;
								term_ok <= 1'b1;
							end
							else if (!berr_n_s) begin
								berr_pending <= 1'b1;
								term_ok <= 1'b1;
							end
							else if (!vpa_n_s)
								b_state <= 5'd10;
							else if (!dtack_n_s)
								term_ok <= 1'b1;
						end
						if ((((DTACK_LAT != 0) || vpa_n_s) || !halt_n_s) || !berr_n_s)
							b_state <= 5'd9;
					end
				end
				5'd9: begin
					if ((DTACK_LAT != 0) && sample_dtack_tick) begin
						if (!halt_n_s) begin
							retry_pending <= 1'b1;
							term_ok <= 1'b1;
						end
						else if (!berr_n_s) begin
							berr_pending <= 1'b1;
							term_ok <= 1'b1;
						end
						else if (!vpa_n_s)
							b_state <= 5'd10;
						else if (!dtack_n_s)
							term_ok <= 1'b1;
					end
					if (end_odd_half) begin
						if (term_ok) begin
							if (((!retry_pending && !berr_pending) && !lat_write) && (lat_space != 4'd0))
								accum_rdata <= shared_beat_merged;
							if ((!retry_pending && !berr_pending) && beat_touches_cia_pra_odd) begin
								ovl_clear_we <= 1'b1;
								ovl_clear_val <= beat_wdata[0];
							end
							b_state <= 5'd13;
						end
						else if (b_state == 5'd9)
							b_state <= 5'd8;
					end
				end
				5'd10:
					if (!halt_n_s) begin
						retry_pending <= 1'b1;
						b_state <= 5'd13;
					end
					else if (!berr_n_s) begin
						berr_pending <= 1'b1;
						b_state <= 5'd13;
					end
					else if ((e_cnt == 4'd2) && (phase == 4'd1)) begin
						vma_n_out <= 1'b0;
						b_state <= 5'd11;
					end
				5'd11:
					if (!halt_n_s) begin
						retry_pending <= 1'b1;
						b_state <= 5'd13;
					end
					else if (!berr_n_s) begin
						berr_pending <= 1'b1;
						b_state <= 5'd13;
					end
					else if ((e_cnt == 4'd9) && end_odd_half) begin
						if (!lat_write && (lat_space != 4'd0))
							accum_rdata <= shared_beat_merged;
						if (beat_touches_cia_pra_odd) begin
							ovl_clear_we <= 1'b1;
							ovl_clear_val <= beat_wdata[0];
						end
						b_state <= 5'd12;
					end
				5'd12:
					if (end_odd_half)
						b_state <= 5'd13;
				5'd13: begin
					if (phase == 4'd1) begin
						as_n_out <= 1'b1;
						uds_n_out <= 1'b1;
						lds_n_out <= 1'b1;
						vma_n_out <= 1'b1;
					end
					if (end_even_half)
						b_state <= 5'd14;
				end
				5'd14: begin
					if (phase == 4'd8) begin
						d_oe_q <= 1'b0;
						rw_out <= 1'b1;
					end
					if (end_odd_half) begin
						d_oe_q <= 1'b0;
						rw_out <= 1'b1;
						if (retry_pending) begin
							retry_pending <= 1'b0;
							b_state <= 5'd15;
						end
						else if (berr_pending) begin
							berr_pending <= 1'b0;
							if (lat_space == 4'd0) begin
								resp_valid <= 1'b1;
								resp_iack_vector <= 8'h60;
							end
							else begin
								resp_valid <= 1'b1;
								resp_berr <= 1'b1;
							end
							b_state <= 5'd0;
						end
						else if (beat_idx < beat_last) begin
							beat_idx <= beat_idx + 2'd1;
							if (!br_n_s)
								b_state <= 5'd3;
							else
								b_state <= 5'd4;
						end
						else begin
							resp_valid <= 1'b1;
							resp_rdata <= accum_rdata;
							if (lat_space == 4'd0)
								resp_iack_vector <= 8'h60 + {3'b000, lat_iack_level, 2'b00};
							b_state <= 5'd0;
						end
					end
				end
				5'd15:
					if (halt_n_s && berr_n_s)
						b_state <= 5'd3;
				default: b_state <= 5'd0;
			endcase
		end
	initial _sv2v_0 = 0;
endmodule
