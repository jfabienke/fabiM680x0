`timescale 1ns / 1ps

// Self-checking Step 4 end-to-end cold & warm boot testbench (docs/07-bring-up.md §4):
//   - Instantiates the full 115-pin Base64 Rev C top-level (fabim68k_top).
//   - Connects the timing-enforcing 32 MB IS42S16160B SDRAM model, all 5
//     SN74CBTD3861 carrier bus-switch banks, an Amiga 500 68000 socket BFM
//     (Gary, 64 KB Chip RAM, 8520 CIAs via /VPA + /VMA + E clock, custom
//     INTENA/INTREQ Level 3 VBlank IRQ, 64 KB Kickstart boot ROM with OVL),
//     and an SPI Mode 0 microSD card BFM.
//   - Boots real 68EC030 firmware from $000000/$000004 via OVL through:
//       1. Peripheral RESET ($4E70) + CIA-A OVL clear ($BFE201 / $BFE001)
//       2. Chip RAM exception vectors + minimal ExecBase (LVO -618 AddMemList)
//       3. 68EC030 persona checks (CACR=$3313, trapped MOVEC ITT0, PMMU & FPU
//          Line-F traps, atomic Fast RAM TAS vs trapped motherboard TAS)
//       4. Zorro II Autoconfig walk ($E80000) configuring Product 13 (8 MB
//          Fast RAM at $200000), Product 14 (64 KB DiagArea + stats at $E90000),
//          and Product 11 (64 KB SPI SD at $EA0000), asserting /CFGOUT low
//       5. Copying Product 14's 160-byte DiagArea to RAM and executing its
//          position-independent DiagPoint (7-point $08000000 non-aliasing probe
//          + ExecBase->AddMemList for 16 MB "turbo memory", returning D0=1)
//       6. Cross-window non-aliasing verification ($00200000..$009FFFFF vs
//          $08000000..$08FFFFFF) and 68030 code/stack execution in $08000000
//       7. Reading Product 14 +$F000..+$F006 cfgdump boot stats & $5A-keyed
//          +$F008 MapROM control word
//       8. Sending SPI SD CMD0 through Product 11 ($EA0000) and receiving R1=$01
//       9. Relocating VBR to $08001000 Fast RAM, sleeping in STOP #$2000,
//          waking on a motherboard Level 3 VBlank interrupt via socket IACK,
//          running the Fast RAM ISR, and halting cleanly on STOP #$2700
//      10. Asserting a motherboard warm /RESET (Ctrl-Amiga-Amiga) and verifying
//          uninterrupted SDRAM refresh, OVL & Autoconfig reset, and Fast RAM
//          data survival across warm reboot.

module s4_is42s16160b_model #(
    parameter int unsigned MEM_WORDS = 16777216, // Full 32 MB (16M x 16)
    parameter real T_RCD_NS       = 20.0,
    parameter real T_RP_NS        = 20.0,
    parameter real T_RAS_NS       = 45.0,
    parameter real T_RC_NS        = 65.0,
    parameter real T_RFC_NS       = 65.0,
    parameter real T_RRD_NS       = 14.0,
    parameter real T_WR_NS        = 15.0,
    parameter real T_REFI_MAX_NS  = 15600.0,
    parameter real INIT_PAUSE_NS  = 500.0
) (
    input  wire        clk,
    input  wire        cke,
    input  wire        cs_n,
    input  wire        ras_n,
    input  wire        cas_n,
    input  wire        we_n,
    input  wire [1:0]  ba,
    input  wire [12:0] a,
    input  wire [1:0]  dqm,
    inout  wire [15:0] dq
);
    localparam logic [3:0] CMD_NOP      = 4'b0111;
    localparam logic [3:0] CMD_ACTIVE   = 4'b0011;
    localparam logic [3:0] CMD_READ     = 4'b0101;
    localparam logic [3:0] CMD_WRITE    = 4'b0100;
    localparam logic [3:0] CMD_PRECHG   = 4'b0010;
    localparam logic [3:0] CMD_REFRESH  = 4'b0001;
    localparam logic [3:0] CMD_LOADMODE = 4'b0000;

    logic [15:0] mem [0:MEM_WORDS-1];
    logic        dirty_row [0:8191];

    logic [3:0]  bank_active = 4'b0000;
    logic [12:0] active_row [0:3];

    real t_cke_rise = -1.0;
    real t_act      [0:3];
    real t_pre      [0:3];
    real t_wr       [0:3];
    real t_any_act  = -1.0e9;
    real t_ref      = -1.0e9;
    real t_mrs      = -1.0e9;

    int unsigned wr_clk_age [0:3];
    int unsigned mrs_clk_age = 100;

    bit          init_pre_seen    = 1'b0;
    int unsigned init_ref_cnt     = 0;
    bit          mrs_done         = 1'b0;
    int unsigned mrs_count        = 0;
    logic [12:0] mrs_value        = 13'd0;
    int unsigned post_mrs_ref_cnt = 0;
    int unsigned timing_errors    = 0;

    logic        rd_slot_v [0:5];
    logic [15:0] rd_slot_d [0:5];
    logic [1:0]  dqm_d1     = 2'b11;
    logic [1:0]  dqm_d2     = 2'b11;
    logic [15:0] dq_out     = 16'h0000;
    logic [1:0]  dq_lane_oe = 2'b00;

    assign dq[7:0]  = dq_lane_oe[0] ? dq_out[7:0]  : 8'bz;
    assign dq[15:8] = dq_lane_oe[1] ? dq_out[15:8] : 8'bz;

    wire [3:0] cmd = cs_n ? CMD_NOP : {1'b0, ras_n, cas_n, we_n};

    function automatic logic [23:0] lin_addr(
        input logic [12:0] r,
        input logic [1:0]  b,
        input logic [8:0]  c
    );
        logic [23:0] full_a;
        begin
            full_a   = {r, b, c};
            lin_addr = full_a & (MEM_WORDS - 1);
        end
    endfunction

    task automatic flag_err(input string msg);
        begin
            timing_errors = timing_errors + 1;
            $display("ERROR [SDRAM @ %0.2f ns] %s", $realtime, msg);
        end
    endtask

    initial begin
        for (int i = 0; i < 8192; i++) dirty_row[i] = 1'b0;
        for (int b = 0; b < 4; b++) begin
            active_row[b] = 13'd0;
            t_act[b]      = -1.0e9;
            t_pre[b]      = -1.0e9;
            t_wr[b]       = -1.0e9;
            wr_clk_age[b] = 100;
        end
        for (int k = 0; k < 6; k++) begin
            rd_slot_v[k] = 1'b0;
            rd_slot_d[k] = 16'h0000;
        end
    end

    logic prev_cke = 1'b0;

    always @(posedge clk) begin
        if (cke && !prev_cke) begin
            t_cke_rise = $realtime;
        end
        if (!cke && prev_cke && mrs_done) begin
            flag_err("CKE dropped after initialization (auto-refresh interrupted!)");
        end
        prev_cke <= cke;

        if (cke) begin
            for (int b = 0; b < 4; b++) begin
                if (wr_clk_age[b] < 100) wr_clk_age[b] <= wr_clk_age[b] + 1;
            end
            if (mrs_clk_age < 100) mrs_clk_age <= mrs_clk_age + 1;

            if (rd_slot_v[0]) begin
                dq_out        <= rd_slot_d[0];
                dq_lane_oe[0] <= ~dqm_d2[0];
                dq_lane_oe[1] <= ~dqm_d2[1];
            end else begin
                dq_lane_oe <= 2'b00;
            end

            dqm_d1 <= dqm;
            dqm_d2 <= dqm_d1;

            for (int k = 0; k < 5; k++) begin
                rd_slot_v[k] <= rd_slot_v[k + 1];
                rd_slot_d[k] <= rd_slot_d[k + 1];
            end
            rd_slot_v[5] <= 1'b0;

            if (cmd != CMD_NOP) begin
                if ((t_cke_rise < 0.0) || (($realtime - t_cke_rise) < INIT_PAUSE_NS)) begin
                    flag_err("Non-NOP command issued before CKE power-up stabilization pause");
                end
                if (mrs_clk_age < 2) begin
                    flag_err("tMRD violated: command issued < 2 clocks after LOAD MODE REGISTER");
                end
            end

            case (cmd)
                CMD_NOP: ;

                CMD_PRECHG: begin
                    if (!mrs_done && a[10]) init_pre_seen = 1'b1;
                    for (int b = 0; b < 4; b++) begin
                        if (a[10] || (b[1:0] == ba)) begin
                            if (bank_active[b]) begin
                                if (($realtime - t_act[b]) < T_RAS_NS)
                                    flag_err("tRAS violated: PRECHARGE too soon after ACTIVATE");
                                if ((($realtime - t_wr[b]) < T_WR_NS) || (wr_clk_age[b] < 2))
                                    flag_err("tWR violated: PRECHARGE too soon after WRITE");
                                t_pre[b] = $realtime;
                            end
                            bank_active[b] <= 1'b0;
                        end
                    end
                end

                CMD_REFRESH: begin
                    if (bank_active != 4'b0000)
                        flag_err("AUTO REFRESH issued while one or more banks are ACTIVE");
                    for (int b = 0; b < 4; b++) begin
                        if (($realtime - t_pre[b]) < T_RP_NS)
                            flag_err("tRP violated: AUTO REFRESH too soon after PRECHARGE");
                    end
                    if (($realtime - t_ref) < T_RFC_NS)
                        flag_err("tRFC violated: back-to-back AUTO REFRESH too close");
                    if (mrs_done && (post_mrs_ref_cnt > 0) && (($realtime - t_ref) > T_REFI_MAX_NS))
                        flag_err("Refresh interval exceeded 2x tREFI");

                    t_ref = $realtime;
                    if (!mrs_done) begin
                        if (!init_pre_seen)
                            flag_err("Init AUTO REFRESH issued before PRECHARGE ALL");
                        init_ref_cnt = init_ref_cnt + 1;
                    end else begin
                        post_mrs_ref_cnt = post_mrs_ref_cnt + 1;
                    end
                end

                CMD_LOADMODE: begin
                    if (bank_active != 4'b0000)
                        flag_err("LOAD MODE REGISTER with an active bank");
                    if (($realtime - t_ref) < T_RFC_NS)
                        flag_err("tRFC violated before LOAD MODE REGISTER");
                    if (init_ref_cnt < 8)
                        flag_err("LOAD MODE REGISTER before 8 init AUTO REFRESH cycles");
                    if (ba != 2'b00)
                        flag_err("LOAD MODE REGISTER requires BA == 2'b00");
                    if (a[6:4] != 3'd3)
                        flag_err("LOAD MODE REGISTER CAS Latency must be 3");
                    if (a[2:0] != 3'b010 || a[3] != 1'b0)
                        flag_err("LOAD MODE REGISTER must select sequential BL = 4");
                    if (a[9] != 1'b1)
                        flag_err("LOAD MODE REGISTER must select M[9]=1 single-location write");

                    mrs_done    = 1'b1;
                    mrs_count   = mrs_count + 1;
                    mrs_value   = a;
                    t_mrs       = $realtime;
                    mrs_clk_age <= 1;
                end

                CMD_ACTIVE: begin
                    if (!mrs_done)
                        flag_err("ACTIVATE issued before LOAD MODE REGISTER");
                    if (bank_active[ba])
                        flag_err("ACTIVATE to an already-active bank");
                    if (($realtime - t_pre[ba]) < T_RP_NS)
                        flag_err("tRP violated: ACTIVATE too soon after PRECHARGE");
                    if (($realtime - t_act[ba]) < T_RC_NS)
                        flag_err("tRC violated: same-bank ACTIVATE to ACTIVATE too close");
                    if (($realtime - t_any_act) < T_RRD_NS)
                        flag_err("tRRD violated: cross-bank ACTIVATE to ACTIVATE too close");
                    if (($realtime - t_ref) < T_RFC_NS)
                        flag_err("tRFC violated: ACTIVATE too soon after AUTO REFRESH");

                    bank_active[ba] <= 1'b1;
                    active_row[ba]  <= a;
                    t_act[ba]       = $realtime;
                    t_any_act       = $realtime;
                end

                CMD_READ: begin
                    if (!mrs_done || !bank_active[ba])
                        flag_err("READ to an inactive bank");
                    if (($realtime - t_act[ba]) < T_RCD_NS)
                        flag_err("tRCD violated: READ too soon after ACTIVATE");
                    if (($realtime - t_ref) < T_RFC_NS)
                        flag_err("tRFC violated: READ too soon after AUTO REFRESH");

                    for (int beat = 0; beat < 4; beat++) begin
                        logic [8:0] c_b;
                        c_b = {a[8:2], a[1:0] + beat[1:0]};
                        rd_slot_v[2 + beat] <= 1'b1;
                        rd_slot_d[2 + beat] <= mem[lin_addr(active_row[ba], ba, c_b)];
                    end
                    if (a[10]) begin
                        bank_active[ba] <= 1'b0;
                        t_pre[ba]       = $realtime;
                    end
                end

                CMD_WRITE: begin
                    if (!mrs_done || !bank_active[ba])
                        flag_err("WRITE to an inactive bank");
                    if (($realtime - t_act[ba]) < T_RCD_NS)
                        flag_err("tRCD violated: WRITE too soon after ACTIVATE");
                    if (dq_lane_oe != 2'b00)
                        flag_err("DQ bus contention: WRITE issued while SDRAM driving read data");

                    begin
                        logic [23:0] wa;
                        logic [15:0] cur;
                        wa  = lin_addr(active_row[ba], ba, a[8:0]);
                        cur = mem[wa];
                        if (!dqm[0]) cur[7:0]  = dq[7:0];
                        if (!dqm[1]) cur[15:8] = dq[15:8];
                        mem[wa] = cur;
                        if (dqm != 2'b11) begin
                            dirty_row[active_row[ba]] = 1'b1;
                        end
                    end

                    t_wr[ba]       = $realtime;
                    wr_clk_age[ba] <= 1;
                    if (a[10]) begin
                        bank_active[ba] <= 1'b0;
                        t_pre[ba]       = $realtime;
                    end
                end

                default: ;
            endcase
        end
    end
endmodule


module tb_step4_boot;
    parameter integer CPU_DIV = 2;

    // -----------------------------------------------------------------------
    // 1. NTSC 12x (85.909 MHz, T = 11.64 ns), synchronous 7.159 MHz, 25 MHz
    // -----------------------------------------------------------------------
    localparam real HALF_12X_NS = 5.82;

    logic clk_12x_revc = 1'b0;
    logic clk_7m_revc  = 1'b1;
    logic clk_i        = 1'b0;
    int unsigned sub12 = 0;

    always #(HALF_12X_NS) begin
        clk_12x_revc <= ~clk_12x_revc;
        if (!clk_12x_revc) begin
            if (sub12 == 11) begin
                sub12       <= 0;
                clk_7m_revc <= 1'b1;
            end else begin
                sub12 <= sub12 + 1;
                if (sub12 == 5) begin
                    clk_7m_revc <= 1'b0;
                end
            end
        end
    end

    always #20.0 clk_i <= ~clk_i;

    // -----------------------------------------------------------------------
    // 2. Top-level Base64 Rev C FPGA pins
    // -----------------------------------------------------------------------
    wire        led;
    wire        d_lo_oe, d_hi_oe;
    tri  [15:0] d;
    wire        a_hi_oe, a_md_oe, a_lo_oe;
    wire [23:1] a;
    wire        rw, lds_n, uds_n, as_n;
    logic       bgack_n = 1'b1;
    wire        bg_n;
    logic       br_n    = 1'b1;
    logic       dtack_n = 1'b1;
    wire        vma_n, e_clk;
    logic       vpa_n   = 1'b1;
    tri1        halt_n;
    tri1        reset_n;
    logic       berr_n  = 1'b1;
    wire [2:0]  ipl_n;
    wire [2:0]  fc;
    wire        cfgout_n;
    logic       cfgin_n = 1'b0; // Grounded on Base64 carrier (first Zorro II board)
    wire        txd;
    logic       rxd     = 1'b1;
    wire        spisd_clk, spisd_mosi, spisd_cs_n;
    logic       spisd_miso = 1'b1;

    wire        sdram_clk, sdram_cke, sdram_cs_n, sdram_ras_n, sdram_cas_n, sdram_we_n;
    wire [1:0]  sdram_ba, sdram_dqm;
    wire [12:0] sdram_a;
    tri  [15:0] sdram_dq;

    // Motherboard Ctrl-Amiga-Amiga warm reset open-drain driver
    logic tb_drive_warm_reset = 1'b0;
    assign reset_n = tb_drive_warm_reset ? 1'b0 : 1'bz;

    // -----------------------------------------------------------------------
    // 3. DUT: Full Step 4 Base64 Rev C Accelerator Top-Level (fabim68k_top)
    // -----------------------------------------------------------------------
    fabim68k_top #(
        .POR_CYCLES             (16),
        .RESET_HOLD_7M_CYCLES   (16),
        .PASSIVE_WAIT_7M_CYCLES (32),
        .RST_INSTR_7M_CYCLES    (12),
        .SDRAM_CLK_HZ           (85_909_090),
        .SDRAM_INIT_WAIT_CYCLES (64),
        .SDRAM_T_REFI_CYCLES    (480),
        .CLKS_PER_MS            (64),
        .HB_LOCK_CYCLES         (64),
        .HB_BLINK_HALF          (128),
        .COMPAT_68000_ERR_FRAME (1'b0),
        .SD_BOOT_ROM_EN         (1'b0),
        .CPU_DIV                (CPU_DIV)
    ) u_dut (
        .clk_7m_revc  (clk_7m_revc),
        .clk_12x_revc (clk_12x_revc),
        .clk_i        (clk_i),
        .led          (led),
        .d_lo_oe      (d_lo_oe),
        .d_hi_oe      (d_hi_oe),
        .d            (d),
        .a_hi_oe      (a_hi_oe),
        .a_md_oe      (a_md_oe),
        .a_lo_oe      (a_lo_oe),
        .a            (a),
        .rw           (rw),
        .lds_n        (lds_n),
        .uds_n        (uds_n),
        .as_n         (as_n),
        .bgack_n      (bgack_n),
        .bg_n         (bg_n),
        .br_n         (br_n),
        .dtack_n      (dtack_n),
        .vma_n        (vma_n),
        .e_clk        (e_clk),
        .vpa_n        (vpa_n),
        .halt_n       (halt_n),
        .reset_n      (reset_n),
        .berr_n       (berr_n),
        .ipl_n        (ipl_n),
        .fc           (fc),
        .cfgout_n     (cfgout_n),
        .cfgin_n      (cfgin_n),
        .txd          (txd),
        .rxd          (rxd),
        .spisd_clk    (spisd_clk),
        .spisd_mosi   (spisd_mosi),
        .spisd_cs_n   (spisd_cs_n),
        .spisd_miso   (spisd_miso),
        .sdram_clk    (sdram_clk),
        .sdram_cke    (sdram_cke),
        .sdram_cs_n   (sdram_cs_n),
        .sdram_ras_n  (sdram_ras_n),
        .sdram_cas_n  (sdram_cas_n),
        .sdram_we_n   (sdram_we_n),
        .sdram_ba     (sdram_ba),
        .sdram_dqm    (sdram_dqm),
        .sdram_a      (sdram_a),
        .sdram_dq     (sdram_dq)
    );

    // -----------------------------------------------------------------------
    // 4. Timing-Enforcing 32 MB IS42S16160B SDRAM Model
    // -----------------------------------------------------------------------
    s4_is42s16160b_model #(
        .INIT_PAUSE_NS (600.0)
    ) u_sdram_chip (
        .clk   (sdram_clk),
        .cke   (sdram_cke),
        .cs_n  (sdram_cs_n),
        .ras_n (sdram_ras_n),
        .cas_n (sdram_cas_n),
        .we_n  (sdram_we_n),
        .ba    (sdram_ba),
        .a     (sdram_a),
        .dqm   (sdram_dqm),
        .dq    (sdram_dq)
    );

    // -----------------------------------------------------------------------
    // 5. Carrier SN74CBTD3861 Bus Switch Model
    // -----------------------------------------------------------------------
    wire [23:1] mb_a;
    assign mb_a[23:18] = !a_hi_oe ? a[23:18] : 6'bz;
    assign mb_a[17:8]  = !a_md_oe ? a[17:8]  : 10'bz;
    assign mb_a[7:1]   = !a_lo_oe ? a[7:1]   : 7'bz;

    tri1 mb_as_n  = !a_hi_oe ? as_n  : 1'bz;
    tri1 mb_uds_n = !a_hi_oe ? uds_n : 1'bz;
    tri1 mb_lds_n = !a_hi_oe ? lds_n : 1'bz;
    tri1 mb_rw    = !a_hi_oe ? rw    : 1'bz;

    logic [15:0] mb_d_out = 16'hFFFF;
    logic        mb_d_oe  = 1'b0;

    assign d[7:0]  = (mb_d_oe && !d_lo_oe) ? mb_d_out[7:0]  : 8'bz;
    assign d[15:8] = (mb_d_oe && !d_hi_oe) ? mb_d_out[15:8] : 8'bz;

    wire [15:0] mb_d_from_fpga = {(!d_hi_oe ? d[15:8] : 8'hFF),
                                  (!d_lo_oe ? d[7:0]  : 8'hFF)};

    // Verify local SDRAM & internal Zorro II slave cycles never leak onto socket
    int unsigned cbt_leak_errors = 0;
    always @(posedge clk_12x_revc) begin
        if (u_dut.fast_req_valid || u_dut.fast_resp_valid ||
            u_dut.z2io_req_valid || u_dut.z2io_resp_valid) begin
            if (!d_lo_oe || !d_hi_oe) begin
                cbt_leak_errors <= cbt_leak_errors + 1;
                $display("ERROR: Data CBT switches not isolated during local/Z2IO cycle!");
            end
            if (mb_as_n === 1'b0) begin
                cbt_leak_errors <= cbt_leak_errors + 1;
                $display("ERROR: Motherboard /AS asserted during local/Z2IO cycle!");
            end
        end
    end

    // -----------------------------------------------------------------------
    // 6. SPI Mode 0 microSD Card BFM (responds to CMD0 = 40 00 00 00 00 95)
    // -----------------------------------------------------------------------
    logic [7:0]  sd_rx_sh     = 8'h00;
    int unsigned sd_rx_bit    = 0;
    logic [7:0]  sd_cmd_buf [0:5];
    int unsigned sd_cmd_idx   = 0;
    int unsigned sd_cmd0_seen = 0;

    logic [7:0]  sd_tx_queue [0:3];
    int unsigned sd_tx_q_len  = 0;
    int unsigned sd_tx_q_idx  = 0;
    logic [7:0]  sd_tx_cur    = 8'hFF;

    always @(negedge spisd_cs_n or posedge spisd_cs_n) begin
        if (!spisd_cs_n) begin
            sd_rx_bit  = 0;
            sd_rx_sh   = 8'h00;
            sd_cmd_idx = 0;
            sd_tx_cur  = 8'hFF;
            spisd_miso = 1'b1;
        end else begin
            spisd_miso = 1'b1;
        end
    end

    always @(posedge spisd_clk) begin
        if (!spisd_cs_n) begin
            sd_rx_sh  = {sd_rx_sh[6:0], spisd_mosi};
            sd_rx_bit = sd_rx_bit + 1;
            if (sd_rx_bit == 8) begin
                sd_rx_bit = 0;
                if (sd_cmd_idx == 0) begin
                    if (sd_rx_sh[7:6] == 2'b01) begin
                        sd_cmd_buf[0] = sd_rx_sh;
                        sd_cmd_idx    = 1;
                    end
                end else if (sd_cmd_idx < 6) begin
                    sd_cmd_buf[sd_cmd_idx] = sd_rx_sh;
                    sd_cmd_idx             = sd_cmd_idx + 1;
                    if (sd_cmd_idx == 6) begin
                        if ((sd_cmd_buf[0] == 8'h40) &&
                            (sd_cmd_buf[1] == 8'h00) &&
                            (sd_cmd_buf[2] == 8'h00) &&
                            (sd_cmd_buf[3] == 8'h00) &&
                            (sd_cmd_buf[4] == 8'h00) &&
                            (sd_cmd_buf[5] == 8'h95)) begin
                            sd_cmd0_seen   = sd_cmd0_seen + 1;
                            sd_tx_queue[0] = 8'hFF; // NCR byte
                            sd_tx_queue[1] = 8'h01; // R1 = IDLE_STATE
                            sd_tx_queue[2] = 8'hAA;
                            sd_tx_queue[3] = 8'h55;
                            sd_tx_q_len    = 4;
                            sd_tx_q_idx    = 0;
                        end
                        sd_cmd_idx = 0;
                    end
                end
            end
        end
    end

    always @(negedge spisd_clk) begin
        if (!spisd_cs_n) begin
            if (sd_rx_bit == 0) begin
                if (sd_tx_q_idx < sd_tx_q_len) begin
                    sd_tx_cur   = sd_tx_queue[sd_tx_q_idx];
                    sd_tx_q_idx = sd_tx_q_idx + 1;
                end else begin
                    sd_tx_cur = 8'hFF;
                end
            end else begin
                sd_tx_cur = {sd_tx_cur[6:0], 1'b1};
            end
            spisd_miso <= sd_tx_cur[7];
        end
    end

    // -----------------------------------------------------------------------
    // 7. Amiga 500 Motherboard BFM (Gary + Chip RAM + CIAs + Custom + Boot ROM)
    // -----------------------------------------------------------------------
    logic [7:0]  mb_chip_ram [0:65535];
    logic [15:0] mb_rom      [0:32767];
    logic [7:0]  mb_cia_a    [0:15];
    logic [7:0]  mb_cia_b    [0:15];
    logic        mb_ovl = 1'b1;

    // Level 3 VBlank interrupt emulation (Paula INTENA $DFF09A / INTREQ $DFF09C)
    logic        mb_vblank_intena    = 1'b0;
    logic        mb_vblank_intreq    = 1'b0;
    int unsigned mb_vblank_countdown = 0;

    assign ipl_n = (reset_n === 1'b1 && mb_vblank_intena && mb_vblank_intreq)
                   ? 3'b100 : 3'b111;

    always @(negedge reset_n) begin
        mb_ovl              <= 1'b1;
        mb_cia_a[0]         <= 8'h03;
        mb_cia_a[2]         <= 8'h00;
        mb_vblank_intena    <= 1'b0;
        mb_vblank_intreq    <= 1'b0;
        mb_vblank_countdown <= 0;
    end

    logic saw_cpu_stopped_before_irq = 1'b0;

    always @(posedge clk_7m_revc) begin
        if (reset_n === 1'b1 && mb_vblank_countdown > 0) begin
            if (u_dut.u_cpu.state == 7'd80) begin
                saw_cpu_stopped_before_irq <= 1'b1;
            end
            if (mb_vblank_countdown == 1) begin
                mb_vblank_countdown <= 0;
                mb_vblank_intreq    <= 1'b1;
            end else begin
                mb_vblank_countdown <= mb_vblank_countdown - 1;
            end
        end
    end

    // Observe peripheral RESET ($4E70) pulse vs power-up /RESET+/HALT clamp
    logic        cold_reset_released         = 1'b0;
    int unsigned periph_reset_pulses         = 0;
    logic        halt_low_during_reset_instr = 1'b0;
    int unsigned socket_cia_vpa_cycles       = 0;
    int unsigned socket_iack_cycles          = 0;
    int unsigned socket_rom_ovl_reads        = 0;

    always @(negedge reset_n) begin
        if (cold_reset_released && !tb_drive_warm_reset) begin
            periph_reset_pulses = periph_reset_pulses + 1;
            if (halt_n !== 1'b1) begin
                halt_low_during_reset_instr = 1'b1;
            end
        end
    end

    // 68000 Socket Responder (Gary /DTACK + /VPA + E-clock 8520 CIAs + IACK)
    logic [23:0] bfm_addr;
    logic [2:0]  bfm_fc;
    logic        bfm_rw;
    logic        bfm_uds_n;
    logic        bfm_lds_n;
    logic [15:0] bfm_wdata;
    logic        bfm_is_iack;
    logic        bfm_is_cia;
    logic [3:0]  bfm_cia_idx;
    logic [7:0]  bfm_cia_byte;

    always begin
        @(negedge mb_as_n);
        if (reset_n === 1'b1) begin
            if (^mb_a === 1'bx) begin
                cbt_leak_errors = cbt_leak_errors + 1;
                $display("ERROR: Floating address bits on motherboard socket: mb_a=%b", mb_a);
            end

            bfm_addr    = {mb_a, 1'b0};
            bfm_fc      = fc;
            bfm_rw      = mb_rw;
            bfm_is_iack = (bfm_fc == 3'b111);
            bfm_is_cia  = (!bfm_is_iack) && (bfm_addr[23:16] == 8'hBF);

            // Sample /UDS, /LDS, and write data two 12x clocks into S2
            @(posedge clk_12x_revc);
            @(posedge clk_12x_revc);
            bfm_uds_n = mb_uds_n;
            bfm_lds_n = mb_lds_n;
            bfm_wdata = mb_d_from_fpga;

            // Wait for S4 rising edge of 7 MHz clock
            @(posedge clk_7m_revc);

            if (bfm_is_iack || bfm_is_cia) begin
                vpa_n = 1'b0;
                if (bfm_is_iack) socket_iack_cycles    = socket_iack_cycles + 1;
                if (bfm_is_cia)  socket_cia_vpa_cycles = socket_cia_vpa_cycles + 1;

                @(negedge vma_n);
                @(posedge e_clk);
                if (bfm_is_cia && bfm_rw) begin
                    bfm_cia_idx  = bfm_addr[11:8];
                    bfm_cia_byte = (bfm_addr[12] == 1'b0)
                                   ? mb_cia_a[bfm_cia_idx]
                                   : mb_cia_b[bfm_cia_idx];
                    mb_d_out = {bfm_cia_byte, bfm_cia_byte};
                    mb_d_oe  = 1'b1;
                end

                @(negedge e_clk);
                if (bfm_is_cia && !bfm_rw) begin
                    bfm_cia_idx = bfm_addr[11:8];
                    if ((bfm_addr[12] == 1'b0) && !mb_lds_n) begin
                        mb_cia_a[bfm_cia_idx] = mb_d_from_fpga[7:0];
                        if (bfm_cia_idx == 4'h0) begin
                            // Effective OVL pin: low only when DDRA[0]=1 and PRA[0]=0
                            mb_ovl = ~(mb_cia_a[2][0] & ~mb_cia_a[0][0]);
                        end else if (bfm_cia_idx == 4'h2) begin
                            mb_ovl = ~(mb_cia_a[2][0] & ~mb_cia_a[0][0]);
                        end
                    end else if ((bfm_addr[12] == 1'b1) && !mb_uds_n) begin
                        mb_cia_b[bfm_cia_idx] = mb_d_from_fpga[15:8];
                    end
                end

                @(posedge mb_as_n);
                vpa_n   = 1'b1;
                mb_d_oe = 1'b0;
            end else begin
                // Normal Gary /DTACK cycle (ROM, Chip RAM, Custom, unclaimed Zorro II)
                if (bfm_rw) begin
                    if ((bfm_addr <= 24'h07_FFFF) && mb_ovl) begin
                        socket_rom_ovl_reads = socket_rom_ovl_reads + 1;
                        mb_d_out = mb_rom[bfm_addr[15:1]];
                    end else if (bfm_addr >= 24'hF8_0000) begin
                        mb_d_out = mb_rom[bfm_addr[15:1]];
                    end else if (bfm_addr <= 24'h00_FFFF) begin
                        mb_d_out = {mb_chip_ram[bfm_addr[15:0]],
                                    mb_chip_ram[bfm_addr[15:0] + 16'd1]};
                    end else begin
                        // Unclaimed Zorro II ($E80000 after chain done) / custom reads
                        mb_d_out = 16'hFFFF;
                    end
                    mb_d_oe = 1'b1;
                end else begin
                    if (bfm_addr <= 24'h00_FFFF) begin
                        if (!bfm_uds_n) mb_chip_ram[bfm_addr[15:0]]         = bfm_wdata[15:8];
                        if (!bfm_lds_n) mb_chip_ram[bfm_addr[15:0] + 16'd1] = bfm_wdata[7:0];
                    end else if (bfm_addr == 24'hDF_F09A) begin
                        // Custom INTENA (set/clear bit 15, VERTB bit 5)
                        if (!bfm_uds_n && !bfm_lds_n && bfm_wdata[5]) begin
                            mb_vblank_intena <= bfm_wdata[15];
                            if (bfm_wdata[15]) begin
                                mb_vblank_countdown <= 32;
                            end
                        end
                    end else if (bfm_addr == 24'hDF_F09C) begin
                        // Custom INTREQ (set/clear bit 15, VERTB bit 5)
                        if (!bfm_uds_n && !bfm_lds_n && bfm_wdata[5]) begin
                            mb_vblank_intreq <= bfm_wdata[15];
                        end
                    end
                end
                dtack_n = 1'b0;

                @(posedge mb_as_n);
                dtack_n = 1'b1;
                mb_d_oe = 1'b0;
            end
        end
    end

    // -----------------------------------------------------------------------
    // 8. Simulated Kickstart Cold/Warm Boot Firmware Assembler ($F80000)
    // -----------------------------------------------------------------------
    int unsigned rom_pc;

    task automatic rom_org(input int unsigned byte_addr);
        begin
            rom_pc = byte_addr & 32'h0000_FFFF;
        end
    endtask

    task automatic emit16(input logic [15:0] w);
        begin
            mb_rom[rom_pc >> 1] = w;
            rom_pc = rom_pc + 2;
        end
    endtask

    task automatic emit32(input logic [31:0] lw);
        begin
            emit16(lw[31:16]);
            emit16(lw[15:0]);
        end
    endtask

    task automatic patch_rel16(input int unsigned ext_word_off, input int unsigned target_off);
        int signed disp;
        begin
            disp = int'(target_off & 32'hFFFF) - int'(ext_word_off & 32'hFFFF);
            mb_rom[ext_word_off >> 1] = disp[15:0];
        end
    endtask

    function automatic logic [15:0] chip16(input logic [15:0] addr);
        chip16 = {mb_chip_ram[addr], mb_chip_ram[addr + 16'd1]};
    endfunction

    function automatic logic [31:0] chip32(input logic [15:0] addr);
        chip32 = {mb_chip_ram[addr],         mb_chip_ram[addr + 16'd1],
                  mb_chip_ram[addr + 16'd2], mb_chip_ram[addr + 16'd3]};
    endfunction

    initial begin : build_boot_rom
        int unsigned warm_beq_ext;
        int unsigned warm_boot_target;
        int unsigned diag_copy_loop;
        int unsigned vbl_copy_loop;
        int unsigned fn_copy_loop;

        for (int i = 0; i < 65536; i++) begin
            mb_chip_ram[i] = 8'h00;
        end
        // Distinct sentinel in Chip RAM at $000000..$000003 so clearing OVL is
        // immediately observable by the 68EC030 before installing vectors.
        mb_chip_ram[0] = 8'hC0; mb_chip_ram[1] = 8'hDE;
        mb_chip_ram[2] = 8'hCA; mb_chip_ram[3] = 8'hFE;
        // Non-zero sentinel at $000400 to prove trapped motherboard TAS never writes
        mb_chip_ram[16'h0400] = 8'h12;

        for (int i = 0; i < 32768; i++) begin
            mb_rom[i] = 16'h4E71; // NOP
        end
        for (int i = 0; i < 16; i++) begin
            mb_cia_a[i] = 8'h00;
            mb_cia_b[i] = 8'h00;
        end
        mb_cia_a[0] = 8'h03;

        // ===================================================================
        // Reset Vector Table at $F80000 (overlaid at $000000 when OVL=1)
        // ===================================================================
        rom_org(32'h00F8_0000);
        emit32(32'h0000_F000); // Initial ISP in Chip RAM
        emit32(32'h00F8_0100); // Initial PC in high $F8xxxx Kickstart ROM

        // ===================================================================
        // Exception Handlers & Subroutines in ROM ($F80800+)
        // ===================================================================

        // $F80800: Vector 4 (Illegal Instruction / Trapped MOVEC / Trapped TAS)
        rom_org(32'h00F8_0800);
        emit16(16'h52B9); emit32(32'h0000_0530); // addq.l #1, ($00000530).l
        emit16(16'hDFAF); emit16(16'h0002);      // add.l  d7, 2(sp)
        emit16(16'h4E73);                        // rte

        // $F80820: Vector 11 (Line-F PMMU / FPU Emulator Trap)
        rom_org(32'h00F8_0820);
        emit16(16'h52B9); emit32(32'h0000_0534); // addq.l #1, ($00000534).l
        emit16(16'hDFAF); emit16(16'h0002);      // add.l  d7, 2(sp)
        emit16(16'h4E73);                        // rte

        // $F80840: Position-independent Level 3 VBlank ISR template (16 bytes)
        //          Copied to $0800_2100 in 32-bit Fast RAM.
        rom_org(32'h00F8_0840);
        emit16(16'h52B9); emit32(32'h0000_0580); // addq.l #1, ($00000580).l
        emit16(16'h33FC); emit16(16'h0020);      // move.w #$0020, ($00DFF09C).l (clear VERTB)
        emit32(32'h00DF_F09C);
        emit16(16'h4E73);                        // rte

        // $F80860: ExecBase->AddMemList stub (called via LVO -618(A6) by Product 14 DiagPoint)
        rom_org(32'h00F8_0860);
        emit16(16'h52B9); emit32(32'h0000_0510); // addq.l #1, ($00000510).l
        emit16(16'h23C0); emit32(32'h0000_0514); // move.l d0, ($00000514).l (size)
        emit16(16'h23C1); emit32(32'h0000_0518); // move.l d1, ($00000518).l (attributes)
        emit16(16'h23C2); emit32(32'h0000_051C); // move.l d2, ($0000051C).l (pri)
        emit16(16'h23C8); emit32(32'h0000_0520); // move.l a0, ($00000520).l (base)
        emit16(16'h23C9); emit32(32'h0000_0524); // move.l a1, ($00000524).l (name ptr)
        emit16(16'h2011);                        // move.l (a1), d0
        emit16(16'h23C0); emit32(32'h0000_0528); // move.l d0, ($00000528).l ("turb")
        emit16(16'h2029); emit16(16'h0004);      // move.l 4(a1), d0
        emit16(16'h23C0); emit32(32'h0000_052C); // move.l d0, ($0000052C).l ("o me")
        emit16(16'h4E75);                        // rts

        // $F808A0: read_ac_raw_byte (A0=$E80000, D1.W=offset -> D0.B=raw byte)
        rom_org(32'h00F8_08A0);
        emit16(16'h3030); emit16(16'h1000);      // move.w 0(a0, d1.w), d0
        emit16(16'hE048);                        // lsr.w  #8, d0
        emit16(16'h0240); emit16(16'h00F0);      // andi.w #$00F0, d0
        emit16(16'h3430); emit16(16'h1002);      // move.w 2(a0, d1.w), d2
        emit16(16'hE95A);                        // rol.w  #4, d2
        emit16(16'h0242); emit16(16'h000F);      // andi.w #$000F, d2
        emit16(16'h8042);                        // or.w   d2, d0
        emit16(16'h4E75);                        // rts

        // $F808C0: read_ac_board_id (A0=$E80000 -> D3.L = {Type, Prod, MfgHi, MfgLo})
        rom_org(32'h00F8_08C0);
        emit16(16'h7600);                        // moveq  #0, d3
        emit16(16'h7200);                        // moveq  #$00, d1 (er_Type, uninverted)
        emit16(16'h4EB9); emit32(32'h00F8_08A0); // jsr    read_ac_raw_byte
        emit16(16'h1600);                        // move.b d0, d3
        emit16(16'hE18B);                        // lsl.l  #8, d3
        emit16(16'h7204);                        // moveq  #$04, d1 (er_Product, inverted)
        emit16(16'h4EB9); emit32(32'h00F8_08A0); // jsr    read_ac_raw_byte
        emit16(16'h4600);                        // not.b  d0
        emit16(16'h1600);                        // move.b d0, d3
        emit16(16'hE18B);                        // lsl.l  #8, d3
        emit16(16'h7210);                        // moveq  #$10, d1 (MFG_HI, inverted)
        emit16(16'h4EB9); emit32(32'h00F8_08A0); // jsr    read_ac_raw_byte
        emit16(16'h4600);                        // not.b  d0
        emit16(16'h1600);                        // move.b d0, d3
        emit16(16'hE18B);                        // lsl.l  #8, d3
        emit16(16'h7214);                        // moveq  #$14, d1 (MFG_LO, inverted)
        emit16(16'h4EB9); emit32(32'h00F8_08A0); // jsr    read_ac_raw_byte
        emit16(16'h4600);                        // not.b  d0
        emit16(16'h1600);                        // move.b d0, d3
        emit16(16'h4E75);                        // rts

        // $F80920: 68030 compute routine template (24 bytes = 6 longwords)
        //          Copied to $0800_2000 in 32-bit Fast RAM and called with Fast RAM SP.
        rom_org(32'h00F8_0920);
        emit16(16'h203C); emit32(32'h0001_2345); // move.l #$00012345, d0
        emit16(16'h223C); emit32(32'h0000_0100); // move.l #$00000100, d1
        emit16(16'h4C01); emit16(16'h0000);      // mulu.l d1, d0       -> $0123_4500
        emit16(16'hE9C0); emit16(16'h2210);      // bfextu d0{8:16}, d2 -> $0000_2345
        emit16(16'h4E75);                        // rts
        emit16(16'h4E71);                        // nop (align to 24 bytes)

        // ===================================================================
        // Main Kickstart Entry Point ($F80100)
        // ===================================================================
        rom_org(32'h00F8_0100);

        // --- Stage 1: Peripheral RESET + CIA-A OVL Clear ---
        emit16(16'h4E70);                        // reset (pulses /RESET, CPU stalls cleanly)
        emit16(16'h13FC); emit16(16'h0003);      // move.b #$03, ($00BFE201).l (CIA-A DDRA)
        emit32(32'h00BF_E201);
        emit16(16'h13FC); emit16(16'h0002);      // move.b #$02, ($00BFE001).l (CIA-A PRA: OVL=0)
        emit32(32'h00BF_E001);

        // If ($00000500).l already holds cold-boot magic $B0070300, take warm-reboot path!
        emit16(16'h0CB9);                        // cmpi.l #$B0070300, ($00000500).l
        emit32(32'hB007_0300);
        emit32(32'h0000_0500);
        emit16(16'h6700);                        // beq.w  warm_boot_path
        warm_beq_ext = rom_pc;
        emit16(16'h0000);

        // Prove $000000 now reads underlying Chip RAM ($C0DECAFE) rather than ROM ($0000F000)
        emit16(16'h2039); emit32(32'h0000_0000); // move.l ($00000000).l, d0
        emit16(16'h23C0); emit32(32'h0000_0504); // move.l d0, ($00000504).l

        // --- Stage 2: Install Low-Memory Vectors & Minimal ExecBase ($00002000) ---
        emit16(16'h23FC); emit32(32'h0000_2000); // move.l #$00002000, ($00000004).l (AbsExecBase)
        emit32(32'h0000_0004);
        emit16(16'h23FC); emit32(32'h00F8_0800); // move.l #$00F80800, ($00000010).l (Vec 4)
        emit32(32'h0000_0010);
        emit16(16'h23FC); emit32(32'h00F8_0820); // move.l #$00F80820, ($0000002C).l (Vec 11)
        emit32(32'h0000_002C);

        // ExecBase->lib_Version = 37 at +20 ($00002014), LVO -618 ($00001D96) = JMP $00F80860
        emit16(16'h33FC); emit16(16'h0025);      // move.w #37, ($00002014).l
        emit32(32'h0000_2014);
        emit16(16'h33FC); emit16(16'h4EF9);      // move.w #$4EF9, ($00001D96).l (JMP)
        emit32(32'h0000_1D96);
        emit16(16'h23FC); emit32(32'h00F8_0860); // move.l #$00F80860, ($00001D98).l
        emit32(32'h0000_1D98);

        // --- Stage 3: 68EC030 CPU Persona Probes (CACR, MMU/FPU traps, TAS trap) ---
        emit16(16'h203C); emit32(32'hFFFF_FFFF); // move.l #$FFFFFFFF, d0
        emit16(16'h4E7B); emit16(16'h0002);      // movec  d0, cacr
        emit16(16'h4E7A); emit16(16'h1002);      // movec  cacr, d1 (expect $0000_3313)
        emit16(16'h23C1); emit32(32'h0000_0538); // move.l d1, ($00000538).l
        // Clear CACR back to $00000000 for clean baseline
        emit16(16'h7000);                        // moveq  #0, d0
        emit16(16'h4E7B); emit16(16'h0002);      // movec  d0, cacr

        // Trapped 68040 MOVEC ITT0, D0 (4 bytes -> Vec 4)
        emit16(16'h7E04);                        // moveq  #4, d7
        emit16(16'h4E7A); emit16(16'h0004);      // movec  itt0, d0 -> Vec 4

        // Trapped 68030 PMMU PMOVE TC, (A0) (4 bytes -> Vec 11) + FPU FNOP (4 bytes -> Vec 11)
        emit16(16'h7E04);                        // moveq  #4, d7
        emit16(16'hF010); emit16(16'h4200);      // pmove  tc, (a0) -> Vec 11
        emit16(16'hF280); emit16(16'h0000);      // fnop            -> Vec 11

        // Trapped motherboard TAS ($00000400).l (6 bytes -> Vec 4, leaves $00000400 untouched!)
        emit16(16'h7E06);                        // moveq  #6, d7
        emit16(16'h4AF9); emit32(32'h0000_0400); // tas    ($00000400).l -> Vec 4

        // Atomic local Fast RAM TAS ($08000100).l (succeeds with zero traps, sets bit 7)
        emit16(16'h13FC); emit16(16'h0005);      // move.b #$05, ($08000100).l
        emit32(32'h0800_0100);
        emit16(16'h4AF9); emit32(32'h0800_0100); // tas    ($08000100).l -> becomes $85
        emit16(16'h7000);                        // moveq  #0, d0
        emit16(16'h1039); emit32(32'h0800_0100); // move.b ($08000100).l, d0
        emit16(16'h23C0); emit32(32'h0000_053C); // move.l d0, ($0000053C).l

        // --- Stage 4: Zorro II Autoconfig Walk at $00E80000 ---
        emit16(16'h207C); emit32(32'h00E8_0000); // movea.l #$00E80000, a0

        // Board 0: Product 13 (8 MB Fast RAM) -> configure at $200000
        emit16(16'h4EB9); emit32(32'h00F8_08C0); // jsr     read_ac_board_id
        emit16(16'h23C3); emit32(32'h0000_0560); // move.l  d3, ($00000560).l
        emit16(16'h117C); emit16(16'h0000); emit16(16'h004A); // move.b #$00, $4A(a0)
        emit16(16'h117C); emit16(16'h0020); emit16(16'h0048); // move.b #$20, $48(a0)

        // Board 1: Product 14 (64 KB AutoConfig DiagArea + stats) -> configure at $E90000
        emit16(16'h4EB9); emit32(32'h00F8_08C0); // jsr     read_ac_board_id
        emit16(16'h23C3); emit32(32'h0000_0564); // move.l  d3, ($00000564).l
        emit16(16'h117C); emit16(16'h0090); emit16(16'h004A); // move.b #$90, $4A(a0)
        emit16(16'h117C); emit16(16'h00E0); emit16(16'h0048); // move.b #$E0, $48(a0)

        // Board 2: Product 11 (64 KB SPI SD card) -> configure at $EA0000
        emit16(16'h4EB9); emit32(32'h00F8_08C0); // jsr     read_ac_board_id
        emit16(16'h23C3); emit32(32'h0000_0568); // move.l  d3, ($00000568).l
        emit16(16'h117C); emit16(16'h00A0); emit16(16'h004A); // move.b #$A0, $4A(a0)
        emit16(16'h117C); emit16(16'h00E0); emit16(16'h0048); // move.b #$E0, $48(a0)

        // Post-chain read of $E80000 now passes through to motherboard socket ($FFFF)
        emit16(16'h3010);                        // move.w  (a0), d0
        emit16(16'h33C0); emit32(32'h0000_056C); // move.w  d0, ($0000056C).l

        // --- Stage 5: Copy Product 14 DiagArea ($00E92000 -> $00003000) & Call DiagPoint ---
        emit16(16'h227C); emit32(32'h00E9_2000); // movea.l #$00E92000, a1
        emit16(16'h247C); emit32(32'h0000_3000); // movea.l #$00003000, a2
        emit16(16'h7027);                        // moveq   #39, d0 (40 longwords = 160 bytes)
        diag_copy_loop = rom_pc;
        emit16(16'h24D9);                        // move.l  (a1)+, (a2)+
        emit16(16'h51C8); emit16(16'h0000);      // dbra    d0, diag_copy_loop
        patch_rel16(rom_pc - 2, diag_copy_loop);

        // Call copied DiagPoint: A0=$00E90000 (board), A2=$00003000 (DiagArea), D0.W=da_DiagPoint
        emit16(16'h207C); emit32(32'h00E9_0000); // movea.l #$00E90000, a0
        emit16(16'h247C); emit32(32'h0000_3000); // movea.l #$00003000, a2
        emit16(16'h267C); emit32(32'h0000_3100); // movea.l #$00003100, a3 (dummy ConfigDev)
        emit16(16'h302A); emit16(16'h0004);      // move.w  4(a2), d0 (da_DiagPoint = $003C)
        emit16(16'h4EB2); emit16(16'h0000);      // jsr     0(a2, d0.w)
        emit16(16'h23C0); emit32(32'h0000_0540); // move.l  d0, ($00000540).l (expect 1)

        // --- Stage 6: Cross-Window Non-Aliasing Probe & 68030 Execution in $08000000 ---
        // Write all 6 probe points across Zorro II Fast RAM ($00200000-$009FFFFF)
        // and 32-bit CPU Fast RAM ($08000000-$08FFFFFF) BEFORE reading any back:
        emit16(16'h23FC); emit32(32'h2000_1111); emit32(32'h0020_0000);
        emit16(16'h23FC); emit32(32'h5FFF_2222); emit32(32'h005F_FFFC);
        emit16(16'h23FC); emit32(32'h9FFF_3333); emit32(32'h009F_FFFC);
        emit16(16'h23FC); emit32(32'h0800_AAAA); emit32(32'h0800_0000);
        emit16(16'h23FC); emit32(32'h087F_BBBB); emit32(32'h087F_FFFC);
        emit16(16'h23FC); emit32(32'h08FF_CCCC); emit32(32'h08FF_FFFC);

        // Read all 6 back into Chip RAM mailbox $000005A0..$000005B4
        emit16(16'h2039); emit32(32'h0020_0000); emit16(16'h23C0); emit32(32'h0000_05A0);
        emit16(16'h2039); emit32(32'h005F_FFFC); emit16(16'h23C0); emit32(32'h0000_05A4);
        emit16(16'h2039); emit32(32'h009F_FFFC); emit16(16'h23C0); emit32(32'h0000_05A8);
        emit16(16'h2039); emit32(32'h0800_0000); emit16(16'h23C0); emit32(32'h0000_05AC);
        emit16(16'h2039); emit32(32'h087F_FFFC); emit16(16'h23C0); emit32(32'h0000_05B0);
        emit16(16'h2039); emit32(32'h08FF_FFFC); emit16(16'h23C0); emit32(32'h0000_05B4);

        // Copy 68030 MULU.L + BFEXTU routine ($F80920 -> $08002000), switch SP to
        // $08008000 in 32-bit Fast RAM, and execute natively out of SDRAM!
        emit16(16'h227C); emit32(32'h00F8_0920); // movea.l #$00F80920, a1
        emit16(16'h247C); emit32(32'h0800_2000); // movea.l #$08002000, a2
        emit16(16'h7005);                        // moveq   #5, d0 (6 longwords)
        fn_copy_loop = rom_pc;
        emit16(16'h24D9);                        // move.l  (a1)+, (a2)+
        emit16(16'h51C8); emit16(16'h0000);      // dbra    d0, fn_copy_loop
        patch_rel16(rom_pc - 2, fn_copy_loop);

        emit16(16'h2E7C); emit32(32'h0800_8000); // movea.l #$08008000, sp (ISP in Fast RAM!)
        emit16(16'h4EB9); emit32(32'h0800_2000); // jsr     ($08002000).l
        emit16(16'h23C2); emit32(32'h0000_054C); // move.l  d2, ($0000054C).l (expect $00002345)

        // --- Stage 7: Product 14 +$F000 cfgdump Boot Stats & +$F008 MapROM Key ---
        emit16(16'h3039); emit32(32'h00E9_F000); emit16(16'h33C0); emit32(32'h0000_0550);
        emit16(16'h3039); emit32(32'h00E9_F002); emit16(16'h33C0); emit32(32'h0000_0552);
        emit16(16'h3039); emit32(32'h00E9_F004); emit16(16'h33C0); emit32(32'h0000_0554);
        emit16(16'h3039); emit32(32'h00E9_F006); emit16(16'h33C0); emit32(32'h0000_0556);

        // Unkeyed write $1203 to +$F008 must be ignored; $5A01 must latch bit 0 = 1
        emit16(16'h33FC); emit16(16'h1203); emit32(32'h00E9_F008);
        emit16(16'h3039); emit32(32'h00E9_F008); emit16(16'h33C0); emit32(32'h0000_0558);
        emit16(16'h33FC); emit16(16'h5A01); emit32(32'h00E9_F008);
        emit16(16'h3039); emit32(32'h00E9_F008); emit16(16'h33C0); emit32(32'h0000_055A);
        emit16(16'h33FC); emit16(16'h5A00); emit32(32'h00E9_F008); // restore 0

        // --- Stage 8: Product 11 SPI SD Card CMD0 Exchange ($00EA0000) ---
        emit16(16'h287C); emit32(32'h00EA_0000); // movea.l #$00EA0000, a4
        emit16(16'h397C); emit16(16'h0003); emit16(16'h0000); // move.w #$0003, 0(a4) (CLKDIV=3, enables regs)
        emit16(16'h302C); emit16(16'h0004);      // move.w  4(a4), d0 (CARD_DET)
        emit16(16'h33C0); emit32(32'h0000_0572); // move.w  d0, ($00000572).l
        emit16(16'h397C); emit16(16'h0001); emit16(16'h0002); // move.w #$0001, 2(a4) (CS low)

        // Queue CMD0 (40 00 00 00 00 95) + 2 dummy bytes (FF FF) into DATA (+$10)
        emit16(16'h397C); emit16(16'h4000); emit16(16'h0010);
        emit16(16'h397C); emit16(16'h0000); emit16(16'h0010);
        emit16(16'h397C); emit16(16'h0095); emit16(16'h0010);
        emit16(16'h397C); emit16(16'hFFFF); emit16(16'h0010);
        emit16(16'h397C); emit16(16'hC000); emit16(16'h0008); // SHIFT_CTRL = XFER_BOTH

        // Poll STATUS (+$06): wait until spi_busy(bit 6)==0 and tx_empty(bit 2)==1
        emit16(16'h302C); emit16(16'h0006);      // poll: move.w 6(a4), d0
        emit16(16'h0240); emit16(16'h0044);      //       andi.w #$0044, d0
        emit16(16'h0C40); emit16(16'h0004);      //       cmpi.w #$0004, d0
        emit16(16'h66F2);                        //       bne.s  poll (-14)

        emit16(16'h397C); emit16(16'h0000); emit16(16'h0008); // SHIFT_CTRL = STOP
        emit16(16'h397C); emit16(16'h0000); emit16(16'h0002); // SLAVE_SEL = 0 (CS high)

        // Pop 4 RX words; 4th word holds {NCR=$FF, R1=$01}
        emit16(16'h302C); emit16(16'h0010);
        emit16(16'h302C); emit16(16'h0010);
        emit16(16'h302C); emit16(16'h0010);
        emit16(16'h302C); emit16(16'h0010);
        emit16(16'h33C0); emit32(32'h0000_0570); // move.w d0, ($00000570).l (expect $FF01)

        // --- Stage 9: Relocate VBR to $08001000 Fast RAM & Sleep for Level 3 VBlank IRQ ---
        emit16(16'h227C); emit32(32'h00F8_0840); // movea.l #$00F80840, a1 (vblank ISR template)
        emit16(16'h247C); emit32(32'h0800_2100); // movea.l #$08002100, a2 (Fast RAM ISR)
        emit16(16'h7003);                        // moveq   #3, d0 (4 longwords)
        vbl_copy_loop = rom_pc;
        emit16(16'h24D9);                        // move.l  (a1)+, (a2)+
        emit16(16'h51C8); emit16(16'h0000);      // dbra    d0, vbl_copy_loop
        patch_rel16(rom_pc - 2, vbl_copy_loop);

        emit16(16'h23FC); emit32(32'h0800_2100); // move.l  #$08002100, ($0800106C).l (Vec 27)
        emit32(32'h0800_106C);
        emit16(16'h203C); emit32(32'h0800_1000); // move.l  #$08001000, d0
        emit16(16'h4E7B); emit16(16'h0801);      // movec   d0, vbr

        // Arm motherboard VBlank timer (fires 32 7M clocks later) and enter STOP #$2000!
        emit16(16'h33FC); emit16(16'h8020);      // move.w  #$8020, ($00DFF09A).l (INTENA VERTB)
        emit32(32'h00DF_F09A);
        emit16(16'h4E72); emit16(16'h2000);      // stop    #$2000 (wakes on Level 3 IRQ -> RTE!)

        // Mark Cold Boot PASS ($B0070300) and halt with interrupts masked
        emit16(16'h23FC); emit32(32'hB007_0300); // move.l  #$B0070300, ($00000500).l
        emit32(32'h0000_0500);
        emit16(16'h4E72); emit16(16'h2700);      // stop    #$2700

        // ===================================================================
        // Warm Reboot Path (entered after Ctrl-Amiga-Amiga warm /RESET)
        // ===================================================================
        warm_boot_target = rom_pc;
        patch_rel16(warm_beq_ext, warm_boot_target);

        // Verify $08000000 and $08FFFFFC survived both warm /RESET and RESET ($4E70)
        emit16(16'h2039); emit32(32'h0800_0000);
        emit16(16'h23C0); emit32(32'h0000_0598);
        emit16(16'h2039); emit32(32'h08FF_FFFC);
        emit16(16'h23C0); emit32(32'h0000_059C);

        // Verify Zorro II Autoconfig chain reset back to unconfigured Product 13 ($E00D144A)
        emit16(16'h207C); emit32(32'h00E8_0000); // movea.l #$00E80000, a0
        emit16(16'h4EB9); emit32(32'h00F8_08C0); // jsr     read_ac_board_id
        emit16(16'h23C3); emit32(32'h0000_0590); // move.l  d3, ($00000590).l

        // Re-configure Product 13 at $200000 and verify $00200000 Fast RAM survived too!
        emit16(16'h117C); emit16(16'h0000); emit16(16'h004A);
        emit16(16'h117C); emit16(16'h0020); emit16(16'h0048);
        emit16(16'h2039); emit32(32'h0020_0000);
        emit16(16'h23C0); emit32(32'h0000_0594);

        // Mark Warm Boot PASS ($B0070301) and halt cleanly
        emit16(16'h23FC); emit32(32'hB007_0301);
        emit32(32'h0000_0500);
        emit16(16'h4E72); emit16(16'h2700);
    end

    // -----------------------------------------------------------------------
    // 9. Self-Checking Verification Sequence
    // -----------------------------------------------------------------------
    int unsigned pass_cnt = 0;
    int unsigned fail_cnt = 0;

    task automatic check(input bit cond, input string msg);
        begin
            if (cond) begin
                pass_cnt = pass_cnt + 1;
                $display("  [PASS] %s", msg);
            end else begin
                fail_cnt = fail_cnt + 1;
                $display("  [FAIL] %s", msg);
            end
        end
    endtask

    initial begin
        // Watchdog timeout (~25 ms sim time)
        #25_000_000;
        $fatal(1, "FATAL: Step 4 boot watchdog timeout! (cpu_pc=$%08x, state=%0d, boot_stage=$%08x)",
                 u_dut.u_cpu.pc, u_dut.u_cpu.state, chip32(16'h0500));
    end

    initial begin
        int unsigned z2_dirty;
        int unsigned unadv_dirty;
        int unsigned cpufast_dirty;
        int unsigned refs_before_warm;

        // -------------------------------------------------------------------
        // Check 1: Power-on /RESET + /HALT clamp & CBT3861 isolation during SDRAM init
        // -------------------------------------------------------------------
        repeat (20) @(posedge clk_12x_revc);
        check((reset_n === 1'b0) && (halt_n === 1'b0),
              "Step 4.1a: /RESET and /HALT clamped low together during SDRAM power-up init");
        check((d_lo_oe === 1'b1) && (d_hi_oe === 1'b1) &&
              (a_hi_oe === 1'b1) && (a_md_oe === 1'b1) && (a_lo_oe === 1'b1),
              "Step 4.1b: All 5 CBT3861 bus-switch banks isolated during reset hold");
        check(led === 1'b0,
              "Step 4.1c: Active-high status LED dark while SDRAM init is in progress");

        // Wait for simultaneous /RESET + /HALT release
        @(posedge reset_n);
        #1;
        cold_reset_released = 1'b1;
        check(halt_n === 1'b1,
              "Step 4.1d: /RESET and /HALT release simultaneously once SDRAM is ready");
        check((u_dut.sdram_init_done === 1'b1) && (u_sdram_chip.mrs_done === 1'b1) &&
              (u_sdram_chip.post_mrs_ref_cnt >= 1),
              "Step 4.1e: JEDEC SDRAM init & normal auto-refresh active prior to /RESET release");
        check(cfgout_n === 1'b1,
              "Step 4.1f: /CFGOUT held high before internal Zorro II boards configure");

        // -------------------------------------------------------------------
        // Wait for Cold Boot to complete (CPU writes $B0070300 & enters STOP #$2700)
        // -------------------------------------------------------------------
        wait ((chip32(16'h0500) == 32'hB007_0300) && (u_dut.u_cpu.state == 7'd80));
        repeat (8) @(posedge clk_12x_revc);

        // --- Stage 1 & 2 Checks: OVL fetch, RESET ($4E70), CIA-A OVL clear ---
        check(socket_rom_ovl_reads >= 4,
              $sformatf("Step 4.2a: Initial ISP/PC fetched via motherboard OVL (%0d OVL ROM word beats)",
                        socket_rom_ovl_reads));
        check((periph_reset_pulses == 1) && !halt_low_during_reset_instr,
              "Step 4.2b: RESET ($4E70) pulsed /RESET low alone while /HALT remained high");
        check((socket_cia_vpa_cycles >= 2) && (u_dut.ovl_state === 1'b0) && (mb_ovl === 1'b0),
              "Step 4.2c: CIA-A writes via /VPA+/VMA+E cleared OVL in both bridge and motherboard");
        check(chip32(16'h0504) == 32'hC0DE_CAFE,
              $sformatf("Step 4.2d: Un-overlaid Chip RAM at $000000 exposed after OVL clear ($%08x)",
                        chip32(16'h0504)));

        // --- Stage 3 Checks: 68EC030 Persona ---
        check(chip32(16'h0538) == 32'h0000_3313,
              $sformatf("Step 4.3a: 68EC030 CACR writable mask == $00003313 (got $%08x)",
                        chip32(16'h0538)));
        check((chip32(16'h0530) == 32'd2) && (mb_chip_ram[16'h0400] == 8'h12),
              $sformatf("Step 4.3b: 68040 MOVEC ITT0 & motherboard TAS trapped to Vector 4 (cnt=%0d, mb_byte=$%02x)",
                        chip32(16'h0530), mb_chip_ram[16'h0400]));
        check(chip32(16'h0534) == 32'd2,
              $sformatf("Step 4.3c: PMMU ($F010) & FPU ($F280) instructions trapped to Line-F Vector 11 (cnt=%0d)",
                        chip32(16'h0534)));
        check(chip32(16'h053C) == 32'h0000_0085,
              $sformatf("Step 4.3d: Local Fast RAM TAS ($08000100) executed atomically ($05 -> $%02x)",
                        chip32(16'h053C)));

        // --- Stage 4 Checks: Zorro II Autoconfig Daisy Chain ---
        check(chip32(16'h0560) == 32'hE00D_144A,
              $sformatf("Step 4.4a: Autoconfig Board 0 == OAHR 5194/13 8 MB Fast RAM ($%08x)",
                        chip32(16'h0560)));
        check(chip32(16'h0564) == 32'hD10E_144A,
              $sformatf("Step 4.4b: Autoconfig Board 1 == OAHR 5194/14 64 KB DiagArea+Stats ($%08x)",
                        chip32(16'h0564)));
        check(chip32(16'h0568) == 32'hD10B_144A,
              $sformatf("Step 4.4c: Autoconfig Board 2 == OAHR 5194/11 64 KB SPI SD ($%08x)",
                        chip32(16'h0568)));
        check((cfgout_n === 1'b0) && (chip16(16'h056C) == 16'hFFFF),
              $sformatf("Step 4.4d: /CFGOUT asserted low and post-chain $E80000 passed to socket ($%04x)",
                        chip16(16'h056C)));

        // --- Stage 5 Checks: Product 14 DiagPoint & ExecBase->AddMemList ---
        check(chip32(16'h0540) == 32'd1,
              $sformatf("Step 4.5a: Product 14 copied DiagPoint returned D0 == 1 (got %0d)",
                        chip32(16'h0540)));
        check((chip32(16'h0510) == 32'd1) &&
              (chip32(16'h0514) == 32'h0100_0000) &&
              (chip32(16'h0518) == 32'h0000_0005) &&
              (chip32(16'h051C) == 32'hFFFF_FFFB) &&
              (chip32(16'h0520) == 32'h0800_0000),
              "Step 4.5b: DiagPoint called AddMemList($01000000, MEMF_FAST|MEMF_PUBLIC=5, pri=-5, $08000000)");
        check((chip32(16'h0524) == 32'h0000_3012) &&
              (chip32(16'h0528) == 32'h7475_7262) &&
              (chip32(16'h052C) == 32'h6F20_6D65),
              "Step 4.5c: AddMemList name points to permanent RAM copy \"turbo memory\" ($00003012)");

        // --- Stage 6 Checks: Non-Aliasing 24 MB SDRAM & Fast RAM Execution ---
        check((chip32(16'h05A0) == 32'h2000_1111) &&
              (chip32(16'h05A4) == 32'h5FFF_2222) &&
              (chip32(16'h05A8) == 32'h9FFF_3333) &&
              (chip32(16'h05AC) == 32'h0800_AAAA) &&
              (chip32(16'h05B0) == 32'h087F_BBBB) &&
              (chip32(16'h05B4) == 32'h08FF_CCCC),
              "Step 4.6a: Zero aliasing across $00200000-$009FFFFF (8 MB) and $08000000-$08FFFFFF (16 MB)");
        check(chip32(16'h054C) == 32'h0000_2345,
              $sformatf("Step 4.6b: 68030 MULU.L+BFEXTU subroutine & ISP executed natively in $08000000 Fast RAM ($%08x)",
                        chip32(16'h054C)));

        z2_dirty      = 0;
        unadv_dirty   = 0;
        cpufast_dirty = 0;
        for (int r = 0; r < 2048; r++)    if (u_sdram_chip.dirty_row[r]) z2_dirty++;
        for (int r = 2048; r < 4096; r++) if (u_sdram_chip.dirty_row[r]) unadv_dirty++;
        for (int r = 4096; r < 8192; r++) if (u_sdram_chip.dirty_row[r]) cpufast_dirty++;
        check((z2_dirty >= 3) && (cpufast_dirty >= 6) && (unadv_dirty == 0),
              $sformatf("Step 4.6c: Physical SDRAM partition clean (z2_rows=%0d, cpufast_rows=%0d, unadv_rows=%0d)",
                        z2_dirty, cpufast_dirty, unadv_dirty));

        // --- Stage 7 Checks: Product 14 +$F000 cfgdump Boot Stats & MapROM Key ---
        check((chip16(16'h0550) == 16'h544D) &&
              (chip16(16'h0552) == 16'h0002) &&
              (chip16(16'h0554) == 16'h0000) &&
              (chip16(16'h0556) >= 16'd1),
              $sformatf("Step 4.7a: Product 14 +$F000 stats: magic=$%04x, flags=$%04x (boot_ok), retries=%0d, ms=%0d",
                        chip16(16'h0550), chip16(16'h0552), chip16(16'h0554), chip16(16'h0556)));
        check((chip16(16'h0558) == 16'h0000) && (chip16(16'h055A) == 16'h0001),
              "Step 4.7b: Product 14 +$F008 rejected unkeyed write and latched $5A-keyed write");

        // --- Stage 8 Checks: Product 11 SPI SD Card CMD0 ---
        check((chip16(16'h0572) == 16'h0001) && (sd_cmd0_seen == 1) &&
              (chip16(16'h0570) == 16'hFF01),
              $sformatf("Step 4.8a: Product 11 SPI SD sent CMD0 and read back NCR/R1 == $%04x",
                        chip16(16'h0570)));

        // --- Stage 9 Checks: Fast RAM VBR Relocation, STOP Wakeup & Level 3 IRQ ---
        check(saw_cpu_stopped_before_irq && (socket_iack_cycles == 1) &&
              (chip32(16'h0580) == 32'd1),
              "Step 4.9a: CPU slept in STOP #$2000, woke on Level 3 VBlank IRQ, ran socket IACK & Fast RAM VBR ISR");

        // -------------------------------------------------------------------
        // Stage 10: Motherboard Warm /RESET (Ctrl-Amiga-Amiga)
        // -------------------------------------------------------------------
        refs_before_warm    = u_sdram_chip.post_mrs_ref_cnt;
        tb_drive_warm_reset = 1'b1;
        repeat (1000) @(posedge clk_12x_revc); // Spans >= 2 periodic auto-refreshes

        check((u_dut.cpu_reset_n === 1'b0) && (u_dut.ovl_state === 1'b1) &&
              (cfgout_n === 1'b1) && (sdram_cke === 1'b1),
              "Step 4.10a: Warm /RESET resets CPU, OVL=1, and /CFGOUT=1 while keeping SDRAM CKE=1");
        check((u_sdram_chip.mrs_count == 1) && (u_sdram_chip.post_mrs_ref_cnt > refs_before_warm),
              $sformatf("Step 4.10b: SDRAM refresh uninterrupted across warm /RESET (%0d -> %0d)",
                        refs_before_warm, u_sdram_chip.post_mrs_ref_cnt));

        tb_drive_warm_reset = 1'b0;

        // Wait for warm reboot firmware path to verify SDRAM survival & halt ($B0070301)
        wait ((chip32(16'h0500) == 32'hB007_0301) && (u_dut.u_cpu.state == 7'd80));
        repeat (8) @(posedge clk_12x_revc);

        check((chip32(16'h0590) == 32'hE00D_144A) &&
              (chip32(16'h0594) == 32'h2000_1111) &&
              (chip32(16'h0598) == 32'h0800_AAAA) &&
              (chip32(16'h059C) == 32'h08FF_CCCC),
              "Step 4.10c: Post-warm-reset re-enumerated Product 13 and verified $00200000 & $08000000 Fast RAM retention");

        check((u_sdram_chip.timing_errors == 0) && (cbt_leak_errors == 0) &&
              (u_dut.phase_slip_cnt == 16'd0) && (u_dut.core_halted === 1'b0),
              $sformatf("Step 4.11: Zero SDRAM timing errors, zero CBT3861 leaks, zero 7 MHz phase slips (%0d refreshes)",
                        u_sdram_chip.post_mrs_ref_cnt));

        if (fail_cnt == 0) begin
            $display("PASS: tb_step4_boot (%0d checks passed)", pass_cnt);
            $finish(0);
        end else begin
            $fatal(1, "FAIL: tb_step4_boot (%0d failed, %0d passed)", fail_cnt, pass_cnt);
        end
    end

endmodule
