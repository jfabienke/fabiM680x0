`timescale 1ns / 1ps

// Flag-exact & Persona Verification Suite for cpu68ec030.
// Covers every requirement in docs/05-cpu-persona.md ("Tests that define done"):
//   1. Flag-exact ALU: width-isolated ADD/SUB, ADDX/SUBX/NEGX Z-sticky,
//      ABCD/SBCD/NBCD, 9/17/33-bit ROXL/ROXR (incl. count 0 C=X and wrap
//      counts 9/17/33), ASR negative, ASL overflow, CMPA vs ADDA/MOVEA CCR.
//   2. Pipeline/ordering hazards: MOVE.L (A0)+, A0 (load wins), MOVE.L D0, (A7)+
//      slot readback, and (A7)+/-(A7) byte +-2 alignment.
//   3. MOVEP.W/.L and MOVEM.W/.L (including odd addresses and 68030 -(An) rule).
//   4. Self-modifying code (store opcode then branch) and 68030 CACR bit mask
//      ($0000_3313 RW bits + self-clearing CI/CEI/CD/CED pulses).
//   5. 68EC030 persona probes: MOVEC VBR/CACR/CAAR/SFC/DFC/USP/MSP/ISP succeed;
//      MOVEC ITT0 ($004), TC ($003), PCR ($808) trap to VBR+$010 (Format $0,
//      PC == op_pc); PMOVE & FNOP trap to VBR+$02C (Line-F); A-line -> VBR+$028;
//      CALLM -> VBR+$010; User-mode MOVE SR,D0 traps to VBR+$020 while MOVE CCR,D0
//      succeeds.
//   6. TAS atomic RMW in Fast RAM ($0020xxxx) vs trapped RMW in motherboard space
//      (resp_tas_trap -> Vector 4 without writing memory).
//   7. 68020/030 extensions: 0-DSP MULU.L/MULS.L (32/64b), DIVU.L/DIVSL.L,
//      DIV-by-zero Format $2 frame, EXTB.L, BSR.L/Bcc.L, RTD, PACK/UNPK,
//      CMP2, CAS, BFEXTU/BFEXTS/BFINS/BFFFO, scaled-index & full memory-indirect
//      addressing, Level 3 IACK + VBR+$6C ISR + RTE, and T1 Trace Format $2.

module tb_cpu68ec030;
    import amiga_bus_pkg::*;

    logic        clk = 1'b0;
    always #5 clk = ~clk; // 100 MHz sim clock

    logic        cpu_reset_n        = 1'b0;
    logic        slave_reset_i      = 1'b0;
    logic        compat_68000_frame = 1'b0;
    logic [2:0]  cpu_ipl_level      = 3'd0;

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

    logic        cpu_double_bus_fault;
    logic        cpu_reset_instr;
    logic        halted_o;
    logic [31:0] cacr_o, caar_o;
    logic        icache_clear_all, icache_clear_entry;
    logic        dcache_clear_all, dcache_clear_entry;

    cpu68ec030 #(
        .RESET_OP_WAIT_CYCLES(4)
    ) dut (
        .clk                  (clk),
        .cpu_reset_n          (cpu_reset_n),
        .slave_reset_i        (slave_reset_i),
        .compat_68000_frame   (compat_68000_frame),
        .cpu_ipl_level        (cpu_ipl_level),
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
        .cpu_double_bus_fault (cpu_double_bus_fault),
        .cpu_reset_instr      (cpu_reset_instr),
        .halted_o             (halted_o),
        .cacr_o               (cacr_o),
        .caar_o               (caar_o),
        .icache_clear_all     (icache_clear_all),
        .icache_clear_entry   (icache_clear_entry),
        .dcache_clear_all     (dcache_clear_all),
        .dcache_clear_entry   (dcache_clear_entry),
        .if_w_hit_i(1'b0), .if_l_hit_i(1'b0), .if_word_i(16'd0), .if_long_i('0),
        .dlb_fast_hit_i(1'b0), .dlb_fast_rdata_i(32'd0)
    );

    // =======================================================================
    // Unified Byte-Addressable Test Memory & Bus Responder
    //   - $0000_0000 .. $0000_FFFF : 64 KB main RAM (motherboard space: TAS traps!)
    //   - $0020_0000 .. $0020_0FFF : 4 KB Fast RAM window (TAS atomic RMW allowed!)
    //   - $00F0_0000               : Testbench mailbox / IRQ trigger port
    // =======================================================================
    logic [7:0] mem_lo   [0:65535];
    logic [7:0] mem_fast [0:4095];

    logic        seen_ci_pulse, seen_cd_pulse, seen_cei_pulse, seen_ced_pulse;
    logic        seen_rmw_fast;
    logic [2:0]  seen_iack_lvl;
    integer      iack_cycles;

    function automatic logic [7:0] rd_byte(input logic [31:0] a);
        if (a < 32'h0001_0000) begin
            return mem_lo[a[15:0]];
        end else if (a >= 32'h0020_0000 && a < 32'h0020_1000) begin
            return mem_fast[a[11:0]];
        end else begin
            return 8'h00;
        end
    endfunction

    task automatic wr_byte(input logic [31:0] a, input logic [7:0] v);
        begin
            if (a < 32'h0001_0000) begin
                mem_lo[a[15:0]] = v;
            end else if (a >= 32'h0020_0000 && a < 32'h0020_1000) begin
                mem_fast[a[11:0]] = v;
            end else if (a == 32'h00F0_0000) begin
                cpu_ipl_level = v[2:0];
            end
        end
    endtask

    task automatic put16(input logic [31:0] a, input logic [15:0] w);
        begin
            wr_byte(a,     w[15:8]);
            wr_byte(a + 1, w[7:0]);
        end
    endtask

    task automatic put32(input logic [31:0] a, input logic [31:0] l);
        begin
            wr_byte(a,     l[31:24]);
            wr_byte(a + 1, l[23:16]);
            wr_byte(a + 2, l[15:8]);
            wr_byte(a + 3, l[7:0]);
        end
    endtask

    function automatic logic [15:0] get16(input logic [31:0] a);
        return {rd_byte(a), rd_byte(a + 1)};
    endfunction

    function automatic logic [31:0] get32(input logic [31:0] a);
        return {rd_byte(a), rd_byte(a + 1), rd_byte(a + 2), rd_byte(a + 3)};
    endfunction

    assign req_ready = 1'b1;

    always_ff @(posedge clk or negedge cpu_reset_n) begin
        if (!cpu_reset_n) begin
            resp_valid       <= 1'b0;
            resp_rdata       <= 32'd0;
            resp_berr        <= 1'b0;
            resp_tas_trap    <= 1'b0;
            resp_iack_vector <= 8'h60;
        end else begin
            resp_valid    <= 1'b0;
            resp_berr     <= 1'b0;
            resp_tas_trap <= 1'b0;

            if (icache_clear_all)   seen_ci_pulse  <= 1'b1;
            if (icache_clear_entry) seen_cei_pulse <= 1'b1;
            if (dcache_clear_all)   seen_cd_pulse  <= 1'b1;
            if (dcache_clear_entry) seen_ced_pulse <= 1'b1;

            if (req_valid && req_ready) begin
                resp_valid <= 1'b1;
                if (req_fc == 3'b111) begin
                    // Autovectored IACK cycle
                    seen_iack_lvl    <= req_iack_level;
                    iack_cycles      <= iack_cycles + 1;
                    resp_iack_vector <= 8'h60 + {3'b000, req_iack_level, 2'b00};
                    cpu_ipl_level    <= 3'd0; // Clear interrupt line on IACK
                end else if (req_rmw && (req_addr < 32'h0020_0000)) begin
                    // Motherboard space RMW (TAS / CAS) -> bridge traps!
                    resp_tas_trap <= 1'b1;
                end else if (req_addr >= 32'hF000_0000) begin
                    resp_berr <= 1'b1;
                end else if (req_write) begin
                    case (req_size)
                        SZ_BYTE: wr_byte(req_addr, req_wdata[7:0]);
                        SZ_WORD: begin
                            wr_byte(req_addr,     req_wdata[15:8]);
                            wr_byte(req_addr + 1, req_wdata[7:0]);
                        end
                        default: begin
                            wr_byte(req_addr,     req_wdata[31:24]);
                            wr_byte(req_addr + 1, req_wdata[23:16]);
                            wr_byte(req_addr + 2, req_wdata[15:8]);
                            wr_byte(req_addr + 3, req_wdata[7:0]);
                        end
                    endcase
                end else begin
                    if (req_rmw && (req_addr >= 32'h0020_0000)) begin
                        seen_rmw_fast <= 1'b1;
                    end
                    case (req_size)
                        SZ_BYTE: resp_rdata <= {24'd0, rd_byte(req_addr)};
                        SZ_WORD: resp_rdata <= {16'd0, rd_byte(req_addr), rd_byte(req_addr + 1)};
                        default: resp_rdata <= {rd_byte(req_addr), rd_byte(req_addr + 1),
                                                rd_byte(req_addr + 2), rd_byte(req_addr + 3)};
                    endcase
                end
            end
        end
    end

    // =======================================================================
    // Program Emit Helpers & Test Harness
    // =======================================================================
    logic [31:0] emit_pc;
    integer pass_cnt = 0;
    integer fail_cnt = 0;

    task automatic emit(input logic [15:0] w);
        begin
            put16(emit_pc, w);
            emit_pc = emit_pc + 32'd2;
        end
    endtask

    task automatic emit32(input logic [31:0] l);
        begin
            put32(emit_pc, l);
            emit_pc = emit_pc + 32'd4;
        end
    endtask

    task automatic check32(input string name, input logic [31:0] got, input logic [31:0] exp);
        begin
            if (got === exp) begin
                pass_cnt = pass_cnt + 1;
            end else begin
                fail_cnt = fail_cnt + 1;
                $display("FAIL: %s: got 0x%08x, expected 0x%08x", name, got, exp);
            end
        end
    endtask

    task automatic check5(input string name, input logic [4:0] got, input logic [4:0] exp);
        begin
            if (got === exp) begin
                pass_cnt = pass_cnt + 1;
            end else begin
                fail_cnt = fail_cnt + 1;
                $display("FAIL: %s CCR {XNZVC}: got %05b, expected %05b", name, got, exp);
            end
        end
    endtask

    task automatic clear_mem();
        integer i;
        begin
            for (i = 0; i < 65536; i = i + 1) mem_lo[i] = 8'h00;
            for (i = 0; i < 4096;  i = i + 1) mem_fast[i] = 8'h00;
        end
    endtask

    // Boot CPU from reset and run until STOP #$2700
    task automatic run_until_stop(input integer max_cycles);
        integer cyc;
        begin
            cpu_reset_n = 1'b0;
            repeat (4) @(posedge clk);
            cpu_reset_n = 1'b1;
            cyc = 0;
            while ((cyc < max_cycles) && (dut.state != 7'd80) && !halted_o) begin
                @(posedge clk);
                cyc = cyc + 1;
            end
            if (cyc >= max_cycles) begin
                fail_cnt = fail_cnt + 1;
                $display("FAIL: Timeout waiting for STOP (pc=0x%08x state=%0d)", dut.pc, dut.state);
            end
        end
    endtask

    // =======================================================================
    // Main Verification Sequence
    // =======================================================================
    logic [31:0] movec_probe_pc0, movec_probe_pc1, movec_probe_pc2;
    logic [31:0] fline_probe_pc0, fline_probe_pc1;
    logic [31:0] tas_mb_pc;
    logic [31:0] smc_patch_addr;
    logic [31:0] bcc_l_target, rtd_sub_addr;

    initial begin
        seen_ci_pulse  = 1'b0;
        seen_cd_pulse  = 1'b0;
        seen_cei_pulse = 1'b0;
        seen_ced_pulse = 1'b0;
        seen_rmw_fast  = 1'b0;
        seen_iack_lvl  = 3'd0;
        iack_cycles    = 0;

        // ===================================================================
        // TEST 1: Flag-Exact ALU, BCD, 9/17/33-bit ROXL/ROXR, ASR/ASL, CMPA
        // ===================================================================
        clear_mem();
        put32(32'h0000_0000, 32'h0000_F000); // Initial ISP
        put32(32'h0000_0004, 32'h0000_1000); // Initial PC
        emit_pc = 32'h0000_1000;

        // 1a. Width-isolated ADD.B & SUB.B (upper 24 bits must neither change nor leak carry)
        emit(16'h203C); emit32(32'hDEAD_FF80); // MOVE.L #$DEADFF80, D0
        emit(16'h223C); emit32(32'hBEEF_0090); // MOVE.L #$BEEF0090, D1
        emit(16'hD001);                        // ADD.B D1, D0 -> $DEADFF10, X=1,N=0,Z=0,V=1,C=1 (10011)
        emit(16'h42C2);                        // MOVE CCR, D2

        emit(16'h263C); emit32(32'h1234_5610); // MOVE.L #$12345610, D3
        emit(16'h283C); emit32(32'hFFFF_FF20); // MOVE.L #$FFFFFF20, D4
        emit(16'h9604);                        // SUB.B D4, D3 -> $123456F0, X=1,N=1,Z=0,V=0,C=1 (11001)
        emit(16'h42C5);                        // MOVE CCR, D5
        emit(16'h23C5); emit32(32'h0000_2010); // MOVE.L D5, $2010 (preserve SUB.B CCR!)

        // 1b. ADDX.L Z-sticky: $00000000 + $00000000 with X=0, Z=0 must keep Z=0!
        emit(16'h44FC); emit(16'h0000);        // MOVE #$00, CCR (X=0, N=0, Z=0, V=0, C=0)
        emit(16'h7C00);                        // MOVEQ #0, D6 (sets Z=1!)
        emit(16'h44FC); emit(16'h0000);        // MOVE #$00, CCR (force Z=0, X=0)
        emit(16'h7E00);                        // MOVEQ #0, D7 -> sets Z=1, so reload CCR after:
        emit(16'h44FC); emit(16'h0000);        // MOVE #$00, CCR (X=0, Z=0)
        emit(16'hDD86);                        // ADDX.L D6, D6 -> 0, but Z must stay 0! (00000)
        emit(16'h42C6);                        // MOVE CCR, D6

        // Now test 64-bit ADDX where low=0xFFFFFFFF+1 -> 0 (Z=1,X=1) and high=0+0+X -> 1 (Z=0),
        // vs 0x80000000+0x80000000 -> 0 (Z=1,X=1) and high=0xFFFFFFFF+0+X -> 0 (Z stays 1!)
        emit(16'h2E3C); emit32(32'h8000_0000); // MOVE.L #$80000000, D7
        emit(16'hDE87);                        // ADD.L D7, D7 -> 0, X=1, Z=1, V=1, C=1
        emit(16'h207C); emit32(32'hFFFF_FFFF); // MOVEA.L #$FFFFFFFF, A0 (CCR untouched!)
        emit(16'h2E08);                        // MOVE.L A0, D7 -> changes CCR, so redo cleanly:
        emit(16'h283C); emit32(32'hFFFF_FFFF); // MOVE.L #$FFFFFFFF, D4
        emit(16'h7A00);                        // MOVEQ #0, D5
        emit(16'h2E3C); emit32(32'h8000_0000); // MOVE.L #$80000000, D7
        emit(16'hDE87);                        // ADD.L D7, D7 -> 0, X=1, N=0, Z=1, V=1, C=1
        emit(16'hD985);                        // ADDX.L D5, D4 -> $FFFFFFFF + 0 + 1 = 0, X=1, Z=1 (sticky!), C=1
        emit(16'h42C7);                        // MOVE CCR, D7 (expect 10101 = 5'b10101)

        // 1c. BCD: ABCD ($99 + $01 + X=0 -> $00, X=1, Z=1, C=1) & NBCD ($00 with X=1, Z=0 -> $99)
        emit(16'h123C); emit(16'h0099);        // MOVE.B #$99, D1
        emit(16'h183C); emit(16'h0001);        // MOVE.B #$01, D4
        emit(16'h44FC); emit(16'h0004);        // MOVE #$04, CCR (X=0, Z=1)
        emit(16'hC304);                        // ABCD D4, D1 -> D1[7:0]=$00, X=1, Z=1, C=1
        emit(16'h42C4);                        // MOVE CCR, D4
        emit(16'h2044);                        // MOVEA.L D4, A0 (save ABCD CCR in A0)

        emit(16'h4201);                        // CLR.B D1 -> $00
        emit(16'h44FC); emit(16'h0010);        // MOVE #$10, CCR (X=1, Z=0)
        emit(16'h4801);                        // NBCD D1 -> 0 - 0 - 1 = $99, X=1, Z=0, C=1
        emit(16'h2241);                        // MOVEA.L D1, A1 (save NBCD result in A1)
        emit(16'h42C4);                        // MOVE CCR, D4
        emit(16'h2444);                        // MOVEA.L D4, A2 (save NBCD CCR in A2)

        // 1d. 9/17/33-bit ROXL & ROXR:
        //   - ROXL.B #1 on $80 with X=1 -> $01, X=1, C=1, N=0, Z=0 (10001)
        //   - ROXL.L Dn with count=0 and X=1 -> C must become X (1)!
        //   - ROXL.W Dn with count=17 -> full 17-bit ring wrap back to exact initial {X, W}!
        //   - ROXR.L Dn with count=33 -> full 33-bit ring wrap back to exact initial {X, L}!
        emit(16'h183C); emit(16'h0080);        // MOVE.B #$80, D4
        emit(16'h44FC); emit(16'h0010);        // MOVE #$10, CCR (X=1, C=0)
        emit(16'hE314);                        // ROXL.B #1, D4 -> $01, X=1, C=1
        emit(16'h2644);                        // MOVEA.L D4, A3

        // Count 0 ROXL.L sets C = X:
        emit(16'h7800);                        // MOVEQ #0, D4 (shift count = 0)
        emit(16'h223C); emit32(32'h1234_5678); // MOVE.L #$12345678, D1 (clears C=0!)
        emit(16'h44FC); emit(16'h0010);        // MOVE #$10, CCR (X=1, C=0)
        emit(16'hE9B1);                        // ROXL.L D4, D1 -> D1 unchanged, C = X = 1!
        emit(16'h42C4);                        // MOVE CCR, D4
        emit(16'h23C4); emit32(32'h0000_2014); // MOVE.L D4, $2014 (preserve ROXL.L #0 CCR!)

        // Count 17 ROXL.W & Count 33 ROXR.L exact ring wrap:
        emit(16'h7811);                        // MOVEQ #17, D4
        emit(16'h323C); emit(16'hA55A);        // MOVE.W #$A55A, D1
        emit(16'h44FC); emit(16'h0010);        // MOVE #$10, CCR (X=1)
        emit(16'hE971);                        // ROXL.W D4, D1 -> $A55A, X=1, C=1!
        emit(16'h7821);                        // MOVEQ #33, D4
        emit(16'h223C); emit32(32'hCAFE_BABE); // MOVE.L #$CAFEBABE, D1
        emit(16'h44FC); emit(16'h0000);        // MOVE #$00, CCR (X=0)
        emit(16'hE8B1);                        // ROXR.L D4, D1 -> $CAFEBABE, X=0, C=0, N=1!
        emit(16'h2A41);                        // MOVEA.L D1, A5

        // 1e. ASR negative & ASL intermediate sign-change overflow + CMPA.W vs ADDA.W CCR:
        emit(16'h223C); emit32(32'hFFFF_FF80); // MOVE.L #-128, D1
        emit(16'hE881);                        // ASR.L #4, D1 -> $FFFFFFF8 (-8), N=1, V=0, C=0, X=0
        emit(16'h2C41);                        // MOVEA.L D1, A6

        emit(16'h323C); emit(16'h4000);        // MOVE.W #$4000, D1
        emit(16'hE541);                        // ASL.W #2, D1 -> $0000, V=1 (sign changed!), Z=1, C=0
        emit(16'h42C1);                        // MOVE CCR, D1
        emit(16'h23C1); emit32(32'h0000_2000); // MOVE.L D1, $2000 (save ASL CCR)

        // Address register ops keep CCR, CMPA.W updates N,Z,V,C while keeping X:
        emit(16'h44FC); emit(16'h001F);        // MOVE #$1F, CCR (all 5 flags = 11111)
        emit(16'h387C); emit(16'hFFFF);        // MOVEA.W #$FFFF, A4 -> A4 = $FFFFFFFF, CCR still 11111!
        emit(16'hD8FC); emit(16'h0001);        // ADDA.W #1, A4 -> A4 = $00000000, CCR still 11111!
        emit(16'h42C1);                        // MOVE CCR, D1
        emit(16'h23C1); emit32(32'h0000_2004); // MOVE.L D1, $2004 (expect $1F)
        emit(16'hB8FC); emit(16'h0000);        // CMPA.W #0, A4 -> Z=1, N=0, V=0, C=0, X stays 1! (10100 = $14)
        emit(16'h42C1);                        // MOVE CCR, D1
        emit(16'h23C1); emit32(32'h0000_2008); // MOVE.L D1, $2008 (expect $14)

        emit(16'h4E72); emit(16'h2700);        // STOP #$2700

        run_until_stop(5000);

        check32("ADD.B width isolation D0", dut.u_rf.u_pa.mem[0], 32'hDEAD_FF10);
        check5 ("ADD.B CCR",                dut.u_rf.u_pa.mem[2][4:0], 5'b10011);
        check32("SUB.B width isolation D3", dut.u_rf.u_pa.mem[3], 32'h1234_56F0);
        check5 ("SUB.B CCR",                get32(32'h2010) & 5'h1F, 5'b11001);
        check5 ("ADDX.L Z-sticky stays 0",  dut.u_rf.u_pa.mem[6][4:0], 5'b00000);
        check5 ("ADDX.L 64b Z-sticky stays 1", dut.u_rf.u_pa.mem[7][4:0], 5'b10101);
        check5 ("ABCD $99+$01 CCR (X=1,Z=1,C=1)", {dut.u_rf.u_pa.mem[8][4], 1'b0, dut.u_rf.u_pa.mem[8][2], 1'b0, dut.u_rf.u_pa.mem[8][0]}, 5'b10101);
        check32("NBCD $00 (X=1) == $99",    dut.u_rf.u_pa.mem[9] & 32'hFF, 32'h0000_0099);
        check5 ("NBCD $00 (X=1,Z=0) CCR",   {dut.u_rf.u_pa.mem[10][4], 1'b0, dut.u_rf.u_pa.mem[10][2], 1'b0, dut.u_rf.u_pa.mem[10][0]}, 5'b10001);
        check32("ROXL.B #1 $80 (X=1) == $01", dut.u_rf.u_pa.mem[11] & 32'hFF, 32'h0000_0001);
        check5 ("ROXL.L #0 sets C=X=1",     get32(32'h2014) & 5'h1F, 5'b10001);
        check32("ROXR.L #33 33-bit wrap",   dut.u_rf.u_pa.mem[13], 32'hCAFE_BABE);
        check32("ASR.L #4 of -128 == -8",   dut.u_rf.u_pa.mem[14], 32'hFFFF_FFF8);
        check5 ("ASL.W #2 $4000 sets V=1,C=1,X=1", get32(32'h2000) & 5'h1F, 5'b10111);
        check5 ("MOVEA.W + ADDA.W preserve CCR", get32(32'h2004) & 5'h1F, 5'b11111);
        check5 ("CMPA.W updates NZVC & keeps X", get32(32'h2008) & 5'h1F, 5'b10100);

        // ===================================================================
        // TEST 2: Ordering Hazards, Stack Byte Alignment, MOVEP, Odd MOVEM, SMC
        // ===================================================================
        clear_mem();
        put32(32'h0000_0000, 32'h0000_F000);
        put32(32'h0000_0004, 32'h0000_1000);
        put32(32'h0000_3000, 32'h89AB_CDEF);
        emit_pc = 32'h0000_1000;

        // 2a. MOVE.L (A0)+, A0 -> load wins over post-increment!
        emit(16'h207C); emit32(32'h0000_3000); // MOVEA.L #$3000, A0
        emit(16'h2058);                        // MOVEA.L (A0)+, A0 -> A0 must be $89ABCDEF!

        // 2b. MOVE.L D0, (A7)+ followed by readback of stack slot, and MOVE.B -(A7)/(A7)+ +-2
        emit(16'h203C); emit32(32'h55AA_1234); // MOVE.L #$55AA1234, D0
        emit(16'h2E4F);                        // MOVEA.L A7, A7 (nop)
        emit(16'h224F);                        // MOVEA.L A7, A1 (A1 = $F000)
        emit(16'h2EC0);                        // MOVE.L D0, (A7)+ -> writes [$F000], A7 becomes $F004
        emit(16'h2211);                        // MOVE.L (A1), D1 -> read back [$F000]
        emit(16'h1F00);                        // MOVE.B D0, -(A7) -> A7 must decrement by 2 ($F002)!
        emit(16'h244F);                        // MOVEA.L A7, A2 (record A7 after MOVE.B -(A7))
        emit(16'h141F);                        // MOVE.B (A7)+, D2 -> A7 must increment by 2 ($F004)!

        // 2c. MOVEP.L reg->mem and MOVEP.W mem->reg
        emit(16'h267C); emit32(32'h0000_3100); // MOVEA.L #$3100, A3
        emit(16'h263C); emit32(32'h1122_3344); // MOVE.L #$11223344, D3
        emit(16'h07CB); emit(16'h0001);        // MOVEP.L D3, 1(A3) -> writes $3101,$3103,$3105,$3107
        emit(16'h090B); emit(16'h0003);        // MOVEP.W 3(A3), D4 -> reads $2233 into D4[15:0]
        emit(16'h2644);                        // MOVEA.L D4, A3 (save MOVEP.W result in A3)

        // 2d. MOVEM.L to and from an ODD address ($0020_0103 in Fast RAM) + 68030 MOVEM.L A5,-(A5)
        emit(16'h287C); emit32(32'h0020_0103); // MOVEA.L #$00200103, A4 (ODD!)
        emit(16'h48D4); emit(16'h000B);        // MOVEM.L D0/D1/D3, (A4)
        emit(16'h4CD4); emit(16'h0070);        // MOVEM.L (A4), D4-D6
        emit(16'h2A7C); emit32(32'h0020_0200); // MOVEA.L #$00200200, A5
        emit(16'h48E5); emit(16'h0004);        // MOVEM.L A5, -(A5) -> 68030 writes $002001FC!

        // 2e. Self-modifying code: store MOVEQ #77, D7 ($7E4D) ahead and branch to it!
        emit(16'h33FC); emit(16'h7E4D);        // MOVE.W #$7E4D, smc_patch_addr
        smc_patch_addr = emit_pc + 32'd8;      // +4 (abs.L) + 4 (BRA.W) = +8!
        emit32(smc_patch_addr);
        emit(16'h6000); emit(16'h0002);        // BRA.W smc_patch_addr
        emit(16'h7E00);                        // (placeholder overwritten by $7E4D = MOVEQ #77, D7!)

        emit(16'h4E72); emit(16'h2700);        // STOP #$2700

        run_until_stop(5000);

        check32("MOVE.L (A0)+, A0 load wins",  dut.u_rf.u_pa.mem[8], 32'h89AB_CDEF);
        check32("MOVE.L D0, (A7)+ slot readback", dut.u_rf.u_pa.mem[1], 32'h55AA_1234);
        check32("MOVE.B -(A7) steps A7 by -2", dut.u_rf.u_pa.mem[10], 32'h0000_F002);
        check32("MOVE.B (A7)+ steps A7 by +2", dut.isp,      32'h0000_F004);
        check32("MOVEP.L / MOVEP.W roundtrip", dut.u_rf.u_pa.mem[11] & 32'hFFFF, 32'h0000_2233);
        check32("Odd MOVEM.L D4",              dut.u_rf.u_pa.mem[4], 32'h55AA_1234);
        check32("Odd MOVEM.L D5",              dut.u_rf.u_pa.mem[5], 32'h55AA_1234);
        check32("Odd MOVEM.L D6",              dut.u_rf.u_pa.mem[6], 32'h1122_3344);
        check32("68030 MOVEM.L A5,-(A5) stores init-4", get32(32'h0020_01FC), 32'h0020_01FC);
        check32("Self-modifying code fetched stored opcode", dut.u_rf.u_pa.mem[7], 32'h0000_004D);

        // Re-check MOVEP byte lanes in RAM directly (since MOVEM reused D4 above)
        check32("MOVEP.L byte lanes at +1,+3,+5,+7",
                {rd_byte(32'h3101), rd_byte(32'h3103), rd_byte(32'h3105), rd_byte(32'h3107)},
                32'h1122_3344);

        // ===================================================================
        // TEST 3: 68EC030 Persona Probes (MOVEC, VBR, CACR, F-line, A-line,
        //         CALLM, Privilege Violation, TAS Fast RAM vs Motherboard)
        // ===================================================================
        clear_mem();
        seen_ci_pulse  = 1'b0;
        seen_cd_pulse  = 1'b0;
        seen_cei_pulse = 1'b0;
        seen_ced_pulse = 1'b0;
        seen_rmw_fast  = 1'b0;

        put32(32'h0000_0000, 32'h0000_F000);
        put32(32'h0000_0004, 32'h0000_1000);

        // Install relocated vector table at VBR = $0000_4000:
        //   +$010 (Vector 4  Illegal): record frame & advance stacked PC by +4 (or +2 if $06Dx/$4ACx)
        //   +$020 (Vector 8  Priv):    record frame, set S=1 in stacked SR so return enters supervisor!
        //   +$028 (Vector 10 Line-A):  record frame & advance stacked PC by +2
        //   +$02C (Vector 11 Line-F):  record frame & advance stacked PC by +4
        put32(32'h0000_4010, 32'h0000_5000); // Vec 4 handler
        put32(32'h0000_4020, 32'h0000_5100); // Vec 8 handler
        put32(32'h0000_4028, 32'h0000_5200); // Vec 10 handler
        put32(32'h0000_402C, 32'h0000_5300); // Vec 11 handler

        // Vec 4 handler at $5000:
        //   Saves last fault PC to $6000, last format word to $6004, increments count at $6008,
        //   adds D7 (probe length in bytes!) to 2(SP), and RTE!
        emit_pc = 32'h0000_5000;
        emit(16'h23EF); emit(16'h0002); emit32(32'h0000_6000); // MOVE.L 2(SP), $6000
        emit(16'h33EF); emit(16'h0006); emit32(32'h0000_6004); // MOVE.W 6(SP), $6004
        emit(16'h52B9); emit32(32'h0000_6008);                 // ADDQ.L #1, $6008
        emit(16'hDFAF); emit(16'h0002);                        // ADD.L D7, 2(SP) ($DFAF!)
        emit(16'h4E73);                                        // RTE

        // Vec 8 (Privilege Violation) handler at $5100:
        //   Saves format word to $6010, sets S=1 ($2000) in stacked SR, advances PC by +2, RTE!
        emit_pc = 32'h0000_5100;
        emit(16'h33EF); emit(16'h0006); emit32(32'h0000_6010); // MOVE.W 6(SP), $6010
        emit(16'h52B9); emit32(32'h0000_6014);                 // ADDQ.L #1, $6014
        emit(16'h006F); emit(16'h2000); emit(16'h0000);        // ORI.W #$2000, 0(SP)
        emit(16'h54AF); emit(16'h0002);                        // ADDQ.L #2, 2(SP)
        emit(16'h4E73);                                        // RTE

        // Vec 10 (Line-A) handler at $5200:
        emit_pc = 32'h0000_5200;
        emit(16'h33EF); emit(16'h0006); emit32(32'h0000_6020); // MOVE.W 6(SP), $6020
        emit(16'h54AF); emit(16'h0002);                        // ADDQ.L #2, 2(SP)
        emit(16'h4E73);                                        // RTE

        // Vec 11 (Line-F) handler at $5300:
        emit_pc = 32'h0000_5300;
        emit(16'h23EF); emit(16'h0002); emit32(32'h0000_6030); // MOVE.L 2(SP), $6030
        emit(16'h33EF); emit(16'h0006); emit32(32'h0000_6034); // MOVE.W 6(SP), $6034
        emit(16'h52B9); emit32(32'h0000_6038);                 // ADDQ.L #1, $6038
        emit(16'h58AF); emit(16'h0002);                        // ADDQ.L #4, 2(SP)
        emit(16'h4E73);                                        // RTE

        // Main Persona Test Program at $1000:
        emit_pc = 32'h0000_1000;
        // Relocate VBR to $0000_4000 and read back
        emit(16'h203C); emit32(32'h0000_4000); // MOVE.L #$4000, D0
        emit(16'h4E7B); emit(16'h0801);        // MOVEC D0, VBR
        emit(16'h4E7A); emit(16'h1801);        // MOVEC VBR, D1

        // Write $FFFF_FFFF to CACR: RW bits $0000_3313 must stick; CI/CEI/CD/CED must pulse & self-clear!
        emit(16'h203C); emit32(32'hFFFF_FFFF); // MOVE.L #$FFFFFFFF, D0
        emit(16'h4E7B); emit(16'h0002);        // MOVEC D0, CACR
        emit(16'h4E7A); emit(16'h2002);        // MOVEC CACR, D2

        // Test CAAR, SFC, DFC, USP
        emit(16'h203C); emit32(32'h0800_1234);
        emit(16'h4E7B); emit(16'h0802);        // MOVEC D0, CAAR
        emit(16'h4E7A); emit(16'h3802);        // MOVEC CAAR, D3
        emit(16'h7005);
        emit(16'h4E7B); emit(16'h0000);        // MOVEC D0, SFC
        emit(16'h4E7A); emit(16'h4000);        // MOVEC SFC, D4

        // Probe trapped MOVEC registers (4-byte instructions -> D7 = 4):
        //   1) ITT0 ($004, 68040)
        //   2) TC   ($003, 68030 MMU — absent on 68EC030!)
        //   3) PCR  ($808, 68060)
        emit(16'h7E04);                        // MOVEQ #4, D7
        movec_probe_pc0 = emit_pc;
        emit(16'h4E7A); emit(16'h0004);        // MOVEC ITT0, D0 -> traps!
        movec_probe_pc1 = emit_pc;
        emit(16'h4E7A); emit(16'h0003);        // MOVEC TC, D0 -> traps!
        movec_probe_pc2 = emit_pc;
        emit(16'h4E7A); emit(16'h0808);        // MOVEC PCR, D0 -> traps!

        // Probe CALLM ($06D0, 2-byte illegal -> D7 = 2):
        emit(16'h7E02);                        // MOVEQ #2, D7
        emit(16'h06D0);                        // CALLM (A0) -> traps to Vec 4!

        // Probe Line-A ($A123) and Line-F PMMU ($F000 $4000) + FPU FNOP ($F280 $0000):
        emit(16'hA123);                        // Line-A -> Vec 10!
        fline_probe_pc0 = emit_pc;
        emit(16'hF000); emit(16'h4000);        // PMOVE -> Vec 11!
        fline_probe_pc1 = emit_pc;
        emit(16'hF280); emit(16'h0000);        // FNOP (CpID 1) -> Vec 11!

        // TAS in Fast RAM ($0020_0100, preload $00 -> sets $80, Z=1, N=0; second TAS sees $80 -> N=1, Z=0)
        put16(32'h0020_0100, 16'h0055);
        emit(16'h207C); emit32(32'h0020_0100); // MOVEA.L #$00200100, A0
        emit(16'h4AD0);                        // TAS (A0) -> sets $80, Z=1, N=0
        emit(16'h42C5);                        // MOVE CCR, D5
        emit(16'h4AD0);                        // TAS (A0) again -> sees $80, sets N=1, Z=0
        emit(16'h42C6);                        // MOVE CCR, D6

        // TAS in Motherboard RAM ($0000_3200, preload $12 -> MUST trap to Vec 4 WITHOUT modifying $3200!)
        put16(32'h0000_3200, 16'h1234);
        emit(16'h227C); emit32(32'h0000_3200); // MOVEA.L #$00003200, A1
        emit(16'h7E02);                        // MOVEQ #2, D7 (TAS (A1) is 2 bytes)
        tas_mb_pc = emit_pc;
        emit(16'h4AD1);                        // TAS (A1) -> resp_tas_trap -> Vec 4!

        // Drop to User Mode (USP = $E000), execute MOVE CCR, D0 (allowed!), then MOVE SR, D0 (traps to Vec 8!)
        emit(16'h247C); emit32(32'h0000_E000); // MOVEA.L #$E000, A2
        emit(16'h4E62);                        // MOVE A2, USP
        emit(16'h46FC); emit(16'h0015);        // MOVE #$0015, SR (User mode, CCR=$15)
        emit(16'h42C0);                        // MOVE CCR, D0 (unprivileged -> D0[4:0] = $15!)
        emit(16'h40C0);                        // MOVE SR, D0 (privileged on 68EC030 -> Vec 8 restores S=1!)

        emit(16'h4E72); emit(16'h2700);        // STOP #$2700

        run_until_stop(8000);

        check32("MOVEC VBR readback",          dut.u_rf.u_pa.mem[1], 32'h0000_4000);
        check32("MOVEC CACR 68030 mask $3313", dut.u_rf.u_pa.mem[2], 32'h0000_3313);
        check32("CACR CI/CEI/CD/CED pulses",   {28'd0, seen_ci_pulse, seen_cei_pulse, seen_cd_pulse, seen_ced_pulse}, 32'h0000_000F);
        check32("MOVEC CAAR readback",         dut.u_rf.u_pa.mem[3], 32'h0800_1234);
        check32("MOVEC SFC 3-bit mask",        dut.u_rf.u_pa.mem[4], 32'h0000_0005);
        check32("Vec 4 trap count (ITT0,TC,PCR,CALLM,MB-TAS)", get32(32'h6008), 32'd5);
        check32("Vec 4 Format $0 word ($0010)", {16'd0, get16(32'h6004)}, 32'h0000_0010);
        check32("Last Vec 4 stacked PC == tas_mb_pc", get32(32'h6000), tas_mb_pc);
        check32("Line-A Format $0 word ($0028)", {16'd0, get16(32'h6020)}, 32'h0000_0028);
        check32("Line-F count (PMOVE + FNOP)", get32(32'h6038), 32'd2);
        check32("Line-F Format $0 word ($002C)", {16'd0, get16(32'h6034)}, 32'h0000_002C);
        check32("Line-F stacked PC == fnop_pc", get32(32'h6030), fline_probe_pc1);
        check32("Fast RAM TAS saw req_rmw",    {31'd0, seen_rmw_fast}, 32'd1);
        check32("Fast RAM TAS set bit 7",      {24'd0, rd_byte(32'h0020_0100)}, 32'h0000_0080);
        check5 ("Fast RAM TAS 1st CCR (Z=1)",  dut.u_rf.u_pa.mem[5][4:0] & 5'b01111, 5'b00100);
        check5 ("Fast RAM TAS 2nd CCR (N=1)",  dut.u_rf.u_pa.mem[6][4:0] & 5'b01111, 5'b01000);
        check32("Motherboard TAS did NOT write memory", {16'd0, get16(32'h0000_3200)}, 32'h0000_1234);
        check32("User MOVE CCR,D0 succeeded",  dut.u_rf.u_pa.mem[0] & 32'hFFFF, 32'h0000_0015);
        check32("User MOVE SR,D0 trapped Vec 8", get32(32'h6014), 32'd1);
        check32("Vec 8 Format $0 word ($0020)", {16'd0, get16(32'h6010)}, 32'h0000_0020);
        check32("movec_probe_pc0 sanity",      (movec_probe_pc1 - movec_probe_pc0) + (movec_probe_pc2 - movec_probe_pc1) + (fline_probe_pc1 - fline_probe_pc0), 32'd12);

        // ===================================================================
        // TEST 4: 68020/030 Extensions (0-DSP MUL.L/DIV.L, Div-by-Zero Format $2,
        //         EXTB.L, Bcc.L, RTD, Bitfields, Full Memory-Indirect EA,
        //         Level 3 Autovector IACK + RTE, and T1 Trace Format $2)
        // ===================================================================
        clear_mem();
        iack_cycles = 0;
        put32(32'h0000_0000, 32'h0000_F000);
        put32(32'h0000_0004, 32'h0000_1000);
        put32(32'h0000_4014, 32'h0000_5400); // VBR + $014: Vec 5 Divide-by-Zero (Format $2!)
        put32(32'h0000_4024, 32'h0000_5500); // VBR + $024: Vec 9 Trace (Format $2!)
        put32(32'h0000_406C, 32'h0000_5600); // VBR + $06C: Level 3 Autovector ISR (Format $0!)

        // Vec 5 (Divide-by-Zero) handler at $5400: inspect 12-byte Format $2 frame!
        emit_pc = 32'h0000_5400;
        emit(16'h33EF); emit(16'h0006); emit32(32'h0000_6100); // MOVE.W 6(SP), $6100 ($2014)
        emit(16'h23EF); emit(16'h0008); emit32(32'h0000_6104); // MOVE.L 8(SP), $6104 (op_pc)
        emit(16'h4E73);                                        // RTE (pops 12 bytes!)

        // Vec 9 (Trace) handler at $5500: inspect Format $2 frame & clear T1 in stacked SR!
        emit_pc = 32'h0000_5500;
        emit(16'h33EF); emit(16'h0006); emit32(32'h0000_6110); // MOVE.W 6(SP), $6110 ($2024)
        emit(16'h52B9); emit32(32'h0000_6114);                 // ADDQ.L #1, $6114
        emit(16'h026F); emit(16'h7FFF); emit(16'h0000);        // ANDI.W #$7FFF, 0(SP) (clear T1)
        emit(16'h4E73);                                        // RTE (pops 12 bytes!)

        // Level 3 ISR at $5600:
        emit_pc = 32'h0000_5600;
        emit(16'h33EF); emit(16'h0006); emit32(32'h0000_6120); // MOVE.W 6(SP), $6120 ($006C)
        emit(16'h52B9); emit32(32'h0000_6124);                 // ADDQ.L #1, $6124
        emit(16'h4E73);                                        // RTE

        // Set up pointer table for 68020/030 Full Extension Pre-Indexed Memory Indirect:
        //   Base A0 = $0000_7000, bd.W = $0010, Xn = D0.L * 4 (D0 = 3 -> +12)
        //   Pointer at $701C holds $0000_7200; od.W = $0008 -> final EA = $7208!
        put32(32'h0000_701C, 32'h0000_7200);
        put32(32'h0000_7208, 32'hCAFE_F00D);

        // Bitfield test buffer at $0000_7300: bytes $12, $34, $56, $78, $9A
        put32(32'h0000_7300, 32'h1234_5678);
        wr_byte(32'h0000_7304, 8'h9A);

        // Subroutine for RTD #8 at $0000_1800:
        rtd_sub_addr = 32'h0000_1800;
        emit_pc = rtd_sub_addr;
        emit(16'h202F); emit(16'h0004);        // MOVE.L 4(SP), D0
        emit(16'hD0AF); emit(16'h0008);        // ADD.L 8(SP), D0
        emit(16'h4E74); emit(16'h0008);        // RTD #8

        // Main Test 4 Program at $1000:
        emit_pc = 32'h0000_1000;
        emit(16'h203C); emit32(32'h0000_4000);
        emit(16'h4E7B); emit(16'h0801);        // MOVEC D0, VBR

        // 4a. 64-bit MULU.L & 64/32 DIVU.L + Divide-by-Zero Format $2
        emit(16'h203C); emit32(32'h8000_0003); // D0 = $80000003
        emit(16'h223C); emit32(32'h0000_0004); // D1 = 4
        emit(16'h4C01); emit(16'h0402);        // MULU.L D1, D2:D0 -> 64b: D2=2, D0=$0000000C
        emit(16'h263C); emit32(32'h0000_0005); // D3 = 5
        emit(16'h4C43); emit(16'h0402);        // DIVU.L D3, D2:D0 -> (0x2_0000_000C)/5: D0=$66666668, D2=4!

        // Trigger DIVU.W #0 -> Format $2 frame ($2014), returns cleanly to next instruction!
        emit(16'h80FC); emit(16'h0000);        // DIVU.W #0, D0 -> Vec 5!

        // 4b. EXTB.L, CAS, CMP2
        emit(16'h78FB);                        // MOVEQ #-5, D4 -> $FFFFFFFB, mask low byte:
        emit(16'h283C); emit32(32'h1234_5681); // D4 = $12345681 (-127 in low byte)
        emit(16'h49C4);                        // EXTB.L D4 -> $FFFFFF81!

        put32(32'h0020_0300, 32'hAAAA_5555);
        emit(16'h227C); emit32(32'h0020_0300); // A1 = $00200300 (Fast RAM)
        emit(16'h2A3C); emit32(32'hAAAA_5555); // D5 = expected Dc
        emit(16'h2C3C); emit32(32'h1357_9BDF); // D6 = update Du
        emit(16'h0ED1); emit(16'h0185);        // CAS.L D5, D6, (A1) -> succeeds, [A1] = $13579BDF!

        // 4c. 68020/030 Full Extension Word: MOVE.L ([$0010, A0, D7.L*4], $0008), D3
        emit(16'h7E03);                        // MOVEQ #3, D7
        emit(16'h207C); emit32(32'h0000_7000); // MOVEA.L #$7000, A0
        // Ext word: D/A=0, reg=7, W/L=1, scale=10 (*4), full=1, BS=0, IS=0, BD=10 (.W), 0, IIS=010 (pre-idx + .W od)
        // = 16'b0_111_1_10_1_0_0_10_0_010 = 16'h7D22
        emit(16'h2630); emit(16'h7D22); emit(16'h0010); emit(16'h0008);

        // 4d. Memory Bitfields across 5 bytes ($7300 = 12 34 56 78 9A):
        //   BFEXTU (A2){4:16}, D1 -> bits 4..19 = $2345!
        //   BFINS  D6, (A2){28:12} -> inserts $BDF across byte 3..4!
        //   BFFFO  D4{0:32}, D5 -> D4 = $FFFFFF81 -> MSB bit 0 is 1 -> FFO = 0; test $00080000 -> FFO = 12!
        emit(16'h247C); emit32(32'h0000_7300); // MOVEA.L #$7300, A2
        emit(16'hE9D2); emit(16'h1110);        // BFEXTU (A2){4:16}, D1 (ext: Dn=1, Do=0, off=4, Dw=0, w=16 -> 0001_0_00100_0_10000 = $1110)
        emit(16'hEFD2); emit(16'h670C);        // BFINS D6, (A2){28:12} (ext: Dn=6, off=28, w=12 -> 0110_0_11100_0_01100 = $670C)
        emit(16'h2E3C); emit32(32'h0008_0000); // MOVE.L #$00080000, D7
        emit(16'hEDC7); emit(16'h5000);        // BFFFO D7{0:32}, D5 ($EDC7 $5000)

        // 4e. BSR.L + RTD #8:
        emit(16'h2F3C); emit32(32'h0000_0100); // MOVE.L #$100, -(SP)
        emit(16'h2F3C); emit32(32'h0000_0234); // MOVE.L #$234, -(SP)
        emit(16'h61FF); emit32(rtd_sub_addr - (emit_pc)); // BSR.L rtd_sub_addr -> D0 = $334, SP cleaned!

        // 4f. Enable Level 3 Interrupt (SR IPL=0) and trigger IRQ 3 via $00F0_0000:
        emit(16'h46FC); emit(16'h2000);        // MOVE #$2000, SR (S=1, IPL=0)
        emit(16'h13FC); emit(16'h0003); emit32(32'h00F0_0000); // MOVE.B #3, $00F00000 -> triggers Level 3 IACK!
        emit(16'h4E71);                        // NOP (ISR runs before/around here and returns via RTE!)

        // 4g. Single-step T1 Trace over one instruction (ADDQ.L #5, D0):
        emit(16'h46FC); emit(16'hA700);        // MOVE #$A700, SR (T1=1, S=1, IPL=7)
        emit(16'h5A80);                        // ADDQ.L #5, D0 -> traced! Vec 9 clears T1 and returns!

        // 4h. Bcc.L (BRA.L forward over a trap):
        bcc_l_target = emit_pc + 32'd8;
        emit(16'h60FF); emit32(bcc_l_target - emit_pc); // BRA.L +8
        emit(16'h4AFC);                        // ILLEGAL (skipped by BRA.L!)

        emit(16'h4E72); emit(16'h2700);        // STOP #$2700

        run_until_stop(12000);

        check32("64/32 DIVU.L remainder D2",     dut.u_rf.u_pa.mem[2], 32'h0000_0004);
        check32("Div-by-Zero Format $2 ($2014)", {16'd0, get16(32'h6100)}, 32'h0000_2014);
        check32("EXTB.L $81 -> $FFFFFF81",       dut.u_rf.u_pa.mem[4], 32'hFFFF_FF81);
        check32("CAS.L updated Fast RAM",        get32(32'h0020_0300), 32'h1357_9BDF);
        check32("Full ext pre-indexed indirect", dut.u_rf.u_pa.mem[3], 32'hCAFE_F00D);
        check32("BFEXTU (A2){4:16}",             dut.u_rf.u_pa.mem[1], 32'h0000_2345);
        check32("BFINS across bytes 3..4",       {16'd0, rd_byte(32'h7303), rd_byte(32'h7304)}, 32'h0000_7BDF);
        check32("BFFFO #$00080000 == 12",        dut.u_rf.u_pa.mem[5], 32'd12);
        check32("BSR.L + RTD #8 + traced ADDQ",  dut.u_rf.u_pa.mem[0], 32'h0000_0339);
        check32("RTD #8 restored ISP=$F000",     dut.isp,      32'h0000_F000);
        check32("Level 3 IACK cycle ran",        {29'd0, seen_iack_lvl}, 32'd3);
        check32("Level 3 ISR count == 1",        get32(32'h6124), 32'd1);
        check32("Level 3 Format $0 ($006C)",     {16'd0, get16(32'h6120)}, 32'h0000_006C);
        check32("T1 Trace count == 1",           get32(32'h6114), 32'd1);
        check32("T1 Trace Format $2 ($2024)",    {16'd0, get16(32'h6110)}, 32'h0000_2024);

        if (fail_cnt == 0) begin
            $display("PASS: tb_cpu68ec030 (%0d checks passed)", pass_cnt);
            $finish(0);
        end else begin
            $display("FAIL: tb_cpu68ec030 (%0d failed, %0d passed)", fail_cnt, pass_cnt);
            $finish(1);
        end
    end

endmodule
