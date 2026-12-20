// Step 3 FPGA top-level bring-up image for Base64 Rev C (docs/07-bring-up.md §3).
//
// Integrates:
//   - sdram_ctrl        : 32 MB IS42S16160B controller at clk_12x_revc, CL=3,
//                         BL=4 reads, single-word writes, 4-bank open-row,
//                         refresh running BEFORE /RESET releases and across
//                         warm resets.
//   - m68k_bus_bridge   : 68000 socket S-state master, CBT3861 isolation,
//                         OVL tracking, and 8 MB Zorro II + 16 MB $08000000
//                         Fast RAM decode (leaving 8 MB physical unadvertised).
//   - step3_sdram_rom_bist : Fetches the first 8 Kickstart bytes ($00000000 SSP
//                         and $00000004 PC) from motherboard ROM through OVL,
//                         then runs the 24 MB SDRAM test + retention check.
//
// Active-high LED (ball A12, iCESugar-Pro D3 blue):
//   - Dark (0)        : SDRAM power-up init not yet complete
//   - Fast ~20 Hz     : Step 3 ROM fetch + 24 MB SDRAM BIST running
//   - Solid ON (1)    : PASS (8 Kickstart bytes valid + 24 MB SDRAM verified)
//   - Slow ~2.5 Hz    : FAIL (latched in bist_fail_code)

module step3_sdram_rom_top
    import amiga_bus_pkg::*;
