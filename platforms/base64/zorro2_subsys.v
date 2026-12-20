module zorro2_subsys (
	clk,
	ext_por_n,
	cpu_reset_n,
	slave_reset,
	cfgin_n_sync,
	cfgout_n,
	ovl_state,
	reset_retries,
	phase_slip_cnt,
	core_halted,
	passive_mode,
	z2_slot_mask,
	fm_configured,
	tm_configured,
	tm_base,
	sd_configured,
	sd_base,
	dec_addr,
	dec_fc,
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
	sd_boot_rom_we,
	sd_boot_rom_waddr,
	sd_boot_rom_wdata,
	spisd_cs_n,
	spisd_clk,
	spisd_mosi,
	spisd_miso
);
	reg _sv2v_0;
	parameter [15:0] MFG_ID = 16'h144a;
	parameter [7:0] PROD_FASTMEM = 8'd13;
	parameter [7:0] PROD_TURBOMEM = 8'd14;
	parameter [7:0] PROD_SDCARD = 8'd11;
	parameter [0:0] OFFER_SPLIT = 1'b1;
	parameter [0:0] SD_BOOT_ROM_EN = 1'b0;
	parameter [31:0] SD_BOOT_BYTES = 256;
	parameter [31:0] CLKS_PER_MS = 85909;
	input wire clk;
	input wire ext_por_n;
	input wire cpu_reset_n;
	input wire slave_reset;
	input wire cfgin_n_sync;
	output wire cfgout_n;
	input wire ovl_state;
	input wire [3:0] reset_retries;
	input wire [15:0] phase_slip_cnt;
	input wire core_halted;
	input wire passive_mode;
	output reg [7:0] z2_slot_mask;
	output reg fm_configured;
	output reg tm_configured;
	output reg [7:0] tm_base;
	output reg sd_configured;
	output reg [7:0] sd_base;
	input wire [31:0] dec_addr;
	input wire [2:0] dec_fc;
	output wire z2io_hit;
	input wire z2io_req_valid;
	input wire z2io_req_write;
	input wire z2io_req_uds_n;
	input wire z2io_req_lds_n;
	input wire [23:1] z2io_req_addr;
	input wire [15:0] z2io_req_wdata;
	input wire z2io_tx_done;
	output wire z2io_resp_valid;
	output wire [15:0] z2io_resp_rdata;
	input wire sd_boot_rom_we;
	input wire [14:0] sd_boot_rom_waddr;
	input wire [7:0] sd_boot_rom_wdata;
	output wire spisd_cs_n;
	output wire spisd_clk;
	output wire spisd_mosi;
	input wire spisd_miso;
	reg [16:0] ms_div_cnt;
	reg [15:0] ms_elapsed;
	reg [15:0] boot_ms;
	reg cpu_reset_n_d;
	reg boot_ok;
	always @(posedge clk or negedge ext_por_n)
		if (!ext_por_n) begin
			ms_div_cnt <= 17'd0;
			ms_elapsed <= 16'd0;
			boot_ms <= 16'd0;
			cpu_reset_n_d <= 1'b0;
			boot_ok <= 1'b0;
		end
		else begin
			cpu_reset_n_d <= cpu_reset_n;
			if ((ms_div_cnt + 17'd1) >= CLKS_PER_MS[16:0]) begin
				ms_div_cnt <= 17'd0;
				if (ms_elapsed != 16'hffff)
					ms_elapsed <= ms_elapsed + 16'd1;
			end
			else
				ms_div_cnt <= ms_div_cnt + 17'd1;
			if (!cpu_reset_n_d && cpu_reset_n)
				boot_ms <= ms_elapsed;
			if (!cpu_reset_n || core_halted)
				boot_ok <= 1'b0;
			else if (((!ovl_state || fm_configured) || tm_configured) || sd_configured)
				boot_ok <= 1'b1;
		end
	wire [15:0] stat_magic = 16'h544d;
	wire [15:0] stat_flags = {12'd0, passive_mode, phase_slip_cnt != 16'd0, boot_ok, core_halted};
	wire [15:0] stat_retries = {12'd0, reset_retries};
	wire [15:0] stat_boot_ms = boot_ms;
	reg [2:0] fm_state;
	reg fm_chain_done;
	reg fm_cfgout_n;
	reg tm_shutup;
	reg tm_cfgout_n;
	reg [1:0] maprom_ctrl;
	reg sd_shutup;
	reg sd_cfgout_n;
	assign cfgout_n = sd_cfgout_n;
	wire fm_ac_turn = !cfgin_n_sync && fm_cfgout_n;
	wire tm_ac_turn = !fm_cfgout_n && tm_cfgout_n;
	wire sd_ac_turn = !tm_cfgout_n && sd_cfgout_n;
	wire dec_hi_zero = dec_addr[31:24] == 8'h00;
	wire dec_is_ac = ((dec_hi_zero && (dec_addr[23:16] == 8'he8)) && !cfgin_n_sync) && sd_cfgout_n;
	wire dec_is_tm = (dec_hi_zero && tm_configured) && (dec_addr[23:16] == tm_base);
	wire dec_is_sd = (dec_hi_zero && sd_configured) && (dec_addr[23:16] == sd_base);
	assign z2io_hit = (dec_fc != 3'b111) && ((dec_is_ac || dec_is_tm) || dec_is_sd);
	wire beat_is_ac = ((z2io_req_addr[23:16] == 8'he8) && !cfgin_n_sync) && sd_cfgout_n;
	wire beat_is_tm = tm_configured && (z2io_req_addr[23:16] == tm_base);
	wire beat_is_sd = sd_configured && (z2io_req_addr[23:16] == sd_base);
	reg [3:0] fm_size_nib;
	always @(*) begin
		if (_sv2v_0)
			;
		case (fm_state)
			3'd0: fm_size_nib = 4'b0000;
			3'd1: fm_size_nib = 4'b0111;
			3'd2: fm_size_nib = 4'b0110;
			3'd3: fm_size_nib = 4'b0101;
			3'd4: fm_size_nib = 4'b0111;
			default: fm_size_nib = 4'b0000;
		endcase
	end
	wire [5:0] ac_reg = z2io_req_addr[6:1];
	reg [3:0] ac_nib;
	always @(*) begin
		if (_sv2v_0)
			;
		ac_nib = 4'hf;
		if (fm_ac_turn)
			case (ac_reg)
				6'h00: ac_nib = 4'b1110;
				6'h01: ac_nib = fm_size_nib;
				6'h02: ac_nib = ~PROD_FASTMEM[7:4];
				6'h03: ac_nib = ~PROD_FASTMEM[3:0];
				6'h04: ac_nib = ~4'b1000;
				6'h05: ac_nib = ~4'b0000;
				6'h08: ac_nib = ~MFG_ID[15:12];
				6'h09: ac_nib = ~MFG_ID[11:8];
				6'h0a: ac_nib = ~MFG_ID[7:4];
				6'h0b: ac_nib = ~MFG_ID[3:0];
				6'h20: ac_nib = 4'b0000;
				6'h21: ac_nib = 4'b0000;
				default: ac_nib = 4'hf;
			endcase
		else if (tm_ac_turn)
			case (ac_reg)
				6'h00: ac_nib = 4'b1101;
				6'h01: ac_nib = 4'b0001;
				6'h02: ac_nib = ~PROD_TURBOMEM[7:4];
				6'h03: ac_nib = ~PROD_TURBOMEM[3:0];
				6'h04: ac_nib = ~4'b1100;
				6'h05: ac_nib = ~4'b0000;
				6'h08: ac_nib = ~MFG_ID[15:12];
				6'h09: ac_nib = ~MFG_ID[11:8];
				6'h0a: ac_nib = ~MFG_ID[7:4];
				6'h0b: ac_nib = ~MFG_ID[3:0];
				6'h14: ac_nib = ~4'h2;
				6'h15: ac_nib = ~4'h0;
				6'h16: ac_nib = ~4'h0;
				6'h17: ac_nib = ~4'h0;
				6'h20: ac_nib = 4'b0000;
				6'h21: ac_nib = 4'b0000;
				default: ac_nib = 4'hf;
			endcase
		else if (sd_ac_turn)
			case (ac_reg)
				6'h00: ac_nib = 4'b1101;
				6'h01: ac_nib = 4'b0001;
				6'h02: ac_nib = ~PROD_SDCARD[7:4];
				6'h03: ac_nib = ~PROD_SDCARD[3:0];
				6'h04: ac_nib = ~4'b1100;
				6'h05: ac_nib = ~4'b0000;
				6'h08: ac_nib = ~MFG_ID[15:12];
				6'h09: ac_nib = ~MFG_ID[11:8];
				6'h0a: ac_nib = ~MFG_ID[7:4];
				6'h0b: ac_nib = ~MFG_ID[3:0];
				6'h14: ac_nib = ~4'h0;
				6'h15: ac_nib = ~4'h0;
				6'h16: ac_nib = ~4'h0;
				6'h17: ac_nib = ~4'h1;
				6'h20: ac_nib = 4'b0000;
				6'h21: ac_nib = 4'b0000;
				default: ac_nib = 4'hf;
			endcase
	end
	wire [15:0] tm_rom_q;
	turbomem_diag_rom u_tm_rom(
		.clk(clk),
		.word_addr(z2io_req_addr[12:1]),
		.rdata(tm_rom_q)
	);
	reg tm_rd_wait;
	reg tm_lat_is_stat;
	reg [2:0] tm_lat_stat_idx;
	reg [15:0] tm_stat_word;
	always @(*) begin
		if (_sv2v_0)
			;
		case (tm_lat_stat_idx)
			3'd0: tm_stat_word = stat_magic;
			3'd1: tm_stat_word = stat_flags;
			3'd2: tm_stat_word = stat_retries;
			3'd3: tm_stat_word = stat_boot_ms;
			3'd4: tm_stat_word = {14'd0, maprom_ctrl};
			default: tm_stat_word = 16'h0000;
		endcase
	end
	wire sd_req_fire = ((z2io_req_valid && !beat_is_ac) && !beat_is_tm) && beat_is_sd;
	// The bridge issues a single strobe and waits for z2io_resp_valid.
    // Capture data with the selected beat, including both byte strobes.
    reg sd_start = 0;
    reg sd_wr, sd_uds_n, sd_lds_n;
    reg [15:1] sd_offset;
    reg [15:0] sd_data;
    always @(posedge clk) begin
        sd_start <= !slave_reset && sd_req_fire;
        sd_wr <= z2io_req_write;
        sd_uds_n <= z2io_req_uds_n;
        sd_lds_n <= z2io_req_lds_n;
        sd_offset <= z2io_req_addr[15:1];
        sd_data <= z2io_req_wdata;
    end
    wire sd_resp_valid;
	wire [15:0] sd_resp_rdata;
	spisd_periph #(
		.BOOT_ROM_EN(SD_BOOT_ROM_EN),
		.BOOT_ROM_BYTES(SD_BOOT_BYTES)
	) u_spisd(
		.clk(clk),
		.reset(slave_reset),
		.req_valid(sd_start),
		.req_write(sd_wr),
		.req_uds_n(sd_uds_n),
		.req_lds_n(sd_lds_n),
		.req_addr_lo16(sd_offset),
		.req_wdata(sd_data),
		.resp_valid(sd_resp_valid),
		.resp_rdata(sd_resp_rdata),
		.boot_rom_we(sd_boot_rom_we),
		.boot_rom_waddr(sd_boot_rom_waddr),
		.boot_rom_wdata(sd_boot_rom_wdata),
		.spisd_cs_n(spisd_cs_n),
		.spisd_clk(spisd_clk),
		.spisd_mosi(spisd_mosi),
		.spisd_miso(spisd_miso)
	);
	reg local_resp_valid;
	reg [15:0] local_resp_rdata;
	assign z2io_resp_valid = local_resp_valid || sd_resp_valid;
	assign z2io_resp_rdata = (sd_resp_valid ? sd_resp_rdata : local_resp_rdata);
	wire [3:0] wr_nib = z2io_req_wdata[15:12];
	always @(posedge clk)
		if (slave_reset) begin
			fm_state <= 3'd0;
			fm_configured <= 1'b0;
			fm_chain_done <= 1'b0;
			fm_cfgout_n <= 1'b1;
			z2_slot_mask <= 8'h00;
			tm_configured <= 1'b0;
			tm_shutup <= 1'b0;
			tm_base <= 8'h00;
			tm_cfgout_n <= 1'b1;
			maprom_ctrl <= 2'b00;
			sd_configured <= 1'b0;
			sd_shutup <= 1'b0;
			sd_base <= 8'h00;
			sd_cfgout_n <= 1'b1;
			tm_rd_wait <= 1'b0;
			tm_lat_is_stat <= 1'b0;
			tm_lat_stat_idx <= 3'd0;
			local_resp_valid <= 1'b0;
			local_resp_rdata <= 16'd0;
		end
		else begin
			local_resp_valid <= 1'b0;
			if (z2io_tx_done) begin
				fm_cfgout_n <= ~fm_chain_done;
				tm_cfgout_n <= ~(tm_configured | tm_shutup);
				sd_cfgout_n <= ~(sd_configured | sd_shutup);
			end
			if (tm_rd_wait) begin
				tm_rd_wait <= 1'b0;
				local_resp_valid <= 1'b1;
				local_resp_rdata <= (tm_lat_is_stat ? tm_stat_word : tm_rom_q);
			end
			else if (z2io_req_valid) begin
				if (beat_is_ac) begin
					local_resp_valid <= 1'b1;
					local_resp_rdata <= {ac_nib, 12'hfff};
					if (z2io_req_write && !z2io_req_uds_n) begin
						if (fm_ac_turn)
							case (ac_reg)
								6'h24:
									case (fm_state)
										3'd0: begin
											z2_slot_mask <= 8'hff;
											fm_configured <= 1'b1;
											fm_chain_done <= 1'b1;
											fm_state <= 3'd5;
										end
										3'd1: begin
											case (wr_nib)
												4'h2: z2_slot_mask <= z2_slot_mask | 8'b00001111;
												4'h4: z2_slot_mask <= z2_slot_mask | 8'b00111100;
												4'h6: z2_slot_mask <= z2_slot_mask | 8'b11110000;
												default:
													;
											endcase
											fm_configured <= 1'b1;
											fm_chain_done <= 1'b1;
											fm_state <= 3'd5;
										end
										3'd2: begin
											case (wr_nib)
												4'h2: z2_slot_mask <= z2_slot_mask | 8'b00000011;
												4'h4: z2_slot_mask <= z2_slot_mask | 8'b00001100;
												4'h6: z2_slot_mask <= z2_slot_mask | 8'b00110000;
												4'h8: z2_slot_mask <= z2_slot_mask | 8'b11000000;
												default:
													;
											endcase
											fm_configured <= 1'b1;
											if (OFFER_SPLIT)
												fm_state <= 3'd4;
											else begin
												fm_chain_done <= 1'b1;
												fm_state <= 3'd5;
											end
										end
										3'd4: begin
											case (wr_nib)
												4'h2: z2_slot_mask <= z2_slot_mask | 8'b00001111;
												4'h4: z2_slot_mask <= z2_slot_mask | 8'b00111100;
												4'h6: z2_slot_mask <= z2_slot_mask | 8'b11110000;
												default:
													;
											endcase
											fm_chain_done <= 1'b1;
											fm_state <= 3'd5;
										end
										3'd3: begin
											case (wr_nib)
												4'h2: z2_slot_mask <= z2_slot_mask | 8'b00000001;
												4'h3: z2_slot_mask <= z2_slot_mask | 8'b00000010;
												4'h4: z2_slot_mask <= z2_slot_mask | 8'b00000100;
												4'h5: z2_slot_mask <= z2_slot_mask | 8'b00001000;
												4'h6: z2_slot_mask <= z2_slot_mask | 8'b00010000;
												4'h7: z2_slot_mask <= z2_slot_mask | 8'b00100000;
												4'h8: z2_slot_mask <= z2_slot_mask | 8'b01000000;
												4'h9: z2_slot_mask <= z2_slot_mask | 8'b10000000;
												default:
													;
											endcase
											fm_configured <= 1'b1;
											fm_chain_done <= 1'b1;
											fm_state <= 3'd5;
										end
										default:
											;
									endcase
								6'h26:
									case (fm_state)
										3'd0: fm_state <= 3'd1;
										3'd1: fm_state <= 3'd2;
										3'd2: fm_state <= 3'd3;
										default: begin
											fm_chain_done <= 1'b1;
											fm_state <= 3'd5;
										end
									endcase
								default:
									;
							endcase
						else if (tm_ac_turn)
							case (ac_reg)
								6'h24: begin
									tm_base[7:4] <= wr_nib;
									tm_configured <= 1'b1;
								end
								6'h25: tm_base[3:0] <= wr_nib;
								6'h26: tm_shutup <= 1'b1;
								default:
									;
							endcase
						else if (sd_ac_turn)
							case (ac_reg)
								6'h24: begin
									sd_base[7:4] <= wr_nib;
									sd_configured <= 1'b1;
								end
								6'h25: sd_base[3:0] <= wr_nib;
								6'h26: sd_shutup <= 1'b1;
								default:
									;
							endcase
					end
				end
				else if (beat_is_tm) begin
					if (z2io_req_write) begin
						local_resp_valid <= 1'b1;
						local_resp_rdata <= 16'd0;
						if (((((z2io_req_addr[15:12] == 4'hf) && (z2io_req_addr[11:1] == 11'd4)) && !z2io_req_uds_n) && !z2io_req_lds_n) && (z2io_req_wdata[15:8] == 8'h5a))
							maprom_ctrl <= z2io_req_wdata[1:0];
					end
					else begin
						tm_rd_wait <= 1'b1;
						tm_lat_is_stat <= z2io_req_addr[15:12] == 4'hf;
						tm_lat_stat_idx <= (z2io_req_addr[11:4] == 8'h00 ? z2io_req_addr[3:1] : 3'd7);
					end
				end
				else if (!beat_is_sd) begin
					local_resp_valid <= 1'b1;
					local_resp_rdata <= 16'hffff;
				end
			end
		end
	initial _sv2v_0 = 0;
endmodule
