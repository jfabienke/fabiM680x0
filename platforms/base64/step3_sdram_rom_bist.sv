// Hardware-synthesizable Step 3 bring-up exerciser:
//   1. Fetches the first 8 Kickstart bytes ($00000000 initial SSP and
//      $00000004 initial PC) from motherboard ROM through the OVL overlay.
//   2. Sweeps all 24 advertised megabytes (8 MB Zorro II $00200000-$009FFFFF
//      and 16 MB CPU Fast RAM $08000000-$08FFFFFF) across all 4 banks, rows,
//      and columns with normal and bit-inverted address-derived patterns,
//      leaving the 8 MB leftover physical SDRAM pages unadvertised/untouched.
//   3. Stresses open-row bursts, 4-bank concurrent interleaving, and same-bank
//      row-conflict precharge/activate turnaround.
//   4. Exercises byte masks (DQM[1:0]), word lanes, cross-dword unaligned
//      accesses, and the unmapped 32-bit bus-error guard.
//   5. Verifies retention across periodic auto-refreshes and across external
//      warm resets (Ctrl-Amiga-Amiga).

module step3_sdram_rom_bist
    import amiga_bus_pkg::*;
#(
    // Dwords tested per 1 MB page (must be >= 4 and <= 262144).
    // Hardware default 2048 touches 49,152 dwords (all 6,144 advertised rows
    // across all 4 banks) in <10 ms at 85.9 MHz.
    parameter int unsigned SWEEP_POINTS_PER_MB   = 2048,
    // Idle clocks to wait before re-checking retention across auto-refreshes.
    parameter int unsigned RETENTION_WAIT_CYCLES = 16384
) (
    input  logic         clk,
    input  logic         ext_por_n,
    input  logic         cpu_reset_n,
    input  logic         ovl_state,

    // Master port to m68k_bus_bridge
    output logic         req_valid,
    input  logic         req_ready,
    output logic         req_write,
    output logic         req_rmw,
    output bus_size_e    req_size,
    output logic [31:0]  req_addr,
    output logic [31:0]  req_wdata,
    output logic [2:0]   req_fc,
    output logic [2:0]   req_iack_level,

    input  logic         resp_valid,
    input  logic [31:0]  resp_rdata,
    input  logic         resp_berr,
    input  logic [3:0]   resp_space,

    // Captured Kickstart overlay reset vectors & BIST status
    output logic [31:0]  rom_ssp,
    output logic [31:0]  rom_pc,
    output logic         bist_done,
    output logic         bist_pass,
    output logic [3:0]   bist_fail_code,
    output logic [15:0]  warm_reset_passes
);

    // Failure codes for LED / logic-analyzer / simulation diagnosis
    localparam logic [3:0] FAIL_NONE       = 4'd0;
    localparam logic [3:0] FAIL_ROM_SSP    = 4'd1;
    localparam logic [3:0] FAIL_ROM_PC     = 4'd2;
    localparam logic [3:0] FAIL_SWEEP_P0   = 4'd3;
    localparam logic [3:0] FAIL_SWEEP_P1   = 4'd4;
    localparam logic [3:0] FAIL_ROW_STRESS = 4'd5;
    localparam logic [3:0] FAIL_LANES      = 4'd6;
    localparam logic [3:0] FAIL_RETENTION  = 4'd7;

    localparam logic [31:0] CANARY_Z2      = 32'hBA5E_64C3;
    localparam logic [31:0] CANARY_CPUFAST = 32'hFA57_CAFE;

    // -----------------------------------------------------------------------
    // Address & pattern helpers
    // -----------------------------------------------------------------------
    function automatic logic [31:0] sweep_addr(
        input logic [4:0]  pg,
        input logic [17:0] pt
    );
        logic [17:0] dword_idx;
        logic [19:0] byte_off;
        logic [3:0]  hi_mb;
        begin
            // Odd multiplier 18'h00507 permutes all 2^18 dwords in 1 MB while
            // stepping bank (+1), row (+1), and col (+7) on every increment.
            dword_idx = pt * 18'h0_0507;
            byte_off  = {dword_idx, 2'b00};
            if (pg < 5'd8) begin
                hi_mb      = 4'd2 + {1'b0, pg[2:0]};
                sweep_addr = {8'h00, hi_mb, byte_off};
            end else begin
                hi_mb      = pg[3:0] - 4'd8;
                sweep_addr = {8'h08, hi_mb, byte_off};
            end
        end
    endfunction

    function automatic logic [31:0] sweep_pat(
        input logic [31:0] a,
        input logic        inv
    );
        logic [31:0] base_p;
        begin
            base_p    = a ^ {a[15:0], a[31:16]} ^ {a[7:0], a[23:0]} ^ 32'h9E37_79B9;
            sweep_pat = inv ? ~base_p : base_p;
        end
    endfunction

    // -----------------------------------------------------------------------
    // Directed lane / unaligned / alias-guard script (Phase 4)
    // -----------------------------------------------------------------------
    localparam int unsigned DIRECTED_STEPS = 27;

    typedef struct packed {
        logic        is_wr;
        logic        exp_berr;
        bus_size_e   sz;
        logic [31:0] addr;
        logic [31:0] data;
    } dir_op_t;

    function automatic dir_op_t get_dir_op(input logic [4:0] idx);
        case (idx)
            // Seed two adjacent dwords in Zorro II Fast RAM
            5'd0:  return '{1'b1, 1'b0, SZ_LONG, 32'h0020_0100, 32'hA1B2_C3D4};
            5'd1:  return '{1'b1, 1'b0, SZ_LONG, 32'h0020_0104, 32'hE5F6_0718};
            // Individual byte writes + full dword read-back after each byte
            5'd2:  return '{1'b1, 1'b0, SZ_BYTE, 32'h0020_0100, 32'h0000_0011};
            5'd3:  return '{1'b0, 1'b0, SZ_LONG, 32'h0020_0100, 32'h11B2_C3D4};
            5'd4:  return '{1'b1, 1'b0, SZ_BYTE, 32'h0020_0101, 32'h0000_0022};
            5'd5:  return '{1'b0, 1'b0, SZ_LONG, 32'h0020_0100, 32'h1122_C3D4};
            5'd6:  return '{1'b1, 1'b0, SZ_BYTE, 32'h0020_0102, 32'h0000_0033};
            5'd7:  return '{1'b0, 1'b0, SZ_LONG, 32'h0020_0100, 32'h1122_33D4};
            5'd8:  return '{1'b1, 1'b0, SZ_BYTE, 32'h0020_0103, 32'h0000_0044};
            5'd9:  return '{1'b0, 1'b0, SZ_LONG, 32'h0020_0100, 32'h1122_3344};
            // Individual byte reads across all 4 byte offsets
            5'd10: return '{1'b0, 1'b0, SZ_BYTE, 32'h0020_0100, 32'h0000_0011};
            5'd11: return '{1'b0, 1'b0, SZ_BYTE, 32'h0020_0101, 32'h0000_0022};
            5'd12: return '{1'b0, 1'b0, SZ_BYTE, 32'h0020_0102, 32'h0000_0033};
            5'd13: return '{1'b0, 1'b0, SZ_BYTE, 32'h0020_0103, 32'h0000_0044};
            // Odd-aligned word inside dword (+1) and cross-dword word (+3)
            5'd14: return '{1'b1, 1'b0, SZ_WORD, 32'h0020_0101, 32'h0000_BEEF};
            5'd15: return '{1'b0, 1'b0, SZ_LONG, 32'h0020_0100, 32'h11BE_EF44};
            5'd16: return '{1'b1, 1'b0, SZ_WORD, 32'h0020_0103, 32'h0000_CAFE};
            5'd17: return '{1'b0, 1'b0, SZ_LONG, 32'h0020_0100, 32'h11BE_EFCA};
            5'd18: return '{1'b0, 1'b0, SZ_LONG, 32'h0020_0104, 32'hFEF6_0718};
            5'd19: return '{1'b0, 1'b0, SZ_WORD, 32'h0020_0103, 32'h0000_CAFE};
            // Cross-dword unaligned longwords in $08000000 CPU Fast RAM
            5'd20: return '{1'b1, 1'b0, SZ_LONG, 32'h0800_0201, 32'h89AB_CDEF};
            5'd21: return '{1'b0, 1'b0, SZ_LONG, 32'h0800_0201, 32'h89AB_CDEF};
            5'd22: return '{1'b1, 1'b0, SZ_LONG, 32'h0800_0206, 32'h1357_9BDF};
            5'd23: return '{1'b0, 1'b0, SZ_LONG, 32'h0800_0206, 32'h1357_9BDF};
            // Unmapped 32-bit address ($01200100) must bus-error and not alias
            5'd24: return '{1'b1, 1'b1, SZ_LONG, 32'h0120_0100, 32'hDEAD_DEAD};
            5'd25: return '{1'b0, 1'b0, SZ_LONG, 32'h0020_0100, 32'h11BE_EFCA};
            // Final step: seed Zorro II canary (CPU Fast canary seeded next)
            default: return '{1'b1, 1'b0, SZ_LONG, 32'h0020_FFF0, CANARY_Z2};
        endcase
    endfunction

    // -----------------------------------------------------------------------
    // State machine
    // -----------------------------------------------------------------------
    typedef enum logic [4:0] {
        ST_RESET_WAIT     = 5'd0,
        ST_ROM_SSP_REQ    = 5'd1,
        ST_ROM_SSP_WAIT   = 5'd2,
        ST_ROM_PC_REQ     = 5'd3,
        ST_ROM_PC_WAIT    = 5'd4,
        ST_WARM_CHK0_REQ  = 5'd5,
        ST_WARM_CHK0_WAIT = 5'd6,
        ST_WARM_CHK1_REQ  = 5'd7,
        ST_WARM_CHK1_WAIT = 5'd8,
        ST_SWEEP_WR_REQ   = 5'd9,
        ST_SWEEP_WR_WAIT  = 5'd10,
        ST_SWEEP_RD_REQ   = 5'd11,
        ST_SWEEP_RD_WAIT  = 5'd12,
        ST_STREAM_WR_REQ  = 5'd13,
        ST_STREAM_WR_WAIT = 5'd14,
        ST_STREAM_RD_REQ  = 5'd15,
        ST_STREAM_RD_WAIT = 5'd16,
        ST_DIR_REQ        = 5'd17,
        ST_DIR_WAIT       = 5'd18,
        ST_CANARY2_REQ    = 5'd19,
        ST_CANARY2_WAIT   = 5'd20,
        ST_RET_DELAY      = 5'd21,
        ST_RET_CHK0_REQ   = 5'd22,
        ST_RET_CHK0_WAIT  = 5'd23,
        ST_RET_CHK1_REQ   = 5'd24,
        ST_RET_CHK1_WAIT  = 5'd25,
        ST_DONE           = 5'd26
    } bist_state_e;

    bist_state_e st = ST_RESET_WAIT;

    logic        cold_pass_done = 1'b0;
    logic        sweep_inv      = 1'b0;
    logic [4:0]  pg_idx         = 5'd0;
    logic [17:0] pt_idx         = 18'd0;
    logic [1:0]  stress_mode    = 2'd0; // 0=open-row stream, 1=4-bank interleave, 2=same-bank thrash
    logic [3:0]  stress_idx     = 4'd0;
    logic [4:0]  dir_idx        = 5'd0;
    logic [31:0] ret_cnt        = 32'd0;

    // Stress-mode address generator (Phase 3)
    function automatic logic [31:0] stress_addr(
        input logic [1:0] mode,
        input logic [3:0] idx
    );
        case (mode)
            2'd0: return 32'h0020_2000 + {26'd0, idx, 2'b00};               // 16 sequential dwords in row
            2'd1: return 32'h0800_4000 + {20'd0, idx[1:0], 7'd0, idx[2], 2'b00}; // 4 banks interleaved
            default: return 32'h0801_0000 + {16'd0, idx, 12'h000};          // 16 rows in same bank 0!
        endcase
    endfunction

    function automatic logic [31:0] stress_pat(
        input logic [1:0] mode,
        input logic [3:0] idx
    );
        return 32'hC3A5_0000 ^ ({26'd0, mode, idx} * 32'h0101_0103);
    endfunction

    wire [7:0]  resp_hi8     = resp_rdata[31:24];
    wire [3:0]  resp_rom_nib = resp_rdata[23:20];
    wire        resp_odd     = resp_rdata[0];

    always_ff @(posedge clk or negedge ext_por_n) begin
        if (!ext_por_n) begin
            st                <= ST_RESET_WAIT;
            cold_pass_done    <= 1'b0;
            sweep_inv         <= 1'b0;
            pg_idx            <= 5'd0;
            pt_idx            <= 18'd0;
            stress_mode       <= 2'd0;
            stress_idx        <= 4'd0;
            dir_idx           <= 5'd0;
            ret_cnt           <= 32'd0;
            req_valid         <= 1'b0;
            req_write         <= 1'b0;
            req_rmw           <= 1'b0;
            req_size          <= SZ_LONG;
            req_addr          <= 32'd0;
            req_wdata         <= 32'd0;
            req_fc            <= 3'b101;
            req_iack_level    <= 3'd0;
            rom_ssp           <= 32'd0;
            rom_pc            <= 32'd0;
            bist_done         <= 1'b0;
            bist_pass         <= 1'b0;
            bist_fail_code    <= FAIL_NONE;
            warm_reset_passes <= 16'd0;
        end else if (!cpu_reset_n) begin
            // Hold master idle during power-up or warm /RESET; preserve cold_pass_done!
            st        <= ST_RESET_WAIT;
            req_valid <= 1'b0;
            req_write <= 1'b0;
            req_rmw   <= 1'b0;
            if (cold_pass_done) begin
                bist_done <= 1'b0;
            end
        end else begin
            case (st)
                ST_RESET_WAIT: begin
                    // cpu_reset_n is high; verify OVL is set coming out of reset
                    if (!ovl_state) begin
                        bist_done      <= 1'b1;
                        bist_pass      <= 1'b0;
                        bist_fail_code <= FAIL_ROM_SSP;
                        st             <= ST_DONE;
                    end else begin
                        st <= ST_ROM_SSP_REQ;
                    end
                end

                // -----------------------------------------------------------
                // Phase 1: Fetch first 8 Kickstart bytes via OVL ($0..$7)
                // -----------------------------------------------------------
                ST_ROM_SSP_REQ: begin
                    if (req_ready) begin
                        req_valid <= 1'b1;
                        req_write <= 1'b0;
                        req_rmw   <= 1'b0;
                        req_size  <= SZ_LONG;
                        req_addr  <= 32'h0000_0000;
                        req_fc    <= 3'b101; // Supervisor data
                        st        <= ST_ROM_SSP_WAIT;
                    end
                end

                ST_ROM_SSP_WAIT: begin
                    req_valid <= 1'b0;
                    if (resp_valid) begin
                        rom_ssp <= resp_rdata;
                        if (resp_berr || (resp_space != SPACE_ROM) ||
                            (resp_rdata == 32'h0000_0000) || (resp_rdata == 32'hFFFF_FFFF)) begin
                            bist_done      <= 1'b1;
                            bist_pass      <= 1'b0;
                            bist_fail_code <= FAIL_ROM_SSP;
                            st             <= ST_DONE;
                        end else begin
                            st <= ST_ROM_PC_REQ;
                        end
                    end
                end

                ST_ROM_PC_REQ: begin
                    if (req_ready) begin
                        req_valid <= 1'b1;
                        req_write <= 1'b0;
                        req_rmw   <= 1'b0;
                        req_size  <= SZ_LONG;
                        req_addr  <= 32'h0000_0004;
                        req_fc    <= 3'b110; // Supervisor program
                        st        <= ST_ROM_PC_WAIT;
                    end
                end

                ST_ROM_PC_WAIT: begin
                    req_valid <= 1'b0;
                    if (resp_valid) begin
                        rom_pc <= resp_rdata;
                        if (resp_berr || (resp_space != SPACE_ROM) || resp_odd ||
                            (resp_hi8 != 8'h00) || (resp_rom_nib != 4'hF)) begin
                            bist_done      <= 1'b1;
                            bist_pass      <= 1'b0;
                            bist_fail_code <= FAIL_ROM_PC;
                            st             <= ST_DONE;
                        end else if (cold_pass_done) begin
                            // Warm reset path: verify SDRAM survived reset clamp!
                            st <= ST_WARM_CHK0_REQ;
                        end else begin
                            sweep_inv <= 1'b0;
                            pg_idx    <= 5'd0;
                            pt_idx    <= 18'd0;
                            st        <= ST_SWEEP_WR_REQ;
                        end
                    end
                end

                // -----------------------------------------------------------
                // Post-Warm-Reset Retention Verification
                // -----------------------------------------------------------
                ST_WARM_CHK0_REQ: begin
                    if (req_ready) begin
                        req_valid <= 1'b1;
                        req_write <= 1'b0;
                        req_size  <= SZ_LONG;
                        req_addr  <= 32'h0020_FFF0;
                        req_fc    <= 3'b101;
                        st        <= ST_WARM_CHK0_WAIT;
                    end
                end

                ST_WARM_CHK0_WAIT: begin
                    req_valid <= 1'b0;
                    if (resp_valid) begin
                        if (resp_berr || (resp_rdata != CANARY_Z2)) begin
                            bist_done      <= 1'b1;
                            bist_pass      <= 1'b0;
                            bist_fail_code <= FAIL_RETENTION;
                            st             <= ST_DONE;
                        end else begin
                            st <= ST_WARM_CHK1_REQ;
                        end
                    end
                end

                ST_WARM_CHK1_REQ: begin
                    if (req_ready) begin
                        req_valid <= 1'b1;
                        req_write <= 1'b0;
                        req_size  <= SZ_LONG;
                        req_addr  <= 32'h08FF_FFF0;
                        req_fc    <= 3'b101;
                        st        <= ST_WARM_CHK1_WAIT;
                    end
                end

                ST_WARM_CHK1_WAIT: begin
                    req_valid <= 1'b0;
                    if (resp_valid) begin
                        if (resp_berr || (resp_rdata != CANARY_CPUFAST)) begin
                            bist_done      <= 1'b1;
                            bist_pass      <= 1'b0;
                            bist_fail_code <= FAIL_RETENTION;
                        end else begin
                            bist_done         <= 1'b1;
                            bist_pass         <= 1'b1;
                            bist_fail_code    <= FAIL_NONE;
                            warm_reset_passes <= warm_reset_passes + 16'd1;
                        end
                        st <= ST_DONE;
                    end
                end

                // -----------------------------------------------------------
                // Phase 2: 24 MB Sweep (8 MB Zorro II + 16 MB $08000000)
                // -----------------------------------------------------------
                ST_SWEEP_WR_REQ: begin
                    if (req_ready) begin
                        logic [31:0] a_cur;
                        a_cur     = sweep_addr(pg_idx, pt_idx);
                        req_valid <= 1'b1;
                        req_write <= 1'b1;
                        req_size  <= SZ_LONG;
                        req_addr  <= a_cur;
                        req_wdata <= sweep_pat(a_cur, sweep_inv);
                        req_fc    <= 3'b101;
                        st        <= ST_SWEEP_WR_WAIT;
                    end
                end

                ST_SWEEP_WR_WAIT: begin
                    req_valid <= 1'b0;
                    if (resp_valid) begin
                        if (resp_berr) begin
                            bist_done      <= 1'b1;
                            bist_pass      <= 1'b0;
                            bist_fail_code <= sweep_inv ? FAIL_SWEEP_P1 : FAIL_SWEEP_P0;
                            st             <= ST_DONE;
                        end else if (pt_idx + 18'd1 < SWEEP_POINTS_PER_MB[17:0]) begin
                            pt_idx <= pt_idx + 18'd1;
                            st     <= ST_SWEEP_WR_REQ;
                        end else if (pg_idx < 5'd23) begin
                            pt_idx <= 18'd0;
                            pg_idx <= pg_idx + 5'd1;
                            st     <= ST_SWEEP_WR_REQ;
                        end else begin
                            pt_idx <= 18'd0;
                            pg_idx <= 5'd0;
                            st     <= ST_SWEEP_RD_REQ;
                        end
                    end
                end

                ST_SWEEP_RD_REQ: begin
                    if (req_ready) begin
                        req_valid <= 1'b1;
                        req_write <= 1'b0;
                        req_size  <= SZ_LONG;
                        req_addr  <= sweep_addr(pg_idx, pt_idx);
                        req_fc    <= 3'b101;
                        st        <= ST_SWEEP_RD_WAIT;
                    end
                end

                ST_SWEEP_RD_WAIT: begin
                    req_valid <= 1'b0;
                    if (resp_valid) begin
                        logic [31:0] exp_d;
                        exp_d = sweep_pat(sweep_addr(pg_idx, pt_idx), sweep_inv);
                        if (resp_berr || (resp_rdata != exp_d)) begin
                            bist_done      <= 1'b1;
                            bist_pass      <= 1'b0;
                            bist_fail_code <= sweep_inv ? FAIL_SWEEP_P1 : FAIL_SWEEP_P0;
                            st             <= ST_DONE;
                        end else if (pt_idx + 18'd1 < SWEEP_POINTS_PER_MB[17:0]) begin
                            pt_idx <= pt_idx + 18'd1;
                            st     <= ST_SWEEP_RD_REQ;
                        end else if (pg_idx < 5'd23) begin
                            pt_idx <= 18'd0;
                            pg_idx <= pg_idx + 5'd1;
                            st     <= ST_SWEEP_RD_REQ;
                        end else if (!sweep_inv) begin
                            sweep_inv <= 1'b1;
                            pt_idx    <= 18'd0;
                            pg_idx    <= 5'd0;
                            st        <= ST_SWEEP_WR_REQ;
                        end else begin
                            stress_mode <= 2'd0;
                            stress_idx  <= 4'd0;
                            st          <= ST_STREAM_WR_REQ;
                        end
                    end
                end

                // -----------------------------------------------------------
                // Phase 3: Open-Row Stream, 4-Bank Interleave & Row Thrash
                // -----------------------------------------------------------
                ST_STREAM_WR_REQ: begin
                    if (req_ready) begin
                        req_valid <= 1'b1;
                        req_write <= 1'b1;
                        req_size  <= SZ_LONG;
                        req_addr  <= stress_addr(stress_mode, stress_idx);
                        req_wdata <= stress_pat(stress_mode, stress_idx);
                        req_fc    <= 3'b101;
                        st        <= ST_STREAM_WR_WAIT;
                    end
                end

                ST_STREAM_WR_WAIT: begin
                    req_valid <= 1'b0;
                    if (resp_valid) begin
                        logic [3:0] last_s;
                        last_s = (stress_mode == 2'd1) ? 4'd7 : 4'd15;
                        if (resp_berr) begin
                            bist_done      <= 1'b1;
                            bist_pass      <= 1'b0;
                            bist_fail_code <= FAIL_ROW_STRESS;
                            st             <= ST_DONE;
                        end else if (stress_idx < last_s) begin
                            stress_idx <= stress_idx + 4'd1;
                            st         <= ST_STREAM_WR_REQ;
                        end else begin
                            stress_idx <= 4'd0;
                            st         <= ST_STREAM_RD_REQ;
                        end
                    end
                end

                ST_STREAM_RD_REQ: begin
                    if (req_ready) begin
                        req_valid <= 1'b1;
                        req_write <= 1'b0;
                        req_size  <= SZ_LONG;
                        req_addr  <= stress_addr(stress_mode, stress_idx);
                        req_fc    <= 3'b101;
                        st        <= ST_STREAM_RD_WAIT;
                    end
                end

                ST_STREAM_RD_WAIT: begin
                    req_valid <= 1'b0;
                    if (resp_valid) begin
                        logic [3:0] last_s;
                        last_s = (stress_mode == 2'd1) ? 4'd7 : 4'd15;
                        if (resp_berr || (resp_rdata != stress_pat(stress_mode, stress_idx))) begin
                            bist_done      <= 1'b1;
                            bist_pass      <= 1'b0;
                            bist_fail_code <= FAIL_ROW_STRESS;
                            st             <= ST_DONE;
                        end else if (stress_idx < last_s) begin
                            stress_idx <= stress_idx + 4'd1;
                            st         <= ST_STREAM_RD_REQ;
                        end else if (stress_mode < 2'd2) begin
                            stress_mode <= stress_mode + 2'd1;
                            stress_idx  <= 4'd0;
                            st          <= ST_STREAM_WR_REQ;
                        end else begin
                            dir_idx <= 5'd0;
                            st      <= ST_DIR_REQ;
                        end
                    end
                end

                // -----------------------------------------------------------
                // Phase 4: Byte Masks, Word Lanes, Cross-Dword & Alias Guard
                // -----------------------------------------------------------
                ST_DIR_REQ: begin
                    if (req_ready) begin
                        dir_op_t op;
                        op        = get_dir_op(dir_idx);
                        req_valid <= 1'b1;
                        req_write <= op.is_wr;
                        req_size  <= op.sz;
                        req_addr  <= op.addr;
                        req_wdata <= op.data;
                        req_fc    <= 3'b101;
                        st        <= ST_DIR_WAIT;
                    end
                end

                ST_DIR_WAIT: begin
                    req_valid <= 1'b0;
                    if (resp_valid) begin
                        dir_op_t op;
                        op = get_dir_op(dir_idx);
                        if ((resp_berr != op.exp_berr) ||
                            (!op.is_wr && !op.exp_berr && (resp_rdata != op.data))) begin
                            bist_done      <= 1'b1;
                            bist_pass      <= 1'b0;
                            bist_fail_code <= FAIL_LANES;
                            st             <= ST_DONE;
                        end else if (dir_idx + 5'd1 < DIRECTED_STEPS[4:0]) begin
                            dir_idx <= dir_idx + 5'd1;
                            st      <= ST_DIR_REQ;
                        end else begin
                            st <= ST_CANARY2_REQ;
                        end
                    end
                end

                ST_CANARY2_REQ: begin
                    if (req_ready) begin
                        req_valid <= 1'b1;
                        req_write <= 1'b1;
                        req_size  <= SZ_LONG;
                        req_addr  <= 32'h08FF_FFF0;
                        req_wdata <= CANARY_CPUFAST;
                        req_fc    <= 3'b101;
                        st        <= ST_CANARY2_WAIT;
                    end
                end

                ST_CANARY2_WAIT: begin
                    req_valid <= 1'b0;
                    if (resp_valid) begin
                        if (resp_berr) begin
                            bist_done      <= 1'b1;
                            bist_pass      <= 1'b0;
                            bist_fail_code <= FAIL_LANES;
                            st             <= ST_DONE;
                        end else begin
                            ret_cnt <= 32'd0;
                            st      <= ST_RET_DELAY;
                        end
                    end
                end

                // -----------------------------------------------------------
                // Phase 5: Refresh Retention Delay & Re-Check
                // -----------------------------------------------------------
                ST_RET_DELAY: begin
                    if (ret_cnt + 32'd1 >= RETENTION_WAIT_CYCLES) begin
                        st <= ST_RET_CHK0_REQ;
                    end else begin
                        ret_cnt <= ret_cnt + 32'd1;
                    end
                end

                ST_RET_CHK0_REQ: begin
                    if (req_ready) begin
                        req_valid <= 1'b1;
                        req_write <= 1'b0;
                        req_size  <= SZ_LONG;
                        req_addr  <= 32'h0020_FFF0;
                        req_fc    <= 3'b101;
                        st        <= ST_RET_CHK0_WAIT;
                    end
                end

                ST_RET_CHK0_WAIT: begin
                    req_valid <= 1'b0;
                    if (resp_valid) begin
                        if (resp_berr || (resp_rdata != CANARY_Z2)) begin
                            bist_done      <= 1'b1;
                            bist_pass      <= 1'b0;
                            bist_fail_code <= FAIL_RETENTION;
                            st             <= ST_DONE;
                        end else begin
                            st <= ST_RET_CHK1_REQ;
                        end
                    end
                end

                ST_RET_CHK1_REQ: begin
                    if (req_ready) begin
                        req_valid <= 1'b1;
                        req_write <= 1'b0;
                        req_size  <= SZ_LONG;
                        req_addr  <= 32'h08FF_FFF0;
                        req_fc    <= 3'b101;
                        st        <= ST_RET_CHK1_WAIT;
                    end
                end

                ST_RET_CHK1_WAIT: begin
                    req_valid <= 1'b0;
                    if (resp_valid) begin
                        if (resp_berr || (resp_rdata != CANARY_CPUFAST)) begin
                            bist_done      <= 1'b1;
                            bist_pass      <= 1'b0;
                            bist_fail_code <= FAIL_RETENTION;
                        end else begin
                            cold_pass_done <= 1'b1;
                            bist_done      <= 1'b1;
                            bist_pass      <= 1'b1;
                            bist_fail_code <= FAIL_NONE;
                        end
                        st <= ST_DONE;
                    end
                end

                ST_DONE: begin
                    req_valid <= 1'b0;
                end

                default: begin
                    st <= ST_DONE;
                end
            endcase
        end
    end

endmodule
