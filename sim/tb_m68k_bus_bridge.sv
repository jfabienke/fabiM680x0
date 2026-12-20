// Step 2 self-checking simulation: m68k_bus_bridge against an Amiga 68000
// motherboard Bus Functional Model (BFM).
// See docs/04-bus-bridge.md and docs/07-bring-up.md.

`timescale 1ns/1ps

module tb_m68k_bus_bridge;
    import amiga_bus_pkg::*;

    // Clocks & POR
    logic        clk_7m;
    logic        clk_12x;
    logic        ext_por_n;

    // Configuration & fault inputs
    logic [3:0]  z2_fast_mb;
    logic        local_rom_en;
    logic        cpu_double_bus_fault;
    logic        cpu_reset_instr;

    // CPU request/response interface
    logic        req_valid;
    logic        req_ready;
    logic        req_write;
    logic        req_rmw;
    bus_size_e   req_size;
    logic [31:0] req_addr;
    logic [31:0] req_wdata;
    logic [2:0]  req_fc;
    logic [2:0]  req_iack_level;

    logic        resp_valid;
    logic [31:0] resp_rdata;
    logic        resp_berr;
    logic        resp_tas_trap;
    logic [7:0]  resp_iack_vector;
    logic [3:0]   resp_space;
    logic        resp_cacheable_i;
    logic        resp_cacheable_d;
    logic        resp_serialized;

    logic [2:0]  cpu_ipl_level;
    logic        cpu_reset_n;
    logic        slave_reset;

    // Diagnostics
    logic        ovl_state;
    logic [3:0]  reset_retries;
    logic [15:0] phase_slip_cnt;
    logic        core_halted;
    logic        passive_mode;
    logic        bus_granted;

    // Local Fast RAM (SDRAM) model signals
    logic        fast_req_valid;
    logic        fast_req_ready;
    logic        fast_req_write;
    logic [24:0] fast_req_addr;
    logic [3:0]  fast_req_ben;
    logic [31:0] fast_req_wdata;
    logic        fast_resp_valid;
    logic [31:0] fast_resp_rdata;

    // Local ROM overlay model signals
    logic        rom_req_valid;
    logic [18:0] rom_req_addr;
    logic        rom_resp_valid;
    logic [31:0] rom_resp_rdata;

    // 68000 socket signals
    logic [23:1] a_out;
    logic        a_oe;
    logic [2:0]  fc_out;
    logic        ctrl_oe;
    logic        as_n_out;
    logic        uds_n_out;
    logic        lds_n_out;
    logic        rw_out;
    logic        vma_n_out;
    logic        e_clk_out;
    logic        bg_n_out;
    logic        bg_oe;

    logic [15:0] d_in;
    logic [15:0] d_out;
    logic        d_oe;

    logic        reset_n_in;
    logic        reset_n_oe;
    logic        halt_n_in;
    logic        halt_n_oe;

    logic        dtack_n;
    logic        vpa_n;
    logic        berr_n;
    logic        br_n;
    logic        bgack_n;
    logic [2:0]  ipl_n;
    logic        cfgin_n;
    logic        cfgout_n;

    logic        d_lo_oe;
    logic        d_hi_oe;
    logic        a_hi_oe;
    logic        a_md_oe;
    logic        a_lo_oe;

    // Resolved socket bus wires (modeling pull-ups and tri-states)
    wire [23:1] sock_a     = a_oe    ? a_out     : 23'h7FFFFF;
    wire [2:0]  sock_fc    = ctrl_oe ? fc_out    : 3'b111;
    wire        sock_as_n  = ctrl_oe ? as_n_out  : 1'b1;
    wire        sock_uds_n = ctrl_oe ? uds_n_out : 1'b1;
    wire        sock_lds_n = ctrl_oe ? lds_n_out : 1'b1;
    wire        sock_rw    = ctrl_oe ? rw_out    : 1'b1;
    wire        sock_vma_n = ctrl_oe ? vma_n_out : 1'b1;
    wire        sock_e_clk = ctrl_oe ? e_clk_out : 1'b0;
    wire        sock_bg_n  = bg_oe   ? bg_n_out  : 1'b1;

    logic       ext_reset_low = 1'b0;
    logic       ext_halt_low  = 1'b0;
    assign reset_n_in = (!reset_n_oe && !ext_reset_low);
    assign halt_n_in  = (!halt_n_oe  && !ext_halt_low);

    logic [15:0] bfm_d_out = 16'hFFFF;
    logic        bfm_d_oe  = 1'b0;
    assign d_in = d_oe ? d_out : (bfm_d_oe ? bfm_d_out : 16'hFFFF);

    // -----------------------------------------------------------------------
    // Clock generation: 12x clock (period 12 ns -> ~83.33 MHz in sim) and
    // phase-aligned 7 MHz clock (period 144 ns = 12 * 12 ns).
    // -----------------------------------------------------------------------
    int unsigned clk12_phase = 0;
    initial begin
        clk_12x = 1'b0;
        clk_7m  = 1'b0;
    end
    always #6 clk_12x = ~clk_12x;

    always @(posedge clk_12x) begin
        if (clk12_phase == 11) begin
            clk12_phase <= 0;
            clk_7m      <= 1'b1;
        end else begin
            clk12_phase <= clk12_phase + 1;
            if (clk12_phase == 5) begin
                clk_7m <= 1'b0;
            end
        end
    end

    // -----------------------------------------------------------------------
    // DUT instantiation
    // -----------------------------------------------------------------------
    m68k_bus_bridge #(
        .RESET_HOLD_7M_CYCLES   (8),
        .PASSIVE_WAIT_7M_CYCLES (32),
        .RST_INSTR_7M_CYCLES    (8),
        .MAX_RESET_RETRIES      (15)
    ) dut (
        .clk_12x_revc         (clk_12x),
        .clk_7m_revc          (clk_7m),
        .ext_por_n            (ext_por_n),
        .sdram_init_done      (1'b1),
        .z2_fast_mb           (z2_fast_mb),
        .z2_slot_mode         (1'b0),
        .z2_slot_mask         (8'hFF),
        .local_rom_en         (local_rom_en),
        .cpu_double_bus_fault (cpu_double_bus_fault),
        .cpu_reset_instr      (cpu_reset_instr),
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
        .resp_iack_vector     (resp_iack_vector),
        .resp_space           (resp_space),
        .resp_cacheable_i     (resp_cacheable_i),
        .resp_cacheable_d     (resp_cacheable_d),
        .resp_serialized      (resp_serialized),
        .cpu_ipl_level        (cpu_ipl_level),
        .cpu_reset_n          (cpu_reset_n),
        .slave_reset          (slave_reset),
        .ovl_state            (ovl_state),
        .reset_retries        (reset_retries),
        .phase_slip_cnt       (phase_slip_cnt),
        .core_halted          (core_halted),
        .passive_mode         (passive_mode),
        .bus_granted          (bus_granted),
        .fast_req_valid       (fast_req_valid),
        .fast_req_ready       (fast_req_ready),
        .fast_req_write       (fast_req_write),
        .fast_req_addr        (fast_req_addr),
        .fast_req_ben         (fast_req_ben),
        .fast_req_wdata       (fast_req_wdata),
        .fast_resp_valid      (fast_resp_valid),
        .fast_resp_rdata      (fast_resp_rdata),
        .rom_req_valid        (rom_req_valid),
        .rom_req_addr         (rom_req_addr),
        .rom_resp_valid       (rom_resp_valid),
        .rom_resp_rdata       (rom_resp_rdata),
        .cfgin_n_sync         (),
        .z2_cfgout_en         (1'b0),
        .z2_cfgout_n_in       (1'b1),
        .z2io_hit             (1'b0),
        .z2io_req_valid       (),
        .z2io_req_write       (),
        .z2io_req_uds_n       (),
        .z2io_req_lds_n       (),
        .z2io_req_addr        (),
        .z2io_req_wdata       (),
        .z2io_tx_done         (),
        .z2io_resp_valid      (1'b0),
        .z2io_resp_rdata      (16'd0),
        .a_out                (a_out),
        .a_oe                 (a_oe),
        .fc_out               (fc_out),
        .ctrl_oe              (ctrl_oe),
        .as_n_out             (as_n_out),
        .uds_n_out            (uds_n_out),
        .lds_n_out            (lds_n_out),
        .rw_out               (rw_out),
        .vma_n_out            (vma_n_out),
        .e_clk_out            (e_clk_out),
        .bg_n_out             (bg_n_out),
        .bg_oe                (bg_oe),
        .d_in                 (d_in),
        .d_out                (d_out),
        .d_oe                 (d_oe),
        .reset_n_in           (reset_n_in),
        .reset_n_oe           (reset_n_oe),
        .halt_n_in            (halt_n_in),
        .halt_n_oe            (halt_n_oe),
        .dtack_n              (dtack_n),
        .vpa_n                (vpa_n),
        .berr_n               (berr_n),
        .br_n                 (br_n),
        .bgack_n              (bgack_n),
        .ipl_n                (ipl_n),
        .cfgin_n              (cfgin_n),
        .cfgout_n             (cfgout_n),
        .d_lo_oe              (d_lo_oe),
        .d_hi_oe              (d_hi_oe),
        .a_hi_oe              (a_hi_oe),
        .a_md_oe              (a_md_oe),
        .a_lo_oe              (a_lo_oe)
    );

    // -----------------------------------------------------------------------
    // Local ROM & Local Fast RAM simulation models
    // -----------------------------------------------------------------------
    logic [31:0] sim_rom [0:63];
    logic [31:0] sim_fast_ram [0:1023];

    initial begin
        for (int i = 0; i < 64; i++) begin
            sim_rom[i] = 32'hF800_0000 + i;
        end
        // Kickstart initial SSP ($000000) and initial PC ($000004)
        sim_rom[0] = 32'h1114_4EF9;
        sim_rom[1] = 32'h00F8_00D2;

        for (int i = 0; i < 1024; i++) begin
            sim_fast_ram[i] = 32'hDEAD_0000 + i;
        end
    end

    assign fast_req_ready = 1'b1;

    always_ff @(posedge clk_12x or negedge ext_por_n) begin
        if (!ext_por_n) begin
            rom_resp_valid  <= 1'b0;
            rom_resp_rdata  <= 32'd0;
            fast_resp_valid <= 1'b0;
            fast_resp_rdata <= 32'd0;
        end else begin
            rom_resp_valid  <= rom_req_valid;
            rom_resp_rdata  <= sim_rom[rom_req_addr[7:2]];

            fast_resp_valid <= fast_req_valid;
            if (fast_req_valid) begin
                logic [9:0] idx;
                idx = fast_req_addr[11:2] ^ {fast_req_addr[24:23], 8'd0};
                if (fast_req_write) begin
                    if (fast_req_ben[3]) sim_fast_ram[idx][31:24] <= fast_req_wdata[31:24];
                    if (fast_req_ben[2]) sim_fast_ram[idx][23:16] <= fast_req_wdata[23:16];
                    if (fast_req_ben[1]) sim_fast_ram[idx][15:8]  <= fast_req_wdata[15:8];
                    if (fast_req_ben[0]) sim_fast_ram[idx][7:0]   <= fast_req_wdata[7:0];
                end
                fast_resp_rdata <= sim_fast_ram[idx];
            end
        end
    end

    // -----------------------------------------------------------------------
    // 68000 Motherboard Bus Functional Model (Gary + Chip RAM + CIAs + Custom)
    // -----------------------------------------------------------------------
    logic [7:0]  mb_chip_ram [0:16383];
    logic [7:0]  mb_cia_a    [0:15];
    logic [7:0]  mb_cia_b    [0:15];
    logic        mb_ovl = 1'b1;
    logic [15:0] mb_vhposr = 16'h0100;

    // Recording log of observed socket cycles for verification
    int unsigned mb_cycle_count = 0;
    logic [23:0] last_mb_byte_addr = 24'd0;
    logic [23:0] prev_mb_byte_addr = 24'd0;
    logic [15:0] last_mb_wdata = 16'd0;
    logic [15:0] prev_mb_wdata = 16'd0;
    logic        last_mb_uds_n = 1'b1;
    logic        last_mb_lds_n = 1'b1;
    logic        prev_mb_uds_n = 1'b1;
    logic        prev_mb_lds_n = 1'b1;
    logic [2:0]  last_mb_fc    = 3'd0;
    logic        last_mb_was_vpa = 1'b0;
    logic        last_mb_saw_vma = 1'b0;

    // Configurable wait states & error injection for BFM
    int unsigned bfm_wait_7m_cycles = 0;
    logic        bfm_inject_retry_once = 1'b0;
    logic        bfm_inject_berr_once  = 1'b0;

    int unsigned errors = 0;

    initial begin
        for (int i = 0; i < 16384; i++) begin
            mb_chip_ram[i] = 8'hA0 ^ i[7:0];
        end
        // Distinct sentinel in Chip RAM at $000000..$000007 so an un-overlaid
        // read is immediately distinguishable from Kickstart ROM.
        mb_chip_ram[0] = 8'hC0; mb_chip_ram[1] = 8'hDE;
        mb_chip_ram[2] = 8'hCA; mb_chip_ram[3] = 8'hFE;
        mb_chip_ram[4] = 8'hFA; mb_chip_ram[5] = 8'hCE;
        mb_chip_ram[6] = 8'hBE; mb_chip_ram[7] = 8'hEF;

        for (int i = 0; i < 16; i++) begin
            mb_cia_a[i] = 8'h00;
            mb_cia_b[i] = 8'h00;
        end
        mb_cia_a[0] = 8'h01; // OVL = 1 at power-on
    end

    // Reset tracking in motherboard BFM
    always @(negedge reset_n_in) begin
        mb_ovl <= 1'b1;
        mb_cia_a[0] <= 8'h01;
    end

    // Live VHPOSR beam counter increments every 7 MHz cycle
    always @(posedge clk_7m) begin
        mb_vhposr <= mb_vhposr + 16'h0001;
    end

    // E clock duty-cycle monitor (must be 6 clocks low, 4 clocks high of 7 MHz)
    int unsigned e_low_7m  = 0;
    int unsigned e_high_7m = 0;
    logic        e_mon_armed = 1'b0;
    always @(negedge clk_7m) begin
        if (!cpu_reset_n || !ctrl_oe) begin
            e_mon_armed <= 1'b0;
            e_low_7m    <= 0;
            e_high_7m   <= 0;
        end else begin
            if (!sock_e_clk) begin
                if (e_high_7m != 0) begin
                    if (e_mon_armed && e_high_7m != 4) begin
                        $display("FAIL E clock high duration=%0d 7M clocks (want 4)", e_high_7m);
                        errors += 1;
                    end
                    e_mon_armed <= 1'b1;
                    e_high_7m   <= 0;
                end
                e_low_7m <= e_low_7m + 1;
            end else begin
                if (e_low_7m != 0) begin
                    if (e_mon_armed && e_low_7m != 6) begin
                        $display("FAIL E clock low duration=%0d 7M clocks (want 6)", e_low_7m);
                        errors += 1;
                    end
                    e_mon_armed <= 1'b1;
                    e_low_7m    <= 0;
                end
                e_high_7m <= e_high_7m + 1;
            end
        end
    end

    // Protocol checker and BFM responder for 68000 socket cycles
    logic [23:0] bfm_byte_addr;
    logic [2:0]  bfm_cyc_fc;
    logic        bfm_cyc_rw;
    logic        bfm_cyc_uds_n;
    logic        bfm_cyc_lds_n;
    logic [15:0] bfm_cyc_wdata;
    logic        bfm_is_iack;
    logic        bfm_is_cia;
    logic [3:0]  bfm_reg_idx;
    logic [7:0]  bfm_cia_val;
    logic [31:0] bfm_rom_lw;
    int unsigned bfm_idx;

    always begin
        @(negedge sock_as_n);
        if (reset_n_in) begin
            bfm_byte_addr = {sock_a, 1'b0};
            bfm_cyc_fc    = sock_fc;
            bfm_cyc_rw    = sock_rw;
            bfm_is_iack   = (bfm_cyc_fc == 3'b111);
            bfm_is_cia    = (!bfm_is_iack) && (bfm_byte_addr[23:16] == 8'hBF);

            // Protocol check 1: /AS must assert while clk_7m is high (S2)
            if (clk_7m !== 1'b1) begin
                $display("FAIL /AS asserted while clk_7m=%b (must be high in S2)", clk_7m);
                errors += 1;
            end

            // Wait slightly into S2 for /UDS and /LDS staggered launch
            @(posedge clk_12x);
            @(posedge clk_12x);

            bfm_cyc_uds_n = sock_uds_n;
            bfm_cyc_lds_n = sock_lds_n;
            bfm_cyc_wdata = d_in;

            // Protocol check 2: On a write, D[15:0] must already be driven
            if (!bfm_cyc_rw && !d_oe) begin
                $display("FAIL write cycle has d_oe=0 when strobes are active");
                errors += 1;
            end

            // Wait for S4 rising edge of clk_7m, plus any configured wait states
            @(posedge clk_7m);
            repeat (bfm_wait_7m_cycles) @(posedge clk_7m);

            if (bfm_inject_retry_once) begin
                bfm_inject_retry_once = 1'b0;
                berr_n    = 1'b0;
                ext_halt_low = 1'b1;
                @(posedge sock_as_n);
                // Hold /HALT and /BERR briefly, then release
                @(posedge clk_7m);
                berr_n    = 1'b1;
                ext_halt_low = 1'b0;
            end else if (bfm_inject_berr_once) begin
                bfm_inject_berr_once = 1'b0;
                berr_n = 1'b0;
                @(posedge sock_as_n);
                berr_n = 1'b1;
            end else if (bfm_is_iack || bfm_is_cia) begin
                // Respond with /VPA (autovector IACK or 6800/8520 CIA cycle)
                vpa_n = 1'b0;
                last_mb_was_vpa = 1'b1;
                last_mb_saw_vma = 1'b0;

                // Wait for bridge to assert /VMA
                @(negedge sock_vma_n);
                last_mb_saw_vma = 1'b1;
                if (sock_e_clk !== 1'b0) begin
                    $display("FAIL /VMA asserted while E=%b (must assert during E low)", sock_e_clk);
                    errors += 1;
                end

                // Wait for E to rise
                @(posedge sock_e_clk);
                if (bfm_is_cia && bfm_cyc_rw) begin
                    bfm_reg_idx = bfm_byte_addr[11:8];
                    bfm_cia_val = (bfm_byte_addr[12] == 1'b0)
                                  ? mb_cia_a[bfm_reg_idx]
                                  : mb_cia_b[bfm_reg_idx];
                    bfm_d_out = {bfm_cia_val, bfm_cia_val};
                    bfm_d_oe  = 1'b1;
                end

                // Latch write or hold read until E falls
                @(negedge sock_e_clk);
                if (bfm_is_cia && !bfm_cyc_rw) begin
                    bfm_reg_idx = bfm_byte_addr[11:8];
                    if (bfm_byte_addr[12] == 1'b0 && !sock_lds_n) begin
                        mb_cia_a[bfm_reg_idx] = d_in[7:0];
                        if (bfm_reg_idx == 4'h0) begin
                            mb_ovl = d_in[0];
                        end
                    end else if (bfm_byte_addr[12] == 1'b1 && !sock_uds_n) begin
                        mb_cia_b[bfm_reg_idx] = d_in[15:8];
                    end
                end

                // Wait for /AS to negate in S6
                @(posedge sock_as_n);
                if (clk_7m !== 1'b1) begin
                    $display("FAIL /AS negated while clk_7m=%b (must be high in S6)", clk_7m);
                    errors += 1;
                end
                vpa_n    = 1'b1;
                bfm_d_oe = 1'b0;
            end else begin
                // Normal /DTACK cycle (Chip RAM, ROM, Custom chips, Ranger RAM)
                last_mb_was_vpa = 1'b0;
                if (bfm_cyc_rw) begin
                    // Read data source
                    if ((bfm_byte_addr <= 24'h07_FFFF && mb_ovl) ||
                        (bfm_byte_addr >= 24'hF8_0000)) begin
                        bfm_rom_lw = sim_rom[bfm_byte_addr[7:2]];
                        bfm_d_out  = bfm_byte_addr[1] ? bfm_rom_lw[15:0] : bfm_rom_lw[31:16];
                    end else if (bfm_byte_addr == 24'hDF_F006) begin
                        bfm_d_out = mb_vhposr;
                    end else begin
                        bfm_idx   = bfm_byte_addr[13:0];
                        bfm_d_out = {mb_chip_ram[bfm_idx], mb_chip_ram[bfm_idx + 1]};
                    end
                    bfm_d_oe = 1'b1;
                end else begin
                    // Write
                    if (bfm_byte_addr <= 24'h1F_FFFF) begin
                        bfm_idx = bfm_byte_addr[13:0];
                        if (!sock_uds_n) mb_chip_ram[bfm_idx]     = d_in[15:8];
                        if (!sock_lds_n) mb_chip_ram[bfm_idx + 1] = d_in[7:0];
                    end
                end

                dtack_n = 1'b0;
                @(posedge sock_as_n);
                if (clk_7m !== 1'b1) begin
                    $display("FAIL /AS negated while clk_7m=%b (must be high in S6)", clk_7m);
                    errors += 1;
                end
                dtack_n  = 1'b1;
                bfm_d_oe = 1'b0;
            end

            prev_mb_byte_addr = last_mb_byte_addr;
            prev_mb_wdata     = last_mb_wdata;
            prev_mb_uds_n     = last_mb_uds_n;
            prev_mb_lds_n     = last_mb_lds_n;

            last_mb_byte_addr = bfm_byte_addr;
            last_mb_wdata     = bfm_cyc_wdata;
            last_mb_uds_n     = bfm_cyc_uds_n;
            last_mb_lds_n     = bfm_cyc_lds_n;
            last_mb_fc        = bfm_cyc_fc;
            mb_cycle_count   += 1;
        end
    end

    // -----------------------------------------------------------------------
    // Helper tasks for issuing CPU requests
    // -----------------------------------------------------------------------
    task automatic cpu_access(
        input  logic        wr,
        input  logic        rmw,
        input  bus_size_e   sz,
        input  logic [31:0] addr,
        input  logic [31:0] wdata,
        input  logic [2:0]  fc,
        input  logic [2:0]  iack_lvl,
        output logic [31:0] rdata,
        output logic        berr,
        output logic        tas_trap,
        output logic [7:0]  vec
    );
        @(posedge clk_12x);
        while (!req_ready) @(posedge clk_12x);
        req_valid      <= 1'b1;
        req_write      <= wr;
        req_rmw        <= rmw;
        req_size       <= sz;
        req_addr       <= addr;
        req_wdata      <= wdata;
        req_fc         <= fc;
        req_iack_level <= iack_lvl;
        @(posedge clk_12x);
        req_valid      <= 1'b0;
        req_rmw        <= 1'b0;

        while (!resp_valid) @(posedge clk_12x);
        rdata    = resp_rdata;
        berr     = resp_berr;
        tas_trap = resp_tas_trap;
        vec      = resp_iack_vector;
    endtask

    task automatic check_eq32(input logic [31:0] got, input logic [31:0] want, input string msg);
        if (got !== want) begin
            $display("FAIL %s: got=%08h want=%08h", msg, got, want);
            errors += 1;
        end else begin
            $display("PASS %s: %08h", msg, got);
        end
    endtask

    task automatic check_cond(input logic cond, input string msg);
        if (!cond) begin
            $display("FAIL %s", msg);
            errors += 1;
        end else begin
            $display("PASS %s", msg);
        end
    endtask

    // -----------------------------------------------------------------------
    // Main test sequence (covers every row of docs/04-bus-bridge.md table)
    // -----------------------------------------------------------------------
    logic [31:0] rdata;
    logic        berr;
    logic        tas_trap;
    logic [7:0]  vec;
    int unsigned c0;

    initial begin
        ext_por_n            = 1'b0;
        z2_fast_mb           = 4'd8;
        local_rom_en         = 1'b1; // Start with local ROM image overlaid at $000000
        cpu_double_bus_fault = 1'b0;
        cpu_reset_instr      = 1'b0;
        req_valid            = 1'b0;
        req_write            = 1'b0;
        req_rmw              = 1'b0;
        req_size             = SZ_LONG;
        req_addr             = 32'd0;
        req_wdata            = 32'd0;
        req_fc               = 3'b101;
        req_iack_level       = 3'd0;

        dtack_n              = 1'b1;
        vpa_n                = 1'b1;
        berr_n               = 1'b1;
        br_n                 = 1'b1;
        bgack_n              = 1'b1;
        ipl_n                = 3'b111;
        cfgin_n              = 1'b0;

        repeat (10) @(posedge clk_12x);
        ext_por_n = 1'b1;

        // ===================================================================
        // CASE 1: Reset hold and simultaneous release of /RESET and /HALT
        // ===================================================================
        @(posedge clk_12x);
        check_cond(reset_n_oe === 1'b1 && halt_n_oe === 1'b1 && cpu_reset_n === 1'b0,
                   "Case 1a: /RESET and /HALT held low together during power-up hold");

        @(negedge reset_n_oe);
        check_cond(halt_n_oe === 1'b0,
                   "Case 1b: /RESET and /HALT release on the exact same cycle");

        @(posedge cpu_reset_n);
        check_cond(ovl_state === 1'b1,
                   "Case 1c: OVL is set coming out of reset");

        // ===================================================================
        // CASE 2: First supervisor reads at $000000 and $000004 with OVL set
        // ===================================================================
        // 2a: With local ROM image overlaid at $000000 (Step 2 simulation ROM)
        cpu_access(1'b0, 1'b0, SZ_LONG, 32'h0000_0000, 32'd0, 3'b101, 3'd0,
                   rdata, berr, tas_trap, vec);
        check_eq32(rdata, 32'h1114_4EF9,
                   "Case 2a: OVL=1 supervisor read $000000 (local ROM overlay) returns Kickstart SSP");

        cpu_access(1'b0, 1'b0, SZ_LONG, 32'h0000_0004, 32'd0, 3'b110, 3'd0,
                   rdata, berr, tas_trap, vec);
        check_eq32(rdata, 32'h00F8_00D2,
                   "Case 2b: OVL=1 supervisor read $000004 (local ROM overlay) returns Kickstart PC");

        // 2b: With local_rom_en=0 (motherboard ROM through overlay)
        local_rom_en = 1'b0;
        c0 = mb_cycle_count;
        cpu_access(1'b0, 1'b0, SZ_LONG, 32'h0000_0000, 32'd0, 3'b101, 3'd0,
                   rdata, berr, tas_trap, vec);
        check_eq32(rdata, 32'h1114_4EF9,
                   "Case 2c: OVL=1 supervisor read $000000 (motherboard ROM) returns Kickstart SSP");
        check_cond((mb_cycle_count - c0) == 2 && resp_cacheable_i === 1'b1,
                   "Case 2d: Motherboard ROM fetch splits into 2 socket beats and is I-cacheable");
        local_rom_en = 1'b1;

        // ===================================================================
        // CASE 3: OVL clear via write to $BFE001 (CIA-A PRA), then read $000000
        // ===================================================================
        c0 = mb_cycle_count;
        cpu_access(1'b1, 1'b0, SZ_BYTE, 32'h00BF_E001, 32'h0000_0000, 3'b101, 3'd0,
                   rdata, berr, tas_trap, vec);
        check_cond(ovl_state === 1'b0 && mb_ovl === 1'b0 &&
                   (mb_cycle_count == c0 + 1) && last_mb_was_vpa && last_mb_saw_vma,
                   "Case 3a: Write $00 to $BFE001 executes real CIA /VPA+/VMA cycle and clears OVL");

        c0 = mb_cycle_count;
        cpu_access(1'b0, 1'b0, SZ_LONG, 32'h0000_0000, 32'd0, 3'b101, 3'd0,
                   rdata, berr, tas_trap, vec);
        check_eq32(rdata, 32'hC0DE_CAFE,
                   "Case 3b: After OVL clear, read of $000000 reaches motherboard Chip RAM");
        check_cond((mb_cycle_count == c0 + 2) && (resp_cacheable_i === 1'b0) && (resp_cacheable_d === 1'b0),
                   "Case 3c: Chip RAM read is uncached (cacheable_i=0, cacheable_d=0)");

        // ===================================================================
        // CASE 4: Word and long to Chip RAM (beat splitting, /UDS, /LDS, addr+2)
        // ===================================================================
        c0 = mb_cycle_count;
        cpu_access(1'b1, 1'b0, SZ_WORD, 32'h0000_1000, 32'h0000_ABCD, 3'b101, 3'd0,
                   rdata, berr, tas_trap, vec);
        check_cond((mb_cycle_count == c0 + 1) &&
                   (last_mb_byte_addr == 24'h00_1000) &&
                   (last_mb_uds_n === 1'b0) && (last_mb_lds_n === 1'b0) &&
                   (last_mb_wdata === 16'hABCD),
                   "Case 4a: Aligned word write to Chip RAM ($001000) is 1 beat with /UDS=0, /LDS=0");

        c0 = mb_cycle_count;
        bfm_wait_7m_cycles = 2; // Also verify wait-state insertion
        cpu_access(1'b1, 1'b0, SZ_LONG, 32'h0000_1004, 32'hCAFE_BABE, 3'b101, 3'd0,
                   rdata, berr, tas_trap, vec);
        bfm_wait_7m_cycles = 0;
        check_cond((mb_cycle_count == c0 + 2) &&
                   (prev_mb_byte_addr == 24'h00_1004) && (prev_mb_wdata == 16'hCAFE) &&
                   (prev_mb_uds_n === 1'b0) && (prev_mb_lds_n === 1'b0) &&
                   (last_mb_byte_addr == 24'h00_1006) && (last_mb_wdata == 16'hBABE) &&
                   (last_mb_uds_n === 1'b0) && (last_mb_lds_n === 1'b0),
                   "Case 4b: Aligned long write ($001004) is 2 beats: upper word at addr, lower word at addr+2");

        cpu_access(1'b0, 1'b0, SZ_LONG, 32'h0000_1004, 32'd0, 3'b101, 3'd0,
                   rdata, berr, tas_trap, vec);
        check_eq32(rdata, 32'hCAFE_BABE,
                   "Case 4c: Aligned long read from Chip RAM ($001004) reassembles both beats");

        // ===================================================================
        // CASE 5: Odd word (and odd longword) to motherboard space
        // ===================================================================
        c0 = mb_cycle_count;
        cpu_access(1'b1, 1'b0, SZ_WORD, 32'h0000_2001, 32'h0000_1234, 3'b101, 3'd0,
                   rdata, berr, tas_trap, vec);
        check_cond((mb_cycle_count == c0 + 2) &&
                   (prev_mb_byte_addr == 24'h00_2000) && (prev_mb_uds_n === 1'b1) && (prev_mb_lds_n === 1'b0) &&
                   (prev_mb_wdata[7:0] == 8'h12) &&
                   (last_mb_byte_addr == 24'h00_2002) && (last_mb_uds_n === 1'b0) && (last_mb_lds_n === 1'b1) &&
                   (last_mb_wdata[15:8] == 8'h34),
                   "Case 5a: Odd word write ($002001) splits into 2 byte beats (/LDS then /UDS at next word)");

        cpu_access(1'b0, 1'b0, SZ_WORD, 32'h0000_2001, 32'd0, 3'b101, 3'd0,
                   rdata, berr, tas_trap, vec);
        check_eq32(rdata & 32'h0000_FFFF, 32'h0000_1234,
                   "Case 5b: Odd word read ($002001) reassembles 2 byte beats into $1234");

        c0 = mb_cycle_count;
        cpu_access(1'b1, 1'b0, SZ_LONG, 32'h0000_2005, 32'h89AB_CDEF, 3'b101, 3'd0,
                   rdata, berr, tas_trap, vec);
        check_cond((mb_cycle_count == c0 + 3),
                   "Case 5c: Odd long write ($002005) splits into 3 socket beats");

        cpu_access(1'b0, 1'b0, SZ_LONG, 32'h0000_2005, 32'd0, 3'b101, 3'd0,
                   rdata, berr, tas_trap, vec);
        check_eq32(rdata, 32'h89AB_CDEF,
                   "Case 5d: Odd long read ($002005) reassembles 3 socket beats into $89ABCDEF");

        // ===================================================================
        // CASE 6: CIA 6800 cycle (/VPA -> /VMA in E window, data latched at end of E high)
        // ===================================================================
        cpu_access(1'b1, 1'b0, SZ_BYTE, 32'h00BF_D100, 32'h0000_005A, 3'b101, 3'd0,
                   rdata, berr, tas_trap, vec);
        check_cond(last_mb_was_vpa && last_mb_saw_vma && (mb_cia_b[1] == 8'h5A),
                   "Case 6a: CIA-B ($BFD100) write uses /VPA -> /VMA in E window");

        cpu_access(1'b0, 1'b0, SZ_BYTE, 32'h00BF_D100, 32'd0, 3'b101, 3'd0,
                   rdata, berr, tas_trap, vec);
        check_eq32(rdata & 32'hFF, 32'h0000_005A,
                   "Case 6b: CIA-B ($BFD100) read latches $5A at end of E high");

        // ===================================================================
        // CASE 7: Autovector IACK level 3 (and spurious interrupt check)
        // ===================================================================
        ipl_n = ~3'd3; // Assert level 3 interrupt
        repeat (6) @(posedge clk_12x);
        check_cond(cpu_ipl_level === 3'd3,
                   "Case 7a: Synchronized /IPL reports level 3");

        c0 = mb_cycle_count;
        cpu_access(1'b0, 1'b0, SZ_BYTE, 32'hFFFF_FFF7, 32'd0, 3'b111, 3'd3,
                   rdata, berr, tas_trap, vec);
        check_cond((mb_cycle_count == c0 + 1) &&
                   (last_mb_fc == 3'b111) &&
                   (last_mb_byte_addr[23:4] == 20'hFFFFF) &&
                   (last_mb_byte_addr[3:1] == 3'd3) &&
                   last_mb_was_vpa && last_mb_saw_vma &&
                   (vec == 8'h6C),
                   "Case 7b: IACK level 3 drives FC=111, A[3:1]=3, /VMA after /VPA, returns vector $6C");

        // Spurious interrupt when /IPL drops to 0 before IACK starts
        ipl_n = 3'b111;
        repeat (6) @(posedge clk_12x);
        c0 = mb_cycle_count;
        cpu_access(1'b0, 1'b0, SZ_BYTE, 32'hFFFF_FFF7, 32'd0, 3'b111, 3'd3,
                   rdata, berr, tas_trap, vec);
        check_cond((mb_cycle_count == c0) && (vec == 8'h60),
                   "Case 7c: Spurious interrupt (level 0 at IACK start) returns vector $60 without hanging");

        // ===================================================================
        // CASE 8: /BR during a Fast RAM burst (socket tri-stated, SDRAM runs,
        //         /BG asserts, /BGACK holds grant)
        // ===================================================================
        br_n = 1'b0;
        // Wait for /BG to assert
        while (sock_bg_n !== 1'b0) @(posedge clk_12x);
        check_cond(a_oe === 1'b0 && ctrl_oe === 1'b0 && d_oe === 1'b0 &&
                   a_hi_oe === 1'b1 && a_md_oe === 1'b1 && a_lo_oe === 1'b1 &&
                   d_lo_oe === 1'b1 && d_hi_oe === 1'b1,
                   "Case 8a: /BR asserts /BG, tri-states socket pins, and opens CBT3861 switches");

        // External master asserts /BGACK and releases /BR; bridge must negate /BG and stay off bus
        bgack_n = 1'b0;
        repeat (6) @(posedge clk_12x);
        br_n = 1'b1;
        repeat (6) @(posedge clk_12x);
        check_cond(sock_bg_n === 1'b1 && bus_granted === 1'b1 && a_oe === 1'b0 && a_hi_oe === 1'b1,
                   "Case 8b: /BGACK negates /BG and holds the grant with socket isolated");

        // Perform a 4-longword burst in Zorro II Fast RAM ($00200000) and CPU Fast RAM ($08000000)
        // while external master still holds /BGACK!
        c0 = mb_cycle_count;
        for (int i = 0; i < 4; i++) begin
            cpu_access(1'b1, 1'b0, SZ_LONG, 32'h0020_0000 + (i * 4), 32'h55AA_0000 + i, 3'b101, 3'd0,
                       rdata, berr, tas_trap, vec);
            cpu_access(1'b0, 1'b0, SZ_LONG, 32'h0020_0000 + (i * 4), 32'd0, 3'b101, 3'd0,
                       rdata, berr, tas_trap, vec);
            if (rdata !== (32'h55AA_0000 + i)) errors += 1;
        end
        cpu_access(1'b1, 1'b0, SZ_LONG, 32'h0800_0010, 32'h1337_C0DE, 3'b101, 3'd0,
                   rdata, berr, tas_trap, vec);
        cpu_access(1'b0, 1'b0, SZ_LONG, 32'h0800_0010, 32'd0, 3'b101, 3'd0,
                   rdata, berr, tas_trap, vec);
        check_cond((rdata == 32'h1337_C0DE) && (mb_cycle_count == c0) &&
                   (a_oe === 1'b0) && (a_hi_oe === 1'b1),
                   "Case 8c: Fast RAM ($200000 & $08000000) bursts finish unimpeded while socket is granted");

        // Release /BGACK after a short delay while a motherboard access is waiting
        fork
            begin
                repeat (24) @(posedge clk_12x);
                bgack_n = 1'b1;
            end
            begin
                cpu_access(1'b0, 1'b0, SZ_WORD, 32'h0000_1000, 32'd0, 3'b101, 3'd0,
                           rdata, berr, tas_trap, vec);
            end
        join
        check_eq32(rdata & 32'hFFFF, 32'h0000_ABCD,
                   "Case 8d: Motherboard access waits for /BGACK release and then completes");

        // 8e: /BR asserted mid-way through Beat 0 of a 2-beat 32-bit Chip RAM read
        fork
            begin
                // Wait for Beat 0 /AS to fall, then assert /BR mid-cycle
                @(negedge sock_as_n);
                br_n = 1'b0;
                // Bridge must finish Beat 0 before asserting /BG
                @(negedge sock_bg_n);
                if (sock_as_n !== 1'b1) begin
                    $display("FAIL /BG asserted while /AS still low");
                    errors += 1;
                end
                bgack_n = 1'b0;
                repeat (6) @(posedge clk_12x);
                br_n = 1'b1;
                repeat (24) @(posedge clk_12x);
                bgack_n = 1'b1;
            end
            begin
                cpu_access(1'b0, 1'b0, SZ_LONG, 32'h0000_1004, 32'd0, 3'b101, 3'd0,
                           rdata, berr, tas_trap, vec);
            end
        join
        check_eq32(rdata, 32'hCAFE_BABE,
                   "Case 8e: /BR mid-way through Beat 0 grants between beats and resumes Beat 1 cleanly");

        // ===================================================================
        // CASE 9: $DFF006 (VHPOSR) live custom-chip read (never shadowed)
        // ===================================================================
        begin
            logic [31:0] vh1, vh2;
            c0 = mb_cycle_count;
            cpu_access(1'b0, 1'b0, SZ_WORD, 32'h00DF_F006, 32'd0, 3'b101, 3'd0,
                       vh1, berr, tas_trap, vec);
            cpu_access(1'b0, 1'b0, SZ_WORD, 32'h00DF_F006, 32'd0, 3'b101, 3'd0,
                       vh2, berr, tas_trap, vec);
            check_cond((mb_cycle_count == c0 + 2) && (vh1 != vh2) &&
                       (resp_serialized === 1'b1) && (resp_cacheable_d === 1'b0),
                       "Case 9: $DFF006 (VHPOSR) reads produce live socket cycles with advancing beam counter");
        end

        // ===================================================================
        // CASE 10: Back-to-back custom chip writes in program order
        // ===================================================================
        c0 = mb_cycle_count;
        cpu_access(1'b1, 1'b0, SZ_WORD, 32'h00DF_F096, 32'h0000_83F0, 3'b101, 3'd0,
                   rdata, berr, tas_trap, vec);
        cpu_access(1'b1, 1'b0, SZ_WORD, 32'h00DF_F09A, 32'h0000_C020, 3'b101, 3'd0,
                   rdata, berr, tas_trap, vec);
        check_cond((mb_cycle_count == c0 + 2) &&
                   (prev_mb_byte_addr == 24'hDF_F096) && (prev_mb_wdata == 16'h83F0) &&
                   (last_mb_byte_addr == 24'hDF_F09A) && (last_mb_wdata == 16'hC020),
                   "Case 10: Back-to-back custom writes ($DFF096, $DFF09A) run as ordered socket cycles");

        // ===================================================================
        // CASE 11: /HALT + /BERR retry, TAS trap, unmapped 32-bit guard
        // ===================================================================
        c0 = mb_cycle_count;
        bfm_inject_retry_once = 1'b1;
        cpu_access(1'b0, 1'b0, SZ_WORD, 32'h0000_1000, 32'd0, 3'b101, 3'd0,
                   rdata, berr, tas_trap, vec);
        check_cond((mb_cycle_count == c0 + 2) && !berr && ((rdata & 32'hFFFF) == 32'hABCD),
                   "Case 11a: /HALT + /BERR retries the socket beat and succeeds on second attempt");

        // TAS to motherboard space traps without running a socket cycle
        c0 = mb_cycle_count;
        cpu_access(1'b0, 1'b1, SZ_BYTE, 32'h0000_1000, 32'd0, 3'b101, 3'd0,
                   rdata, berr, tas_trap, vec);
        check_cond((mb_cycle_count == c0) && (tas_trap === 1'b1),
                   "Case 11b: TAS to motherboard space traps without tearing on socket");

        // Unmapped 32-bit address ($01200000) faults instead of aliasing into $00200000 Fast RAM
        cpu_access(1'b1, 1'b0, SZ_LONG, 32'h0120_0000, 32'hBAD0_BAD0, 3'b101, 3'd0,
                   rdata, berr, tas_trap, vec);
        check_cond(berr === 1'b1,
                   "Case 11c: Unmapped 32-bit address $01200000 returns bus error instead of aliasing");
        cpu_access(1'b0, 1'b0, SZ_LONG, 32'h0020_0000, 32'd0, 3'b101, 3'd0,
                   rdata, berr, tas_trap, vec);
        check_eq32(rdata, 32'h55AA_0000,
                   "Case 11d: Zorro II Fast RAM at $00200000 is uncorrupted by $01200000 write");

        // Unaligned cross-dword word and longword accesses in Local Fast RAM
        cpu_access(1'b1, 1'b0, SZ_WORD, 32'h0020_0023, 32'h0000_BEEF, 3'b101, 3'd0,
                   rdata, berr, tas_trap, vec);
        cpu_access(1'b0, 1'b0, SZ_WORD, 32'h0020_0023, 32'd0, 3'b101, 3'd0,
                   rdata, berr, tas_trap, vec);
        check_eq32(rdata & 32'hFFFF, 32'h0000_BEEF,
                   "Case 11e: Cross-dword unaligned word write/read ($00200023) in Fast RAM");

        cpu_access(1'b1, 1'b0, SZ_LONG, 32'h0800_0031, 32'h1122_3344, 3'b101, 3'd0,
                   rdata, berr, tas_trap, vec);
        cpu_access(1'b0, 1'b0, SZ_LONG, 32'h0800_0031, 32'd0, 3'b101, 3'd0,
                   rdata, berr, tas_trap, vec);
        check_eq32(rdata, 32'h1122_3344,
                   "Case 11f: Cross-dword unaligned long write/read ($08000031) in CPU Fast RAM");

        // External warm reset (Ctrl-Amiga-Amiga pulling /RESET low on motherboard)
        ext_reset_low = 1'b1;
        repeat (12) @(posedge clk_12x);
        check_cond(cpu_reset_n === 1'b0 && ovl_state === 1'b1,
                   "Case 11g: External motherboard /RESET asserts cpu_reset_n=0 and restores OVL=1");
        ext_reset_low = 1'b0;
        @(posedge cpu_reset_n);
        cpu_access(1'b0, 1'b0, SZ_LONG, 32'h0000_0000, 32'd0, 3'b101, 3'd0,
                   rdata, berr, tas_trap, vec);
        check_eq32(rdata, 32'h1114_4EF9,
                   "Case 11h: Post-warm-reset read of $000000 fetches Kickstart SSP via restored OVL");

        // Double bus fault reset retry
        @(posedge clk_12x);
        cpu_double_bus_fault = 1'b1;
        @(posedge clk_12x);
        cpu_double_bus_fault = 1'b0;
        repeat (2) @(posedge clk_12x);
        check_cond(reset_n_oe === 1'b1 && halt_n_oe === 1'b1 && reset_retries === 4'd1,
                   "Case 11i: Double bus fault drives /RESET and /HALT low and increments reset_retries");
        @(posedge cpu_reset_n);
        check_cond(reset_n_oe === 1'b0 && halt_n_oe === 1'b0 && ovl_state === 1'b1,
                   "Case 11j: Double bus fault retry releases /RESET and /HALT together with OVL=1");

        // CPU RESET instruction (drives /RESET low and slave_reset=1 without asserting /HALT or cpu_reset_n=0)
        @(posedge clk_12x);
        cpu_reset_instr = 1'b1;
        @(posedge clk_12x);
        cpu_reset_instr = 1'b0;
        repeat (4) @(posedge clk_12x);
        check_cond(reset_n_oe === 1'b1 && halt_n_oe === 1'b0 &&
                   cpu_reset_n === 1'b1 && slave_reset === 1'b1 && ovl_state === 1'b1,
                   "Case 11k: RESET instruction drives /RESET & slave_reset without resetting CPU or /HALT");
        @(negedge reset_n_oe);
        repeat (6) @(posedge clk_12x);
        check_cond(slave_reset === 1'b0 && cpu_reset_n === 1'b1,
                   "Case 11l: RESET instruction stretch completes and releases /RESET & slave_reset");

        if (phase_slip_cnt != 0) begin
            $display("FAIL phase_slip_cnt=%0d (want 0)", phase_slip_cnt);
            errors += 1;
        end else begin
            $display("PASS phase_slip_cnt=0 across entire run");
        end

        if (errors == 0) begin
            $display("ALL BRIDGE TESTS PASS (%0d socket cycles verified)", mb_cycle_count);
            $finish(0);
        end else begin
            $display("%0d FAILURES", errors);
            $fatal(1);
        end
    end

    initial begin
        #5_000_000;
        $display("FAIL timeout");
        $fatal(1);
    end

endmodule
