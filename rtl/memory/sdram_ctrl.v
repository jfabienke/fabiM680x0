module sdram_ctrl (
	clk,
	ext_por_n,
	init_done,
	refresh_cnt,
	req_valid,
	req_ready,
	req_write,
	req_burst4,
	req_addr,
	req_ben,
	req_wdata,
	resp_valid,
	resp_rdata,
	resp_rdata_lo,
	sdram_cke,
	sdram_cs_n,
	sdram_ras_n,
	sdram_cas_n,
	sdram_we_n,
	sdram_ba,
	sdram_a,
	sdram_dqm,
	sdram_dq_in,
	sdram_dq_out,
	sdram_dq_oe
);
	parameter [31:0] CLK_HZ = 85909090;
	parameter [31:0] INIT_WAIT_CYCLES = (CLK_HZ / 5000) + 16;
	parameter [31:0] INIT_REF_COUNT = 8;
	parameter [31:0] CAS_LATENCY = 3;
	parameter [31:0] T_RCD_CYCLES = 2;
	parameter [31:0] T_RP_CYCLES = 2;
	parameter [31:0] T_RAS_CYCLES = 5;
	parameter [31:0] T_RC_CYCLES = 6;
	parameter [31:0] T_RFC_CYCLES = 6;
	parameter [31:0] T_WR_CYCLES = 2;
	parameter [31:0] T_MRD_CYCLES = 2;
	parameter [31:0] T_REFI_CYCLES = 620;
	parameter [31:0] REF_MAX_DEFER = 64;
	input wire clk;
	input wire ext_por_n;
	output reg init_done;
	output reg [31:0] refresh_cnt;
	input wire req_valid;
	output wire req_ready;
	input wire req_write;
	input wire req_burst4;
	input wire [24:0] req_addr;
	input wire [3:0] req_ben;
	input wire [31:0] req_wdata;
	output reg resp_valid;
	output reg [31:0] resp_rdata;
	output reg [31:0] resp_rdata_lo;
	output reg sdram_cke;
	output wire sdram_cs_n;
	output wire sdram_ras_n;
	output wire sdram_cas_n;
	output wire sdram_we_n;
	output reg [1:0] sdram_ba;
	output reg [12:0] sdram_a;
	output reg [1:0] sdram_dqm;
	input wire [15:0] sdram_dq_in;
	output reg [15:0] sdram_dq_out;
	output reg sdram_dq_oe;
	localparam [3:0] CMD_NOP = 4'b0111;
	localparam [3:0] CMD_ACTIVE = 4'b0011;
	localparam [3:0] CMD_READ = 4'b0101;
	localparam [3:0] CMD_WRITE = 4'b0100;
	localparam [3:0] CMD_PRECHG = 4'b0010;
	localparam [3:0] CMD_REFRESH = 4'b0001;
	localparam [3:0] CMD_LOADMODE = 4'b0000;
	localparam [12:0] MODE_REG_VAL = {6'b000100, CAS_LATENCY[2:0], 4'b0010};
	(* IO_FF = "TRUE", IOB = "TRUE" *) reg [15:0] dq_in_q = 16'h0000;
	always @(posedge clk) dq_in_q <= sdram_dq_in;
	wire [12:0] req_row = req_addr[24:12];
	wire [1:0] req_bank = req_addr[11:10];
	wire [7:0] req_col8 = req_addr[9:2];
	wire [1:0] req_ben_hi = req_ben[3:2];
	wire [15:0] req_wdata_hi = req_wdata[31:16];
	reg [4:0] state = 5'd0;
	reg [3:0] cmd_q = CMD_NOP;
	assign {sdram_cs_n, sdram_ras_n, sdram_cas_n, sdram_we_n} = cmd_q;
	reg [15:0] init_cnt = INIT_WAIT_CYCLES[15:0];
	reg [3:0] init_ref_rem = INIT_REF_COUNT[3:0];
	reg [3:0] wait_cnt = 4'd0;
	reg [3:0] wr_wait_cnt = 4'd0;
	reg [3:0] row_open = 4'b0000;
	reg [12:0] open_row [0:3];
	reg [15:0] age_ge [0:3];
	reg [11:0] ref_timer = 12'd0;
	reg refresh_due = 1'b0;
	reg [7:0] ref_defer = 8'd0;
	wire ref_urgent = ref_defer >= REF_MAX_DEFER[7:0];
	reg lat_write = 1'b0;
	reg lat_burst4 = 1'b0;
	reg [1:0] lat_bank = 2'd0;
	reg [12:0] lat_row = 13'd0;
	reg [7:0] lat_col8 = 8'd0;
	reg [31:0] lat_wdata = 32'd0;
	reg [3:0] lat_ben = 4'd0;
	wire [1:0] lat_ben_hi = lat_ben[3:2];
	wire [1:0] lat_ben_lo = lat_ben[1:0];
	wire [15:0] lat_wdata_hi = lat_wdata[31:16];
	wire [15:0] lat_wdata_lo = lat_wdata[15:0];
	reg [15:0] rdata_w0 = 16'd0;
	reg [15:0] rdata_w1 = 16'd0;
	reg [15:0] rdata_w2 = 16'd0;
	wire bank0_pre_ok = !row_open[0] || (age_ge[0][T_RAS_CYCLES[3:0]]);
	wire bank1_pre_ok = !row_open[1] || (age_ge[1][T_RAS_CYCLES[3:0]]);
	wire bank2_pre_ok = !row_open[2] || (age_ge[2][T_RAS_CYCLES[3:0]]);
	wire bank3_pre_ok = !row_open[3] || (age_ge[3][T_RAS_CYCLES[3:0]]);
	wire all_open_can_pre = (((bank0_pre_ok && bank1_pre_ok) && bank2_pre_ok) && bank3_pre_ok) && (wr_wait_cnt == 4'd0);
	// A read finishes in 15 or 16, a write in 18, refresh in 21.
    // In state 5 an unclaimed, idle slot remains available unless
    // refresh wins. A newly asserted refresh starts with zero defer.
    wire returning_idle = ((state == 15 && !lat_burst4) || state == 16 ||
                           state == 18 || state == 21) && wait_cnt == 0;
    wire staying_idle = state == 5 && (wait_cnt == 1 ||
                        (wait_cnt == 0 && !refresh_due && !req_valid));
    wire urgent_next = refresh_due && (ref_defer >= REF_MAX_DEFER[7:0] - 8'd1);
    reg ready_q = 0;
    always @(posedge clk or negedge ext_por_n)
        if (!ext_por_n) ready_q <= 0;
        else ready_q <= init_done && (returning_idle || staying_idle) && !urgent_next;
    assign req_ready = ready_q;
`ifndef SYNTHESIS
    initial if (!REF_MAX_DEFER[7:0]) $fatal(1, "Expected a positive refresh threshold");
    always @(posedge clk)
        if (ext_por_n && ready_q !== (init_done && state == 5 && wait_cnt == 0 &&
                                      !(refresh_due && ref_urgent)))
            $fatal(1, "SDRAM ready mismatch in state %0d", state);
`endif
	reg signed [31:0] b_i;
	always @(posedge clk or negedge ext_por_n)
		if (!ext_por_n) begin
			state <= 5'd0;
			init_cnt <= INIT_WAIT_CYCLES[15:0];
			init_ref_rem <= INIT_REF_COUNT[3:0];
			wait_cnt <= 4'd0;
			wr_wait_cnt <= 4'd0;
			init_done <= 1'b0;
			refresh_cnt <= 32'd0;
			ref_timer <= 12'd0;
			refresh_due <= 1'b0;
			ref_defer <= 8'd0;
			row_open <= 4'b0000;
			for (b_i = 0; b_i < 4; b_i = b_i + 1)
				begin
					open_row[b_i] <= 13'd0;
					age_ge[b_i] <= 16'hffff;
				end
			cmd_q <= CMD_NOP;
			sdram_cke <= 1'b0;
			sdram_ba <= 2'b00;
			sdram_a <= 13'd0;
			sdram_dqm <= 2'b11;
			sdram_dq_out <= 16'd0;
			sdram_dq_oe <= 1'b0;
			resp_valid <= 1'b0;
			resp_rdata <= 32'd0;
			resp_rdata_lo <= 32'd0;
			lat_write <= 1'b0;
			lat_burst4 <= 1'b0;
			lat_bank <= 2'd0;
			lat_row <= 13'd0;
			lat_col8 <= 8'd0;
			lat_wdata <= 32'd0;
			lat_ben <= 4'd0;
			rdata_w0 <= 16'd0;
			rdata_w1 <= 16'd0;
			rdata_w2 <= 16'd0;
		end
		else begin
			cmd_q <= CMD_NOP;
			sdram_dq_oe <= 1'b0;
            sdram_dq_out <= (state == 5'd5) ? req_wdata_hi :
                            (state == 5'd17) ? lat_wdata_lo : lat_wdata_hi;
			resp_valid <= 1'b0;
			for (b_i = 0; b_i < 4; b_i = b_i + 1)
				
					age_ge[b_i] <= {age_ge[b_i][14:0], 1'b1};
			if (wr_wait_cnt != 4'd0)
				wr_wait_cnt <= wr_wait_cnt - 4'd1;
			if (init_done) begin
				if ((ref_timer + 12'd1) >= T_REFI_CYCLES[11:0]) begin
					ref_timer <= 12'd0;
					refresh_due <= 1'b1;
				end
				else
					ref_timer <= ref_timer + 12'd1;
				if (refresh_due && (ref_defer != 8'hff))
					ref_defer <= ref_defer + 8'd1;
				else if (!refresh_due)
					ref_defer <= 8'd0;
			end
			case (state)
				5'd0: begin
					sdram_cke <= 1'b1;
					sdram_dqm <= 2'b11;
					if (init_cnt == 16'd0)
						state <= 5'd1;
					else
						init_cnt <= init_cnt - 16'd1;
				end
				5'd1: begin
					cmd_q <= CMD_PRECHG;
					sdram_ba <= 2'b00;
					sdram_a <= 13'h0400;
					row_open <= 4'b0000;
					init_ref_rem <= INIT_REF_COUNT[3:0];
					wait_cnt <= T_RP_CYCLES[3:0] - 4'd1;
					state <= 5'd2;
				end
				5'd2:
					if (wait_cnt != 4'd0)
						wait_cnt <= wait_cnt - 4'd1;
					else begin
						cmd_q <= CMD_REFRESH;
						wait_cnt <= T_RFC_CYCLES[3:0] - 4'd1;
						if (init_ref_rem <= 4'd1)
							state <= 5'd3;
						else
							init_ref_rem <= init_ref_rem - 4'd1;
					end
				5'd3:
					if (wait_cnt != 4'd0)
						wait_cnt <= wait_cnt - 4'd1;
					else begin
						cmd_q <= CMD_LOADMODE;
						sdram_ba <= 2'b00;
						sdram_a <= MODE_REG_VAL;
						wait_cnt <= T_MRD_CYCLES[3:0] - 4'd1;
						state <= 5'd4;
					end
				5'd4:
					if (wait_cnt != 4'd0)
						wait_cnt <= wait_cnt - 4'd1;
					else begin
						cmd_q <= CMD_REFRESH;
						refresh_cnt <= refresh_cnt + 32'd1;
						ref_timer <= 12'd0;
						wait_cnt <= T_RFC_CYCLES[3:0] - 4'd1;
						init_done <= 1'b1;
						state <= 5'd21;
					end
				5'd5: begin
					sdram_dqm <= 2'b11;
					if (wait_cnt != 4'd0)
						wait_cnt <= wait_cnt - 4'd1;
					else if (refresh_due && (!req_valid || ref_urgent)) begin
						refresh_due <= 1'b0;
						ref_defer <= 8'd0;
						if (row_open == 4'b0000) begin
							cmd_q <= CMD_REFRESH;
							refresh_cnt <= refresh_cnt + 32'd1;
							wait_cnt <= T_RFC_CYCLES[3:0] - 4'd1;
							state <= 5'd21;
						end
						else if (all_open_can_pre) begin
							cmd_q <= CMD_PRECHG;
							sdram_ba <= 2'b00;
							sdram_a <= 13'h0400;
							row_open <= 4'b0000;
							wait_cnt <= T_RP_CYCLES[3:0] - 4'd1;
							state <= 5'd20;
						end
						else
							state <= 5'd19;
					end
					else if (req_valid) begin
						lat_write <= req_write;
						lat_burst4 <= req_burst4;
						lat_bank <= req_bank;
						lat_row <= req_row;
						lat_col8 <= req_col8;
						lat_wdata <= req_wdata;
						lat_ben <= req_ben;
						if ((req_bank == 2'd0 && row_open[0] && open_row[0] == req_row) ||
                            (req_bank == 2'd1 && row_open[1] && open_row[1] == req_row) ||
                            (req_bank == 2'd2 && row_open[2] && open_row[2] == req_row) ||
                            (req_bank == 2'd3 && row_open[3] && open_row[3] == req_row)) begin
							if (!req_write) begin
								cmd_q <= CMD_READ;
								sdram_ba <= req_bank;
								sdram_a <= {4'b0000, req_col8, 1'b0};
								sdram_dqm <= 2'b00;
								state <= 5'd9;
							end
							else begin
								cmd_q <= CMD_WRITE;
								sdram_ba <= req_bank;
								sdram_a <= {4'b0000, req_col8, 1'b0};
								sdram_dqm <= ~req_ben_hi;
								
								sdram_dq_oe <= 1'b1;
								wr_wait_cnt <= T_WR_CYCLES[3:0];
								state <= 5'd17;
							end
						end
						else if (row_open[req_bank]) begin
							if ((age_ge[req_bank][T_RAS_CYCLES[3:0]]) && (wr_wait_cnt == 4'd0)) begin
								cmd_q <= CMD_PRECHG;
								sdram_ba <= req_bank;
								sdram_a <= 13'h0000;
								row_open[req_bank] <= 1'b0;
								wait_cnt <= T_RP_CYCLES[3:0] - 4'd1;
								state <= 5'd7;
							end
							else
								state <= 5'd6;
						end
						else if (age_ge[req_bank][T_RC_CYCLES[3:0]]) begin
							cmd_q <= CMD_ACTIVE;
							sdram_ba <= req_bank;
							sdram_a <= req_row;
							row_open[req_bank] <= 1'b1;
							open_row[req_bank] <= req_row;
							age_ge[req_bank] <= 16'd3;
							wait_cnt <= T_RCD_CYCLES[3:0] - 4'd1;
							state <= 5'd8;
						end
						else
							state <= 5'd7;
					end
				end
				5'd6: begin
					sdram_dqm <= 2'b11;
					if ((age_ge[lat_bank][T_RAS_CYCLES[3:0]]) && (wr_wait_cnt == 4'd0)) begin
						cmd_q <= CMD_PRECHG;
						sdram_ba <= lat_bank;
						sdram_a <= 13'h0000;
						row_open[lat_bank] <= 1'b0;
						wait_cnt <= T_RP_CYCLES[3:0] - 4'd1;
						state <= 5'd7;
					end
				end
				5'd7: begin
					sdram_dqm <= 2'b11;
					if (wait_cnt != 4'd0)
						wait_cnt <= wait_cnt - 4'd1;
					else if (age_ge[lat_bank][T_RC_CYCLES[3:0]]) begin
						cmd_q <= CMD_ACTIVE;
						sdram_ba <= lat_bank;
						sdram_a <= lat_row;
						row_open[lat_bank] <= 1'b1;
						open_row[lat_bank] <= lat_row;
						age_ge[lat_bank] <= 16'd3;
						wait_cnt <= T_RCD_CYCLES[3:0] - 4'd1;
						state <= 5'd8;
					end
				end
				5'd8: begin
					sdram_dqm <= 2'b11;
					if (wait_cnt != 4'd0)
						wait_cnt <= wait_cnt - 4'd1;
					else if (!lat_write) begin
						cmd_q <= CMD_READ;
						sdram_ba <= lat_bank;
						sdram_a <= {4'b0000, lat_col8, 1'b0};
						sdram_dqm <= 2'b00;
						state <= 5'd9;
					end
					else begin
						cmd_q <= CMD_WRITE;
						sdram_ba <= lat_bank;
						sdram_a <= {4'b0000, lat_col8, 1'b0};
						sdram_dqm <= ~lat_ben_hi;
						
						sdram_dq_oe <= 1'b1;
						wr_wait_cnt <= T_WR_CYCLES[3:0];
						state <= 5'd17;
					end
				end
				5'd9: begin
					sdram_dqm <= 2'b00;
					state <= 5'd10;
				end
				5'd10: begin
					sdram_dqm <= 2'b00;
					state <= 5'd11;
				end
				5'd11: begin
					sdram_dqm <= (lat_burst4 ? 2'b00 : 2'b11);
					state <= 5'd12;
				end
				5'd12: begin
					sdram_dqm <= (lat_burst4 ? 2'b00 : 2'b11);
					state <= 5'd13;
				end
				5'd13: begin
					rdata_w0 <= dq_in_q;
					sdram_dqm <= 2'b11;
					state <= 5'd14;
				end
				5'd14: begin
					rdata_w1 <= dq_in_q;
					sdram_dqm <= 2'b11;
					if (!lat_burst4) begin
						resp_valid <= 1'b1;
						resp_rdata <= {rdata_w0, dq_in_q};
					end
					state <= 5'd15;
				end
				5'd15: begin
					rdata_w2 <= dq_in_q;
					sdram_dqm <= 2'b11;
					if (!lat_burst4)
						state <= 5'd5;
					else
						state <= 5'd16;
				end
				5'd16: begin
					sdram_dqm <= 2'b11;
					resp_valid <= 1'b1;
					resp_rdata <= {rdata_w0, rdata_w1};
					resp_rdata_lo <= {rdata_w2, dq_in_q};
					state <= 5'd5;
				end
				5'd17: begin
					cmd_q <= CMD_WRITE;
					sdram_ba <= lat_bank;
					sdram_a <= {4'b0000, lat_col8, 1'b1};
					sdram_dqm <= ~lat_ben_lo;
					
					sdram_dq_oe <= 1'b1;
					wr_wait_cnt <= T_WR_CYCLES[3:0] - 4'd1;
					resp_valid <= 1'b1;
					state <= 5'd18;
				end
				5'd18: begin
					sdram_dqm <= 2'b11;
					state <= 5'd5;
				end
				5'd19: begin
					sdram_dqm <= 2'b11;
					if (all_open_can_pre) begin
						cmd_q <= CMD_PRECHG;
						sdram_ba <= 2'b00;
						sdram_a <= 13'h0400;
						row_open <= 4'b0000;
						wait_cnt <= T_RP_CYCLES[3:0] - 4'd1;
						state <= 5'd20;
					end
				end
				5'd20: begin
					sdram_dqm <= 2'b11;
					if (wait_cnt != 4'd0)
						wait_cnt <= wait_cnt - 4'd1;
					else begin
						cmd_q <= CMD_REFRESH;
						refresh_cnt <= refresh_cnt + 32'd1;
						wait_cnt <= T_RFC_CYCLES[3:0] - 4'd1;
						state <= 5'd21;
					end
				end
				5'd21: begin
					sdram_dqm <= 2'b11;
					if (wait_cnt != 4'd0)
						wait_cnt <= wait_cnt - 4'd1;
					else
						state <= 5'd5;
				end
				default: state <= 5'd5;
			endcase
		end
endmodule
