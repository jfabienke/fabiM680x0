module mxrt_personality (
    input  wire        clk,
    input  wire        cpu_clk,
    input  wire        rst_n,
    input  wire [15:0] raddr_a,
    output wire [31:0] rdata_a,
    input  wire [15:0] raddr_b,
    output wire [31:0] rdata_b,
    input  wire        we,
    input  wire [15:0] waddr,
    input  wire [31:0] wdata,
    output wire        quiesced
);
    assign quiesced = 1'b1;
    wire rst = ~rst_n;

    wire is_clear = we && (waddr == 16'h040C);
    wire is_db    = we && (waddr[15:12] == 4'h9) && (waddr[1:0] == 2'b00);
    wire db_s0    = is_db && (waddr[11:2] == 10'd0); // 0x9000: run, boot_mode, view, psel
    wire db_s1    = is_db && (waddr[11:2] == 10'd1); // 0x9004: set host_addr[14:0]
    wire db_s2    = is_db && (waddr[11:2] == 10'd2); // 0x9008: write word + auto-inc
    wire db_s3    = is_db && (waddr[11:2] == 10'd3); // 0x900C: read word  + auto-inc

    reg [31:0] write_count;
    reg [31:0] last_slot_inv;
    reg        run;
    reg        boot_mode;
    reg [3:0]  view;
    reg [4:0]  psel;

    reg [14:0] host_addr;
    reg [14:0] host_req_addr;
    reg [31:0] host_req_wdata;
    reg        host_req_wr;
    reg        host_req_tog;

    always @(posedge clk) begin
        if (rst || is_clear) begin
            write_count    <= 32'd0;
            last_slot_inv  <= 32'd0;
            run            <= 1'b0;
            boot_mode      <= 1'b0;
            view           <= 4'd0;
            psel           <= 5'd0;
            host_addr      <= 15'd0;
            host_req_addr  <= 15'd0;
            host_req_wdata <= 32'd0;
            host_req_wr    <= 1'b0;
            host_req_tog   <= 1'b0;
        end else if (is_db) begin
            write_count   <= write_count + 32'd1;
            last_slot_inv <= ~{22'd0, waddr[11:2]};
            if (db_s0) begin
                run       <= wdata[0];
                boot_mode <= wdata[1];
                view      <= wdata[7:4];
                psel      <= wdata[12:8];
            end else if (db_s1) begin
                host_addr <= wdata[14:0];
            end else if (db_s2) begin
                host_req_addr  <= host_addr;
                host_req_wdata <= wdata;
                host_req_wr    <= 1'b1;
                host_req_tog   <= ~host_req_tog;
                host_addr      <= host_addr + 15'd1;
            end else if (db_s3) begin
                host_req_addr  <= host_addr;
                host_req_wr    <= 1'b0;
                host_req_tog   <= ~host_req_tog;
                host_addr      <= host_addr + 15'd1;
            end
        end
    end
    wire [31:0] last_slot = ~last_slot_inv;

    reg [1:0] por_sync;
    always @(posedge cpu_clk or negedge rst_n) begin
        if (!rst_n) por_sync <= 2'b00;
        else        por_sync <= {por_sync[0], 1'b1};
    end
    wire por_rst_n = por_sync[1];

    wire hold_rst = !(rst_n && run);
    reg [1:0] cr_sync;
    always @(posedge cpu_clk or posedge hold_rst) begin
        if (hold_rst) cr_sync <= 2'b00;
        else          cr_sync <= {cr_sync[0], 1'b1};
    end
    wire core_rst_n = cr_sync[1];

    wire        host_ack_tog;
    wire [31:0] host_rdata;
    reg  [1:0]  cr_mon;
    reg  [1:0]  ack_mon;
    always @(posedge clk) begin
        if (rst) begin
            cr_mon  <= 2'b00;
            ack_mon <= 2'b00;
        end else begin
            cr_mon  <= {cr_mon[0], core_rst_n};
            ack_mon <= {ack_mon[0], host_ack_tog};
        end
    end
    wire host_busy = (host_req_tog != ack_mon[1]);

    // Live hardware frequency meter
    reg [3:0] cpu_div = 4'd0;
    always @(posedge cpu_clk) cpu_div <= cpu_div + 4'd1;

    reg [2:0]  div_s;
    reg [19:0] win_cnt, acc_cnt, meas_cnt;
    reg [31:0] win_seq;
    always @(posedge clk) begin
        if (rst) begin
            div_s <= 3'd0; win_cnt <= 20'd0; acc_cnt <= 20'd0; meas_cnt <= 20'd0; win_seq <= 32'd0;
        end else begin
            div_s <= {div_s[1:0], cpu_div[3]};
            win_cnt <= win_cnt + 20'd1;
            if (win_cnt == 20'hFFFFF) begin
                meas_cnt <= acc_cnt;
                acc_cnt  <= 20'd0;
                win_seq  <= win_seq + 32'd1;
            end else if (div_s[1] && !div_s[2]) begin
                acc_cnt <= acc_cnt + 20'd1;
            end
        end
    end

    wire [31:0] view_data;
    fabim68k_u50_sys u_sys (
        .clk            (cpu_clk),
        .ext_por_n      (por_rst_n),
        .cpu_reset_n    (core_rst_n),
        .boot_mode      (boot_mode),
        .view           (view),
        .view_data      (view_data),
        .host_req_tog   (host_req_tog),
        .host_req_wr    (host_req_wr),
        .host_req_addr  (host_req_addr),
        .host_req_wdata (host_req_wdata),
        .host_ack_tog   (host_ack_tog),
        .host_rdata     (host_rdata)
    );

    function [31:0] read_word;
        input [15:0] a;
        input [31:0] wc, ls;
        input        r_run, r_bmode;
        input [3:0]  r_view;
        input [4:0]  r_psel;
        input [19:0] f_cnt;
        input [31:0] f_seq;
        input [31:0] v_data;
        input        cr_ok, h_busy;
        input [31:0] h_rdata;
        begin
            case (a)
                16'h0000: read_word = 32'h5452584D;
                16'h0008: read_word = 32'h00300020;
                16'h000C: read_word = 32'h00000001;
                16'h0010: read_word = 32'h00000040;
                16'h0018: read_word = 32'hAA19E84E;
                16'h0040: read_word = 32'h00000002;
                16'h0048: read_word = 32'h00000400;
                16'h0050: read_word = 32'h00000040;
                16'h0058: read_word = 32'h00009000;
                16'h0068: read_word = 32'h00000001;
                16'h0400: read_word = 32'h424F5250;
                16'h0404: read_word = wc;
                16'h0408: read_word = ls;
                16'h0500: read_word = 32'h6803_0001;
                16'h0504: read_word = {19'd0, r_psel, r_view, 2'd0, r_bmode, r_run};
                16'h0508: read_word = {12'd0, f_cnt};
                16'h050C: read_word = f_seq;
                16'h0510: read_word = v_data;
                16'h0514: read_word = {29'd0, h_busy, cr_ok, r_run};
                16'h0518: read_word = h_rdata;
                default:  read_word = 32'h0;
            endcase
        end
    endfunction

    assign rdata_a = read_word(raddr_a, write_count, last_slot, run, boot_mode, view, psel, meas_cnt, win_seq, view_data, cr_mon[1], host_busy, host_rdata);
    assign rdata_b = read_word(raddr_b, write_count, last_slot, run, boot_mode, view, psel, meas_cnt, win_seq, view_data, cr_mon[1], host_busy, host_rdata);
endmodule
