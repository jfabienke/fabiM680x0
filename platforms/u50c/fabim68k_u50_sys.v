module fabim68k_u50_sys (
    input  wire        clk,
    input  wire        ext_por_n,
    input  wire        cpu_reset_n,
    input  wire        boot_mode,
    input  wire [3:0]  view,
    output reg  [31:0] view_data,
    // Host-loader CDC interface (used while cpu_reset_n == 0)
    input  wire        host_req_tog,
    input  wire        host_req_wr,
    input  wire [14:0] host_req_addr,
    input  wire [31:0] host_req_wdata,
    output reg         host_ack_tog,
    output reg  [31:0] host_rdata
);
    parameter ROM_EVEN_HEX = "platforms/u50c/boot_rom_even.hex";
    parameter ROM_ODD_HEX  = "platforms/u50c/boot_rom_odd.hex";

    localparam [1:0] SZ_BYTE = 2'd0;
    localparam [1:0] SZ_WORD = 2'd1;
    localparam [1:0] SZ_LONG = 2'd2;

    // -----------------------------------------------------------------------
    // 1. cpu68ec030 <-> m68k_cache_subsys
    // -----------------------------------------------------------------------
    wire        cpu_req_valid, cpu_req_ready, cpu_req_write, cpu_req_rmw;
    wire [1:0]  cpu_req_size;
    wire [31:0] cpu_req_addr, cpu_req_wdata;
    wire [2:0]  cpu_req_fc, cpu_req_iack_level;

    wire        cpu_resp_valid, cpu_resp_berr, cpu_resp_tas_trap;
    wire [31:0] cpu_resp_rdata;
    wire [7:0]  cpu_resp_iack_vector;

    wire        cpu_double_bus_fault, cpu_reset_instr, cpu_halted;
    wire [31:0] cacr_o, caar_o;
    wire        icache_clear_all, icache_clear_entry;
    wire [66:0] if_long;
    wire [31:0] if_pc, if_hit_pc;
    wire [15:0] if_word;
    wire        if_w_hit, if_l_hit, if_hit_consume, dlb_fast_hit;
    wire [31:0] dlb_fast_rdata;
    wire        dcache_clear_all, dcache_clear_entry;

    wire [8:0]  if_set_nxt, req_set_nxt;
    wire        req_valid_nxt;
    wire        cpu_ext_hit;
    wire [31:0] cpu_dbg_pc;
    cpu68ec030 #(.RESET_OP_WAIT_CYCLES(4)) u_cpu (
        .clk                  (clk),
        .cpu_reset_n          (cpu_reset_n),
        .slave_reset_i        (1'b0),
        .compat_68000_frame   (1'b0),
        .cpu_ipl_level        (3'd0),
        .req_valid            (cpu_req_valid),
        .req_ready            (cpu_req_ready),
        .req_write            (cpu_req_write),
        .req_rmw              (cpu_req_rmw),
        .req_size             (cpu_req_size),
        .req_addr             (cpu_req_addr),
        .req_wdata            (cpu_req_wdata),
        .req_fc               (cpu_req_fc),
        .req_iack_level       (cpu_req_iack_level),
        .resp_valid           (cpu_resp_valid),
        .resp_rdata           (cpu_resp_rdata),
        .resp_berr            (cpu_resp_berr),
        .resp_tas_trap        (cpu_resp_tas_trap),
        .resp_iack_vector     (cpu_resp_iack_vector),
        .cpu_double_bus_fault (cpu_double_bus_fault),
        .cpu_reset_instr      (cpu_reset_instr),
        .halted_o             (cpu_halted),
        .cacr_o               (cacr_o),
        .caar_o               (caar_o),
        .icache_clear_all     (icache_clear_all),
        .icache_clear_entry   (icache_clear_entry),
        .dcache_clear_all     (dcache_clear_all),
        .dcache_clear_entry   (dcache_clear_entry),
        .if_pc_o              (if_pc),
        .if_w_hit_i           (if_w_hit),
        .if_l_hit_i           (if_l_hit),
        .if_word_i            (if_word),
        .if_long_i            (if_long),
        .if_hit_consume_o     (if_hit_consume),
        .if_hit_pc_o          (if_hit_pc),
        .dlb_fast_hit_i       (dlb_fast_hit),
        .dlb_fast_rdata_i     (dlb_fast_rdata),
        .if_set_nxt_o         (if_set_nxt),
        .req_set_nxt_o        (req_set_nxt),
        .req_valid_nxt_o      (req_valid_nxt),
        .ext_hit_o            (cpu_ext_hit),
        .dbg_pc_o             (cpu_dbg_pc)
    );

    wire        fast_req_valid, fast_req_ready, fast_req_write, fast_req_burst4;
    wire [24:0] fast_req_addr;
    wire [3:0]  fast_req_ben;
    wire [31:0] fast_req_wdata;
    wire        fast_resp_valid;
    wire [31:0] fast_resp_rdata, fast_resp_rdata_lo;

    wire        br_req_valid, br_req_ready, br_req_write, br_req_rmw;
    wire [1:0]  br_req_size;
    wire [31:0] br_req_addr, br_req_wdata;
    wire [2:0]  br_req_fc, br_req_iack_level;
    wire        br_resp_valid, br_resp_berr, br_resp_tas_trap;
    reg  [31:0] br_resp_rdata;
    wire [7:0]  br_resp_iack_vector;

    wire        local_active;
    wire [31:0] ic_hit_cnt, ic_miss_cnt, dc_hit_cnt, dc_miss_cnt, smc_snoop_cnt;

    m68k_cache_subsys #(.EPOCH_MAX(13'h1FFF)) u_cache (
        .clk                  (clk),
        .ext_por_n            (ext_por_n),
        .cpu_reset_n          (cpu_reset_n),
        .slave_reset          (1'b0),
        .passive_mode         (1'b0),
        .ovl_state            (1'b1),
        .z2_fast_mb           (4'd0),
        .z2_slot_mode         (1'b0),
        .z2_slot_mask         (8'h00),
        .local_rom_en         (1'b0),
        .cacr_i               (cacr_o),
        .caar_i               (caar_o),
        .icache_clear_all     (icache_clear_all),
        .icache_clear_entry   (icache_clear_entry),
        .dcache_clear_all     (dcache_clear_all),
        .dcache_clear_entry   (dcache_clear_entry),
        .cpu_req_valid        (cpu_req_valid),
        .cpu_req_ready        (cpu_req_ready),
        .cpu_req_write        (cpu_req_write),
        .cpu_req_rmw          (cpu_req_rmw),
        .cpu_req_size         (cpu_req_size),
        .cpu_req_addr         (cpu_req_addr),
        .cpu_req_wdata        (cpu_req_wdata),
        .cpu_req_fc           (cpu_req_fc),
        .cpu_req_iack_level   (cpu_req_iack_level),
        .cpu_resp_valid       (cpu_resp_valid),
        .cpu_resp_rdata       (cpu_resp_rdata),
        .cpu_resp_berr        (cpu_resp_berr),
        .cpu_resp_tas_trap    (cpu_resp_tas_trap),
        .cpu_resp_iack_vector (cpu_resp_iack_vector),
        .fast_req_valid       (fast_req_valid),
        .fast_req_ready       (fast_req_ready),
        .fast_req_write       (fast_req_write),
        .fast_req_burst4      (fast_req_burst4),
        .fast_req_addr        (fast_req_addr),
        .fast_req_ben         (fast_req_ben),
        .fast_req_wdata       (fast_req_wdata),
        .fast_resp_valid      (fast_resp_valid),
        .fast_resp_rdata      (fast_resp_rdata),
        .fast_resp_rdata_lo   (fast_resp_rdata_lo),
        .br_req_valid         (br_req_valid),
        .br_req_ready         (br_req_ready),
        .br_req_write         (br_req_write),
        .br_req_rmw           (br_req_rmw),
        .br_req_size          (br_req_size),
        .br_req_addr          (br_req_addr),
        .br_req_wdata         (br_req_wdata),
        .br_req_fc            (br_req_fc),
        .br_req_iack_level    (br_req_iack_level),
        .br_resp_valid        (br_resp_valid),
        .br_resp_rdata        (br_resp_rdata),
        .br_resp_berr         (br_resp_berr),
        .br_resp_tas_trap     (br_resp_tas_trap),
        .br_resp_iack_vector  (br_resp_iack_vector),
        .local_active         (local_active),
        .ic_hit_cnt           (ic_hit_cnt),
        .ic_miss_cnt          (ic_miss_cnt),
        .dc_hit_cnt           (dc_hit_cnt),
        .dc_miss_cnt          (dc_miss_cnt),
        .smc_snoop_cnt        (smc_snoop_cnt),
        .if_pc_i              (if_pc),
        .if_hit_consume_i     (if_hit_consume),
        .if_w_hit_o           (if_w_hit),
        .if_l_hit_o           (if_l_hit),
        .if_word_o            (if_word),
        .if_long_o            (if_long),
        .dlb_fast_hit_o       (dlb_fast_hit),
        .dlb_fast_rdata_o     (dlb_fast_rdata),
        .if_set_nxt_i         (if_set_nxt),
        .req_set_nxt_i        (req_set_nxt),
        .req_valid_nxt_i      (req_valid_nxt)
    );

    // -----------------------------------------------------------------------
    // 2. Host-Loader 2-Phase CDC Handshake (cpu_clk domain, reset on ext_por_n)
    // -----------------------------------------------------------------------
    reg [2:0] host_req_s;
    reg       host_rd_d1;
    reg       host_rd_odd_d1;
    wire      host_req_edge = (host_req_s[2] != host_req_s[1]);
    wire      host_mode     = !cpu_reset_n;
    wire      host_wr_pulse = host_mode && host_req_edge && host_req_wr;

    // -----------------------------------------------------------------------
    // 3. On-Chip 128 KB Dual-Bank Fast RAM ($0800_0000 .. $0801_FFFF)
    //    2 x 16384x32 BRAM banks (32 x RAMB36E2) -> 1-cycle 64b BL=4 burst
    //    + full BAR0 host read/write access when cpu_reset_n == 0!
    // -----------------------------------------------------------------------
    wire [31:0] fast_even_q, fast_odd_q;
    reg        fast_pend, fast_pend_burst, fast_pend_odd;

    wire [13:0] fast_qw_idx  = fast_req_addr[16:3];
    wire        fast_is_odd  = fast_req_addr[2];
    wire        fast_accept  = fast_req_valid && fast_req_ready;
    assign      fast_req_ready = !fast_pend;

    wire [13:0] fr_idx     = host_mode ? host_req_addr[14:1] : fast_qw_idx;
    wire [3:0]  fr_be_even = host_mode
        ? ((host_wr_pulse && !host_req_addr[0]) ? 4'b1111 : 4'b0000)
        : ((fast_accept && fast_req_write && !fast_is_odd) ? fast_req_ben : 4'b0000);
    wire [3:0]  fr_be_odd  = host_mode
        ? ((host_wr_pulse &&  host_req_addr[0]) ? 4'b1111 : 4'b0000)
        : ((fast_accept && fast_req_write &&  fast_is_odd) ? fast_req_ben : 4'b0000);
    wire [31:0] fr_wdata   = host_mode ? host_req_wdata : fast_req_wdata;

    m68k_fastram_uram128k u_fastram_uram (
        .clk(clk), .idx(fr_idx), .be_even(fr_be_even), .be_odd(fr_be_odd),
        .wdata(fr_wdata), .rdata_even(fast_even_q), .rdata_odd(fast_odd_q)
    );

    always @(posedge clk or negedge ext_por_n) begin
        if (!ext_por_n) begin
            host_req_s     <= 3'b000;
            host_rd_d1     <= 1'b0;
            host_rd_odd_d1 <= 1'b0;
            host_rdata     <= 32'd0;
            host_ack_tog   <= 1'b0;
        end else begin
            host_req_s <= {host_req_s[1:0], host_req_tog};
            host_rd_d1 <= 1'b0;
            if (host_req_edge) begin
                if (!host_mode || host_req_wr) begin
                    host_ack_tog <= host_req_s[1];
                end else begin
                    host_rd_d1     <= 1'b1;
                    host_rd_odd_d1 <= host_req_addr[0];
                end
            end
            if (host_rd_d1) begin
                host_rdata   <= host_rd_odd_d1 ? fast_odd_q : fast_even_q;
                host_ack_tog <= host_req_s[2];
            end
        end
    end

    always @(posedge clk or negedge cpu_reset_n) begin
        if (!cpu_reset_n) begin
            fast_pend       <= 1'b0;
            fast_pend_burst <= 1'b0;
            fast_pend_odd   <= 1'b0;
        end else begin
            if (fast_accept) begin
                fast_pend       <= 1'b1;
                fast_pend_burst <= fast_req_burst4;
                fast_pend_odd   <= fast_is_odd;
            end else begin
                fast_pend <= 1'b0;
            end
        end
    end

    assign fast_resp_valid    = fast_pend;
    assign fast_resp_rdata    = fast_pend_burst ? fast_even_q : (fast_pend_odd ? fast_odd_q : fast_even_q);
    assign fast_resp_rdata_lo = fast_pend_burst ? fast_odd_q  : 32'd0;

    // -----------------------------------------------------------------------
    // 4. On-Chip 4 KB Dual-Bank Boot ROM + 4 KB Dual-Bank Chip RAM + Telemetry MMIO
    // -----------------------------------------------------------------------
    reg [31:0] boot_rom_even [0:511];
    reg [31:0] boot_rom_odd  [0:511];
    initial begin
        $readmemh(ROM_EVEN_HEX, boot_rom_even);
        $readmemh(ROM_ODD_HEX,  boot_rom_odd);
    end

    reg [31:0] chip_ram_even [0:511];
    reg [31:0] chip_ram_odd  [0:511];
    reg [31:0] rom_even_q, rom_odd_q, chip_even_q, chip_odd_q;

    reg        br_pend;
    reg [1:0]  br_pend_src;
    reg [1:0]  br_pend_size;
    reg [1:0]  br_pend_lo2;
    reg        br_pend_odd;
    reg [31:0] br_pend_mmio;

    wire [9:0] br_dw_idx  = br_req_addr[11:2];
    wire       br_dw_odd  = br_dw_idx[0];
    wire [8:0] br_even_a  = br_dw_idx[9:1] + {8'd0, br_dw_odd};
    wire [8:0] br_odd_a   = br_dw_idx[9:1];
    wire       br_accept  = br_req_valid && br_req_ready;
    assign     br_req_ready = !br_pend;

    wire br_is_rom  = (br_req_addr[31:12] == 20'h00000) || (br_req_addr[31:12] == 20'h00F80);
    wire br_is_chip = (br_req_addr[31:12] == 20'h00080);
    wire br_is_mmio = (br_req_addr[31:8]  == 24'h00F000);

    reg [3:0]  chip_w0_be, chip_w1_be;
    reg [31:0] chip_w0_d,  chip_w1_d;
    reg [3:0]  chip_even_be, chip_odd_be;
    reg [31:0] chip_even_d,  chip_odd_d;

    always @(*) begin
        chip_w0_be = 4'b0000;
        chip_w1_be = 4'b0000;
        chip_w0_d  = 32'd0;
        chip_w1_d  = 32'd0;
        if (br_accept && br_req_write && br_is_chip) begin
            case (br_req_size)
                SZ_BYTE: begin
                    chip_w0_d = {4{br_req_wdata[7:0]}};
                    case (br_req_addr[1:0])
                        2'd0: chip_w0_be = 4'b1000;
                        2'd1: chip_w0_be = 4'b0100;
                        2'd2: chip_w0_be = 4'b0010;
                        2'd3: chip_w0_be = 4'b0001;
                    endcase
                end
                SZ_WORD: begin
                    case (br_req_addr[1:0])
                        2'd0: begin chip_w0_be = 4'b1100; chip_w0_d = {br_req_wdata[15:0], 16'd0}; end
                        2'd1: begin chip_w0_be = 4'b0110; chip_w0_d = {8'd0, br_req_wdata[15:0], 8'd0}; end
                        2'd2: begin chip_w0_be = 4'b0011; chip_w0_d = {16'd0, br_req_wdata[15:0]}; end
                        2'd3: begin
                            chip_w0_be = 4'b0001; chip_w0_d = {24'd0, br_req_wdata[15:8]};
                            chip_w1_be = 4'b1000; chip_w1_d = {br_req_wdata[7:0], 24'd0};
                        end
                    endcase
                end
                default: begin
                    case (br_req_addr[1:0])
                        2'd0: begin chip_w0_be = 4'b1111; chip_w0_d = br_req_wdata; end
                        2'd1: begin
                            chip_w0_be = 4'b0111; chip_w0_d = {8'd0, br_req_wdata[31:8]};
                            chip_w1_be = 4'b1000; chip_w1_d = {br_req_wdata[7:0], 24'd0};
                        end
                        2'd2: begin
                            chip_w0_be = 4'b0011; chip_w0_d = {16'd0, br_req_wdata[31:16]};
                            chip_w1_be = 4'b1100; chip_w1_d = {br_req_wdata[15:0], 16'd0};
                        end
                        2'd3: begin
                            chip_w0_be = 4'b0001; chip_w0_d = {24'd0, br_req_wdata[31:24]};
                            chip_w1_be = 4'b1110; chip_w1_d = {br_req_wdata[23:0], 8'd0};
                        end
                    endcase
                end
            endcase
        end
        chip_even_be = br_dw_odd ? chip_w1_be : chip_w0_be;
        chip_odd_be  = br_dw_odd ? chip_w0_be : chip_w1_be;
        chip_even_d  = br_dw_odd ? chip_w1_d  : chip_w0_d;
        chip_odd_d   = br_dw_odd ? chip_w0_d  : chip_w1_d;
    end

    always @(posedge clk) begin
        rom_even_q  <= boot_rom_even[br_even_a];
        rom_odd_q   <= boot_rom_odd[br_odd_a];
        chip_even_q <= chip_ram_even[br_even_a];
        chip_odd_q  <= chip_ram_odd[br_odd_a];
        if (chip_even_be[3]) chip_ram_even[br_even_a][31:24] <= chip_even_d[31:24];
        if (chip_even_be[2]) chip_ram_even[br_even_a][23:16] <= chip_even_d[23:16];
        if (chip_even_be[1]) chip_ram_even[br_even_a][15:8]  <= chip_even_d[15:8];
        if (chip_even_be[0]) chip_ram_even[br_even_a][7:0]   <= chip_even_d[7:0];
        if (chip_odd_be[3])  chip_ram_odd[br_odd_a][31:24]   <= chip_odd_d[31:24];
        if (chip_odd_be[2])  chip_ram_odd[br_odd_a][23:16]   <= chip_odd_d[23:16];
        if (chip_odd_be[1])  chip_ram_odd[br_odd_a][15:8]    <= chip_odd_d[15:8];
        if (chip_odd_be[0])  chip_ram_odd[br_odd_a][7:0]     <= chip_odd_d[7:0];
    end

    // -----------------------------------------------------------------------
    // 5. Cycle-Accurate Hardware Telemetry, Dual CRC-32, and Cache Deltas
    // -----------------------------------------------------------------------
    reg [31:0] cyc_free;
    reg [31:0] t_start, t_end;
    reg        started, ended, done;
    reg [7:0]  verdict;
    reg [31:0] digest;
    reg [31:0] bus_ops;
    reg [31:0] last_fetch_addr;
    reg [31:0] pc_crc, st_crc;

    reg [31:0] ic_hit_s, ic_miss_s, dc_hit_s, dc_miss_s, smc_s;
    reg [31:0] ic_hit_e, ic_miss_e, dc_hit_e, dc_miss_e, smc_e;

    function [31:0] crc32_byte;
        input [31:0] c;
        input [7:0]  b;
        reg [31:0] x;
        integer k;
        begin
            x = c ^ {24'd0, b};
            for (k = 0; k < 8; k = k + 1) begin
                if (x[0]) x = (x >> 1) ^ 32'hEDB88320;
                else      x = (x >> 1);
            end
            crc32_byte = x;
        end
    endfunction

    function [31:0] crc32_word;
        input [31:0] c;
        input [31:0] w;
        reg [31:0] t0, t1, t2;
        begin
            t0 = crc32_byte(c,  w[7:0]);
            t1 = crc32_byte(t0, w[15:8]);
            t2 = crc32_byte(t1, w[23:16]);
            crc32_word = crc32_byte(t2, w[31:24]);
        end
    endfunction

    wire cpu_req_fire = cpu_req_valid && cpu_req_ready;
    // The single hit output reports the next opcode. An extension was
    // also consumed in this cycle (one address for a word or long).
    reg extension_hit = 0;
    reg [31:0] extension_pc;
    always @(posedge clk) begin
        extension_hit <= cpu_reset_n && cpu_ext_hit;
        extension_pc <= cpu_dbg_pc;
`ifndef SYNTHESIS
        if (cpu_reset_n && extension_hit && (!if_hit_consume ||
            (cpu_req_fire && !cpu_req_write && cpu_req_fc[1:0] == 2'b10)))
            $fatal(1, "Missing or ambiguous paired instruction fetch");
`endif
    end

    wire bench_active = started && !ended;

    always @(posedge clk or negedge cpu_reset_n) begin
        if (!cpu_reset_n) begin
            br_pend         <= 1'b0;
            br_pend_src     <= 2'd3;
            br_pend_size    <= SZ_LONG;
            br_pend_lo2     <= 2'd0;
            br_pend_odd     <= 1'b0;
            br_pend_mmio    <= 32'd0;

            cyc_free        <= 32'd0;
            t_start         <= 32'd0;
            t_end           <= 32'd0;
            started         <= 1'b0;
            ended           <= 1'b0;
            done            <= 1'b0;
            verdict         <= 8'h00;
            digest          <= 32'd0;
            bus_ops         <= 32'd0;
            last_fetch_addr <= 32'd0;
            pc_crc          <= 32'hFFFF_FFFF;
            st_crc          <= 32'hFFFF_FFFF;
            ic_hit_s        <= 32'd0;
            ic_miss_s       <= 32'd0;
            dc_hit_s        <= 32'd0;
            dc_miss_s       <= 32'd0;
            smc_s           <= 32'd0;
            ic_hit_e        <= 32'd0;
            ic_miss_e       <= 32'd0;
            dc_hit_e        <= 32'd0;
            dc_miss_e       <= 32'd0;
            smc_e           <= 32'd0;
        end else begin
            cyc_free <= cyc_free + 32'd1;

            if (br_accept) begin
                br_pend      <= 1'b1;
                br_pend_size <= br_req_size;
                br_pend_lo2  <= br_req_addr[1:0];
                br_pend_odd  <= br_dw_odd;
                if (br_is_rom)       br_pend_src <= 2'd0;
                else if (br_is_chip) br_pend_src <= 2'd1;
                else if (br_is_mmio) begin
                    br_pend_src <= 2'd2;
                    case (br_req_addr[7:0])
                        8'h0C: br_pend_mmio <= cyc_free;
                        8'h10: br_pend_mmio <= {31'd0, boot_mode};
                        8'h14: br_pend_mmio <= ic_hit_cnt;
                        8'h18: br_pend_mmio <= dc_hit_cnt;
                        8'h1C: br_pend_mmio <= ic_miss_cnt;
                        8'h20: br_pend_mmio <= dc_miss_cnt;
                        8'h24: br_pend_mmio <= smc_snoop_cnt;
                        default: br_pend_mmio <= 32'd0;
                    endcase
                    if (br_req_write) begin
                        case (br_req_addr[7:0])
                            8'h00: begin
                                verdict <= br_req_wdata[31:24];
                                done    <= 1'b1;
                            end
                            8'h04: begin
                                digest <= br_req_wdata;
                            end
                            8'h08: begin
                                if (br_req_wdata == 32'd1) begin
                                    t_start   <= cyc_free;
                                    started   <= 1'b1;
                                    ended     <= 1'b0;
                                    ic_hit_s  <= ic_hit_cnt;
                                    ic_miss_s <= ic_miss_cnt;
                                    dc_hit_s  <= dc_hit_cnt;
                                    dc_miss_s <= dc_miss_cnt;
                                    smc_s     <= smc_snoop_cnt;
                                end else if (br_req_wdata == 32'd2) begin
                                    t_end     <= cyc_free;
                                    ended     <= 1'b1;
                                    ic_hit_e  <= ic_hit_cnt;
                                    ic_miss_e <= ic_miss_cnt;
                                    dc_hit_e  <= dc_hit_cnt;
                                    dc_miss_e <= dc_miss_cnt;
                                    smc_e     <= smc_snoop_cnt;
                                end
                            end
                            default: ;
                        endcase
                    end
                end else begin
                    br_pend_src <= 2'd3;
                end
            end else begin
                br_pend <= 1'b0;
            end

            if ((cpu_req_fire || if_hit_consume) && bench_active) begin
                bus_ops <= bus_ops + extension_hit + {30'd0, (cpu_req_fire && if_hit_consume) ? 2'd2 : 2'd1};
                if (if_hit_consume && !(cpu_req_fire && !cpu_req_write && (cpu_req_fc[1:0] == 2'b10))) begin
                    last_fetch_addr <= if_hit_pc;
                    pc_crc          <= crc32_word(extension_hit ?
                        crc32_word(pc_crc, extension_pc) : pc_crc, if_hit_pc);
                end else if (cpu_req_fire && !cpu_req_write && (cpu_req_fc[1:0] == 2'b10)) begin
                    last_fetch_addr <= cpu_req_addr;
                    pc_crc          <= crc32_word(if_hit_consume ? crc32_word(pc_crc, if_hit_pc) : pc_crc, cpu_req_addr);
                end
                if (cpu_req_fire && cpu_req_write) begin
                    st_crc <= crc32_word(st_crc, cpu_req_addr ^ cpu_req_wdata);
                end
            end
        end
    end

    reg [31:0] br_w0, br_w1, br_aligned32;
    always @(*) begin
        case (br_pend_src)
            2'd0: begin
                br_w0 = br_pend_odd ? rom_odd_q  : rom_even_q;
                br_w1 = br_pend_odd ? rom_even_q : rom_odd_q;
            end
            2'd1: begin
                br_w0 = br_pend_odd ? chip_odd_q  : chip_even_q;
                br_w1 = br_pend_odd ? chip_even_q : chip_odd_q;
            end
            2'd2: begin
                br_w0 = br_pend_mmio;
                br_w1 = 32'd0;
            end
            default: begin
                br_w0 = 32'd0;
                br_w1 = 32'd0;
            end
        endcase
        case (br_pend_lo2)
            2'd0: br_aligned32 = br_w0;
            2'd1: br_aligned32 = {br_w0[23:0], br_w1[31:24]};
            2'd2: br_aligned32 = {br_w0[15:0], br_w1[31:16]};
            2'd3: br_aligned32 = {br_w0[7:0],  br_w1[31:8]};
        endcase
    end

    always @(*) begin
        case (br_pend_size)
            SZ_BYTE: br_resp_rdata = {24'd0, br_aligned32[31:24]};
            SZ_WORD: br_resp_rdata = {16'd0, br_aligned32[31:16]};
            default: br_resp_rdata = br_aligned32;
        endcase
    end

    assign br_resp_valid       = br_pend;
    assign br_resp_berr        = 1'b0;
    assign br_resp_tas_trap    = 1'b0;
    assign br_resp_iack_vector = 8'h60;

    wire [31:0] status_word = {
        verdict,
        16'd0,
        cpu_double_bus_fault,
        cpu_halted,
        1'b0,
        done,
        ended,
        started,
        cpu_reset_n,
        cpu_reset_n
    };

    always @(*) begin
        case (view)
            4'd0:  view_data = 32'hFA68_0301;
            4'd1:  view_data = bus_ops;
            4'd2:  view_data = cyc_free;
            4'd3:  view_data = t_start;
            4'd4:  view_data = t_end;
            4'd5:  view_data = t_end - t_start;
            4'd6:  view_data = status_word;
            4'd7:  view_data = last_fetch_addr;
            4'd8:  view_data = digest;
            4'd9:  view_data = ic_hit_e - ic_hit_s;
            4'd10: view_data = ic_miss_e - ic_miss_s;
            4'd11: view_data = dc_hit_e - dc_hit_s;
            4'd12: view_data = pc_crc;
            4'd13: view_data = st_crc;
            4'd14: view_data = dc_miss_e - dc_miss_s;
            4'd15: view_data = smc_e - smc_s;
            default: view_data = 32'd0;
        endcase
    end
endmodule
