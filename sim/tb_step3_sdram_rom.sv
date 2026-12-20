`timescale 1ns / 1ps

// Self-checking Step 3 simulation testbench (docs/07-bring-up.md §3):
//   - Instantiates the full FPGA top-level step3_sdram_rom_top.
//   - Connects a timing-enforcing JEDEC IS42S16160B 32 MB SDRAM model
//     (verifying >=200-cycle sim pause, PRECHARGE ALL, 8x init AUTO REFRESH,
//     MRS with CL=3 & BL=4 & Single-Write, tRCD/tRP/tRAS/tRC/tRFC/tRRD/tWR/tMRD,
//     2-clock DQM read masking, DQ contention, and periodic tREFI refresh).
//   - Connects all 5 SN74CBTD3861 bus-switch models and an Amiga 68000 socket
//     Kickstart ROM + Gary /DTACK BFM serving the first 8 Kickstart bytes
//     ($11144EF9 SSP, $00F800D2 PC) through OVL.
//   - Verifies pre-/RESET refresh, OVL ROM fetch, 24 MB SDRAM test across
//     $00200000-$009FFFFF (8 MB) and $08000000-$08FFFFFF (16 MB), zero touches
//     to the unadvertised 8 MB physical region, and SDRAM retention + OVL
//     restoration across a motherboard warm /RESET clamp.

module is42s16160b_checked_model #(
    parameter int unsigned MEM_WORDS = 16777216, // Default full 32 MB (16M x 16)
    parameter real T_RCD_NS       = 20.0,
    parameter real T_RP_NS        = 20.0,
    parameter real T_RAS_NS       = 45.0,
    parameter real T_RC_NS        = 65.0,
    parameter real T_RFC_NS       = 65.0,
    parameter real T_RRD_NS       = 14.0,
    parameter real T_WR_NS        = 15.0,
    parameter real T_REFI_MAX_NS  = 15600.0, // 2x 7.8 us guard
    parameter real INIT_PAUSE_NS  = 500.0    // Scaled for simulation INIT_WAIT_CYCLES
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

    // Storage indexed by {row[12:0], ba[1:0], col[8:0]} (masked to MEM_WORDS-1)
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

    // Init & protocol counters (inspected by testbench)
    bit          init_pre_seen    = 1'b0;
    int unsigned init_ref_cnt     = 0;
    bit          mrs_done         = 1'b0;
    int unsigned mrs_count        = 0;
    logic [12:0] mrs_value        = 13'd0;
    int unsigned post_mrs_ref_cnt = 0;
    int unsigned timing_errors    = 0;

    // Read burst pipeline (slots 0..5 -> CL=3, BL=4) and 2-clock DQM delay
    logic        rd_slot_v [0:5];
    logic [15:0] rd_slot_d [0:5];
    logic [1:0]  dqm_d1     = 2'b11;
    logic [1:0]  dqm_d2     = 2'b11;
    logic [15:0] dq_out     = 16'h0000;
    logic [1:0]  dq_lane_oe = 2'b00; // per-byte output enable

    assign dq[7:0]  = dq_lane_oe[0] ? dq_out[7:0]  : 8'bz;
    assign dq[15:8] = dq_lane_oe[1] ? dq_out[15:8] : 8'bz;

    wire [3:0] cmd = cs_n ? CMD_NOP : {1'b0, ras_n, cas_n, we_n};

    function automatic logic [23:0] lin_addr(
        input logic [12:0] r,
        input logic [1:0]  b,
        input logic [8:0]  c
    );
        logic [23:0] full_a;
        full_a = {r, b, c};
        return full_a & (MEM_WORDS - 1);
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

            // Drive DQ for due read slot (CL=3 -> slot 0 arrives at edge #3)
            // using DQM sampled 2 clocks earlier (dqm_d2: #1->#3, #2->#4, #3->#5, #4->#6).
            if (rd_slot_v[0]) begin
                dq_out        <= rd_slot_d[0];
                dq_lane_oe[0] <= ~dqm_d2[0];
                dq_lane_oe[1] <= ~dqm_d2[1];
            end else begin
                dq_lane_oe <= 2'b00;
            end

            dqm_d1 <= dqm;
            dqm_d2 <= dqm_d1;

            // Shift read burst slots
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

                    // Queue 4 sequential words within the 4-word aligned column block (BL = 4)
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


module tb_step3_sdram_rom;

    // -----------------------------------------------------------------------
    // NTSC 12x (85.909 MHz, T = 11.64 ns) and synchronous 7.159 MHz (T = 139.68 ns)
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

    always #20.0 clk_i <= ~clk_i; // 25 MHz module crystal

    // -----------------------------------------------------------------------
    // Top-level FPGA pins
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
    logic [2:0] ipl_n   = 3'b111;
    wire [2:0]  fc;
    wire        cfgout_n;
    logic       cfgin_n = 1'b1;
    wire        txd;
    logic       rxd     = 1'b1;
    wire        spisd_clk, spisd_mosi, spisd_cs_n;
    logic       spisd_miso = 1'b1;

    wire        sdram_clk, sdram_cke, sdram_cs_n, sdram_ras_n, sdram_cas_n, sdram_we_n;
    wire [1:0]  sdram_ba, sdram_dqm;
    wire [12:0] sdram_a;
    tri  [15:0] sdram_dq;

    // External warm-reset driver on open-drain socket reset_n
    logic tb_drive_warm_reset = 1'b0;
    assign reset_n = tb_drive_warm_reset ? 1'b0 : 1'bz;

    // -----------------------------------------------------------------------
    // DUT: Full Step 3 FPGA Top Module
    // -----------------------------------------------------------------------
    step3_sdram_rom_top #(
        .POR_CYCLES             (8),
        .RESET_HOLD_7M_CYCLES   (16),
        .PASSIVE_WAIT_7M_CYCLES (32),
        .SDRAM_CLK_HZ           (85_909_090),
        .SDRAM_INIT_WAIT_CYCLES (64),
        .SDRAM_T_REFI_CYCLES    (320),  // Accelerated slightly so many refreshes fire in sim
        .SWEEP_POINTS_PER_MB    (8),    // 24 MB x 8 points (all 4 banks & 8 rows per MB)
        .RETENTION_WAIT_CYCLES  (1600)  // Spans ~5 periodic auto-refreshes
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
    // Timing-Enforcing 32 MB IS42S16160B SDRAM Model
    // -----------------------------------------------------------------------
    is42s16160b_checked_model #(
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
    // Carrier SN74CBTD3861 Bus Switch Model + Motherboard Kickstart ROM BFM
    // -----------------------------------------------------------------------
    // U4 switches a[23:18], as_n, uds_n, lds_n, rw via a_hi_oe
    // U7 switches a[17:8] via a_md_oe (ball P12!)
    // U8 switches a[7:1]  via a_lo_oe
    // U2/U3 switch d[7:0] / d[15:8] via d_lo_oe / d_hi_oe
    wire [23:1] mb_a;
    assign mb_a[23:18] = !a_hi_oe ? a[23:18] : 6'bz;
    assign mb_a[17:8]  = !a_md_oe ? a[17:8]  : 10'bz;
    assign mb_a[7:1]   = !a_lo_oe ? a[7:1]   : 7'bz;

    tri1 mb_as_n  = !a_hi_oe ? as_n  : 1'bz;
    tri1 mb_uds_n = !a_hi_oe ? uds_n : 1'bz;
    tri1 mb_lds_n = !a_hi_oe ? lds_n : 1'bz;
    tri1 mb_rw    = !a_hi_oe ? rw    : 1'bz;

    logic [15:0] mb_rom_d_out = 16'hFFFF;
    logic        mb_rom_d_oe  = 1'b0;

    // Drive FPGA d[15:0] from motherboard only when CBT data switches U2/U3 are closed
    assign d[7:0]  = (mb_rom_d_oe && !d_lo_oe) ? mb_rom_d_out[7:0]  : 8'bz;
    assign d[15:8] = (mb_rom_d_oe && !d_hi_oe) ? mb_rom_d_out[15:8] : 8'bz;

    // Kickstart 3.1 reset overlay image (first 16 words)
    logic [15:0] mb_kickstart_rom [0:31];
    initial begin
        for (int i = 0; i < 32; i++) begin
            mb_kickstart_rom[i] = 16'hF800 ^ i[15:0];
        end
        // First 8 Kickstart bytes:
        //   $000000..$000003 = $1114_4EF9 (512 KB ROM ID + JMP -> initial SSP)
        //   $000004..$000007 = $00F8_00D2 (Kickstart entry point -> initial PC)
        mb_kickstart_rom[0] = 16'h1114;
        mb_kickstart_rom[1] = 16'h4EF9;
        mb_kickstart_rom[2] = 16'h00F8;
        mb_kickstart_rom[3] = 16'h00D2;
    end

    int unsigned mb_rom_beats      = 0;
    int unsigned cbt_leak_errors   = 0;
    logic [23:0] rom_beat_log [0:15];

    // Monitor that local SDRAM activity never leaks onto the motherboard socket
    always @(posedge clk_12x_revc) begin
        if (u_dut.fast_req_valid || u_dut.fast_resp_valid) begin
            if (!d_lo_oe || !d_hi_oe) begin
                cbt_leak_errors <= cbt_leak_errors + 1;
                $display("ERROR: Data CBT switches not isolated during local SDRAM cycle!");
            end
            if (mb_as_n === 1'b0) begin
                cbt_leak_errors <= cbt_leak_errors + 1;
                $display("ERROR: Motherboard /AS asserted during local SDRAM cycle!");
            end
        end
    end

    // Gary + Kickstart ROM socket responder (with OVL=1 on motherboard)
    always begin
        @(negedge mb_as_n);
        if (reset_n === 1'b1) begin
            // Verify none of the 23 address bits (including U7 a_md_oe!) are floating
            if (^mb_a === 1'bx) begin
                cbt_leak_errors = cbt_leak_errors + 1;
                $display("ERROR: Floating address bits on motherboard socket: mb_a=%b", mb_a);
            end
            // Wait until S4 rising 7 MHz edge like real Gary, then present ROM word + /DTACK
            @(posedge clk_7m_revc);
            if (mb_rw === 1'b1) begin
                logic [23:0] byte_a;
                byte_a = {mb_a, 1'b0};
                if (mb_rom_beats < 16) begin
                    rom_beat_log[mb_rom_beats] = byte_a;
                end
                mb_rom_beats = mb_rom_beats + 1;
                mb_rom_d_out = mb_kickstart_rom[mb_a[5:1]];
                mb_rom_d_oe  = 1'b1;
            end
            dtack_n = 1'b0;

            @(posedge mb_as_n);
            dtack_n      = 1'b1;
            mb_rom_d_oe  = 1'b0;
        end
    end

    // -----------------------------------------------------------------------
    // Direct sdram_ctrl exerciser for BL=4 64-bit burst4 + ref_urgent saturation
    // -----------------------------------------------------------------------
    logic        dir_por_n       = 1'b0;
    logic        dir_init_done;
    logic [31:0] dir_ref_cnt;
    logic        dir_req_valid   = 1'b0;
    logic        dir_req_ready;
    logic        dir_req_write   = 1'b0;
    logic        dir_req_burst4  = 1'b0;
    logic [24:0] dir_req_addr    = 25'd0;
    logic [3:0]  dir_req_ben     = 4'b1111;
    logic [31:0] dir_req_wdata   = 32'd0;
    logic        dir_resp_valid;
    logic [31:0] dir_resp_hi;
    logic [31:0] dir_resp_lo;

    wire         dir_cke, dir_cs_n, dir_ras_n, dir_cas_n, dir_we_n;
    wire  [1:0]  dir_ba, dir_dqm;
    wire  [12:0] dir_a;
    logic [15:0] dir_dq_out;
    logic        dir_dq_oe;
    tri   [15:0] dir_dq = dir_dq_oe ? dir_dq_out : 16'bz;

    sdram_ctrl #(
        .CLK_HZ           (85_909_090),
        .INIT_WAIT_CYCLES (64),
        .CAS_LATENCY      (3),
        .T_REFI_CYCLES    (160),
        .REF_MAX_DEFER    (24)
    ) u_ctrl_direct (
        .clk           (clk_12x_revc),
        .ext_por_n     (dir_por_n),
        .init_done     (dir_init_done),
        .refresh_cnt   (dir_ref_cnt),
        .req_valid     (dir_req_valid),
        .req_ready     (dir_req_ready),
        .req_write     (dir_req_write),
        .req_burst4    (dir_req_burst4),
        .req_addr      (dir_req_addr),
        .req_ben       (dir_req_ben),
        .req_wdata     (dir_req_wdata),
        .resp_valid    (dir_resp_valid),
        .resp_rdata    (dir_resp_hi),
        .resp_rdata_lo (dir_resp_lo),
        .sdram_cke     (dir_cke),
        .sdram_cs_n    (dir_cs_n),
        .sdram_ras_n   (dir_ras_n),
        .sdram_cas_n   (dir_cas_n),
        .sdram_we_n    (dir_we_n),
        .sdram_ba      (dir_ba),
        .sdram_a       (dir_a),
        .sdram_dqm     (dir_dqm),
        .sdram_dq_in   (dir_dq),
        .sdram_dq_out  (dir_dq_out),
        .sdram_dq_oe   (dir_dq_oe)
    );

    is42s16160b_checked_model #(
        .MEM_WORDS     (65536),
        .INIT_PAUSE_NS (600.0)
    ) u_sdram_direct (
        .clk   (sdram_clk),
        .cke   (dir_cke),
        .cs_n  (dir_cs_n),
        .ras_n (dir_ras_n),
        .cas_n (dir_cas_n),
        .we_n  (dir_we_n),
        .ba    (dir_ba),
        .a     (dir_a),
        .dqm   (dir_dqm),
        .dq    (dir_dq)
    );

    // -----------------------------------------------------------------------
    // Verification sequence
    // -----------------------------------------------------------------------
    int unsigned errors = 0;

    task automatic check(input bit cond, input string msg);
        begin
            if (cond) begin
                $display("PASS %s", msg);
            end else begin
                $display("FAIL %s", msg);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        // Watchdog timeout (~5 ms sim time)
        #5_000_000;
        $display("FATAL: Simulation watchdog timeout!");
        $finish(1);
    end

    initial begin
        int unsigned z2_dirty;
        int unsigned unadv_dirty;
        int unsigned cpufast_dirty;
        int unsigned refs_before_warm;

        // Wait for internal POR to complete so /RESET + /HALT clamp is active
        repeat (12) @(posedge clk_12x_revc);
        check((reset_n === 1'b0) && (halt_n === 1'b0),
              "Step 3.1a: /RESET and /HALT clamped low during SDRAM power-up init");
        check((d_lo_oe === 1'b1) && (d_hi_oe === 1'b1) &&
              (a_hi_oe === 1'b1) && (a_md_oe === 1'b1) && (a_lo_oe === 1'b1),
              "Step 3.1b: All 5 CBT3861 banks (incl. P12 a_md_oe) isolated during reset hold");

        // Wait for /RESET to release on the socket
        @(posedge reset_n);
        #1;
        check(halt_n === 1'b1,
              "Step 3.1c: /RESET and /HALT release simultaneously");
        check(u_dut.sdram_init_done === 1'b1,
              "Step 3.1d: /RESET held until sdram_init_done asserted");
        check((u_sdram_chip.mrs_done === 1'b1) && (u_sdram_chip.init_ref_cnt == 8),
              "Step 3.1e: JEDEC init (PRECHARGE ALL + 8x AUTO REFRESH + CL=3/BL=4 MRS) done before /RESET release");
        check(u_sdram_chip.post_mrs_ref_cnt >= 1,
              "Step 3.1f: Normal post-MRS auto-refresh already running before /RESET release");

        // Wait for cold-boot Step 3 BIST (8-byte OVL ROM fetch + 24 MB SDRAM test) to finish
        wait (u_dut.bist_done === 1'b1);
        @(posedge clk_12x_revc);

        check(mb_rom_beats == 4,
              $sformatf("Step 3.2a: First 8 Kickstart bytes fetched as 4 socket word beats via OVL (got %0d)", mb_rom_beats));
        check((rom_beat_log[0] == 24'h000000) && (rom_beat_log[1] == 24'h000002) &&
              (rom_beat_log[2] == 24'h000004) && (rom_beat_log[3] == 24'h000006),
              "Step 3.2b: Socket OVL ROM beat addresses are $000000, $000002, $000004, $000006");
        check(u_dut.rom_ssp === 32'h1114_4EF9,
              $sformatf("Step 3.2c: Captured Kickstart initial SSP == $11144EF9 (got %08x)", u_dut.rom_ssp));
        check(u_dut.rom_pc === 32'h00F8_00D2,
              $sformatf("Step 3.2d: Captured Kickstart initial PC  == $00F800D2 (got %08x)", u_dut.rom_pc));
        check(u_dut.rom_req_valid === 1'b0,
              "Step 3.2e: Motherboard ROM used via OVL (local MapROM disabled per Step 3 spec)");

        check((u_dut.bist_pass === 1'b1) && (u_dut.bist_fail_code == 4'd0),
              $sformatf("Step 3.3a: 24 MB CL=3 SDRAM sweep + row-thrash + byte/unaligned + retention PASS (fail_code=%0d)",
                        u_dut.bist_fail_code));
        check(led === 1'b1,
              "Step 3.3b: Active-high LED (ball A12) driven solid ON (1) on PASS");

        // Inspect physical SDRAM dirty rows across the 32 MB chip:
        //   Rows 0..2047    : $00000000-$007FFFFF (8 MB Zorro II Fast RAM)
        //   Rows 2048..4095 : $00800000-$00FFFFFF (8 MB leftover -> MUST BE UNTOUCHED)
        //   Rows 4096..8191 : $01000000-$01FFFFFF (16 MB $08000000 CPU Fast RAM)
        z2_dirty      = 0;
        unadv_dirty   = 0;
        cpufast_dirty = 0;
        for (int r = 0; r < 2048; r++)    if (u_sdram_chip.dirty_row[r]) z2_dirty++;
        for (int r = 2048; r < 4096; r++) if (u_sdram_chip.dirty_row[r]) unadv_dirty++;
        for (int r = 4096; r < 8192; r++) if (u_sdram_chip.dirty_row[r]) cpufast_dirty++;

        check((z2_dirty >= 64) && (cpufast_dirty >= 128),
              $sformatf("Step 3.4a: Both advertised windows exercised in SDRAM (z2_rows=%0d, cpufast_rows=%0d)",
                        z2_dirty, cpufast_dirty));
        check(unadv_dirty == 0,
              $sformatf("Step 3.4b: Unadvertised 8 MB physical SDRAM ($00800000-$00FFFFFF) untouched (dirty=%0d)",
                        unadv_dirty));

        // -------------------------------------------------------------------
        // Warm Motherboard /RESET Test (Ctrl-Amiga-Amiga):
        //   Clamp /RESET low long enough for multiple periodic refreshes;
        //   verify CKE stays high, SDRAM does NOT re-init, OVL restores,
        //   Kickstart 8 bytes re-fetch, and pre-reset SDRAM canaries survive!
        // -------------------------------------------------------------------
        refs_before_warm = u_sdram_chip.post_mrs_ref_cnt;
        tb_drive_warm_reset = 1'b1;
        repeat (800) @(posedge clk_12x_revc); // ~9.3 us -> ~2-3 periodic refreshes during clamp!
        check((u_dut.cpu_reset_n === 1'b0) && (u_dut.sdram_cke === 1'b1),
              "Step 3.5a: Warm /RESET resets CPU while keeping SDRAM CKE=1");
        check((u_sdram_chip.mrs_count == 1) && (u_sdram_chip.post_mrs_ref_cnt > refs_before_warm),
              $sformatf("Step 3.5b: Periodic auto-refresh runs uninterrupted during warm /RESET (%0d -> %0d)",
                        refs_before_warm, u_sdram_chip.post_mrs_ref_cnt));
        tb_drive_warm_reset = 1'b0;

        // Wait for post-warm-reset OVL ROM re-fetch + SDRAM canary check to complete
        wait (u_dut.warm_reset_passes == 16'd1 && u_dut.bist_done === 1'b1);
        @(posedge clk_12x_revc);

        check((u_dut.bist_pass === 1'b1) && (mb_rom_beats == 8),
              "Step 3.5c: Post-warm-reset OVL re-fetched 8 Kickstart bytes and verified SDRAM canary survival");

        check(u_sdram_chip.timing_errors == 0,
              $sformatf("Step 3.6a: Zero JEDEC SDRAM timing/protocol/contention violations (%0d refreshes verified)",
                        u_sdram_chip.post_mrs_ref_cnt));
        check((cbt_leak_errors == 0) && (u_dut.phase_slip_cnt == 16'd0),
              "Step 3.6b: Zero CBT3861 isolation leaks and zero 7 MHz phase slips");

        // -------------------------------------------------------------------
        // Direct controller checks: BL=4 64-bit burst4 + ref_urgent preemption
        // -------------------------------------------------------------------
        dir_por_n = 1'b1;
        wait (dir_init_done === 1'b1);
        @(posedge clk_12x_revc);

        // Write two consecutive dwords ($00001000 = $CAFE_BABE, $00001004 = $DEAD_BEEF)
        wait (dir_req_ready);
        dir_req_valid  <= 1'b1;
        dir_req_write  <= 1'b1;
        dir_req_burst4 <= 1'b0;
        dir_req_addr   <= 25'h000_1000;
        dir_req_ben    <= 4'b1111;
        dir_req_wdata  <= 32'hCAFE_BABE;
        @(posedge clk_12x_revc);
        dir_req_valid  <= 1'b0;
        wait (dir_resp_valid);
        @(posedge clk_12x_revc);

        wait (dir_req_ready);
        dir_req_valid  <= 1'b1;
        dir_req_write  <= 1'b1;
        dir_req_burst4 <= 1'b0;
        dir_req_addr   <= 25'h000_1004;
        dir_req_ben    <= 4'b1111;
        dir_req_wdata  <= 32'hDEAD_BEEF;
        @(posedge clk_12x_revc);
        dir_req_valid  <= 1'b0;
        wait (dir_resp_valid);
        @(posedge clk_12x_revc);

        // Single BL=4 64-bit read at $00001000
        wait (dir_req_ready);
        dir_req_valid  <= 1'b1;
        dir_req_write  <= 1'b0;
        dir_req_burst4 <= 1'b1;
        dir_req_addr   <= 25'h000_1000;
        @(posedge clk_12x_revc);
        dir_req_valid  <= 1'b0;
        dir_req_burst4 <= 1'b0;
        wait (dir_resp_valid);
        check((dir_resp_hi === 32'hCAFE_BABE) && (dir_resp_lo === 32'hDEAD_BEEF),
              $sformatf("Step 3.7a: BL=4 64-bit burst4 read returns {CAFEBABE, DEADBEEF} (got %08x_%08x)",
                        dir_resp_hi, dir_resp_lo));
        @(posedge clk_12x_revc);

        // Zero-bubble continuous req_valid=1 saturation across >3 refresh intervals
        begin
            int unsigned sat_refs_start;
            int unsigned accepted_wr;
            sat_refs_start = u_sdram_direct.post_mrs_ref_cnt;
            accepted_wr    = 0;
            dir_req_valid  <= 1'b1;
            dir_req_write  <= 1'b1;
            dir_req_burst4 <= 1'b0;
            dir_req_ben    <= 4'b1111;
            dir_req_addr   <= 25'h000_2000;
            dir_req_wdata  <= 32'h5000_0000;

            while (accepted_wr < 160) begin
                @(posedge clk_12x_revc);
                if (dir_req_valid && dir_req_ready) begin
                    accepted_wr   = accepted_wr + 1;
                    dir_req_addr  <= 25'h000_2000 + {accepted_wr[11:0], 2'b00};
                    dir_req_wdata <= 32'h5000_0000 + accepted_wr;
                end
            end
            dir_req_valid <= 1'b0;
            repeat (16) @(posedge clk_12x_revc);

            check((u_sdram_direct.post_mrs_ref_cnt >= sat_refs_start + 3) &&
                  (u_sdram_direct.timing_errors == 0),
                  $sformatf("Step 3.7b: Zero-bubble req_valid=1 saturation preempts cleanly via ref_urgent (%0d -> %0d refreshes, 0 errors)",
                            sat_refs_start, u_sdram_direct.post_mrs_ref_cnt));
        end

        if (errors == 0 && u_sdram_chip.timing_errors == 0 &&
            u_sdram_direct.timing_errors == 0 && cbt_leak_errors == 0) begin
            $display("ALL STEP 3 SDRAM + ROM FETCH TESTS PASS");
            $finish(0);
        end else begin
            $display("STEP 3 FAILED with %0d check errors", errors);
            $finish(1);
        end
    end

endmodule