#(
    parameter int unsigned POR_CYCLES             = 64,
    parameter int unsigned RESET_HOLD_7M_CYCLES   = 4096,
    parameter int unsigned PASSIVE_WAIT_7M_CYCLES = 10600,
    parameter int unsigned SDRAM_CLK_HZ           = 85_909_090,
    parameter int unsigned SDRAM_INIT_WAIT_CYCLES = (SDRAM_CLK_HZ / 5000) + 16,
    parameter int unsigned SDRAM_T_REFI_CYCLES    = 620,
    parameter int unsigned SWEEP_POINTS_PER_MB    = 2048,
    parameter int unsigned RETENTION_WAIT_CYCLES  = 16384
) (
    // Clocks & heartbeat LED
    input  logic        clk_7m_revc,
    input  logic        clk_12x_revc,
    input  logic        clk_i,
    output logic        led,

    // 68000 socket data bus + U2/U3 CBTD3861 /OE
    output logic        d_lo_oe,
    output logic        d_hi_oe,
    inout  wire  [15:0] d,

    // 68000 socket address/strobes + U4/U7/U8 CBTD3861 /OE
    output logic        a_hi_oe,
    output logic        a_md_oe,
    output logic        a_lo_oe,
    output wire  [23:1] a,
    output wire         rw,
    output wire         lds_n,
    output wire         uds_n,
    output wire         as_n,

    // 68000 socket control (U5/U6 /OE tied low on carrier -> tri-state at ball)
    input  logic        bgack_n,
    output wire         bg_n,
    input  logic        br_n,
    input  logic        dtack_n,
    output wire         vma_n,
    output wire         e_clk,
    input  logic        vpa_n,
    inout  wire         halt_n,
    inout  wire         reset_n,
    input  logic        berr_n,
    input  logic [2:0]  ipl_n,
    output wire  [2:0]  fc,
    output logic        cfgout_n,
    input  logic        cfgin_n,

    // Module UART & SPI microSD (held safely idle in Step 3)
    output logic        txd,
    input  logic        rxd,
    output logic        spisd_clk,
    output logic        spisd_mosi,
    output logic        spisd_cs_n,
    input  logic        spisd_miso,

    // On-module IS42S16160B 32 MB SDRAM
    output wire         sdram_clk,
    output logic        sdram_cke,
    output logic        sdram_cs_n,
    output logic        sdram_ras_n,
    output logic        sdram_cas_n,
    output logic        sdram_we_n,
    output logic [1:0]  sdram_ba,
    output logic [1:0]  sdram_dqm,
    output logic [12:0] sdram_a,
    inout  wire  [15:0] sdram_dq
);

    // Keep unused auxiliary inputs acknowledged cleanly
    wire unused_inputs = &{1'b0, clk_i, rxd, spisd_miso};
    assign txd        = 1'b1; // UART idle mark
    assign spisd_clk  = 1'b0;
    assign spisd_mosi = 1'b1;
    assign spisd_cs_n = 1'b1; // microSD deselected

    // -----------------------------------------------------------------------
    // Internal power-on reset generator (independent of socket reset_n!)
    // -----------------------------------------------------------------------
    logic [15:0] por_cnt   = 16'd0;
    logic        ext_por_n = 1'b0;

    always_ff @(posedge clk_12x_revc) begin
        if (por_cnt + 16'd1 >= POR_CYCLES[15:0]) begin
            ext_por_n <= 1'b1;
        end else begin
            por_cnt   <= por_cnt + 16'd1;
            ext_por_n <= 1'b0;
        end
    end

    // -----------------------------------------------------------------------
    // 180-degree phase-shifted SDRAM clock output (ODDRX1F on ECP5 silicon)
    // -----------------------------------------------------------------------
`ifdef __ICARUS__
    assign sdram_clk = ~clk_12x_revc;
`elsif VERILATOR
    assign sdram_clk = ~clk_12x_revc;
`elsif SIMULATION
    assign sdram_clk = ~clk_12x_revc;
`else
    ODDRX1F u_sdram_clk_oddr (
        .SCLK (clk_12x_revc),
        .RST  (1'b0),
        .D0   (1'b0),
        .D1   (1'b1),
        .Q    (sdram_clk)
    );
`endif

    // -----------------------------------------------------------------------
    // Native 32-bit SDRAM Controller (CL = 3, BL = 4, pre-/RESET refresh)
    // -----------------------------------------------------------------------
    logic        sdram_init_done;
    logic [31:0] sdram_refresh_cnt;
    logic        fast_req_valid;
    logic        fast_req_ready;
    logic        fast_req_write;
    logic [24:0] fast_req_addr;
    logic [3:0]  fast_req_ben;
    logic [31:0] fast_req_wdata;
    logic        fast_resp_valid;
    logic [31:0] fast_resp_rdata;
    logic [31:0] fast_resp_rdata_lo;
    logic [15:0] sdram_dq_out;
    logic        sdram_dq_oe;

    assign sdram_dq = sdram_dq_oe ? sdram_dq_out : 16'bz;

    sdram_ctrl #(
        .CLK_HZ           (SDRAM_CLK_HZ),
        .INIT_WAIT_CYCLES (SDRAM_INIT_WAIT_CYCLES),
        .CAS_LATENCY      (3),
        .T_REFI_CYCLES    (SDRAM_T_REFI_CYCLES)
    ) u_sdram (
        .clk           (clk_12x_revc),
        .ext_por_n     (ext_por_n),
        .init_done     (sdram_init_done),
        .refresh_cnt   (sdram_refresh_cnt),
        .req_valid     (fast_req_valid),
        .req_ready     (fast_req_ready),
        .req_write     (fast_req_write),
        .req_burst4    (1'b0),
        .req_addr      (fast_req_addr),
        .req_ben       (fast_req_ben),
        .req_wdata     (fast_req_wdata),
        .resp_valid    (fast_resp_valid),
        .resp_rdata    (fast_resp_rdata),
        .resp_rdata_lo (fast_resp_rdata_lo),
        .sdram_cke     (sdram_cke),
        .sdram_cs_n    (sdram_cs_n),
        .sdram_ras_n   (sdram_ras_n),
        .sdram_cas_n   (sdram_cas_n),
        .sdram_we_n    (sdram_we_n),
        .sdram_ba      (sdram_ba),
        .sdram_a       (sdram_a),
        .sdram_dqm     (sdram_dqm),
        .sdram_dq_in   (sdram_dq),
        .sdram_dq_out  (sdram_dq_out),
        .sdram_dq_oe   (sdram_dq_oe)
    );

    // -----------------------------------------------------------------------
    // 68000 Socket Bus Bridge (local_rom_en = 0 -> motherboard ROM via OVL)
    // -----------------------------------------------------------------------
    logic         req_valid;
    logic         req_ready;
    logic         req_write;
    logic         req_rmw;
    bus_size_e    req_size;
    logic [31:0]  req_addr;
    logic [31:0]  req_wdata;
    logic [2:0]   req_fc;
    logic [2:0]   req_iack_level;

    logic         resp_valid;
    logic [31:0]  resp_rdata;
    logic         resp_berr;
    logic         resp_tas_trap;
    logic [7:0]   resp_iack_vector;
    logic [3:0]   resp_space;
    logic         resp_cacheable_i;
    logic         resp_cacheable_d;
    logic         resp_serialized;

    logic [2:0]   cpu_ipl_level;
    logic         cpu_reset_n;
    logic         slave_reset;
    logic         ovl_state;
    logic [3:0]   reset_retries;
    logic [15:0]  phase_slip_cnt;
    logic         core_halted;
    logic         passive_mode;
    logic         bus_granted;

    logic         rom_req_valid;
    logic [18:0]  rom_req_addr;

    logic [23:1]  a_out;
    logic         a_oe;
    logic [2:0]   fc_out;
    logic         ctrl_oe;
    logic         as_n_out;
    logic         uds_n_out;
    logic         lds_n_out;
    logic         rw_out;
    logic         vma_n_out;
    logic         e_clk_out;
    logic         bg_n_out;
    logic         bg_oe;
    logic [15:0]  d_out;
    logic         d_oe;
    logic         reset_n_oe;
    logic         halt_n_oe;

    assign a       = a_oe       ? a_out     : 23'bz;
    assign fc      = ctrl_oe    ? fc_out    : 3'bz;
    assign as_n    = ctrl_oe    ? as_n_out  : 1'bz;
    assign uds_n   = ctrl_oe    ? uds_n_out : 1'bz;
    assign lds_n   = ctrl_oe    ? lds_n_out : 1'bz;
    assign rw      = ctrl_oe    ? rw_out    : 1'bz;
    assign vma_n   = ctrl_oe    ? vma_n_out : 1'bz;
    assign e_clk   = ctrl_oe    ? e_clk_out : 1'bz;
    assign bg_n    = bg_oe      ? bg_n_out  : 1'bz;
    assign d       = d_oe       ? d_out     : 16'bz;
    assign reset_n = reset_n_oe ? 1'b0      : 1'bz;
    assign halt_n  = halt_n_oe  ? 1'b0      : 1'bz;

    m68k_bus_bridge #(
        .RESET_HOLD_7M_CYCLES   (RESET_HOLD_7M_CYCLES),
        .PASSIVE_WAIT_7M_CYCLES (PASSIVE_WAIT_7M_CYCLES)
    ) u_bridge (
        .clk_12x_revc         (clk_12x_revc),
        .clk_7m_revc          (clk_7m_revc),
        .ext_por_n            (ext_por_n),
        .sdram_init_done      (sdram_init_done),
        .z2_fast_mb           (4'd8), // 8 MB Zorro II + 16 MB $08000000 = 24 MB advertised
        .z2_slot_mode         (1'b0),
        .z2_slot_mask         (8'hFF),
        .local_rom_en         (1'b0), // Step 3: fetch motherboard ROM through OVL (no MapROM)
        .cpu_double_bus_fault (1'b0),
        .cpu_reset_instr      (1'b0),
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
        .rom_resp_valid       (1'b0),
        .rom_resp_rdata       (32'd0),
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
        .d_in                 (d),
        .d_out                (d_out),
        .d_oe                 (d_oe),
        .reset_n_in           (reset_n),
        .reset_n_oe           (reset_n_oe),
        .halt_n_in            (halt_n),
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
    // Step 3 Kickstart OVL ROM Fetch + 24 MB SDRAM Exerciser
    // -----------------------------------------------------------------------
    logic [31:0] rom_ssp;
    logic [31:0] rom_pc;
    logic        bist_done;
    logic        bist_pass;
    logic [3:0]  bist_fail_code;
    logic [15:0] warm_reset_passes;

    step3_sdram_rom_bist #(
        .SWEEP_POINTS_PER_MB   (SWEEP_POINTS_PER_MB),
        .RETENTION_WAIT_CYCLES (RETENTION_WAIT_CYCLES)
    ) u_bist (
        .clk               (clk_12x_revc),
        .ext_por_n         (ext_por_n),
        .cpu_reset_n       (cpu_reset_n),
        .ovl_state         (ovl_state),
        .req_valid         (req_valid),
        .req_ready         (req_ready),
        .req_write         (req_write),
        .req_rmw           (req_rmw),
        .req_size          (req_size),
        .req_addr          (req_addr),
        .req_wdata         (req_wdata),
        .req_fc            (req_fc),
        .req_iack_level    (req_iack_level),
        .resp_valid        (resp_valid),
        .resp_rdata        (resp_rdata),
        .resp_berr         (resp_berr),
        .resp_space        (resp_space),
        .rom_ssp           (rom_ssp),
        .rom_pc            (rom_pc),
        .bist_done         (bist_done),
        .bist_pass         (bist_pass),
        .bist_fail_code    (bist_fail_code),
        .warm_reset_passes (warm_reset_passes)
    );

    // -----------------------------------------------------------------------
    // Active-high status LED (A12)
    // -----------------------------------------------------------------------
    logic [24:0] blink_cnt = 25'd0;
    always_ff @(posedge clk_12x_revc) begin
        if (!ext_por_n) begin
            blink_cnt <= 25'd0;
        end else begin
            blink_cnt <= blink_cnt + 25'd1;
        end
    end

    wire blink_fast = blink_cnt[21]; // ~20 Hz while running
    wire blink_slow = blink_cnt[24]; // ~2.5 Hz on failure

    always_comb begin
        if (!sdram_init_done) begin
            led = 1'b0;
        end else if (!bist_done) begin
            led = blink_fast;
        end else if (bist_pass) begin
            led = 1'b1;
        end else begin
            led = blink_slow;
        end
    end

endmodule
