`timescale 1ns / 1ps

// Self-checking Step 5 Cache & Coherency Testbench (docs/07-bring-up.md §5,
// docs/05-cpu-persona.md, docs/04-bus-bridge.md, docs/03-memory-map.md).
//
// Runs real 68EC030 firmware on the full 115-pin fabim68k_top connected to the
// timing-checked 32 MB IS42S16160B SDRAM model, 5x SN74CBTD3861 bus switches,
// and an Amiga 500 motherboard BFM (Chip RAM, Ranger RAM, 8520 CIAs, live
// Custom VHPOSR beam counter, /BR+/BGACK DMA bus master, and Kickstart ROM).
//
// Verifies:
//   1. I-Cache + ILB Predictor + 2x BL=4 16B Burst Refill speedup in both
//      $08000000 Fast RAM and $F80000 Kickstart ROM (zero socket fetches on
//      cached ROM loop iterations).
//   2. Store-then-branch self-modifying code coherency at store commit:
//        a) Intra-line patch inside the currently active 16B ILB line.
//        b) Cross-16B-line unaligned MOVE.L patch at line_base+14 ($0800210E)
//           followed by immediate JSR without CacheClearU.
//   3. Simulated Packer / dos.library LoadSeg unpacker: XOR-unpacks a 4-line
//      68030 binary payload over previously hot cached lines in $08003000 and
//      jumps straight to it without CACR.CI.
//   4. CACR.CI / CACR.CD 1-cycle epoch invalidation AND full epoch wrap-around
//      safety scrub (tested with CACHE_EPOCH_MAX = 8 across 12 flushes).
//   5. CACR.CEI / CACR.CED per-longword entry clear via CAAR (sibling dwords in
//      the same 16B line stay valid) and CACR.FI / CACR.FD freeze modes.
//   6. D-Cache write-through, strict no-write-allocate (even when CACR.WA=1),
//      and unaligned cross-dword / cross-line Fast RAM byte/word/long splits.
//   7. Non-cacheable spaces (Chip RAM, Ranger RAM, CIAs, live $DFF006 VHPOSR)
//      never hit or allocate, and CPU continues executing from I-cache, D-cache,
//      and local SDRAM while /BR + /BGACK grants the 68000 socket away.

module s5_is42s16160b_model #(
    parameter int unsigned MEM_WORDS = 16777216,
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
    logic [3:0]  bank_active = 4'b0000;
    logic [12:0] active_row [0:3];

    real t_cke_rise = -1.0;
    real t_act      [0:3];
    real t_pre      [0:3];
    real t_wr       [0:3];
    real t_any_act  = -1.0e9;
    real t_ref      = -1.0e9;

    int unsigned wr_clk_age [0:3];
    int unsigned mrs_clk_age = 100;

    bit          init_pre_seen    = 1'b0;
    int unsigned init_ref_cnt     = 0;
    bit          mrs_done         = 1'b0;
    int unsigned post_mrs_ref_cnt = 0;
    int unsigned timing_errors    = 0;
    int unsigned rd_cmd_cnt       = 0;
    int unsigned wr_cmd_cnt       = 0;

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

    // Helper for backdoor 32-bit physical SDRAM inspection/injection in tests
    // Physical byte address mapping in sdram_ctrl:
    //   row = phys_byte[24:12], bank = phys_byte[11:10], col = {phys_byte[9:2], word_idx}
    task automatic backdoor_write32(input logic [24:0] phys_byte, input logic [31:0] val);
        logic [12:0] r;
        logic [1:0]  b;
        logic [8:0]  c0, c1;
        begin
            r  = phys_byte[24:12];
            b  = phys_byte[11:10];
            c0 = {phys_byte[9:2], 1'b0};
            c1 = {phys_byte[9:2], 1'b1};
            mem[lin_addr(r, b, c0)] = val[31:16];
            mem[lin_addr(r, b, c1)] = val[15:0];
        end
    endtask

    function automatic logic [31:0] backdoor_read32(input logic [24:0] phys_byte);
        logic [12:0] r;
        logic [1:0]  b;
        logic [8:0]  c0, c1;
        begin
            r  = phys_byte[24:12];
            b  = phys_byte[11:10];
            c0 = {phys_byte[9:2], 1'b0};
            c1 = {phys_byte[9:2], 1'b1};
            backdoor_read32 = {mem[lin_addr(r, b, c0)], mem[lin_addr(r, b, c1)]};
        end
    endfunction

    task automatic flag_err(input string msg);
        begin
            timing_errors = timing_errors + 1;
            $display("ERROR [SDRAM @ %0.2f ns] %s", $realtime, msg);
        end
    endtask

    initial begin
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
        if (cke && !prev_cke) t_cke_rise = $realtime;
        if (!cke && prev_cke && mrs_done) flag_err("CKE dropped after initialization");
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
                if ((t_cke_rise < 0.0) || (($realtime - t_cke_rise) < INIT_PAUSE_NS))
                    flag_err("Command before CKE stabilization pause");
                if (mrs_clk_age < 2)
                    flag_err("tMRD violated");
            end

            case (cmd)
                CMD_NOP: ;
                CMD_PRECHG: begin
                    if (!mrs_done && a[10]) init_pre_seen = 1'b1;
                    for (int b = 0; b < 4; b++) begin
                        if (a[10] || (b[1:0] == ba)) begin
                            if (bank_active[b]) begin
                                if (($realtime - t_act[b]) < T_RAS_NS) flag_err("tRAS violated");
                                if ((($realtime - t_wr[b]) < T_WR_NS) || (wr_clk_age[b] < 2)) flag_err("tWR violated");
                                t_pre[b] = $realtime;
                            end
                            bank_active[b] <= 1'b0;
                        end
                    end
                end
                CMD_REFRESH: begin
                    if (bank_active != 4'b0000) flag_err("REFRESH while bank active");
                    for (int b = 0; b < 4; b++)
                        if (($realtime - t_pre[b]) < T_RP_NS) flag_err("tRP before REFRESH");
                    if (($realtime - t_ref) < T_RFC_NS) flag_err("tRFC violated");
                    if (mrs_done && (post_mrs_ref_cnt > 0) && (($realtime - t_ref) > T_REFI_MAX_NS))
                        flag_err("Refresh interval exceeded 2x tREFI");
                    t_ref = $realtime;
                    if (!mrs_done) begin
                        if (!init_pre_seen) flag_err("Init REFRESH before PRECHARGE ALL");
                        init_ref_cnt = init_ref_cnt + 1;
                    end else begin
                        post_mrs_ref_cnt = post_mrs_ref_cnt + 1;
                    end
                end
                CMD_LOADMODE: begin
                    if (bank_active != 4'b0000) flag_err("MRS with active bank");
                    if (($realtime - t_ref) < T_RFC_NS) flag_err("tRFC before MRS");
                    if (init_ref_cnt < 8) flag_err("MRS before 8 init refreshes");
                    mrs_done    = 1'b1;
                    mrs_clk_age <= 1;
                end
                CMD_ACTIVE: begin
                    if (!mrs_done) flag_err("ACTIVATE before MRS");
                    if (bank_active[ba]) flag_err("ACTIVATE to active bank");
                    if (($realtime - t_pre[ba]) < T_RP_NS) flag_err("tRP violated");
                    if (($realtime - t_act[ba]) < T_RC_NS) flag_err("tRC violated");
                    if (($realtime - t_any_act) < T_RRD_NS) flag_err("tRRD violated");
                    if (($realtime - t_ref) < T_RFC_NS) flag_err("tRFC violated");
                    bank_active[ba] <= 1'b1;
                    active_row[ba]  <= a;
                    t_act[ba]       = $realtime;
                    t_any_act       = $realtime;
                end
                CMD_READ: begin
                    if (!mrs_done || !bank_active[ba]) flag_err("READ to inactive bank");
                    if (($realtime - t_act[ba]) < T_RCD_NS) flag_err("tRCD violated");
                    rd_cmd_cnt = rd_cmd_cnt + 1;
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
                    if (!mrs_done || !bank_active[ba]) flag_err("WRITE to inactive bank");
                    if (($realtime - t_act[ba]) < T_RCD_NS) flag_err("tRCD violated");
                    if (dq_lane_oe != 2'b00) flag_err("DQ contention");
                    wr_cmd_cnt = wr_cmd_cnt + 1;
                    begin
                        logic [23:0] wa;
                        logic [15:0] cur;
                        wa  = lin_addr(active_row[ba], ba, a[8:0]);
                        cur = mem[wa];
                        if (!dqm[0]) cur[7:0]  = dq[7:0];
                        if (!dqm[1]) cur[15:8] = dq[15:8];
                        mem[wa] = cur;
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


module tb_step5_cache;
    parameter integer CPU_DIV = 2;

    // -----------------------------------------------------------------------
    // 1. Clocks: NTSC 12x (85.909 MHz), synchronous 7.159 MHz, 25 MHz
    // -----------------------------------------------------------------------
    localparam real HALF_12X_NS = 5.82;

    logic clk_12x_revc = 1'b0;
    logic clk_7m_revc  = 1'b1;
    logic clk_i        = 1'b0;
    int unsigned sub12 = 0;
    int unsigned sim_12x_cycles = 0;

    always #(HALF_12X_NS) begin
        clk_12x_revc <= ~clk_12x_revc;
        if (!clk_12x_revc) begin
            sim_12x_cycles <= sim_12x_cycles + 1;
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
    logic [2:0] ipl_n   = 3'b111;
    wire [2:0]  fc;
    wire        cfgout_n;
    logic       cfgin_n = 1'b0;
    wire        txd;
    logic       rxd     = 1'b1;
    wire        spisd_clk, spisd_mosi, spisd_cs_n;
    logic       spisd_miso = 1'b1;

    wire        sdram_clk, sdram_cke, sdram_cs_n, sdram_ras_n, sdram_cas_n, sdram_we_n;
    wire [1:0]  sdram_ba, sdram_dqm;
    wire [12:0] sdram_a;
    tri  [15:0] sdram_dq;

    // -----------------------------------------------------------------------
    // 3. DUT: fabim68k_top with CACHE_EPOCH_MAX = 8 to exercise both 1-cycle
    //    epoch increments AND full epoch wrap-around scrub in simulation!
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
        .CACHE_EPOCH_MAX        (8),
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
    s5_is42s16160b_model #(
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
    // 5. Carrier SN74CBTD3861 Bus Switch Model & Isolation Checker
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
        if (!bgack_n) begin
            if (!d_lo_oe || !d_hi_oe || !a_hi_oe || !a_md_oe || !a_lo_oe) begin
                cbt_leak_errors <= cbt_leak_errors + 1;
                $display("ERROR: CBT3861 switches not isolated during /BGACK bus grant!");
            end
        end
    end

    // -----------------------------------------------------------------------
    // 6. Amiga 500 Motherboard BFM (Chip RAM, Ranger RAM, CIAs, VHPOSR, ROM)
    // -----------------------------------------------------------------------
    logic [7:0]  mb_chip_ram   [0:65535];
    logic [7:0]  mb_ranger_ram [0:4095];
    logic [15:0] mb_rom        [0:32767];
    logic [7:0]  mb_cia_a      [0:15];
    logic [7:0]  mb_cia_b      [0:15];
    logic        mb_ovl    = 1'b1;
    logic [15:0] mb_vhposr = 16'h0100;

    int unsigned mb_rom_socket_reads = 0;
    int unsigned mb_rom_loop_reads   = 0;
    int unsigned mb_vhposr_reads     = 0;

    always @(negedge reset_n) begin
        mb_ovl      <= 1'b1;
        mb_cia_a[0] <= 8'h03;
        mb_cia_a[2] <= 8'h00;
    end

    always @(posedge clk_7m_revc) begin
        mb_vhposr <= mb_vhposr + 16'h0001;
    end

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
            bfm_addr    = {mb_a, 1'b0};
            bfm_fc      = fc;
            bfm_rw      = mb_rw;
            bfm_is_iack = (bfm_fc == 3'b111);
            bfm_is_cia  = (!bfm_is_iack) && (bfm_addr[23:16] == 8'hBF);

            @(posedge clk_12x_revc);
            @(posedge clk_12x_revc);
            bfm_uds_n = mb_uds_n;
            bfm_lds_n = mb_lds_n;
            bfm_wdata = mb_d_from_fpga;

            @(posedge clk_7m_revc);

            if (bfm_is_iack || bfm_is_cia) begin
                vpa_n = 1'b0;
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
                        if ((bfm_cia_idx == 4'h0) || (bfm_cia_idx == 4'h2)) begin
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
                if (bfm_rw) begin
                    if ((bfm_addr <= 24'h07_FFFF) && mb_ovl) begin
                        mb_d_out = mb_rom[bfm_addr[15:1]];
                    end else if (bfm_addr >= 24'hF8_0000) begin
                        mb_rom_socket_reads = mb_rom_socket_reads + 1;
                        if ((bfm_addr >= 24'hF8_0600) && (bfm_addr <= 24'hF8_061F)) begin
                            mb_rom_loop_reads = mb_rom_loop_reads + 1;
                        end
                        mb_d_out = mb_rom[bfm_addr[15:1]];
                    end else if (bfm_addr <= 24'h00_FFFF) begin
                        mb_d_out = {mb_chip_ram[bfm_addr[15:0]],
                                    mb_chip_ram[bfm_addr[15:0] + 16'd1]};
                    end else if ((bfm_addr >= 24'hC0_0000) && (bfm_addr <= 24'hC0_0FFF)) begin
                        mb_d_out = {mb_ranger_ram[bfm_addr[11:0]],
                                    mb_ranger_ram[bfm_addr[11:0] + 12'd1]};
                    end else if (bfm_addr == 24'hDF_F006) begin
                        mb_vhposr_reads = mb_vhposr_reads + 1;
                        mb_d_out = mb_vhposr;
                    end else begin
                        mb_d_out = 16'hFFFF;
                    end
                    mb_d_oe = 1'b1;
                end else begin
                    if (bfm_addr <= 24'h00_FFFF) begin
                        if (!bfm_uds_n) mb_chip_ram[bfm_addr[15:0]]         = bfm_wdata[15:8];
                        if (!bfm_lds_n) mb_chip_ram[bfm_addr[15:0] + 16'd1] = bfm_wdata[7:0];
                    end else if ((bfm_addr >= 24'hC0_0000) && (bfm_addr <= 24'hC0_0FFF)) begin
                        if (!bfm_uds_n) mb_ranger_ram[bfm_addr[11:0]]         = bfm_wdata[15:8];
                        if (!bfm_lds_n) mb_ranger_ram[bfm_addr[11:0] + 12'd1] = bfm_wdata[7:0];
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
    // 7. Firmware Assembler Helpers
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

    // Build firmware in mb_rom ($F80000)
    // Handshake protocol between 68EC030 and SV checker via Chip RAM $000005F0:
    //   CPU writes stage ID to ($000005F0).W and polls ($000005F2).W == stage ID
    //   when testbench inspection / backdoor SDRAM injection / /BR grant is needed!
    initial begin : build_firmware
        int unsigned loop_lbl;

        for (int i = 0; i < 65536; i++) mb_chip_ram[i]   = 8'h00;
        for (int i = 0; i < 4096;  i++) mb_ranger_ram[i] = 8'h00;
        for (int i = 0; i < 32768; i++) mb_rom[i]        = 16'h4E71;
        for (int i = 0; i < 16;    i++) begin
            mb_cia_a[i] = 8'h00;
            mb_cia_b[i] = 8'h00;
        end
        mb_cia_a[0] = 8'h03;
        mb_cia_b[1] = 8'hA5; // CIA-B PRB sentinel ($BFD100)
        mb_chip_ram[16'h0600] = 8'hC1; mb_chip_ram[16'h0601] = 8'h1F;
        mb_ranger_ram[12'h100] = 8'hC0; mb_ranger_ram[12'h101] = 8'h01;

        // Reset vectors
        rom_org(32'h00F8_0000);
        emit32(32'h0000_F000);
        emit32(32'h00F8_0100);

        // -------------------------------------------------------------------
        // $F80600: Tight 16-iteration Kickstart ROM subroutine (tests ROM I-cache!)
        // -------------------------------------------------------------------
        rom_org(32'h00F8_0600);
        emit16(16'h7000);                        // moveq #0, d0
        emit16(16'h720F);                        // moveq #15, d1 (16 iterations)
        loop_lbl = rom_pc;
        emit16(16'h5280);                        // addq.l #1, d0
        emit16(16'h5480);                        // addq.l #2, d0
        emit16(16'h51C9); emit16(16'h0000);      // dbra d1, loop_lbl
        patch_rel16(rom_pc - 2, loop_lbl);
        emit16(16'h4E75);                        // rts (returns D0 = 16 * 3 = 48)

        // -------------------------------------------------------------------
        // $F80640: Template for Fast RAM benchmark loop (copied to $08001000, 16B)
        // -------------------------------------------------------------------
        rom_org(32'h00F8_0640);
        emit16(16'h7000);                        // moveq #0, d0
        emit16(16'h727F);                        // moveq #127, d1 (128 iterations)
        loop_lbl = rom_pc;
        emit16(16'h5280);                        // addq.l #1, d0
        emit16(16'h5680);                        // addq.l #3, d0
        emit16(16'h51C9); emit16(16'h0000);      // dbra d1, loop_lbl
        patch_rel16(rom_pc - 2, loop_lbl);
        emit16(16'h4E75);                        // rts (returns D0 = 128 * 4 = 512)
        emit16(16'h4E71);                        // pad to 16 bytes (4 longwords)

        // -------------------------------------------------------------------
        // $F80680: XOR-encrypted "LoadSeg / Packer" 68030 payload (16 words = 32B)
        //          Plaintext program (executed at $08003000):
        //            move.l  #$0010AD5E, d0    (203C 0010 AD5E)
        //            move.l  #$00000100, d1    (223C 0000 0100)
        //            mulu.l  d1, d0            (4C01 0000) -> $10AD_5E00
        //            addi.l  #$00000060, d0    (0680 0000 0060) -> $10AD_5E60
        //            rts                       (4E75)
        //            nop ; nop ; nop           (4E71 4E71 4E71)
        //          Each word stored XORed with $5A5A!
        // -------------------------------------------------------------------
        rom_org(32'h00F8_0680);
        emit16(16'h203C ^ 16'h5A5A); emit16(16'h0010 ^ 16'h5A5A); emit16(16'hAD5E ^ 16'h5A5A);
        emit16(16'h223C ^ 16'h5A5A); emit16(16'h0000 ^ 16'h5A5A); emit16(16'h0100 ^ 16'h5A5A);
        emit16(16'h4C01 ^ 16'h5A5A); emit16(16'h0000 ^ 16'h5A5A);
        emit16(16'h0680 ^ 16'h5A5A); emit16(16'h0000 ^ 16'h5A5A); emit16(16'h0060 ^ 16'h5A5A);
        emit16(16'h4E75 ^ 16'h5A5A);
        emit16(16'h4E71 ^ 16'h5A5A); emit16(16'h4E71 ^ 16'h5A5A);
        emit16(16'h4E71 ^ 16'h5A5A); emit16(16'h4E71 ^ 16'h5A5A);

        // -------------------------------------------------------------------
        // $F80700: Pure-Fast-RAM workload subroutine (copied to $08006000, 56B)
        //          First writes #3 to ($000005F0).W (while PC is ALREADY in
        //          $08006000 Fast RAM!) to trigger /BR + /BGACK on the socket,
        //          then runs two passes across $08006100 & $00206100 Fast RAM!
        // -------------------------------------------------------------------
        rom_org(32'h00F8_0700);
        emit16(16'h33FC); emit16(16'h0003); emit32(32'h0000_05F0); // trigger /BR while in Fast RAM!
        emit16(16'h7000);                        // moveq  #0, d0
        emit16(16'h720F);                        // moveq  #15, d1 (16 iterations)
        emit16(16'h207C); emit32(32'h0800_6100); // movea.l #$08006100, a0
        emit16(16'h227C); emit32(32'h0020_6100); // movea.l #$00206100, a1
        loop_lbl = rom_pc;
        emit16(16'h5280);                        // addq.l #1, d0
        emit16(16'h20C0);                        // move.l d0, (a0)+
        emit16(16'h22C0);                        // move.l d0, (a1)+
        emit16(16'h51C9); emit16(16'h0000);      // dbra   d1, loop_lbl
        patch_rel16(rom_pc - 2, loop_lbl);
        emit16(16'h2439); emit32(32'h0800_613C); // move.l ($0800613C).l, d2 (16th entry = 16)
        emit16(16'hD0B9); emit32(32'h0020_613C); // add.l  ($0020613C).l, d0 (16 + 16 = 32)
        emit16(16'hD082);                        // add.l  d2, d0            (32 + 16 = 48)
        emit16(16'h4E75);                        // rts (returns D0 = 48 = $30)
        emit16(16'h4E71);                        // pad to 52 bytes (13 longwords)

        // ===================================================================
        // Main Test Sequence ($F80100)
        // ===================================================================
        rom_org(32'h00F8_0100);

        // Stage 0: Clear OVL via CIA-A, configure Product 13 (8 MB at $200000),
        //          and move ISP to $0800F000 in 32-bit Fast RAM.
        emit16(16'h13FC); emit16(16'h0003); emit32(32'h00BF_E201);
        emit16(16'h13FC); emit16(16'h0002); emit32(32'h00BF_E001);
        emit16(16'h207C); emit32(32'h00E8_0000); // movea.l #$00E80000, a0
        emit16(16'h117C); emit16(16'h0000); emit16(16'h004A);
        emit16(16'h117C); emit16(16'h0020); emit16(16'h0048);
        emit16(16'h2E7C); emit32(32'h0800_F000); // movea.l #$0800F000, sp

        // Copy Fast RAM benchmark loop ($F80640 -> $08001000, 4 longwords)
        emit16(16'h227C); emit32(32'h00F8_0640);
        emit16(16'h247C); emit32(32'h0800_1000);
        emit16(16'h7003);
        loop_lbl = rom_pc;
        emit16(16'h24D9);
        emit16(16'h51C8); emit16(16'h0000);
        patch_rel16(rom_pc - 2, loop_lbl);

        // -------------------------------------------------------------------
        // Test 1: Uncached vs Cached (EI=1, IBE=1) Fast RAM & ROM Loop Speedup
        // -------------------------------------------------------------------
        // Marker 1a: start uncached Fast RAM benchmark
        emit16(16'h33FC); emit16(16'h0010); emit32(32'h0000_05E0);
        emit16(16'h4EB9); emit32(32'h0800_1000); // jsr ($08001000).l (uncached)
        emit16(16'h33FC); emit16(16'h0011); emit32(32'h0000_05E0);
        emit16(16'h23C0); emit32(32'h0000_0504); // expect 128

        // Enable EI=1, IBE=1, CI=1 ($0019 -> reads back $0011)
        emit16(16'h203C); emit32(32'h0000_0019);
        emit16(16'h4E7B); emit16(16'h0002);      // movec d0, cacr

        // Warm call + timed cached call to ($08001000).l
        emit16(16'h4EB9); emit32(32'h0800_1000); // warm fill (2x BL=4 16B burst!)
        emit16(16'h33FC); emit16(16'h0012); emit32(32'h0000_05E0);
        emit16(16'h4EB9); emit32(32'h0800_1000); // 100% I-cache + ILB hit!
        emit16(16'h33FC); emit16(16'h0013); emit32(32'h0000_05E0);
        emit16(16'h23C0); emit32(32'h0000_0508); // expect 128

        // Cached Kickstart ROM loop at $F80600 (warm once, then second call hits 100% in EBR/ILB!)
        emit16(16'h4EB9); emit32(32'h00F8_0600);
        emit16(16'h33FC); emit16(16'h0014); emit32(32'h0000_05E0);
        emit16(16'h4EB9); emit32(32'h00F8_0600);
        emit16(16'h33FC); emit16(16'h0015); emit32(32'h0000_05E0);
        emit16(16'h23C0); emit32(32'h0000_050C); // expect 48

        // -------------------------------------------------------------------
        // Test 2a: Intra-Line Store-Then-Branch (Active ILB Coherency!)
        //   Construct 16-byte line at $08002020:
        //     +$00 ($08002020): move.w #$702A, ($0800202A).l  (33FC 702A 0800 202A = 8 bytes)
        //     +$08 ($08002028): nop                           (4E71 = 2 bytes)
        //     +$0A ($0800202A): moveq  #1, d0                 (7001 -> overwritten to 702A = #42!)
        //     +$0C ($0800202C): rts                           (4E75 = 2 bytes)
        //     +$0E ($0800202E): nop                           (4E71 = 2 bytes)
        //   Notice when CPU executes $08002020, the 2x BL=4 burst loads ALL 16 bytes
        //   ($08002020..$0800202F, including stale $7001 at +$0A!) into BOTH the EBR
        //   I-cache AND the 128-bit ILB BEFORE the store at +$00 commits!
        // -------------------------------------------------------------------
        emit16(16'h23FC); emit32(32'h33FC_702A); emit32(32'h0800_2020);
        emit16(16'h23FC); emit32(32'h0800_202A); emit32(32'h0800_2024);
        emit16(16'h23FC); emit32(32'h4E71_7001); emit32(32'h0800_2028);
        emit16(16'h23FC); emit32(32'h4E75_4E71); emit32(32'h0800_202C);
        emit16(16'h4EB9); emit32(32'h0800_2020); // jsr ($08002020).l -> must return D0 = 42!
        emit16(16'h23C0); emit32(32'h0000_0510);

        // -------------------------------------------------------------------
        // Test 2b: Cross-16B-Line Unaligned Store-Then-Branch ($0800210E..$08002111)
        // -------------------------------------------------------------------
        emit16(16'h23FC); emit32(32'h4E71_7007); emit32(32'h0800_210C); // +$0E = 7007 (moveq #7,d0)
        emit16(16'h23FC); emit32(32'h4E75_4E71); emit32(32'h0800_2110); // +$10 = 4E75 (rts)
        emit16(16'h4EB9); emit32(32'h0800_210E); // warm both lines ($210 & $211) in I-cache
        emit16(16'h23C0); emit32(32'h0000_0514); // expect 7

        // Unaligned MOVE.L across line boundary ($0800210E) + immediate JSR (no CACR.CI!)
        emit16(16'h23FC); emit32(32'h7063_4E75); emit32(32'h0800_210E);
        emit16(16'h4EB9); emit32(32'h0800_210E);
        emit16(16'h23C0); emit32(32'h0000_0518); // expect 99 ($63)

        // -------------------------------------------------------------------
        // Test 3: Packer / LoadSeg Unpack-and-Jump Over Hot Stale Cached Lines
        // -------------------------------------------------------------------
        // Enable full I+D caches + bursts: CACR = $3111 (WA=1, DBE=1, ED=1, IBE=1, EI=1)
        emit16(16'h203C); emit32(32'h0000_3111);
        emit16(16'h4E7B); emit16(16'h0002);

        // Fill $08003000..$0800301F (2 cache lines) with stale "moveq #-1, d0 ; rts" (70FF 4E75)
        // and call BOTH lines so both are hot in I-cache!
        emit16(16'h247C); emit32(32'h0800_3000);
        emit16(16'h7007);
        loop_lbl = rom_pc;
        emit16(16'h24FC); emit32(32'h70FF_4E75); // move.l #$70FF4E75, (a2)+
        emit16(16'h51C8); emit16(16'h0000);
        patch_rel16(rom_pc - 2, loop_lbl);

        emit16(16'h4EB9); emit32(32'h0800_3000); // warm line 0 -> returns -1
        emit16(16'h4EB9); emit32(32'h0800_3010); // warm line 1 -> returns -1

        // Unpack XOR-$5A5A encrypted 16-word payload from $F80680 into $08003000
        // and jump IMMEDIATELY to $08003000 WITHOUT calling CacheClearU / CACR.CI!
        emit16(16'h207C); emit32(32'h00F8_0680); // movea.l #$00F80680, a0
        emit16(16'h227C); emit32(32'h0800_3000); // movea.l #$08003000, a1
        emit16(16'h720F);                        // moveq   #15, d1 (16 words)
        loop_lbl = rom_pc;
        emit16(16'h3018);                        // move.w  (a0)+, d0
        emit16(16'h0A40); emit16(16'h5A5A);      // eori.w  #$5A5A, d0
        emit16(16'h32C0);                        // move.w  d0, (a1)+
        emit16(16'h51C9); emit16(16'h0000);      // dbra    d1, loop_lbl
        patch_rel16(rom_pc - 2, loop_lbl);

        emit16(16'h4EB9); emit32(32'h0800_3000); // jsr ($08003000).l -> must return $10AD5E60!
        emit16(16'h23C0); emit32(32'h0000_051C);

        // -------------------------------------------------------------------
        // Test 4: CACR.CI / CACR.CD 1-Cycle Epoch Flush & Wrap-Around (EPOCH_MAX=8)
        // -------------------------------------------------------------------
        // Put code "moveq #55, d0 ; rts" ($7037_4E75) at $08003800 and data $11112222 at $08003900;
        // call & read once so both are cached at current epoch!
        emit16(16'h23FC); emit32(32'h7037_4E75); emit32(32'h0800_3800);
        emit16(16'h23FC); emit32(32'h1111_2222); emit32(32'h0800_3900);
        emit16(16'h4EB9); emit32(32'h0800_3800); // caches $08003800 in I-cache
        emit16(16'h2039); emit32(32'h0800_3900); // caches $08003900 in D-cache

        // Handshake Stage 1: ask SV testbench to backdoor-patch physical SDRAM at
        // $08003800 -> "moveq #88, d0 ; rts" ($7058_4E75) and $08003900 -> $9999AAAA
        // (simulating why stale epoch wrap would return 55 / $11112222 if not scrubbed!)
        emit16(16'h33FC); emit16(16'h0001); emit32(32'h0000_05F0);
        loop_lbl = rom_pc;
        emit16(16'h0C79); emit16(16'h0001); emit32(32'h0000_05F2); // cmpi.w #1, ($000005F2).l
        emit16(16'h66F6);                        // bne.s  loop_lbl (-10)

        // Issue 12 consecutive CACR.CI + CACR.CD flushes (wraps epoch past EPOCH_MAX=8
        // back to the exact same epoch number that $08003800 & $08003900 were cached at!)
        emit16(16'h720B);                        // moveq  #11, d1 (12 flushes)
        emit16(16'h203C); emit32(32'h0000_3919); // EI|IBE|CI + ED|DBE|WA|CD
        loop_lbl = rom_pc;
        emit16(16'h4E7B); emit16(16'h0002);      // movec  d0, cacr
        emit16(16'h51C9); emit16(16'h0000);      // dbra   d1, loop_lbl
        patch_rel16(rom_pc - 2, loop_lbl);

        // Now fetch $08003800 and read $08003900: MUST miss and read new backdoor values!
        emit16(16'h4EB9); emit32(32'h0800_3800);
        emit16(16'h23C0); emit32(32'h0000_0520); // expect 88 ($58)
        emit16(16'h2039); emit32(32'h0800_3900);
        emit16(16'h23C0); emit32(32'h0000_0524); // expect $9999AAAA

        // -------------------------------------------------------------------
        // Test 5: CAAR Entry Clear (CED / CEI) & Freeze Modes (FD / FI)
        // -------------------------------------------------------------------
        // Populate 4 dwords of line $08004000..$0800400C and burst-read $08004000 into D-cache
        emit16(16'h23FC); emit32(32'hA000_0000); emit32(32'h0800_4000);
        emit16(16'h23FC); emit32(32'hA000_0001); emit32(32'h0800_4004);
        emit16(16'h23FC); emit32(32'hA000_0002); emit32(32'h0800_4008);
        emit16(16'h23FC); emit32(32'hA000_0003); emit32(32'h0800_400C);
        emit16(16'h23FC); emit32(32'hF000_1111); emit32(32'h0800_4100);
        emit16(16'h2039); emit32(32'h0800_4000); // DBE=1 bursts all 4 dwords into D-cache!

        // Clear ONLY dword 1 ($08004004) via CAAR + CED, disabling DBE so miss fills only dw1
        emit16(16'h203C); emit32(32'h0800_4004);
        emit16(16'h4E7B); emit16(16'h0802);      // movec d0, caar
        emit16(16'h203C); emit32(32'h0000_0511); // ED=1, CED=1, DBE=0, IBE=1, EI=1
        emit16(16'h4E7B); emit16(16'h0002);      // movec d0, cacr

        // Handshake Stage 2: SV backdoor-modifies SDRAM at BOTH $08004004 ($B0000001)
        // and $08004008 ($B0000002) and $08004100 ($F0002222)
        emit16(16'h33FC); emit16(16'h0002); emit32(32'h0000_05F0);
        loop_lbl = rom_pc;
        emit16(16'h0C79); emit16(16'h0002); emit32(32'h0000_05F2);
        emit16(16'h66F6);

        // Read $08004004 (was cleared by CED -> misses and sees $B0000001!)
        // Read $08004008 (sibling dword NOT cleared -> hits D-cache and sees $A0000002!)
        emit16(16'h2039); emit32(32'h0800_4004);
        emit16(16'h23C0); emit32(32'h0000_0528); // expect $B0000001
        emit16(16'h2039); emit32(32'h0800_4008);
        emit16(16'h23C0); emit32(32'h0000_052C); // expect $A0000002

        // Enable Freeze D-Cache (FD=1: CACR = $0311 -> ED=1, FD=1, IBE=1, EI=1)
        emit16(16'h203C); emit32(32'h0000_0311);
        emit16(16'h4E7B); emit16(16'h0002);
        emit16(16'h33FC); emit16(16'h0020); emit32(32'h0000_05E0); // snapshot dc_miss
        emit16(16'h2039); emit32(32'h0800_4100); // miss 1 (must NOT allocate!)
        emit16(16'h2039); emit32(32'h0800_4100); // miss 2 (must ALSO miss!)
        emit16(16'h33FC); emit16(16'h0021); emit32(32'h0000_05E0);
        emit16(16'h23C0); emit32(32'h0000_0530); // expect $F0002222

        // Write-through to frozen valid line $08004008 updates both frozen cache & SDRAM
        emit16(16'h23FC); emit32(32'hDEAD_C0DE); emit32(32'h0800_4008);
        emit16(16'h2039); emit32(32'h0800_4008);
        emit16(16'h23C0); emit32(32'h0000_0534); // expect $DEADC0DE

        // -------------------------------------------------------------------
        // Test 6: Strict No-Write-Allocate (WA=1 Ignored) & Unaligned Fast RAM Splits
        // -------------------------------------------------------------------
        // Re-enable full caches + WA=1 + CD=1 ($3911 -> WA=1, DBE=1, CD=1, ED=1, IBE=1, EI=1)
        emit16(16'h203C); emit32(32'h0000_3911);
        emit16(16'h4E7B); emit16(16'h0002);

        // Write to cold address $08005000 while WA=1, then snapshot dc_miss and read $08005000:
        // read MUST miss (proving WA=1 did NOT allocate on write!)
        emit16(16'h23FC); emit32(32'hCAFE_F00D); emit32(32'h0800_5000);
        emit16(16'h33FC); emit16(16'h0030); emit32(32'h0000_05E0);
        emit16(16'h2039); emit32(32'h0800_5000); // read miss -> bursts $08005000..$0800500F!
        emit16(16'h33FC); emit16(16'h0031); emit32(32'h0000_05E0);

        // Warm adjacent line $08005010..$0800501F in D-cache too
        emit16(16'h23FC); emit32(32'h1122_3344); emit32(32'h0800_500C);
        emit16(16'h23FC); emit32(32'h5566_7788); emit32(32'h0800_5010);
        emit16(16'h2039); emit32(32'h0800_5010); // bursts line $08005010..$0800501F into D-cache

        // Cross-16B-line unaligned MOVE.L write at $0800500E (hits line $500 dw3 AND line $501 dw0!)
        //   $0800500C becomes $1122_AABB, $08005010 becomes $CCDD_7788
        emit16(16'h23FC); emit32(32'hAABB_CCDD); emit32(32'h0800_500E);
        // Odd cross-dword MOVE.W write at $08005003 (hits line $500 dw0 byte3 & dw1 byte0)
        emit16(16'h23FC); emit32(32'h0102_0304); emit32(32'h0800_5004);
        emit16(16'h33FC); emit16(16'hEE77);      emit32(32'h0800_5003);

        // Read back unaligned & aligned values through D-cache
        emit16(16'h2039); emit32(32'h0800_500E); // unaligned cross-line .L read
        emit16(16'h23C0); emit32(32'h0000_0538); // expect $AABBCCDD
        emit16(16'h2039); emit32(32'h0800_5000); // expect $CAFEE0EE? $CAFE_F0EE!
        emit16(16'h23C0); emit32(32'h0000_053C);
        emit16(16'h2039); emit32(32'h0800_5004); // expect $7702_0304!
        emit16(16'h23C0); emit32(32'h0000_0540);

        // -------------------------------------------------------------------
        // Test 7: Non-Cacheable Spaces & Execution During /BR + /BGACK Bus Grant
        // -------------------------------------------------------------------
        // Copy Fast RAM grant-workload ($F80700 -> $08006000, 13 longwords)
        emit16(16'h227C); emit32(32'h00F8_0700);
        emit16(16'h247C); emit32(32'h0800_6000);
        emit16(16'h700C);
        loop_lbl = rom_pc;
        emit16(16'h24D9);
        emit16(16'h51C8); emit16(16'h0000);
        patch_rel16(rom_pc - 2, loop_lbl);

        // Snapshot D-cache counters, then read Chip RAM ($000600), Ranger RAM ($C00100),
        // CIA-B ($BFD100), and live VHPOSR ($DFF006) twice!
        emit16(16'h33FC); emit16(16'h0040); emit32(32'h0000_05E0);
        emit16(16'h3039); emit32(32'h0000_0600); // Chip RAM -> $C11F
        emit16(16'h3239); emit32(32'h00C0_0100); // Ranger RAM -> $C001
        emit16(16'h1439); emit32(32'h00BF_D100); // CIA-B -> $A5
        emit16(16'h3639); emit32(32'h00DF_F006); // VHPOSR read 1 -> D3
        emit16(16'h3839); emit32(32'h00DF_F006); // VHPOSR read 2 -> D4
        emit16(16'h33FC); emit16(16'h0041); emit32(32'h0000_05E0);

        emit16(16'h33C0); emit32(32'h0000_0544); // $C11F
        emit16(16'h33C1); emit32(32'h0000_0546); // $C001
        emit16(16'h13C2); emit32(32'h0000_0548); // $A5
        emit16(16'h33C3); emit32(32'h0000_054A); // VHPOSR 1
        emit16(16'h33C4); emit32(32'h0000_054C); // VHPOSR 2

        // Jump into Fast RAM ($08006000): the routine itself triggers /BR + /BGACK
        // on the 68000 socket and then executes its I-cache + D-cache + SDRAM loop
        // entirely inside local Fast RAM while /BGACK holds the socket!
        emit16(16'h4EB9); emit32(32'h0800_6000);
        emit16(16'h23C0); emit32(32'h0000_0550); // waits for /BGACK release, then writes Chip RAM ($30)!

        // -------------------------------------------------------------------
        // Test 8: I-Cache CAAR+CEI, FI=1 Freeze, & $F80000 ROM-Write Snoop
        // -------------------------------------------------------------------
        // Populate two 4-byte functions inside the same 16B line $08007000..$0800700F:
        //   $08007000 (dw=0): moveq #10, d0 ; rts ($700A_4E75)
        //   $08007008 (dw=2): moveq #20, d0 ; rts ($7014_4E75)
        emit16(16'h23FC); emit32(32'h700A_4E75); emit32(32'h0800_7000);
        emit16(16'h23FC); emit32(32'h7014_4E75); emit32(32'h0800_7008);
        emit16(16'h4EB9); emit32(32'h0800_7000); // IBE=1 bursts all 4 dwords (dw0..dw3) into I-cache!

        // Clear ONLY dw0 ($08007000) via CAAR + CEI while simultaneously setting FI=1 (Freeze I-cache!)
        emit16(16'h203C); emit32(32'h0800_7000);
        emit16(16'h4E7B); emit16(16'h0802);      // movec d0, caar
        emit16(16'h203C); emit32(32'h0000_0107); // ED=1, FI=1, CEI=1, EI=1 (IBE=0)
        emit16(16'h4E7B); emit16(16'h0002);      // movec d0, cacr

        // Handshake Stage 4: SV backdoor-patches $08007000 -> moveq #30,d0;rts ($701E_4E75)
        // and $08007008 -> moveq #40,d0;rts ($7028_4E75)
        emit16(16'h33FC); emit16(16'h0004); emit32(32'h0000_05F0);
        loop_lbl = rom_pc;
        emit16(16'h0C79); emit16(16'h0004); emit32(32'h0000_05F2);
        emit16(16'h66F6);

        // Snapshot ic_miss, call $08007000 TWICE (both must miss & return 30 because dw0 was
        // cleared by CEI and FI=1 prevents reallocation!), then call $08007008 (must HIT
        // frozen I-cache dw2 and return 20!)
        emit16(16'h33FC); emit16(16'h0050); emit32(32'h0000_05E0);
        emit16(16'h4EB9); emit32(32'h0800_7000);
        emit16(16'h4EB9); emit32(32'h0800_7000);
        emit16(16'h33FC); emit16(16'h0051); emit32(32'h0000_05E0);
        emit16(16'h23C0); emit32(32'h0000_0554); // expect 30

        emit16(16'h4EB9); emit32(32'h0800_7008);
        emit16(16'h23C0); emit32(32'h0000_0558); // expect 20 (sibling dw2 preserved!)

        // Unfreeze I-cache (EI=1, IBE=1 -> $0111), warm $F80600 ROM loop so it's cached,
        // then write to $F80600 ROM space (must invalidate ROM I-cache!) and call $F80600 again!
        emit16(16'h203C); emit32(32'h0000_0111);
        emit16(16'h4E7B); emit16(16'h0002);
        emit16(16'h4EB9); emit32(32'h00F8_0600); // ensure $F80600 is hot in I-cache
        emit16(16'h33FC); emit16(16'h0000); emit32(32'h00F8_0600); // write to ROM window -> invalidates!
        emit16(16'h33FC); emit16(16'h0052); emit32(32'h0000_05E0);
        emit16(16'h4EB9); emit32(32'h00F8_0600); // must re-fetch 8 socket beats from ROM!
        emit16(16'h33FC); emit16(16'h0053); emit32(32'h0000_05E0);

        // Final Step 5 completion magic: $CA5E0500 ("CACHE 05!")
        emit16(16'h23FC); emit32(32'hCA5E_0500); emit32(32'h0000_0500);
        emit16(16'h4E72); emit16(16'h2700);      // stop #$2700
    end

    // -----------------------------------------------------------------------
    // 8. Measurement Probes & Interactive Handshake Responders
    // -----------------------------------------------------------------------
    int unsigned t_uncached_start = 0, t_uncached_end = 0;
    int unsigned t_cached_start   = 0, t_cached_end   = 0;
    int unsigned rom_reads_before = 0, rom_reads_after = 0;
    int unsigned fd_miss_before   = 0, fd_miss_after   = 0;
    int unsigned wa_miss_before   = 0, wa_miss_after   = 0;
    int unsigned nc_dhit_before   = 0, nc_dhit_after   = 0;
    int unsigned nc_dmiss_before  = 0, nc_dmiss_after  = 0;
    int unsigned fi_imiss_before  = 0, fi_imiss_after  = 0;
    int unsigned rom_wr_before    = 0, rom_wr_after    = 0;
    logic        saw_fast_exec_during_bgack = 1'b0;

    logic [15:0] prev_marker = 16'h0000;
    always @(posedge clk_12x_revc) begin
        logic [15:0] m;
        m = chip16(16'h05E0);
        if (m != prev_marker) begin
            prev_marker <= m;
            case (m)
                16'h0010: t_uncached_start = sim_12x_cycles;
                16'h0011: t_uncached_end   = sim_12x_cycles;
                16'h0012: t_cached_start   = sim_12x_cycles;
                16'h0013: t_cached_end     = sim_12x_cycles;
                16'h0014: rom_reads_before = mb_rom_loop_reads;
                16'h0015: rom_reads_after  = mb_rom_loop_reads;
                16'h0020: fd_miss_before   = u_dut.dc_miss_cnt;
                16'h0021: fd_miss_after    = u_dut.dc_miss_cnt;
                16'h0030: wa_miss_before   = u_dut.dc_miss_cnt;
                16'h0031: wa_miss_after    = u_dut.dc_miss_cnt;
                16'h0040: begin
                    nc_dhit_before  = u_dut.dc_hit_cnt;
                    nc_dmiss_before = u_dut.dc_miss_cnt;
                end
                16'h0041: begin
                    nc_dhit_after  = u_dut.dc_hit_cnt;
                    nc_dmiss_after = u_dut.dc_miss_cnt;
                end
                16'h0050: fi_imiss_before = u_dut.ic_miss_cnt;
                16'h0051: fi_imiss_after  = u_dut.ic_miss_cnt;
                16'h0052: rom_wr_before   = mb_rom_loop_reads;
                16'h0053: rom_wr_after    = mb_rom_loop_reads;
                default: ;
            endcase
        end

        if (!bgack_n && (u_dut.u_cpu.pc >= 32'h0800_6008) && (u_dut.u_cpu.pc <= 32'h0800_6040)) begin
            if (u_dut.fast_req_valid) begin
                saw_fast_exec_during_bgack <= 1'b1;
            end
        end
    end

    // Respond to Stage 1, Stage 2, and Stage 3 handshakes on ($000005F0).W
    initial begin
        // Stage 1: Backdoor SDRAM update for Epoch Wrap-Around Test
        //   $08003800 -> physical SDRAM {1'b1, 24'h00_3800} = 25'h100_3800
        //   $08003900 -> physical SDRAM {1'b1, 24'h00_3900} = 25'h100_3900
        while (chip16(16'h05F0) != 16'h0001) @(posedge clk_12x_revc);
        u_sdram_chip.backdoor_write32(25'h100_3800, 32'h7058_4E75); // moveq #88, d0 ; rts
        u_sdram_chip.backdoor_write32(25'h100_3900, 32'h9999_AAAA);
        mb_chip_ram[16'h05F2] = 8'h00;
        mb_chip_ram[16'h05F3] = 8'h01;

        // Stage 2: Backdoor SDRAM update for CAAR CED & FD Freeze Test
        while (chip16(16'h05F0) != 16'h0002) @(posedge clk_12x_revc);
        u_sdram_chip.backdoor_write32(25'h100_4004, 32'hB000_0001);
        u_sdram_chip.backdoor_write32(25'h100_4008, 32'hB000_0002);
        u_sdram_chip.backdoor_write32(25'h100_4100, 32'hF000_2222);
        mb_chip_ram[16'h05F2] = 8'h00;
        mb_chip_ram[16'h05F3] = 8'h02;

        // Stage 3: Assert /BR -> wait /BG -> assert /BGACK for 1,200 12x clocks!
        while (chip16(16'h05F0) != 16'h0003) @(posedge clk_12x_revc);
        br_n = 1'b0;
        while (bg_n !== 1'b0) @(posedge clk_12x_revc);
        @(posedge clk_12x_revc);
        bgack_n = 1'b0;
        br_n    = 1'b1;
        repeat (1200) @(posedge clk_12x_revc);
        bgack_n = 1'b1;

        // Stage 4: Backdoor SDRAM update for CAAR+CEI & FI=1 Frozen I-Cache Test
        while (chip16(16'h05F0) != 16'h0004) @(posedge clk_12x_revc);
        u_sdram_chip.backdoor_write32(25'h100_7000, 32'h701E_4E75); // moveq #30, d0 ; rts
        u_sdram_chip.backdoor_write32(25'h100_7008, 32'h7028_4E75); // moveq #40, d0 ; rts
        mb_chip_ram[16'h05F2] = 8'h00;
        mb_chip_ram[16'h05F3] = 8'h04;
    end

    // -----------------------------------------------------------------------
    // 9. Self-Checking Assertions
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
        #35_000_000;
        $fatal(1, "FATAL: Step 5 cache watchdog timeout! (pc=$%08x, state=%0d, c_state=%0d, stage=$%04x)",
                 u_dut.u_cpu.pc, u_dut.u_cpu.state, u_dut.u_cache.c_state, chip16(16'h05F0));
    end

    initial begin
        int unsigned uncached_clks;
        int unsigned cached_clks;

        while (!((chip32(16'h0500) == 32'hCA5E_0500) && (u_dut.u_cpu.state == 7'd80))) begin
            @(posedge clk_12x_revc);
        end
        repeat (8) @(posedge clk_12x_revc);

        uncached_clks = t_uncached_end - t_uncached_start;
        cached_clks   = t_cached_end   - t_cached_start;

        // --- Test 1 Checks: I-Cache + ILB + 2x BL=4 Speedup (Fast RAM & ROM) ---
        check((chip32(16'h0504) == 32'd512) && (chip32(16'h0508) == 32'd512) &&
              (cached_clks * 2 < uncached_clks),
              $sformatf("Step 5.1a: Fast RAM loop >2x faster with I-cache+ILB+IBE (%0d -> %0d 12x clks)",
                        uncached_clks, cached_clks));
        check((chip32(16'h050C) == 32'd48) && (rom_reads_before == 8) &&
              ((rom_reads_after - rom_reads_before) == 0),
              $sformatf("Step 5.1b: Cached Kickstart ROM ($F80600) 16-iter loop ran with 0 socket beats (warm=%0d, cached_delta=%0d)",
                        rom_reads_before, rom_reads_after - rom_reads_before));

        // --- Test 2 Checks: Store-Then-Branch Coherency (Intra-ILB & Cross-Line) ---
        check(chip32(16'h0510) == 32'd42,
              $sformatf("Step 5.2a: Intra-line store-then-branch invalidated active ILB & EBR line (got %0d)",
                        chip32(16'h0510)));
        check((chip32(16'h0514) == 32'd7) && (chip32(16'h0518) == 32'd99),
              $sformatf("Step 5.2b: Cross-16B-line unaligned store at $0800210E invalidated both lines (7 -> %0d)",
                        chip32(16'h0518)));
        check(u_dut.smc_snoop_cnt >= 32'd5,
              $sformatf("Step 5.2c: Store-commit I-cache snoop counter recorded %0d coherent line invalidations",
                        u_dut.smc_snoop_cnt));

        // --- Test 3 Check: Packer / LoadSeg Unpack-and-Jump Without CacheClearU ---
        check(chip32(16'h051C) == 32'h10AD_5E60,
              $sformatf("Step 5.3: Packer/LoadSeg unpack over hot cached lines executed new payload ($%08x)",
                        chip32(16'h051C)));

        // --- Test 4 Check: CACR.CI / CACR.CD Epoch Flush & Wrap-Around Scrub ---
        check((chip32(16'h0520) == 32'd88) && (chip32(16'h0524) == 32'h9999_AAAA),
              $sformatf("Step 5.4: CACR.CI/CD epoch flush & wrap-around scrub (EPOCH_MAX=8) prevented stale hits (I=%0d, D=$%08x)",
                        chip32(16'h0520), chip32(16'h0524)));

        // --- Test 5 Checks: CAAR Entry Clear (CED) & Freeze Mode (FD) ---
        check((chip32(16'h0528) == 32'hB000_0001) && (chip32(16'h052C) == 32'hA000_0002),
              $sformatf("Step 5.5a: CAAR+CED cleared target dword ($%08x) while preserving sibling dword ($%08x)",
                        chip32(16'h0528), chip32(16'h052C)));
        check((chip32(16'h0530) == 32'hF000_2222) && ((fd_miss_after - fd_miss_before) == 2),
              $sformatf("Step 5.5b: Frozen D-cache (FD=1) did not allocate on repeated misses (misses=%0d)",
                        fd_miss_after - fd_miss_before));
        check((chip32(16'h0534) == 32'hDEAD_C0DE) &&
              (u_sdram_chip.backdoor_read32(25'h100_4008) == 32'hDEAD_C0DE),
              "Step 5.5c: Write-through to frozen valid D-cache entry updated both cache and physical SDRAM");

        // --- Test 6 Checks: Strict No-Write-Allocate (WA=1) & Unaligned Write-Through ---
        check((wa_miss_after - wa_miss_before) == 1,
              $sformatf("Step 5.6a: Write miss with CACR.WA=1 did NOT allocate (subsequent read missed=%0d)",
                        wa_miss_after - wa_miss_before));
        check((chip32(16'h0538) == 32'hAABB_CCDD) &&
              (chip32(16'h053C) == 32'hCAFE_F0EE) &&
              (chip32(16'h0540) == 32'h7702_0304),
              "Step 5.6b: Cross-line unaligned .L ($0800500E) and odd .W ($08005003) hits returned exact data");
        check((u_sdram_chip.backdoor_read32(25'h100_5000) == 32'hCAFE_F0EE) &&
              (u_sdram_chip.backdoor_read32(25'h100_5004) == 32'h7702_0304) &&
              (u_sdram_chip.backdoor_read32(25'h100_500C) == 32'h1122_AABB) &&
              (u_sdram_chip.backdoor_read32(25'h100_5010) == 32'hCCDD_7788),
              "Step 5.6c: Write-through committed all unaligned byte lanes directly to physical SDRAM");

        // --- Test 7 Checks: Non-Cacheable Motherboard Spaces & /BR+/BGACK Execution ---
        check(((nc_dhit_after - nc_dhit_before) == 0) &&
              ((nc_dmiss_after - nc_dmiss_before) == 0) &&
              (chip16(16'h0544) == 16'hC11F) &&
              (chip16(16'h0546) == 16'hC001) &&
              (mb_chip_ram[16'h0548] == 8'hA5),
              "Step 5.7a: Chip RAM, Ranger RAM, and CIA-B bypassed D-cache completely (0 hits, 0 misses)");
        check((mb_vhposr_reads == 2) && (chip16(16'h054A) != chip16(16'h054C)),
              $sformatf("Step 5.7b: Custom VHPOSR ($DFF006) produced 2 live socket reads ($%04x -> $%04x)",
                        chip16(16'h054A), chip16(16'h054C)));
        check(saw_fast_exec_during_bgack && (chip32(16'h0550) == 32'd48),
              "Step 5.7c: CPU executed I-cache, D-cache, and Fast RAM SDRAM cycles while socket held in /BGACK");

        // --- Test 8 Checks: I-Cache CAAR+CEI, FI=1 Freeze, & ROM Write Invalidation ---
        check((chip32(16'h0554) == 32'd30) && (chip32(16'h0558) == 32'd20) &&
              ((fi_imiss_after - fi_imiss_before) >= 2),
              $sformatf("Step 5.8a: I-cache CAAR+CEI & FI=1 cleared dw0 (%0d, non-allocating) and kept sibling dw2 (%0d)",
                        chip32(16'h0554), chip32(16'h0558)));
        check((rom_wr_after - rom_wr_before) == 8,
              $sformatf("Step 5.8b: Write to $F80600 ROM window invalidated cached ROM lines (refetched %0d socket beats)",
                        rom_wr_after - rom_wr_before));

        check((u_sdram_chip.timing_errors == 0) && (cbt_leak_errors == 0) &&
              (u_dut.phase_slip_cnt == 16'd0) && (u_dut.core_halted === 1'b0),
              $sformatf("Step 5.9: Zero SDRAM timing errors, zero CBT3861 leaks, zero phase slips (ic_hits=%0d, dc_hits=%0d)",
                        u_dut.ic_hit_cnt, u_dut.dc_hit_cnt));

        if (fail_cnt == 0) begin
            $display("PASS: tb_step5_cache (%0d checks passed)", pass_cnt);
            $finish(0);
        end else begin
            $fatal(1, "FAIL: tb_step5_cache (%0d failed, %0d passed)", fail_cnt, pass_cnt);
        end
    end

endmodule
