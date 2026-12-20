module clk_heartbeat (
	clk_7m_revc,
	clk_12x_revc,
	clk_i,
	led,
	lock,
	phase_err,
	ratio
);
	parameter signed [31:0] RATIO_MIN = 11;
	parameter signed [31:0] RATIO_MAX = 13;
	parameter signed [31:0] LOCK_CYCLES = 6250000;
	parameter signed [31:0] BLINK_HALF = 12500000;
	input wire clk_7m_revc;
	input wire clk_12x_revc;
	input wire clk_i;
	output wire led;
	output wire lock;
	output wire phase_err;
	output wire [7:0] ratio;
	reg [7:0] rise_cnt = 1'sb0;
	reg [7:0] rise_gray = 1'sb0;
	reg [7:0] gray_meta = 1'sb0;
	reg [7:0] gray_sync = 1'sb0;
	reg [7:0] gray_sync_d = 1'sb0;
	reg [7:0] captured = 1'sb0;
	reg arm = 1'b0;
	function automatic [7:0] bin2gray;
		input reg [7:0] b;
		bin2gray = b ^ (b >> 1);
	endfunction
	function automatic [7:0] gray2bin;
		input reg [7:0] g;
		reg [7:0] b;
		begin
			b[7] = g[7];
			begin : sv2v_autoblock_1
				reg signed [31:0] i;
				for (i = 6; i >= 0; i = i - 1)
					b[i] = b[i + 1] ^ g[i];
			end
			gray2bin = b;
		end
	endfunction
	always @(posedge clk_12x_revc) begin
		rise_cnt <= rise_cnt + 8'd1;
		rise_gray <= bin2gray(rise_cnt + 8'd1);
	end
	always @(posedge clk_7m_revc) begin
		gray_meta <= rise_gray;
		gray_sync <= gray_meta;
		gray_sync_d <= gray_sync;
		if (!arm) begin
			arm <= 1'b1;
			captured <= 1'sb0;
		end
		else
			captured <= gray2bin(gray_sync) - gray2bin(gray_sync_d);
	end
	assign ratio = captured;
	wire in_range;
	assign in_range = (captured >= RATIO_MIN[7:0]) && (captured <= RATIO_MAX[7:0]);
	reg in_range_m = 1'b0;
	reg in_range_s = 1'b0;
	reg [7:0] ratio_m = 1'sb0;
	reg [7:0] ratio_s = 1'sb0;
	always @(posedge clk_i) begin
		in_range_m <= in_range;
		in_range_s <= in_range_m;
		ratio_m <= captured;
		ratio_s <= ratio_m;
	end
	reg [31:0] lock_cnt = 1'sb0;
	reg locked_q = 1'b0;
	always @(posedge clk_i)
		if (!in_range_s) begin
			lock_cnt <= 1'sb0;
			locked_q <= 1'b0;
		end
		else if (!locked_q) begin
			if (lock_cnt == (LOCK_CYCLES[31:0] - 32'd1))
				locked_q <= 1'b1;
			else
				lock_cnt <= lock_cnt + 32'd1;
		end
	assign lock = locked_q;
	reg phase_err_q = 1'b0;
	always @(posedge clk_i)
		if (locked_q && in_range_s)
			phase_err_q <= 1'b0;
		else if (!in_range_s && (lock_cnt != {32 {1'sb0}}))
			phase_err_q <= 1'b1;
	assign phase_err = phase_err_q;
	reg [31:0] blink_cnt = 1'sb0;
	reg blink_q = 1'b0;
	always @(posedge clk_i)
		if (!locked_q) begin
			blink_cnt <= 1'sb0;
			blink_q <= 1'b0;
		end
		else if (blink_cnt == (BLINK_HALF[31:0] - 32'd1)) begin
			blink_cnt <= 1'sb0;
			blink_q <= ~blink_q;
		end
		else
			blink_cnt <= blink_cnt + 32'd1;
	assign led = (locked_q ? ~blink_q : 1'b0);
	(* syn_keep = 1 *) reg [7:0] ratio_keep;
	always @(posedge clk_i) ratio_keep <= ratio_s;
endmodule
