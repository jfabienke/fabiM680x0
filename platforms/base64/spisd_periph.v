module spisd_periph (
	clk,
	reset,
	req_valid,
	req_write,
	req_uds_n,
	req_lds_n,
	req_addr_lo16,
	req_wdata,
	resp_valid,
	resp_rdata,
	boot_rom_we,
	boot_rom_waddr,
	boot_rom_wdata,
	spisd_cs_n,
	spisd_clk,
	spisd_mosi,
	spisd_miso
);
	parameter [0:0] BOOT_ROM_EN = 1'b0;
	parameter [31:0] BOOT_ROM_BYTES = 256;
	input wire clk;
	input wire reset;
	input wire req_valid;
	input wire req_write;
	input wire req_uds_n;
	input wire req_lds_n;
	input wire [15:1] req_addr_lo16;
	input wire [15:0] req_wdata;
	output reg resp_valid;
	output reg [15:0] resp_rdata;
	input wire boot_rom_we;
	input wire [14:0] boot_rom_waddr;
	input wire [7:0] boot_rom_wdata;
	output wire spisd_cs_n;
	output reg spisd_clk;
	output reg spisd_mosi;
	input wire spisd_miso;
	reg miso_m = 1'b1;
	reg miso_s = 1'b1;
	always @(posedge clk) begin
		miso_m <= spisd_miso;
		miso_s <= miso_m;
	end
	reg [7:0] boot_rom_q;
	generate
		if (BOOT_ROM_EN) begin : g_boot_rom
			localparam signed [31:0] AW = $clog2(BOOT_ROM_BYTES);
			reg [7:0] rom_mem [0:BOOT_ROM_BYTES - 1];
			integer k;
			initial for (k = 0; k < BOOT_ROM_BYTES; k = k + 1)
				rom_mem[k] = 8'h00;
			always @(posedge clk) begin
				if (boot_rom_we && ({17'd0, boot_rom_waddr} < BOOT_ROM_BYTES))
					rom_mem[boot_rom_waddr[AW - 1:0]] <= boot_rom_wdata;
				boot_rom_q <= ({17'd0, req_addr_lo16} < BOOT_ROM_BYTES ? rom_mem[req_addr_lo16[1+:AW]] : 8'h00);
			end
		end
		else begin : g_no_boot_rom
			wire [8:1] sv2v_tmp_F5AB3;
			assign sv2v_tmp_F5AB3 = 8'h00;
			always @(*) boot_rom_q = sv2v_tmp_F5AB3;
		end
	endgenerate
	localparam [1:0] XFER_STOP = 2'd0;
	localparam [1:0] XFER_RX = 2'd1;
	localparam [1:0] XFER_TX = 2'd2;
	localparam [1:0] XFER_BOTH = 2'd3;
	reg sd_enabled;
	reg [7:0] clk_div;
	reg cs_assert;
	reg [1:0] xfer_mode;
	reg [12:0] rx_rem_bytes;
	reg cd_changed;
	reg [15:0] int_ena;
	assign spisd_cs_n = ~cs_assert;
	(* no_rw_check *) (* ram_style = "block" *) reg [7:0] tx_mem_e [0:2047];
	(* no_rw_check *) (* ram_style = "block" *) reg [7:0] tx_mem_o [0:2047];
	reg [5:0] tx_wptr;
	reg [5:0] tx_rptr;
	reg [6:0] tx_count;
	(* no_rw_check *) (* ram_style = "block" *) reg [7:0] rx_mem_e [0:2047];
	(* no_rw_check *) (* ram_style = "block" *) reg [7:0] rx_mem_o [0:2047];
	reg [5:0] rx_wptr;
	reg [5:0] rx_rptr;
	reg [6:0] rx_count;
	reg [1:0] sh_state;
	reg [7:0] sh_reg;
	reg [2:0] sh_bit_idx;
	reg [7:0] sh_div_cnt;
	reg [1:0] sh_lat_mode;
	wire spi_busy = sh_state != 2'd0;
	wire rx_empty = rx_count == 7'd0;
	wire rx_ge2 = rx_count >= 7'd2;
	wire rx_ge16 = rx_count >= 7'd16;
	wire tx_empty = tx_count == 7'd0;
	wire tx_full = tx_count >= 7'd33;
	wire tx_lt16 = tx_count < 7'd16;
	wire [15:0] int_req_w = {15'd0, cd_changed};
	wire [15:0] int_act_w = int_req_w & int_ena;
	wire [15:0] status_w = {9'd0, spi_busy, tx_lt16, rx_ge16, tx_full, tx_empty, rx_ge2, rx_empty};
	wire ds_valid = !req_uds_n || !req_lds_n;
	wire is_data_reg = req_addr_lo16[4];
	wire is_word_acc = !req_uds_n && !req_lds_n;
	wire is_even_b = !req_uds_n && req_lds_n;
	reg rd_rom_wait;
	// Next-cycle read pointer prefetch for 0-cycle-latency DP16KD EBRs
	wire tx_pop_fire = !reset && (sh_state == 2'd0)
	                   && !(((req_valid && req_write) && !is_data_reg) && (req_addr_lo16[3:1] == 3'd4))
	                   && (((xfer_mode == XFER_TX) && (tx_count != 7'd0))
	                       || ((xfer_mode == XFER_BOTH) && (tx_count != 7'd0) && (rx_count < 7'd63)));
	wire [4:0] nxt_tx_ridx = tx_rptr[5:1];
    wire rx_rd_data = !reset && !rd_rom_wait && req_valid && !req_write && sd_enabled && is_data_reg;
	wire [1:0] rx_pop_step = !rx_rd_data ? 2'd0 :
	                         is_word_acc ? ((rx_count >= 7'd2) ? 2'd2 : ((rx_count == 7'd1) ? 2'd1 : 2'd0)) :
	                                       ((rx_count >= 7'd1) ? 2'd1 : 2'd0);
	wire [4:0] rx_row = rx_rptr[5:1];
    wire [4:0] rx_plus_one = rx_row + 5'd1;
    wire [4:0] rx_plus_two = rx_row + 5'd2;
    wire [4:0] nxt_rx_e_ridx = reset ? 5'd0 :
        (rx_rptr[0] && rx_pop_step[1]) ? rx_plus_two :
        (rx_rptr[0] || (|rx_pop_step)) ? rx_plus_one : rx_row;
    wire [4:0] nxt_rx_o_ridx = reset ? 5'd0 :
        (rx_pop_step[1] || (rx_rptr[0] && rx_pop_step[0])) ? rx_plus_one : rx_row;
`ifndef SYNTHESIS
    wire [5:0] reference_ptr = reset ? 0 : rx_rptr + rx_pop_step;
    always @(posedge clk)
        if (nxt_rx_o_ridx !== reference_ptr[5:1] ||
            nxt_rx_e_ridx !== (reference_ptr[5:1] + {4'd0, reference_ptr[0]}))
            $fatal(1, "SPI receive pointer mismatch");
`endif
    wire [4:0] tx_e_widx  = tx_wptr[0] ? (tx_wptr[5:1] + 5'd1) : tx_wptr[5:1];
	wire [4:0] tx_o_widx  = tx_wptr[5:1];
	wire       tx_do_wr_w = !reset && !rd_rom_wait && req_valid && req_write && ds_valid && is_data_reg && is_word_acc && (tx_count <= 7'd62);
	wire       tx_do_wr_b = !reset && !rd_rom_wait && req_valid && req_write && ds_valid && is_data_reg && !is_word_acc && (tx_count <= 7'd63);
	wire [7:0] tx_b_val   = is_even_b ? req_wdata[15:8] : req_wdata[7:0];
	wire       tx_we_e    = tx_do_wr_w || (tx_do_wr_b && !tx_wptr[0]);
	wire       tx_we_o    = tx_do_wr_w || (tx_do_wr_b &&  tx_wptr[0]);
	wire [7:0] tx_wd_e    = tx_do_wr_w ? (tx_wptr[0] ? req_wdata[7:0]  : req_wdata[15:8]) : tx_b_val;
	wire [7:0] tx_wd_o    = tx_do_wr_w ? (tx_wptr[0] ? req_wdata[15:8] : req_wdata[7:0])  : tx_b_val;
	wire       rx_wr_fire = !reset && (sh_state == 2'd1) && (sh_div_cnt == clk_div) && spisd_clk
	                        && (sh_bit_idx == 3'd7) && ((sh_lat_mode == XFER_RX) || (sh_lat_mode == XFER_BOTH));
	wire [7:0] rx_wr_byte = {sh_reg[6:0], miso_s};
	wire       rx_we_e    = rx_wr_fire && !rx_wptr[0];
	wire       rx_we_o    = rx_wr_fire &&  rx_wptr[0];
	wire [4:0] rx_widx    = rx_wptr[5:1];
	reg [7:0] tx_e_q, tx_o_q;
	
	reg  [7:0] rx_e_q, rx_o_q, rx_e_byp_d, rx_o_byp_d;
	reg        rx_e_byp_v, rx_o_byp_v;
	always @(posedge clk) begin
		if (tx_we_e) tx_mem_e[{6'd0, tx_e_widx}] <= tx_wd_e;
		if (tx_we_o) tx_mem_o[{6'd0, tx_o_widx}] <= tx_wd_o;
		tx_e_q     <= tx_mem_e[{6'd0, nxt_tx_ridx}];
		tx_o_q     <= tx_mem_o[{6'd0, nxt_tx_ridx}];
		if (rx_we_e) rx_mem_e[{6'd0, rx_widx}] <= rx_wr_byte;
		if (rx_we_o) rx_mem_o[{6'd0, rx_widx}] <= rx_wr_byte;
		rx_e_q     <= rx_mem_e[{6'd0, nxt_rx_e_ridx}];
		rx_o_q     <= rx_mem_o[{6'd0, nxt_rx_o_ridx}];
		rx_e_byp_v <= rx_we_e && (rx_widx == nxt_rx_e_ridx);
		rx_e_byp_d <= rx_wr_byte;
		rx_o_byp_v <= rx_we_o && (rx_widx == nxt_rx_o_ridx);
		rx_o_byp_d <= rx_wr_byte;
	end
	wire [7:0] rx_e_val  = rx_e_byp_v ? rx_e_byp_d : rx_e_q;
	wire [7:0] rx_o_val  = rx_o_byp_v ? rx_o_byp_d : rx_o_q;
	wire [7:0] rx_head0  = (rx_count >= 7'd1) ? (rx_rptr[0] ? rx_o_val : rx_e_val) : 8'hff;
	wire [7:0] rx_head1  = (rx_count >= 7'd2) ? (rx_rptr[0] ? rx_e_val : rx_o_val) : 8'hff;
	// An empty FIFO can transmit on the cycle after the write.
    // Forward that first byte and hold it through the EBR collision.
    // Consecutive pops are at least 17 clocks apart even at divider 0.
    reg [7:0] tx_rbyte;
    reg was_empty;
    always @(posedge clk) begin
        was_empty <= tx_empty;
        if (tx_empty)
            tx_rbyte <= !req_uds_n ? req_wdata[15:8] : req_wdata[7:0];
        else if (!was_empty)
            tx_rbyte <= tx_rptr[0] ? tx_o_q : tx_e_q;
    end
    reg [6:0] tx_push_n;
	reg tx_pop_n;
	reg rx_push_n;
	reg [6:0] rx_pop_n;
	reg [7:0] next_sr;
	always @(posedge clk)
		if (reset) begin
			sd_enabled <= 1'b0;
			clk_div <= 8'd255;
			cs_assert <= 1'b0;
			xfer_mode <= XFER_STOP;
			rx_rem_bytes <= 13'd0;
			cd_changed <= 1'b0;
			int_ena <= 16'd0;
			tx_wptr <= 6'd0;
			tx_rptr <= 6'd0;
			tx_count <= 7'd0;
			rx_wptr <= 6'd0;
			rx_rptr <= 6'd0;
			rx_count <= 7'd0;
			sh_state <= 2'd0;
			sh_reg <= 8'hff;
			sh_bit_idx <= 3'd0;
			sh_div_cnt <= 8'd0;
			sh_lat_mode <= XFER_STOP;
			spisd_clk <= 1'b0;
			spisd_mosi <= 1'b1;
			rd_rom_wait <= 1'b0;
			resp_valid <= 1'b0;
			resp_rdata <= 16'd0;
		end
		else begin
			tx_push_n = 7'd0;
			tx_pop_n = 1'b0;
			rx_push_n = 1'b0;
			rx_pop_n = 7'd0;
			resp_valid <= 1'b0;
			if (rd_rom_wait) begin
				rd_rom_wait <= 1'b0;
				resp_valid <= 1'b1;
				resp_rdata <= {boot_rom_q, boot_rom_q};
			end
			else if (req_valid) begin
				if (req_write && ds_valid) begin
					sd_enabled <= 1'b1;
					resp_valid <= 1'b1;
					resp_rdata <= 16'd0;
					if (is_data_reg) begin
						if (is_word_acc) begin
							if (tx_count <= 7'd62) begin
								tx_wptr <= tx_wptr + 6'd2;
								tx_push_n = 7'd2;
							end
						end
						else if (tx_count <= 7'd63) begin
							tx_wptr <= tx_wptr + 6'd1;
							tx_push_n = 7'd1;
						end
					end
					else
						case (req_addr_lo16[3:1])
							3'd0: clk_div <= req_wdata[7:0];
							3'd1: cs_assert <= req_wdata[0];
							3'd4: begin
								xfer_mode <= req_wdata[15:14];
								rx_rem_bytes <= req_wdata[12:0];
							end
							3'd5:
								if (req_wdata[0])
									cd_changed <= 1'b0;
							3'd6: int_ena <= req_wdata;
							default:
								;
						endcase
				end
				else if (!req_write) begin
					if (!sd_enabled)
						rd_rom_wait <= 1'b1;
					else begin
						resp_valid <= 1'b1;
						if (is_data_reg) begin
							if (is_word_acc) begin
								resp_rdata <= {rx_head0, rx_head1};
								if (rx_count >= 7'd2) begin
									rx_rptr <= rx_rptr + 6'd2;
									rx_pop_n = 7'd2;
								end
								else if (rx_count == 7'd1) begin
									rx_rptr <= rx_rptr + 6'd1;
									rx_pop_n = 7'd1;
								end
							end
							else begin
								resp_rdata <= {rx_head0, rx_head0};
								if (rx_count >= 7'd1) begin
									rx_rptr <= rx_rptr + 6'd1;
									rx_pop_n = 7'd1;
								end
							end
						end
						else
							case (req_addr_lo16[3:1])
								3'd0: resp_rdata <= {8'd0, clk_div};
								3'd1: resp_rdata <= {15'd0, cs_assert};
								3'd2: resp_rdata <= 16'h0001;
								3'd3: resp_rdata <= status_w;
								3'd4: resp_rdata <= 16'h0000;
								3'd5: resp_rdata <= int_req_w;
								3'd6: resp_rdata <= int_ena;
								3'd7: resp_rdata <= int_act_w;
							endcase
					end
				end
				else begin
					resp_valid <= 1'b1;
					resp_rdata <= 16'd0;
				end
			end
			case (sh_state)
				2'd0: begin
					spisd_clk <= 1'b0;
					spisd_mosi <= 1'b1;
					sh_div_cnt <= 8'd0;
					sh_bit_idx <= 3'd0;
					if (!(((req_valid && req_write) && !is_data_reg) && (req_addr_lo16[3:1] == 3'd4)))
						case (xfer_mode)
							XFER_RX:
								if ((rx_rem_bytes != 13'd0) && (rx_count < 7'd63)) begin
									sh_reg <= 8'hff;
									spisd_mosi <= 1'b1;
									sh_lat_mode <= XFER_RX;
									sh_state <= 2'd1;
								end
							XFER_TX:
								if (tx_count != 7'd0) begin
									sh_reg <= tx_rbyte;
									spisd_mosi <= tx_rbyte[7];
									tx_rptr <= tx_rptr + 6'd1;
									tx_pop_n = 1'b1;
									sh_lat_mode <= XFER_TX;
									sh_state <= 2'd1;
								end
							XFER_BOTH:
								if ((tx_count != 7'd0) && (rx_count < 7'd63)) begin
									sh_reg <= tx_rbyte;
									spisd_mosi <= tx_rbyte[7];
									tx_rptr <= tx_rptr + 6'd1;
									tx_pop_n = 1'b1;
									sh_lat_mode <= XFER_BOTH;
									sh_state <= 2'd1;
								end
							default:
								;
						endcase
				end
				2'd1:
					if (sh_div_cnt == clk_div) begin
						sh_div_cnt <= 8'd0;
						if (!spisd_clk)
							spisd_clk <= 1'b1;
						else begin
							next_sr = {sh_reg[6:0], miso_s};
							spisd_clk <= 1'b0;
							sh_reg <= next_sr;
							if (sh_bit_idx == 3'd7) begin
								spisd_mosi <= 1'b1;
								sh_bit_idx <= 3'd0;
								sh_state <= 2'd0;
								if ((sh_lat_mode == XFER_RX) || (sh_lat_mode == XFER_BOTH)) begin
									rx_wptr <= rx_wptr + 6'd1;
									rx_push_n = 1'b1;
									if (sh_lat_mode == XFER_RX)
										rx_rem_bytes <= rx_rem_bytes - 13'd1;
								end
							end
							else begin
								spisd_mosi <= next_sr[7];
								sh_bit_idx <= sh_bit_idx + 3'd1;
							end
						end
					end
					else
						sh_div_cnt <= sh_div_cnt + 8'd1;
				default: sh_state <= 2'd0;
			endcase
			tx_count <= (tx_count + tx_push_n) - {6'd0, tx_pop_n};
			rx_count <= (rx_count + {6'd0, rx_push_n}) - rx_pop_n;
		end
endmodule
