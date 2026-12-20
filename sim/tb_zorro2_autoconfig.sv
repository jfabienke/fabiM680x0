// Milestone 4A self-checking testbench: Zorro II Autoconfig chain (5194/13,
// 5194/14, 5194/11), split Fast RAM SDRAM packing, Product 14 DiagArea +
// +$F000 boot stats, and Product 11 SPI SD peripheral with m68k_bus_bridge.

`timescale 1ns / 1ps

module tb_zorro2_autoconfig;
    import amiga_bus_pkg::*;

    // 7.09379 MHz (141.0 ns) and 12x (~85.13 MHz, 11.75 ns)
    logic clk_12x = 1'b0;
    logic clk_7m  = 1'b0;
    always #(11.75 / 2.0) clk_12x = ~clk_12x;
    always #(141.0 / 2.0) clk_7m  = ~clk_7m;

    logic ext_por_n = 1'b0;

    // CPU-side bus master signals
    logic        cpu_reset_instr      = 1'b0;
    logic        req_valid            = 1'b0;
    logic        req_ready;
    logic        req_write            = 1'b0;
    logic        req_rmw              = 1'b0;
    bus_size_e   req_size             = SZ_WORD;
    logic [31:0] req_addr             = 32'd0;
    logic [31:0] req_wdata            = 32'd0;
    logic [2:0]  req_fc               = 3'b101;

    logic        resp_valid;
    logic [31:0] resp_rdata;
    logic        resp_berr;
    logic        resp_tas_trap;
    logic [7:0]  resp_iack_vector;
    amiga_space_e resp_space;
    logic        resp_cacheable_i;
    logic        resp_cacheable_d;
    logic        resp_serialized;

    logic [2:0]  cpu_ipl_level;
    logic        cpu_reset_n;
    logic        slave_reset;
    logic        ovl_state;
    logic [3:0]  reset_retries;
    logic [15:0] phase_slip_cnt;
    logic        core_halted;
    logic        passive_mode;
    logic        bus_granted;

    // Fast RAM model (simple synchronous 32-bit array recording last physical address)
    logic        fast_req_valid;
    logic        fast_req_ready = 1'b1;
    logic        fast_req_write;
    logic [24:0] fast_req_addr;
    logic [3:0]  fast_req_ben;
    logic [31:0] fast_req_wdata;
    logic        fast_resp_valid = 1'b0;
    logic [31:0] fast_resp_rdata = 32'd0;
    logic [24:0] last_fast_phys_addr = 25'd0;

    // Compact CAM-backed Fast RAM model for testbench verification
    logic [24:2] fast_cam_tag [0:31];
    logic [31:0] fast_cam_dat [0:31];
    int          fast_cam_used = 0;

    always_ff @(posedge clk_12x) begin
        fast_resp_valid <= 1'b0;
        if (fast_req_valid && fast_req_ready) begin : blk_fast_cam
            integer hit_i;
            logic [31:0] cur_w;
            hit_i = -1;
            for (integer k = 0; k < 32; k = k + 1) begin
                if ((k < fast_cam_used) && (fast_cam_tag[k] == fast_req_addr[24:2])) begin
                    hit_i = k;
                end
            end
            cur_w = (hit_i >= 0) ? fast_cam_dat[hit_i] : 32'h0000_0000;
            last_fast_phys_addr <= fast_req_addr;
            if (fast_req_write) begin
                if (fast_req_ben[3]) cur_w[31:24] = fast_req_wdata[31:24];
                if (fast_req_ben[2]) cur_w[23:16] = fast_req_wdata[23:16];
                if (fast_req_ben[1]) cur_w[15:8]  = fast_req_wdata[15:8];
                if (fast_req_ben[0]) cur_w[7:0]   = fast_req_wdata[7:0];
                if (hit_i >= 0) begin
                    fast_cam_dat[hit_i] <= cur_w;
                end else if (fast_cam_used < 32) begin
                    fast_cam_tag[fast_cam_used] <= fast_req_addr[24:2];
                    fast_cam_dat[fast_cam_used] <= cur_w;
                    fast_cam_used <= fast_cam_used + 1;
                end
            end
            fast_resp_rdata <= cur_w;
            fast_resp_valid <= 1'b1;
        end
    end

    // Zorro II internal interconnect wires
    logic        cfgin_n_sync;
    logic        z2_cfgout_n;
    logic [7:0]  z2_slot_mask;
    logic        fm_configured, tm_configured, sd_configured;
    logic [7:0]  tm_base, sd_base;
    logic        z2io_hit;
    logic        z2io_req_valid, z2io_req_write, z2io_req_uds_n, z2io_req_lds_n;
    logic [23:1] z2io_req_addr;
    logic [15:0] z2io_req_wdata;
    logic        z2io_tx_done;
    logic        z2io_resp_valid;
    logic [15:0] z2io_resp_rdata;

    // Socket & SPI wires
    logic [23:1] a_out;
    logic        a_oe, ctrl_oe, as_n_out, uds_n_out, lds_n_out, rw_out, vma_n_out, e_clk_out;
    logic [2:0]  fc_out;
    logic        bg_n_out, bg_oe;
    logic [15:0] d_in = 16'hBEEF;
    logic [15:0] d_out;
    logic        d_oe;
    logic        reset_n_oe, halt_n_oe;
    logic        cfgin_n = 1'b1; // Start high (upstream Zorro II card present)
    logic        cfgout_n;
    logic        d_lo_oe, d_hi_oe, a_hi_oe, a_md_oe, a_lo_oe;

    logic        sd_boot_rom_we    = 1'b0;
    logic [14:0] sd_boot_rom_waddr = 15'd0;
    logic [7:0]  sd_boot_rom_wdata = 8'd0;

    logic        spisd_cs_n, spisd_clk, spisd_mosi;
    logic        spisd_miso = 1'b1;

    // Count motherboard socket /AS assertions
    int unsigned mb_as_cycles = 0;
    logic        as_d = 1'b1;
    logic        dtack_n = 1'b1;

    always_ff @(posedge clk_12x) begin
        as_d <= (!ctrl_oe) ? 1'b1 : as_n_out;
        if (as_d && (ctrl_oe && !as_n_out)) begin
            mb_as_cycles <= mb_as_cycles + 1;
        end
        dtack_n <= (ctrl_oe && !as_n_out) ? 1'b0 : 1'b1;
    end

    wire reset_n_line = reset_n_oe ? 1'b0 : 1'b1;
    wire halt_n_line  = halt_n_oe  ? 1'b0 : 1'b1;

    // Simple SPI SD slave BFM: captures TX bytes on posedge SCLK, shifts out
    // scripted RX bytes ($AA, $55, $C3, $3C) on negedge SCLK once TX finishes.
    logic [7:0] spi_captured_tx [0:31];
    int         spi_captured_cnt = 0;
    logic [7:0] spi_tx_accum = 8'd0;
    int         spi_rx_bit_cnt = 0;
    logic [7:0] spi_script [0:3];
    int         spi_script_idx = 0;
    logic [7:0] spi_miso_shift = 8'hFF;

    initial begin
        spi_script[0] = 8'hAA;
        spi_script[1] = 8'h55;
        spi_script[2] = 8'hC3;
        spi_script[3] = 8'h3C;
    end

    always @(negedge spisd_cs_n) begin
        spi_rx_bit_cnt = 0;
        spi_script_idx = 0;
        spi_miso_shift = 8'hFF;
        spisd_miso     = 1'b1;
    end

    always @(posedge spisd_clk) begin
        if (!spisd_cs_n) begin
            spi_tx_accum   = {spi_tx_accum[6:0], spisd_mosi};
            spi_rx_bit_cnt = spi_rx_bit_cnt + 1;
            if (spi_rx_bit_cnt == 8) begin
                if (spi_captured_cnt < 32) begin
                    spi_captured_tx[spi_captured_cnt] = spi_tx_accum;
                    spi_captured_cnt = spi_captured_cnt + 1;
                end
                spi_rx_bit_cnt = 0;
            end
        end
    end

    always @(negedge spisd_clk) begin
        if (!spisd_cs_n) begin
            if (spi_rx_bit_cnt == 0) begin
                // After receiving the 6-byte CMD0, reply with spi_script[0..3]
                if (spi_captured_cnt >= 6 && spi_script_idx < 4) begin
                    spi_miso_shift = spi_script[spi_script_idx];
                    spi_script_idx = spi_script_idx + 1;
                end else begin
                    spi_miso_shift = 8'hFF;
                end
            end else begin
                spi_miso_shift = {spi_miso_shift[6:0], 1'b1};
            end
            spisd_miso = spi_miso_shift[7];
        end else begin
            spisd_miso = 1'b1;
        end
    end

    // Instantiate DUTs
    zorro2_subsys #(
        .OFFER_SPLIT    (1'b1),
        .SD_BOOT_ROM_EN (1'b1),
        .SD_BOOT_BYTES  (64),
        .CLKS_PER_MS    (64) // Scaled down for simulation ms counter check
    ) u_z2 (
        .clk               (clk_12x),
        .ext_por_n         (ext_por_n),
        .cpu_reset_n       (cpu_reset_n),
        .slave_reset       (slave_reset),
        .cfgin_n_sync      (cfgin_n_sync),
        .cfgout_n          (z2_cfgout_n),
        .ovl_state         (ovl_state),
        .reset_retries     (reset_retries),
        .phase_slip_cnt    (phase_slip_cnt),
        .core_halted       (core_halted),
        .passive_mode      (passive_mode),
        .z2_slot_mask      (z2_slot_mask),
        .fm_configured     (fm_configured),
        .tm_configured     (tm_configured),
        .tm_base           (tm_base),
        .sd_configured     (sd_configured),
        .sd_base           (sd_base),
        .dec_addr          (req_addr),
        .dec_fc            (req_fc),
        .z2io_hit          (z2io_hit),
        .z2io_req_valid    (z2io_req_valid),
        .z2io_req_write    (z2io_req_write),
        .z2io_req_uds_n    (z2io_req_uds_n),
        .z2io_req_lds_n    (z2io_req_lds_n),
        .z2io_req_addr     (z2io_req_addr),
        .z2io_req_wdata    (z2io_req_wdata),
        .z2io_tx_done      (z2io_tx_done),
        .z2io_resp_valid   (z2io_resp_valid),
        .z2io_resp_rdata   (z2io_resp_rdata),
        .sd_boot_rom_we    (sd_boot_rom_we),
        .sd_boot_rom_waddr (sd_boot_rom_waddr),
        .sd_boot_rom_wdata (sd_boot_rom_wdata),
        .spisd_cs_n        (spisd_cs_n),
        .spisd_clk         (spisd_clk),
        .spisd_mosi        (spisd_mosi),
        .spisd_miso        (spisd_miso)
    );

    m68k_bus_bridge #(
        .RESET_HOLD_7M_CYCLES   (8),
        .PASSIVE_WAIT_7M_CYCLES (16),
        .RST_INSTR_7M_CYCLES    (8)
    ) u_bridge (
        .clk_12x_revc         (clk_12x),
        .clk_7m_revc          (clk_7m),
        .ext_por_n            (ext_por_n),
        .sdram_init_done      (1'b1),
        .z2_fast_mb           (4'd8),
        .z2_slot_mode         (1'b1),
        .z2_slot_mask         (z2_slot_mask),
        .local_rom_en         (1'b0),
        .cpu_double_bus_fault (1'b0),
        .cpu_reset_instr      (cpu_reset_instr),
        .req_valid            (req_valid),
        .req_ready            (req_ready),
        .req_write            (req_write),
        .req_rmw              (req_rmw),
        .req_size             (req_size),
        .req_addr             (req_addr),
        .req_wdata            (req_wdata),
        .req_fc               (req_fc),
        .req_iack_level       (3'd0),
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
        .rom_req_valid        (),
        .rom_req_addr         (),
        .rom_resp_valid       (1'b0),
        .rom_resp_rdata       (32'd0),
        .cfgin_n_sync         (cfgin_n_sync),
        .z2_cfgout_en         (1'b1),
        .z2_cfgout_n_in       (z2_cfgout_n),
        .z2io_hit             (z2io_hit),
        .z2io_req_valid       (z2io_req_valid),
        .z2io_req_write       (z2io_req_write),
        .z2io_req_uds_n       (z2io_req_uds_n),
        .z2io_req_lds_n       (z2io_req_lds_n),
        .z2io_req_addr        (z2io_req_addr),
        .z2io_req_wdata       (z2io_req_wdata),
        .z2io_tx_done         (z2io_tx_done),
        .z2io_resp_valid      (z2io_resp_valid),
        .z2io_resp_rdata      (z2io_resp_rdata),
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
        .reset_n_in           (reset_n_line),
        .reset_n_oe           (reset_n_oe),
        .halt_n_in            (halt_n_line),
        .halt_n_oe            (halt_n_oe),
        .dtack_n              (dtack_n),
        .vpa_n                (1'b1),
        .berr_n               (1'b1),
        .br_n                 (1'b1),
        .bgack_n              (1'b1),
        .ipl_n                (3'b111),
        .cfgin_n              (cfgin_n),
        .cfgout_n             (cfgout_n),
        .d_lo_oe              (d_lo_oe),
        .d_hi_oe              (d_hi_oe),
        .a_hi_oe              (a_hi_oe),
        .a_md_oe              (a_md_oe),
        .a_lo_oe              (a_lo_oe)
    );

    // -----------------------------------------------------------------------
    // Helper tasks
    // -----------------------------------------------------------------------
    int pass_cnt = 0;
    int fail_cnt = 0;

    task automatic check(input bit cond, input string msg);
        if (cond) begin
            pass_cnt++;
        end else begin
            fail_cnt++;
            $display("FAIL: %s (t=%0t)", msg, $time);
        end
    endtask

    task automatic bus_rw(
        input  bit          wr,
        input  bus_size_e   sz,
        input  logic [31:0] addr,
        input  logic [31:0] wdata,
        output logic [31:0] rdata
    );
        @(posedge clk_12x);
        while (!req_ready) @(posedge clk_12x);
        req_valid <= 1'b1;
        req_write <= wr;
        req_rmw   <= 1'b0;
        req_size  <= sz;
        req_addr  <= addr;
        req_wdata <= wdata;
        @(posedge clk_12x);
        req_valid <= 1'b0;
        while (!resp_valid) @(posedge clk_12x);
        rdata = resp_rdata;
    endtask

    // Read an 8-bit Autoconfig register exactly as expansion.library does:
    // high nibble at $E80000 + off, low nibble at $E80000 + off + 2.
    // Offsets $00 and $40 are uninverted; all other registers are bitwise inverted.
    task automatic read_ac_byte(
        input  logic [7:0] off,
        output logic [7:0] val
    );
        logic [31:0] hi_d, lo_d;
        logic [3:0]  hi_n, lo_n;
        bus_rw(1'b0, SZ_BYTE, 32'h00E8_0000 + {24'd0, off}, 32'd0, hi_d);
        bus_rw(1'b0, SZ_BYTE, 32'h00E8_0002 + {24'd0, off}, 32'd0, lo_d);
        hi_n = hi_d[7:4];
        lo_n = lo_d[7:4];
        if ((off == 8'h00) || (off == 8'h40)) begin
            val = {hi_n, lo_n};
        end else begin
            val = ~{hi_n, lo_n};
        end
    endtask

    // Write an 8-bit Autoconfig register via MOVE.B (even byte lane)
    task automatic write_ac_nibble(input logic [7:0] off, input logic [3:0] nib);
        logic [31:0] dummy;
        bus_rw(1'b1, SZ_BYTE, 32'h00E8_0000 + {24'd0, off}, {24'd0, nib, 4'h0}, dummy);
    endtask

    initial begin
        logic [31:0] rd, dummy;
        logic [7:0]  er_type, er_prod, er_flags, mfg_hi, mfg_lo, vec_hi, vec_lo;
        int unsigned mb_before;

        // Preload 4 test bytes into Product 11's odd-byte boot ROM
        @(posedge clk_12x);
        ext_por_n <= 1'b1;
        for (int i = 0; i < 4; i++) begin
            @(posedge clk_12x);
            sd_boot_rom_we    <= 1'b1;
            sd_boot_rom_waddr <= 15'(i);
            sd_boot_rom_wdata <= 8'hA0 + 8'(i);
        end
        @(posedge clk_12x);
        sd_boot_rom_we <= 1'b0;

        wait (cpu_reset_n === 1'b1);
        repeat (8) @(posedge clk_12x);

        // -------------------------------------------------------------------
        // 1. Upstream Zorro II card check (cfgin_n == 1) & unconfigured safety
        // -------------------------------------------------------------------
        mb_before = mb_as_cycles;
        bus_rw(1'b0, SZ_BYTE, 32'h00E8_0000, 32'd0, rd);
        check((mb_as_cycles == mb_before + 1) && (rd[7:0] == 8'hBE),
              "Upstream Z2 pass-through: $00E80000 hits motherboard socket while cfgin_n=1");
        check(cfgout_n == 1'b1, "cfgout_n stays high before internal boards configure");

        // Unconfigured $00200000 and $00000000 must hit motherboard, NOT local Z2
        mb_before = mb_as_cycles;
        bus_rw(1'b0, SZ_WORD, 32'h0000_0000, 32'd0, rd);
        check(mb_as_cycles == mb_before + 1,
              "Unconfigured tm_base/sd_base ($00) never hijack $00000000 vector fetches");

        mb_before = mb_as_cycles;
        bus_rw(1'b0, SZ_WORD, 32'h0020_0000, 32'd0, rd);
        check(mb_as_cycles == mb_before + 1,
              "Unconfigured Product 13 ($00200000) falls through to motherboard");

        // -------------------------------------------------------------------
        // 2. Assert cfgin_n = 0 -> Enumerate Board 0 (5194/13, Split 2M + 4M)
        // -------------------------------------------------------------------
        cfgin_n <= 1'b0;
        repeat (5) @(posedge clk_12x);

        mb_before = mb_as_cycles;
        read_ac_byte(8'h00, er_type);
        read_ac_byte(8'h04, er_prod);
        read_ac_byte(8'h08, er_flags);
        read_ac_byte(8'h10, mfg_hi);
        read_ac_byte(8'h14, mfg_lo);
        check(mb_as_cycles == mb_before,
              "Internal Z2 Autoconfig reads complete internally without /AS on socket");
        check((er_type == 8'hE0) && (er_prod == 8'd13) && (er_flags == 8'h80) &&
              ({mfg_hi, mfg_lo} == 16'h144A),
              "Board 0 enumerates as Mfg 5194 (0x144A), Product 13, Z2 8 MB MEMLIST ($E0)");

        // Exercise fallback: shutup 8M -> offers 4M ($E7); shutup 4M -> offers 2M ($E6)
        write_ac_nibble(8'h4C, 4'h0);
        read_ac_byte(8'h00, er_type);
        check(er_type == 8'hE7, "Product 13 steps down 8 MB -> 4 MB ($E7) on $4C");

        write_ac_nibble(8'h4C, 4'h0);
        read_ac_byte(8'h00, er_type);
        check(er_type == 8'hE6, "Product 13 steps down 4 MB -> 2 MB ($E6) on $4C");

        // Place 2 MB at $200000 ($48 <- $2); with OFFER_SPLIT=1 it next offers 4 MB ($E7)!
        write_ac_nibble(8'h48, 4'h2);
        read_ac_byte(8'h00, er_type);
        check((er_type == 8'hE7) && (z2_slot_mask == 8'b0000_0011),
              "Product 13 places 2 MB at $200000 and offers split 4 MB ($E7)");

        // Place second split 4 MB block at $600000 ($48 <- $6), leaving $400000-$5FFFFF for external card
        write_ac_nibble(8'h48, 4'h6);
        check(z2_slot_mask == 8'b1111_0011,
              "Product 13 owns split slots $200000-$3FFFFF and $600000-$9FFFFF (mask 8'hF3)");

        // Verify dense SDRAM packing: $200000 -> phys $000000, $600000 -> phys $200000!
        bus_rw(1'b1, SZ_LONG, 32'h0020_0010, 32'h1122_3344, dummy);
        check(last_fast_phys_addr == 25'h000_0010,
              "Split slot 0 ($200010) maps to dense physical SDRAM $000010");

        bus_rw(1'b1, SZ_LONG, 32'h0060_0010, 32'h5566_7788, dummy);
        check(last_fast_phys_addr == 25'h020_0010,
              "Split slot 4 ($600010) packs densely to physical SDRAM $200010");

        bus_rw(1'b0, SZ_LONG, 32'h0020_0010, 32'd0, rd);
        check(rd == 32'h1122_3344, "Readback of $00200010 intact (no aliasing with $00600010)");

        // Unowned $00400000 gap falls through to motherboard socket!
        mb_before = mb_as_cycles;
        bus_rw(1'b0, SZ_WORD, 32'h0040_0000, 32'd0, rd);
        check(mb_as_cycles == mb_before + 1,
              "Unowned Zorro II hole ($00400000) falls through to motherboard socket");

        // -------------------------------------------------------------------
        // 3. Enumerate Board 1 (5194/14, AutoConfig ROM + +$F000 boot stats)
        // -------------------------------------------------------------------
        read_ac_byte(8'h00, er_type);
        read_ac_byte(8'h04, er_prod);
        read_ac_byte(8'h08, er_flags);
        read_ac_byte(8'h10, mfg_hi);
        read_ac_byte(8'h14, mfg_lo);
        read_ac_byte(8'h28, vec_hi);
        read_ac_byte(8'h2C, vec_lo);
        check((er_type == 8'hD1) && (er_prod == 8'd14) && (er_flags == 8'hC0) &&
              ({mfg_hi, mfg_lo} == 16'h144A) && ({vec_hi, vec_lo} == 16'h2000),
              "Board 1 enumerates as Mfg 5194, Product 14, 64 KB DIAGVALID ($D1), DiagVec $2000");

        // Assign Board 1 to $00E90000 ($4A <- $9, $48 <- $E)
        write_ac_nibble(8'h4A, 4'h9);
        write_ac_nibble(8'h48, 4'hE);
        check(tm_configured && (tm_base == 8'hE9) && (cfgout_n == 1'b1),
              "Board 1 configured at $00E90000 while cfgout_n remains high for Board 2");

        // Verify DiagArea header at both +$0000 and +$2000, and non-aliasing with $08E90000
        bus_rw(1'b0, SZ_LONG, 32'h00E9_0000, 32'd0, rd);
        check(rd == 32'h9000_00A0, "Product 14 +$0000 serves DiagArea ($9000, da_Size=$00A0)");
        bus_rw(1'b0, SZ_LONG, 32'h00E9_2000, 32'd0, rd);
        check(rd == 32'h9000_00A0, "Product 14 +$2000 mirrors DiagArea ($9000, da_Size=$00A0)");
        bus_rw(1'b0, SZ_LONG, 32'h00E9_2004, 32'd0, rd);
        check(rd == 32'h003C_000E, "Product 14 DiagPoint=$003C, non-zero BootPoint=$000E");

        // Verify $08E90000 hits CPU Fast RAM, NOT Product 14!
        bus_rw(1'b1, SZ_LONG, 32'h08E9_2000, 32'hCAFE_F00D, dummy);
        bus_rw(1'b0, SZ_LONG, 32'h08E9_2000, 32'd0, rd);
        check(rd == 32'hCAFE_F00D, "$08E92000 accesses CPU Fast RAM without colliding with Product 14");

        // Verify cfgdump byte-by-byte read of +$F000..+$F007 boot statistics
        begin
            logic [31:0] b0, b1, b2, b3;
            bus_rw(1'b0, SZ_BYTE, 32'h00E9_F000, 32'd0, b0);
            bus_rw(1'b0, SZ_BYTE, 32'h00E9_F001, 32'd0, b1);
            bus_rw(1'b0, SZ_BYTE, 32'h00E9_F002, 32'd0, b2);
            bus_rw(1'b0, SZ_BYTE, 32'h00E9_F003, 32'd0, b3);
            check(({b0[7:0], b1[7:0]} == 16'h544D) && ({b2[7:0], b3[7:0]} == 16'h0002),
                  "Product 14 +$F000 status magic == 0x544D and flags == 0x0002 (boot_ok=1)");
        end

        // -------------------------------------------------------------------
        // 4. Enumerate Board 2 (5194/11, SPI SD card) & verify cfgout_n drop
        // -------------------------------------------------------------------
        read_ac_byte(8'h00, er_type);
        read_ac_byte(8'h04, er_prod);
        read_ac_byte(8'h08, er_flags);
        read_ac_byte(8'h10, mfg_hi);
        read_ac_byte(8'h14, mfg_lo);
        read_ac_byte(8'h28, vec_hi);
        read_ac_byte(8'h2C, vec_lo);
        check((er_type == 8'hD1) && (er_prod == 8'd11) && (er_flags == 8'hC0) &&
              ({mfg_hi, mfg_lo} == 16'h144A) && ({vec_hi, vec_lo} == 16'h0001),
              "Board 2 enumerates as Mfg 5194, Product 11, 64 KB DIAGVALID ($D1), DiagVec $0001");

        // Assign Board 2 to $00EA0000 ($4A <- $A, $48 <- $E)
        write_ac_nibble(8'h4A, 4'hA);
        write_ac_nibble(8'h48, 4'hE);
        check(sd_configured && (sd_base == 8'hEA) && (cfgout_n == 1'b0),
              "Board 2 configured at $00EA0000 and external cfgout_n drops low");

        // Downstream Zorro II pass-through once cfgout_n == 0
        mb_before = mb_as_cycles;
        bus_rw(1'b0, SZ_BYTE, 32'h00E8_0000, 32'd0, rd);
        check(mb_as_cycles == mb_before + 1,
              "Downstream Z2 pass-through: $00E80000 hits motherboard socket after cfgout_n=0");

        // -------------------------------------------------------------------
        // 5. Exercise Product 11 Boot ROM overlay & SPI SD transfers
        // -------------------------------------------------------------------
        bus_rw(1'b0, SZ_BYTE, 32'h00EA_0001, 32'd0, rd);
        check(rd[7:0] == 8'hA0, "Product 11 odd-byte boot ROM overlay reads 0xA0 before first write");
        bus_rw(1'b0, SZ_BYTE, 32'h00EA_0003, 32'd0, rd);
        check(rd[7:0] == 8'hA1, "Product 11 odd-byte boot ROM overlay reads 0xA1 at +$0003");

        // First write (CLKDIV = 1 at +$00) switches window to SPI registers
        bus_rw(1'b1, SZ_WORD, 32'h00EA_0000, 32'h0001, dummy);
        bus_rw(1'b0, SZ_WORD, 32'h00EA_0000, 32'd0, rd);
        check(rd[15:0] == 16'h0001, "First write enables SPI SD register reads (CLKDIV == 1)");
        bus_rw(1'b0, SZ_WORD, 32'h00EA_0004, 32'd0, rd);
        check(rd[15:0] == 16'h0001, "Product 11 CARD_DET (+$04) reports card present");

        // Assert CS (SLAVE_SEL +$02 <- 1), start XFER_TX (+$08 <- $8000), send 6-byte CMD0
        bus_rw(1'b1, SZ_WORD, 32'h00EA_0002, 32'h0001, dummy);
        check(spisd_cs_n == 1'b0, "SLAVE_SEL (+$02) asserts spisd_cs_n low");
        bus_rw(1'b1, SZ_WORD, 32'h00EA_0008, 32'h8000, dummy); // mode 2 = TX_ONLY
        bus_rw(1'b1, SZ_LONG, 32'h00EA_0010, 32'h4000_0000, dummy);
        bus_rw(1'b1, SZ_WORD, 32'h00EA_0010, 32'h0095, dummy);

        // Poll STATUS (+$06) until tx_empty (bit 2 == 1) and spi_busy (bit 6 == 0)
        do begin
            bus_rw(1'b0, SZ_WORD, 32'h00EA_0006, 32'd0, rd);
        end while ((rd[6] == 1'b1) || (rd[2] == 1'b0));

        check((spi_captured_cnt == 6) &&
              (spi_captured_tx[0] == 8'h40) &&
              (spi_captured_tx[5] == 8'h95),
              "SPI SD master shifted out 6-byte CMD0 (40 00 00 00 00 95) MSB-first");

        // Request 4 RX bytes via XFER_RX (+$08 <- $4004), wait until rx_ge2 and !spi_busy
        bus_rw(1'b1, SZ_WORD, 32'h00EA_0008, 32'h4004, dummy);
        do begin
            bus_rw(1'b0, SZ_WORD, 32'h00EA_0006, 32'd0, rd);
        end while ((rd[6] == 1'b1) || (rd[1] == 1'b0));

        bus_rw(1'b0, SZ_LONG, 32'h00EA_0010, 32'd0, rd);
        check(rd == 32'hAA55_C33C,
              "SPI SD 32-bit read from +$10 returns 4 received bytes (0xAA55C33C)");

        // Deassert CS
        bus_rw(1'b1, SZ_WORD, 32'h00EA_0002, 32'h0000, dummy);
        check(spisd_cs_n == 1'b1, "SLAVE_SEL <- 0 releases spisd_cs_n high");

        // -------------------------------------------------------------------
        // 6. TAS to Zorro II I/O traps, and RESET opcode resets all 3 boards
        // -------------------------------------------------------------------
        @(posedge clk_12x);
        while (!req_ready) @(posedge clk_12x);
        req_valid <= 1'b1;
        req_write <= 1'b0;
        req_rmw   <= 1'b1;
        req_size  <= SZ_BYTE;
        req_addr  <= 32'h00E9_0000;
        @(posedge clk_12x);
        req_valid <= 1'b0;
        req_rmw   <= 1'b0;
        while (!resp_valid) @(posedge clk_12x);
        check(resp_tas_trap == 1'b1, "TAS to internal Zorro II I/O window traps cleanly");

        @(posedge clk_12x);
        cpu_reset_instr <= 1'b1;
        @(posedge clk_12x);
        cpu_reset_instr <= 1'b0;
        repeat (6) @(posedge clk_12x);
        check(!fm_configured && !tm_configured && !sd_configured && (cfgout_n == 1'b1),
              "CPU RESET instruction resets all 3 Zorro II boards and restores cfgout_n=1");

        if (fail_cnt == 0) begin
            $display("tb_zorro2_autoconfig: PASS (%0d checks)", pass_cnt);
            $finish(0);
        end else begin
            $display("tb_zorro2_autoconfig: FAIL (%0d failed, %0d passed)", fail_cnt, pass_cnt);
            $finish(1);
        end
    end

endmodule
