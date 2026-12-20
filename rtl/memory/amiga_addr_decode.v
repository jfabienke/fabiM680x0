module amiga_addr_decode (
	addr,
	is_write,
	fc,
	ovl,
	z2_fast_mb,
	z2_slot_mode,
	z2_slot_mask,
	local_rom_en,
	space,
	is_motherboard,
	is_local_fast,
	is_local_rom,
	is_unmapped_32,
	cacheable_i,
	cacheable_d,
	serialized,
	is_cia_a_pra_Sel,
	sdram_addr
);
	reg _sv2v_0;
	input wire [31:0] addr;
	input wire is_write;
	input wire [2:0] fc;
	input wire ovl;
	input wire [3:0] z2_fast_mb;
	input wire z2_slot_mode;
	input wire [7:0] z2_slot_mask;
	input wire local_rom_en;
	output reg [3:0] space;
	output reg is_motherboard;
	output reg is_local_fast;
	output reg is_local_rom;
	output reg is_unmapped_32;
	output reg cacheable_i;
	output reg cacheable_d;
	output reg serialized;
	output wire is_cia_a_pra_Sel;
	output reg [24:0] sdram_addr;
	wire [7:0] hi8;
	wire [23:0] a24;
	wire [19:0] a20;
	wire [3:0] a24_mb;
	wire [2:0] z2_mb_idx;
	reg [2:0] z2_dense_mb;
	reg in_z2_window;
	assign hi8 = addr[31:24];
	assign a24 = addr[23:0];
	assign a20 = addr[19:0];
	assign a24_mb = addr[23:20];
	assign z2_mb_idx = a24_mb[2:0] - 3'd2;
	wire [2:0] slots_below_cnt = (((((((z2_mb_idx > 3'd0) && z2_slot_mask[0] ? 3'd1 : 3'd0) + ((z2_mb_idx > 3'd1) && z2_slot_mask[1] ? 3'd1 : 3'd0)) + ((z2_mb_idx > 3'd2) && z2_slot_mask[2] ? 3'd1 : 3'd0)) + ((z2_mb_idx > 3'd3) && z2_slot_mask[3] ? 3'd1 : 3'd0)) + ((z2_mb_idx > 3'd4) && z2_slot_mask[4] ? 3'd1 : 3'd0)) + ((z2_mb_idx > 3'd5) && z2_slot_mask[5] ? 3'd1 : 3'd0)) + ((z2_mb_idx > 3'd6) && z2_slot_mask[6] ? 3'd1 : 3'd0);
	wire slot_owned = z2_slot_mask[z2_mb_idx];
	always @(*) begin
		if (_sv2v_0)
			;
		if (z2_slot_mode) begin
			in_z2_window = ((a24[23:20] >= 4'h2) && (a24[23:20] <= 4'h9)) && slot_owned;
			z2_dense_mb = slots_below_cnt;
		end
		else begin
			z2_dense_mb = z2_mb_idx;
			case (z2_fast_mb)
				4'd0: in_z2_window = 1'b0;
				4'd1: in_z2_window = (a24[23:20] == 4'h2);
				4'd2: in_z2_window = (a24[23:21] == 3'b001);
				4'd4: in_z2_window = (a24[23:20] >= 4'h2) && (a24[23:20] <= 4'h5);
				default: in_z2_window = (a24[23:20] >= 4'h2) && (a24[23:20] <= 4'h9);
			endcase
		end
	end
	assign is_cia_a_pra_Sel = ((a24[23:16] == 8'hbf) && (a24[12] == 1'b0)) && (a24[11:8] == 4'h0);
	always @(*) begin
		if (_sv2v_0)
			;
		space = 4'd10;
		is_motherboard = 1'b0;
		is_local_fast = 1'b0;
		is_local_rom = 1'b0;
		is_unmapped_32 = 1'b0;
		cacheable_i = 1'b0;
		cacheable_d = 1'b0;
		serialized = 1'b0;
		sdram_addr = 25'd0;
		if (fc == 3'b111) begin
			space = 4'd0;
			is_motherboard = 1'b1;
			serialized = 1'b1;
		end
		else if (hi8 == 8'h08) begin
			space = 4'd9;
			is_local_fast = 1'b1;
			cacheable_i = 1'b1;
			cacheable_d = 1'b1;
			sdram_addr = {1'b1, a24};
		end
		else if (((hi8 != 8'h00) && (a24[23:20] >= 4'h2)) && (a24[23:20] <= 4'h9)) begin
			space = 4'd11;
			is_unmapped_32 = 1'b1;
			serialized = 1'b1;
		end
		else if ((hi8 != 8'h00) && (hi8 >= 8'h09)) begin
			space = 4'd11;
			is_unmapped_32 = 1'b1;
			serialized = 1'b1;
		end
		else if ((a24[23:21] == 3'b000)) begin
			if ((ovl && !is_write) && ((a24[23:19] == 5'b00000))) begin
				space = 4'd7;
				is_local_rom = local_rom_en;
				is_motherboard = !local_rom_en;
				cacheable_i = 1'b1;
			end
			else begin
				space = 4'd1;
				is_motherboard = 1'b1;
			end
		end
		else if ((a24[23:20] >= 4'h2) && (a24[23:20] <= 4'h9)) begin
			if ((hi8 == 8'h00) && in_z2_window) begin
				space = 4'd2;
				is_local_fast = 1'b1;
				cacheable_i = 1'b1;
				cacheable_d = 1'b1;
				sdram_addr = {2'b00, z2_dense_mb, a20};
			end
			else begin
				space = 4'd10;
				is_motherboard = 1'b1;
			end
		end
		else if ((a24[23:16] >= 8'ha0) && (a24[23:16] <= 8'hbe)) begin
			space = 4'd10;
			is_motherboard = 1'b1;
		end
		else if ((a24[23:16] == 8'hbf)) begin
			space = 4'd3;
			is_motherboard = 1'b1;
			serialized = 1'b1;
		end
		else if ((a24[23:19] >= 5'h18) && (a24[23:19] <= 5'h1a)) begin
			space = 4'd4;
			is_motherboard = 1'b1;
		end
		else if ((a24[23:19] == 5'h1b)) begin
			space = 4'd5;
			is_motherboard = 1'b1;
			serialized = 1'b1;
		end
		else if ((a24[23:19] == 5'h1c)) begin
			space = 4'd8;
			is_motherboard = 1'b1;
		end
		else if ((a24[23:16] == 8'he8)) begin
			space = 4'd6;
			is_motherboard = 1'b1;
			serialized = 1'b1;
		end
		else if ((a24[23:19] == 5'h1f)) begin
			space = 4'd7;
			if (!is_write && local_rom_en) begin
				is_local_rom = 1'b1;
				is_motherboard = 1'b0;
			end
			else begin
				is_local_rom = 1'b0;
				is_motherboard = 1'b1;
			end
			cacheable_i = !is_write;
		end
		else begin
			space = 4'd10;
			is_motherboard = 1'b1;
		end
	end
	initial _sv2v_0 = 0;
endmodule
