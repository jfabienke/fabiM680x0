`timescale 1ns/1ps
// Top-level wrapper for SingleStepTests / WinUAE differential testing
// of cpu68ec030 (zero changes to RTL).
module tb_sst_top (
    input  wire        clk,
    input  wire        cpu_reset_n,
    input  wire        compat_68000_frame,
    // Bus interface
    output wire        req_valid,
    input  wire        req_ready,
    output wire        req_write,
    output wire        req_rmw,
    output wire [1:0]  req_size,
    output wire [31:0] req_addr,
    output wire [31:0] req_wdata,
    output wire [2:0]  req_fc,
    input  wire        resp_valid,
    input  wire [31:0] resp_rdata,
    input  wire        resp_berr,
    input  wire        resp_tas_trap,
    // Architectural state observation
    output wire [6:0]  obs_state,
    output wire [31:0] obs_pc,
    output wire [15:0] obs_sr,
    output wire [31:0] obs_usp,
    output wire [31:0] obs_isp,
    output wire        obs_halted,
    output wire        obs_dbf,
    output wire [31:0] obs_d0,
    output wire [31:0] obs_d1,
    output wire [31:0] obs_d2,
    output wire [31:0] obs_d3,
    output wire [31:0] obs_d4,
    output wire [31:0] obs_d5,
    output wire [31:0] obs_d6,
    output wire [31:0] obs_d7,
    output wire [31:0] obs_a0,
    output wire [31:0] obs_a1,
    output wire [31:0] obs_a2,
    output wire [31:0] obs_a3,
    output wire [31:0] obs_a4,
    output wire [31:0] obs_a5,
    output wire [31:0] obs_a6
);
    wire [2:0]  req_iack_level;
    wire        cpu_reset_instr;
    wire [31:0] cacr_o, caar_o, if_pc_o, if_hit_pc_o, dbg_pc_o;
    wire        ic_clr_all, ic_clr_ent, dc_clr_all, dc_clr_ent;
    wire        if_hit_consume_o, req_valid_nxt_o, ext_hit_o;
    wire [8:0]  if_set_nxt_o, req_set_nxt_o;

    cpu68ec030 #(.RESET_OP_WAIT_CYCLES(1)) u_cpu (
        .clk                  (clk),
        .cpu_reset_n          (cpu_reset_n),
        .slave_reset_i        (1'b0),
        .compat_68000_frame   (compat_68000_frame),
        .cpu_ipl_level        (3'd0),
        .req_valid            (req_valid),
        .req_ready            (req_ready),
        .req_write            (req_write),
        .req_rmw              (req_rmw),
        .req_size             (req_size),
        .req_addr             (req_addr),
        .req_wdata            (req_wdata),
        .req_fc               (req_fc),
        .req_iack_level       (req_iack_level),
        .resp_valid           (resp_valid),
        .resp_rdata           (resp_rdata),
        .resp_berr            (resp_berr),
        .resp_tas_trap        (resp_tas_trap),
        .resp_iack_vector     (8'h00),
        .cpu_double_bus_fault (obs_dbf),
        .cpu_reset_instr      (cpu_reset_instr),
        .halted_o             (obs_halted),
        .cacr_o               (cacr_o),
        .caar_o               (caar_o),
        .icache_clear_all     (ic_clr_all),
        .icache_clear_entry   (ic_clr_ent),
        .dcache_clear_all     (dc_clr_all),
        .dcache_clear_entry   (dc_clr_ent),
        .if_pc_o              (if_pc_o),
        .if_w_hit_i           (1'b0),
        .if_l_hit_i           (1'b0),
        .if_word_i            (16'd0),
        .if_long_i            (67'd0),
        .if_hit_consume_o     (if_hit_consume_o),
        .if_hit_pc_o          (if_hit_pc_o),
        .dlb_fast_hit_i       (1'b0),
        .dlb_fast_rdata_i     (32'd0),
        .if_set_nxt_o         (if_set_nxt_o),
        .req_set_nxt_o        (req_set_nxt_o),
        .req_valid_nxt_o      (req_valid_nxt_o),
        .ext_hit_o            (ext_hit_o),
        .dbg_pc_o             (dbg_pc_o)
    );

    assign obs_state = u_cpu.state;
    assign obs_pc    = u_cpu.pc;
    assign obs_sr    = u_cpu.sr_word;
    assign obs_usp   = u_cpu.usp;
    assign obs_isp   = u_cpu.isp;

    // Include any in-flight write-back on u_rf (we_q/be_q/waddr_q/wdata_q) so
    // architectural registers are exact on the very first cycle of S_DECODE!
    function [31:0] rf_obs(input [3:0] idx);
        reg [31:0] base;
        begin
            base = u_cpu.u_rf.u_pa.mem[idx];
            if (u_cpu.u_rf.we_q && (u_cpu.u_rf.waddr_q == idx)) begin
                if (u_cpu.u_rf.be_q[0]) base[7:0]   = u_cpu.u_rf.wdata_q[7:0];
                if (u_cpu.u_rf.be_q[1]) base[15:8]  = u_cpu.u_rf.wdata_q[15:8];
                if (u_cpu.u_rf.be_q[2]) base[31:16] = u_cpu.u_rf.wdata_q[31:16];
            end
            rf_obs = base;
        end
    endfunction

    assign obs_d0 = rf_obs(4'd0);
    assign obs_d1 = rf_obs(4'd1);
    assign obs_d2 = rf_obs(4'd2);
    assign obs_d3 = rf_obs(4'd3);
    assign obs_d4 = rf_obs(4'd4);
    assign obs_d5 = rf_obs(4'd5);
    assign obs_d6 = rf_obs(4'd6);
    assign obs_d7 = rf_obs(4'd7);
    assign obs_a0 = rf_obs(4'd8);
    assign obs_a1 = rf_obs(4'd9);
    assign obs_a2 = rf_obs(4'd10);
    assign obs_a3 = rf_obs(4'd11);
    assign obs_a4 = rf_obs(4'd12);
    assign obs_a5 = rf_obs(4'd13);
    assign obs_a6 = rf_obs(4'd14);
endmodule
