module fabim68k_top (
	clk_7m_revc,
	clk_12x_revc,
	clk_i,
	led,
	d_lo_oe,
	d_hi_oe,
	d,
	a_hi_oe,
	a_md_oe,
	a_lo_oe,
	a,
	rw,
	lds_n,
	uds_n,
	as_n,
	bgack_n,
	bg_n,
	br_n,
	dtack_n,
	vma_n,
	e_clk,
	vpa_n,
	halt_n,
	reset_n,
	berr_n,
	ipl_n,
	fc,
	cfgout_n,
	cfgin_n,
	txd,
	rxd,
	spisd_clk,
	spisd_mosi,
	spisd_cs_n,
	spisd_miso,
	sdram_clk,
	sdram_cke,
	sdram_cs_n,
	sdram_ras_n,
	sdram_cas_n,
	sdram_we_n,
	sdram_ba,
	sdram_dqm,
	sdram_a,
	sdram_dq
);
	parameter [31:0] POR_CYCLES = 64;
	parameter [31:0] RESET_HOLD_7M_CYCLES = 4096;
	parameter [31:0] PASSIVE_WAIT_7M_CYCLES = 10600;
	parameter [31:0] RST_INSTR_7M_CYCLES = 132;
	parameter [31:0] SDRAM_CLK_HZ = 85909090;
	parameter [31:0] SDRAM_INIT_WAIT_CYCLES = (SDRAM_CLK_HZ / 5000) + 16;
	parameter [31:0] SDRAM_T_REFI_CYCLES = 620;
	parameter [31:0] CLKS_PER_MS = 85909;
	parameter [31:0] HB_LOCK_CYCLES = 6250000;
	parameter [31:0] HB_BLINK_HALF = 12500000;
	parameter [31:0] CACHE_EPOCH_MAX = 13'h1fff;
	parameter [0:0] COMPAT_68000_ERR_FRAME = 1'b0;
	parameter [0:0] SD_BOOT_ROM_EN = 1'b0;
	parameter integer CPU_DIV = 2;
	input wire clk_7m_revc;
	input wire clk_12x_revc;
	input wire clk_i;
	output reg led;
	output wire d_lo_oe;
	output wire d_hi_oe;
	inout wire [15:0] d;
	output wire a_hi_oe;
	output wire a_md_oe;
	output wire a_lo_oe;
	output wire [23:1] a;
	output wire rw;
	output wire lds_n;
	output wire uds_n;
	output wire as_n;
	input wire bgack_n;
	output wire bg_n;
	input wire br_n;
	input wire dtack_n;
	output wire vma_n;
	output wire e_clk;
	input wire vpa_n;
	inout wire halt_n;
	inout wire reset_n;
	input wire berr_n;
	input wire [2:0] ipl_n;
	output wire [2:0] fc;
	output wire cfgout_n;
	input wire cfgin_n;
	output wire txd;
	input wire rxd;
	output wire spisd_clk;
	output wire spisd_mosi;
	output wire spisd_cs_n;
	input wire spisd_miso;
	output wire sdram_clk;
	output wire sdram_cke;
	output wire sdram_cs_n;
	output wire sdram_ras_n;
	output wire sdram_cas_n;
	output wire sdram_we_n;
	output wire [1:0] sdram_ba;
	output wire [1:0] sdram_dqm;
	output wire [12:0] sdram_a;
	inout wire [15:0] sdram_dq;
	wire unused_rxd = &{1'b0, rxd};
	assign txd = 1'b1;
	reg [15:0] por_cnt = 16'd0;
	reg ext_por_n = 1'b0;
    wire bus_clk, core_clk;
    wire cpu_phase;
    wire cpu_pre_launch;
    reg fast_pending = 0;
    reg br_pending = 0;
    generate
        if (CPU_DIV == 3) begin : g_div3
            reg [1:0] cpu_div_q = 2'd0;
            always @(posedge bus_clk)
                cpu_div_q <= (cpu_div_q == 2'd2) ? 2'd0 : (cpu_div_q + 2'd1);
            assign cpu_phase = (cpu_div_q == 2'd2);
            assign cpu_pre_launch = (cpu_div_q == 2'd1);
        end else begin : g_div2
            reg cpu_phase_q = 1'b0;
            always @(posedge bus_clk) cpu_phase_q <= !cpu_phase_q;
            assign cpu_phase = cpu_phase_q;
            assign cpu_pre_launch = !cpu_phase_q;
        end
    endgenerate
    DCCA u_bus_clock(.CLKI(clk_12x_revc), .CE(1'b1), .CLKO(bus_clk));
    DCCA u_cpu_clock(.CLKI(clk_12x_revc), .CE(cpu_phase), .CLKO(core_clk));

	always @(posedge bus_clk)
		if ((por_cnt + 16'd1) >= POR_CYCLES[15:0])
			ext_por_n <= 1'b1;
		else begin
			por_cnt <= por_cnt + 16'd1;
			ext_por_n <= 1'b0;
		end
	wire hb_led;
	wire hb_lock;
	wire hb_phase_err;
	wire [7:0] hb_ratio;
	clk_heartbeat #(
		.LOCK_CYCLES(HB_LOCK_CYCLES),
		.BLINK_HALF(HB_BLINK_HALF)
	) u_heartbeat(
		.clk_7m_revc(clk_7m_revc),
		.clk_12x_revc(bus_clk),
		.clk_i(clk_i),
		.led(hb_led),
		.lock(hb_lock),
		.phase_err(hb_phase_err),
		.ratio(hb_ratio)
	);
	ODDRX1F u_sdram_clk_oddr(
		.SCLK(bus_clk),
		.RST(1'b0),
		.D0(1'b0),
		.D1(1'b1),
		.Q(sdram_clk)
	);
	wire sdram_init_done;
	wire [31:0] sdram_refresh_cnt;
	
    reg sdram_por_n = 0;
    reg [1:0] cache_por = 0;
    always @(posedge bus_clk) sdram_por_n <= ext_por_n;
    always @(posedge core_clk) cache_por <= {cache_por[0], ext_por_n};
    wire fast_req_valid;
	wire fast_req_ready;
    wire fast_req_ready_cpu = fast_req_ready && !fast_pending;
	wire fast_req_write;
	wire fast_req_burst4;
	wire [24:0] fast_req_addr;
	wire [3:0] fast_req_ben;
	wire [31:0] fast_req_wdata;
    reg fast_launch = 0;
    reg fast_launch_write;
    reg fast_launch_burst4;
    reg [3:0] fast_launch_ben;
    reg [24:0] fast_launch_addr;
    reg [31:0] fast_launch_wdata;
    always @(posedge bus_clk) begin
        fast_launch <= cpu_pre_launch && fast_req_valid && !fast_pending;
        fast_launch_write <= fast_req_write;
        fast_launch_burst4 <= fast_req_burst4;
        fast_launch_ben <= fast_req_ben;
        fast_launch_addr <= fast_req_addr;
        fast_launch_wdata <= fast_req_wdata;
    end
`ifndef SYNTHESIS
    always @(posedge bus_clk)
        if (ext_por_n && (u_sdram.req_valid !== (cpu_phase && fast_req_valid && !fast_pending) ||
                (u_sdram.req_valid && (fast_launch_write !== fast_req_write ||
                fast_launch_burst4 !== fast_req_burst4 ||
                fast_launch_ben !== fast_req_ben ||
                fast_launch_addr !== fast_req_addr ||
                fast_launch_wdata !== fast_req_wdata))))
            $fatal(1, "fast request changed before acceptance");
`endif

	wire fast_resp_valid;
	wire [31:0] fast_resp_rdata;
	wire [31:0] fast_resp_rdata_lo;
	wire [15:0] sdram_dq_out;
	wire sdram_dq_oe;
	assign sdram_dq = (sdram_dq_oe ? sdram_dq_out : 16'bzzzzzzzzzzzzzzzz);
	sdram_ctrl #(
		.CLK_HZ(SDRAM_CLK_HZ),
		.INIT_WAIT_CYCLES(SDRAM_INIT_WAIT_CYCLES),
		.CAS_LATENCY(3),
		.T_REFI_CYCLES(SDRAM_T_REFI_CYCLES)
	) u_sdram(
		.clk(bus_clk),
		.ext_por_n(sdram_por_n),
		.init_done(sdram_init_done),
		.refresh_cnt(sdram_refresh_cnt),
		.req_valid(fast_launch),
		.req_ready(fast_req_ready),
		.req_write(fast_launch_write),
		.req_burst4(fast_launch_burst4),
		.req_addr(fast_launch_addr),
		.req_ben(fast_launch_ben),
		.req_wdata(fast_launch_wdata),
		.resp_valid(fast_resp_valid),
		.resp_rdata(fast_resp_rdata),
		.resp_rdata_lo(fast_resp_rdata_lo),
		.sdram_cke(sdram_cke),
		.sdram_cs_n(sdram_cs_n),
		.sdram_ras_n(sdram_ras_n),
		.sdram_cas_n(sdram_cas_n),
		.sdram_we_n(sdram_we_n),
		.sdram_ba(sdram_ba),
		.sdram_a(sdram_a),
		.sdram_dqm(sdram_dqm),
		.sdram_dq_in(sdram_dq),
		.sdram_dq_out(sdram_dq_out),
		.sdram_dq_oe(sdram_dq_oe)
	);
	wire cpu_req_valid;
	wire cpu_req_ready;
	wire cpu_req_write;
	wire cpu_req_rmw;
	wire [1:0] cpu_req_size;
	wire [31:0] cpu_req_addr;
	wire [31:0] cpu_req_wdata;
	wire [2:0] cpu_req_fc;
	wire [2:0] cpu_req_iack_level;
	wire cpu_resp_valid;
	wire [31:0] cpu_resp_rdata;
	wire cpu_resp_berr;
	wire cpu_resp_tas_trap;
	wire [7:0] cpu_resp_iack_vector;
	wire br_req_valid;
	wire br_req_ready;
	wire br_req_write;
	wire br_req_rmw;
	wire [1:0] br_req_size;
	wire [31:0] br_req_addr;
	wire [31:0] br_req_wdata;
	wire [2:0] br_req_fc;
	wire [2:0] br_req_iack_level;
    reg br_launch = 0;
    reg br_launch_write;
    reg br_launch_rmw;
    reg [1:0] br_launch_size;
    reg [2:0] br_launch_fc;
    reg [2:0] br_launch_iack_level;
    reg [31:0] br_launch_addr;
    reg [31:0] br_launch_wdata;
    always @(posedge bus_clk) begin
        br_launch <= cpu_pre_launch && br_req_valid && !br_pending;
        br_launch_write <= br_req_write;
        br_launch_rmw <= br_req_rmw;
        br_launch_size <= br_req_size;
        br_launch_fc <= br_req_fc;
        br_launch_iack_level <= br_req_iack_level;
        br_launch_addr <= br_req_addr;
        br_launch_wdata <= br_req_wdata;
    end
`ifndef SYNTHESIS
    always @(posedge bus_clk)
        if (ext_por_n && (u_bridge.req_valid !== (cpu_phase && br_req_valid && !br_pending) ||
                (u_bridge.req_valid && (br_launch_write !== br_req_write ||
                br_launch_rmw !== br_req_rmw ||
                br_launch_size !== br_req_size ||
                br_launch_fc !== br_req_fc ||
                br_launch_iack_level !== br_req_iack_level ||
                br_launch_addr !== br_req_addr ||
                br_launch_wdata !== br_req_wdata))))
            $fatal(1, "br request changed before acceptance");
`endif

	wire br_resp_valid;
	wire [31:0] br_resp_rdata;
	wire br_resp_berr;
	wire br_resp_tas_trap;
	wire [7:0] br_resp_iack_vector;
	wire [3:0] resp_space;
	wire resp_cacheable_i;
	wire resp_cacheable_d;
	wire resp_serialized;
	wire [2:0] cpu_ipl_level;
	wire cpu_reset_n;
	wire slave_reset;
	wire ovl_state;
	wire [3:0] reset_retries;
	wire [15:0] phase_slip_cnt;
	wire core_halted;
	wire passive_mode;
	wire bus_granted;
	wire cpu_double_bus_fault;
	wire cpu_reset_instr;
	wire cpu_halted;
	wire [31:0] cacr_val;
	wire [31:0] caar_val;
	wire icache_clear_all;
	wire icache_clear_entry;
	wire dcache_clear_all;
	wire dcache_clear_entry;
	wire [66:0] p2_if_long;
    wire [31:0] p2_if_pc, p2_if_hit_pc, p2_dlb_rdata;
	wire [15:0] p2_if_word;
	wire p2_if_w_hit, p2_if_l_hit, p2_if_consume, p2_dlb_hit;
	wire [8:0] p2_if_set_nxt, p2_req_set_nxt;
	wire p2_req_valid_nxt;
	wire cfgin_n_sync;
	wire z2_cfgout_n;
	wire [7:0] z2_slot_mask;
	wire fm_configured;
	wire tm_configured;
	wire sd_configured;
	wire [7:0] tm_base;
	wire [7:0] sd_base;
	wire z2io_hit;
	wire z2io_req_valid;
	wire z2io_req_write;
	wire z2io_req_uds_n;
	wire z2io_req_lds_n;
	wire [23:1] z2io_req_addr;
	wire [15:0] z2io_req_wdata;
	wire z2io_tx_done;
	wire z2io_resp_valid;
	wire [15:0] z2io_resp_rdata;
	zorro2_subsys #(
		.OFFER_SPLIT(1'b1),
		.SD_BOOT_ROM_EN(SD_BOOT_ROM_EN),
		.CLKS_PER_MS(CLKS_PER_MS)
	) u_zorro2(
		.clk(bus_clk),
		.ext_por_n(ext_por_n),
		.cpu_reset_n(cpu_reset_n),
		.slave_reset(slave_reset),
		.cfgin_n_sync(cfgin_n_sync),
		.cfgout_n(z2_cfgout_n),
		.ovl_state(ovl_state),
		.reset_retries(reset_retries),
		.phase_slip_cnt(phase_slip_cnt),
		.core_halted(core_halted),
		.passive_mode(passive_mode),
		.z2_slot_mask(z2_slot_mask),
		.fm_configured(fm_configured),
		.tm_configured(tm_configured),
		.tm_base(tm_base),
		.sd_configured(sd_configured),
		.sd_base(sd_base),
		.dec_addr(br_launch_addr),
		.dec_fc(br_launch_fc),
		.z2io_hit(z2io_hit),
		.z2io_req_valid(z2io_req_valid),
		.z2io_req_write(z2io_req_write),
		.z2io_req_uds_n(z2io_req_uds_n),
		.z2io_req_lds_n(z2io_req_lds_n),
		.z2io_req_addr(z2io_req_addr),
		.z2io_req_wdata(z2io_req_wdata),
		.z2io_tx_done(z2io_tx_done),
		.z2io_resp_valid(z2io_resp_valid),
		.z2io_resp_rdata(z2io_resp_rdata),
		.sd_boot_rom_we(1'b0),
		.sd_boot_rom_waddr(15'd0),
		.sd_boot_rom_wdata(8'd0),
		.spisd_cs_n(spisd_cs_n),
		.spisd_clk(spisd_clk),
		.spisd_mosi(spisd_mosi),
		.spisd_miso(spisd_miso)
	);
	wire rom_req_valid;
	wire [18:0] rom_req_addr;
	wire [23:1] a_out;
	wire a_oe;
	wire [2:0] fc_out;
	wire ctrl_oe;
	wire as_n_out;
	wire uds_n_out;
	wire lds_n_out;
	wire rw_out;
	wire vma_n_out;
	wire e_clk_out;
	wire bg_n_out;
	wire bg_oe;
	wire [15:0] d_out;
	wire d_oe;
	wire reset_n_oe;
	wire halt_n_oe;
	wire br_d_lo_oe;
	wire br_d_hi_oe;
	wire cache_local_active;
	wire br_fast_req_valid;
	wire br_fast_req_write;
	wire [24:0] br_fast_req_addr;
	wire [3:0] br_fast_req_ben;
	wire [31:0] br_fast_req_wdata;
	wire [31:0] ic_hit_cnt;
	wire [31:0] ic_miss_cnt;
	wire [31:0] dc_hit_cnt;
	wire [31:0] dc_miss_cnt;
	wire [31:0] smc_snoop_cnt;
	assign a = (a_oe ? a_out : 23'bzzzzzzzzzzzzzzzzzzzzzzz);
	assign fc = (ctrl_oe ? fc_out : 3'bzzz);
	assign as_n = (ctrl_oe ? as_n_out : 1'bz);
	assign uds_n = (ctrl_oe ? uds_n_out : 1'bz);
	assign lds_n = (ctrl_oe ? lds_n_out : 1'bz);
	assign rw = (ctrl_oe ? rw_out : 1'bz);
	assign vma_n = (ctrl_oe ? vma_n_out : 1'bz);
	assign e_clk = (ctrl_oe ? e_clk_out : 1'bz);
	assign bg_n = (bg_oe ? bg_n_out : 1'bz);
	assign d = (d_oe ? d_out : 16'bzzzzzzzzzzzzzzzz);
	assign reset_n = (reset_n_oe ? 1'b0 : 1'bz);
	assign halt_n = (halt_n_oe ? 1'b0 : 1'bz);
	assign d_lo_oe = br_d_lo_oe || cache_local_active || fast_resp_valid || fast_pending;
	assign d_hi_oe = br_d_hi_oe || cache_local_active || fast_resp_valid || fast_pending;
	m68k_bus_bridge #(
		.RESET_HOLD_7M_CYCLES(RESET_HOLD_7M_CYCLES),
		.PASSIVE_WAIT_7M_CYCLES(PASSIVE_WAIT_7M_CYCLES),
		.RST_INSTR_7M_CYCLES(RST_INSTR_7M_CYCLES),
		.HAS_LOCAL_FAST(1'b0),
		.HAS_LOCAL_ROM(1'b0)
	) u_bridge(
		.clk_12x_revc(bus_clk),
		.clk_7m_revc(clk_7m_revc),
		.ext_por_n(ext_por_n),
		.sdram_init_done(sdram_init_done),
		.z2_fast_mb(4'd8),
		.z2_slot_mode(1'b1),
		.z2_slot_mask(z2_slot_mask),
		.local_rom_en(1'b0),
		.cpu_double_bus_fault(cpu_double_bus_fault),
		.cpu_reset_instr(cpu_reset_instr),
		.req_valid(br_launch),
		.req_ready(br_req_ready),
		.req_write(br_launch_write),
		.req_rmw(br_launch_rmw),
		.req_size(br_launch_size),
		.req_addr(br_launch_addr),
		.req_wdata(br_launch_wdata),
		.req_fc(br_launch_fc),
		.req_iack_level(br_launch_iack_level),
		.resp_valid(br_resp_valid),
		.resp_rdata(br_resp_rdata),
		.resp_berr(br_resp_berr),
		.resp_tas_trap(br_resp_tas_trap),
		.resp_iack_vector(br_resp_iack_vector),
		.resp_space(resp_space),
		.resp_cacheable_i(resp_cacheable_i),
		.resp_cacheable_d(resp_cacheable_d),
		.resp_serialized(resp_serialized),
		.cpu_ipl_level(cpu_ipl_level),
		.cpu_reset_n(cpu_reset_n),
		.slave_reset(slave_reset),
		.ovl_state(ovl_state),
		.reset_retries(reset_retries),
		.phase_slip_cnt(phase_slip_cnt),
		.core_halted(core_halted),
		.passive_mode(passive_mode),
		.bus_granted(bus_granted),
		.fast_req_valid(br_fast_req_valid),
		.fast_req_ready(1'b0),
		.fast_req_write(br_fast_req_write),
		.fast_req_addr(br_fast_req_addr),
		.fast_req_ben(br_fast_req_ben),
		.fast_req_wdata(br_fast_req_wdata),
		.fast_resp_valid(1'b0),
		.fast_resp_rdata(32'd0),
		.rom_req_valid(rom_req_valid),
		.rom_req_addr(rom_req_addr),
		.rom_resp_valid(1'b0),
		.rom_resp_rdata(32'd0),
		.cfgin_n_sync(cfgin_n_sync),
		.z2_cfgout_en(1'b1),
		.z2_cfgout_n_in(z2_cfgout_n),
		.z2io_hit(z2io_hit),
		.z2io_req_valid(z2io_req_valid),
		.z2io_req_write(z2io_req_write),
		.z2io_req_uds_n(z2io_req_uds_n),
		.z2io_req_lds_n(z2io_req_lds_n),
		.z2io_req_addr(z2io_req_addr),
		.z2io_req_wdata(z2io_req_wdata),
		.z2io_tx_done(z2io_tx_done),
		.z2io_resp_valid(z2io_resp_valid),
		.z2io_resp_rdata(z2io_resp_rdata),
		.a_out(a_out),
		.a_oe(a_oe),
		.fc_out(fc_out),
		.ctrl_oe(ctrl_oe),
		.as_n_out(as_n_out),
		.uds_n_out(uds_n_out),
		.lds_n_out(lds_n_out),
		.rw_out(rw_out),
		.vma_n_out(vma_n_out),
		.e_clk_out(e_clk_out),
		.bg_n_out(bg_n_out),
		.bg_oe(bg_oe),
		.d_in(d),
		.d_out(d_out),
		.d_oe(d_oe),
		.reset_n_in(reset_n),
		.reset_n_oe(reset_n_oe),
		.halt_n_in(halt_n),
		.halt_n_oe(halt_n_oe),
		.dtack_n(dtack_n),
		.vpa_n(vpa_n),
		.berr_n(berr_n),
		.br_n(br_n),
		.bgack_n(bgack_n),
		.ipl_n(ipl_n),
		.cfgin_n(cfgin_n),
		.cfgout_n(cfgout_n),
		.d_lo_oe(br_d_lo_oe),
		.d_hi_oe(br_d_hi_oe),
		.a_hi_oe(a_hi_oe),
		.a_md_oe(a_md_oe),
		.a_lo_oe(a_lo_oe)
	);
	    // Both controllers accept at most one outstanding transaction per
    // interface. A pulse between CPU edges must survive to the next edge.
    // A burst reply transfers both 32-bit halves together.
    reg [63:0] held_fast;
    reg [41:0] held_br;
    wire [63:0] cpu_fast_reply = fast_pending ? held_fast :
                                  {fast_resp_rdata, fast_resp_rdata_lo};
    wire [41:0] cpu_br_reply = br_pending ? held_br :
                                {br_resp_rdata, br_resp_berr, br_resp_tas_trap, br_resp_iack_vector};
`ifndef SYNTHESIS
    integer fast_sent = 0, fast_seen = 0, fast_held = 0;
    integer br_sent = 0, br_seen = 0, br_held = 0;
    // Count at the controller pins and the receiving cache pins, independently
    // of the reply multiplexers. Both interfaces are idle at each test verdict.
    always @(posedge bus_clk) begin
        if (ext_por_n) begin
            if (u_sdram.req_valid && u_sdram.req_ready) fast_sent <= fast_sent + 1;
            if (u_bridge.req_valid && u_bridge.req_ready) br_sent <= br_sent + 1;
            if (fast_resp_valid && !cpu_phase) fast_held <= fast_held + 1;
            if (br_resp_valid && !cpu_phase) br_held <= br_held + 1;
        end
    end
    always @(posedge core_clk) begin
        if (ext_por_n && !cpu_phase) $fatal(1, "Unscheduled CPU edge");
        if (ext_por_n) begin
            if (u_cache.fast_resp_valid) fast_seen <= fast_seen + 1;
            if (u_cache.br_resp_valid) br_seen <= br_seen + 1;
        end
    end
    final begin
        $display("CPU_DIV=%0d", CPU_DIV);
        $display("HALF fast=%0d/%0d held=%0d bridge=%0d/%0d held=%0d",
                 fast_seen, fast_sent, fast_held, br_seen, br_sent, br_held);
    end
    always @(posedge bus_clk)
        if (ext_por_n && !cpu_phase && ((fast_pending && fast_resp_valid) || (br_pending && br_resp_valid)))
            $fatal(1, "Consecutive replies exceed the clock-bridge capacity");
`endif
    always @(posedge bus_clk or negedge ext_por_n) begin
        if (!ext_por_n) begin
            fast_pending <= 0;
            br_pending <= 0;
        end else begin
            fast_pending <= cpu_phase ? (fast_pending && fast_resp_valid)
                                      : (fast_pending || fast_resp_valid);
            br_pending <= cpu_phase ? (br_pending && br_resp_valid)
                                    : (br_pending || br_resp_valid);
            if (fast_resp_valid)
                held_fast <= {fast_resp_rdata, fast_resp_rdata_lo};
            if (br_resp_valid)
                held_br <= {br_resp_rdata, br_resp_berr, br_resp_tas_trap, br_resp_iack_vector};
        end
    end

    // Assert reset immediately. Release it together on a core clock edge.
    reg [1:0] release_q = 0;
    always @(posedge core_clk or negedge cpu_reset_n)
        if (!cpu_reset_n) release_q <= 0;
        else release_q <= {release_q[0], 1'b1};
    wire core_reset_n = release_q[1];
    reg fast_q_valid = 0;
    reg [63:0] fast_q;
    always @(posedge core_clk or negedge core_reset_n)
        if (!core_reset_n) fast_q_valid <= 0;
        else fast_q_valid <= fast_pending || fast_resp_valid;
    always @(posedge core_clk) fast_q <= cpu_fast_reply;


    // One extra cycle for motherboard accesses. Leave SDRAM unchanged.
    reg reply_valid = 0;
    reg [41:0] reply_q;
    always @(posedge core_clk or negedge core_reset_n)
        if (!core_reset_n) reply_valid <= 0;
        else reply_valid <= br_pending || br_resp_valid;
    always @(posedge core_clk) reply_q <= cpu_br_reply;

    
    // Register the bridge status before it gates all RF, tag and EX logic.
    // Autoconfig and overlay changes arrive before the registered reply.
    reg [2:0] core_cpu_ipl_level = 0;
    reg core_slave_reset = 1, core_passive_mode = 0, core_ovl_state = 1;
    reg [7:0] core_z2_slot_mask = 0;
    always @(posedge core_clk) begin
        core_cpu_ipl_level <= cpu_ipl_level;
        core_slave_reset <= slave_reset;
        core_passive_mode <= passive_mode;
        core_ovl_state <= ovl_state;
        core_z2_slot_mask <= z2_slot_mask;
    end
`ifndef SYNTHESIS
    always @(posedge core_clk)
        if (core_reset_n && cpu_req_valid && cpu_req_ready &&
            (passive_mode || slave_reset || core_ovl_state !== ovl_state ||
             core_z2_slot_mask !== z2_slot_mask))
            $fatal(1, "Request accepted across an ownership or address-map change");
`endif
    m68k_cache_subsys #(.EPOCH_MAX(CACHE_EPOCH_MAX)) u_cache(
		.clk(core_clk),
		.ext_por_n(cache_por[1]),
		.cpu_reset_n(core_reset_n),
		.slave_reset(core_slave_reset),
		.passive_mode(core_passive_mode),
		.ovl_state(core_ovl_state),
		.z2_fast_mb(4'd8),
		.z2_slot_mode(1'b1),
		.z2_slot_mask(core_z2_slot_mask),
		.local_rom_en(1'b0),
		.cacr_i(cacr_val),
		.caar_i(caar_val),
		.icache_clear_all(icache_clear_all),
		.icache_clear_entry(icache_clear_entry),
		.dcache_clear_all(dcache_clear_all),
		.dcache_clear_entry(dcache_clear_entry),
		.cpu_req_valid(cpu_req_valid),
		.cpu_req_ready(cpu_req_ready),
		.cpu_req_write(cpu_req_write),
		.cpu_req_rmw(cpu_req_rmw),
		.cpu_req_size(cpu_req_size),
		.cpu_req_addr(cpu_req_addr),
		.cpu_req_wdata(cpu_req_wdata),
		.cpu_req_fc(cpu_req_fc),
		.cpu_req_iack_level(cpu_req_iack_level),
		.cpu_resp_valid(cpu_resp_valid),
		.cpu_resp_rdata(cpu_resp_rdata),
		.cpu_resp_berr(cpu_resp_berr),
		.cpu_resp_tas_trap(cpu_resp_tas_trap),
		.cpu_resp_iack_vector(cpu_resp_iack_vector),
		.fast_req_valid(fast_req_valid),
		.fast_req_ready(fast_req_ready_cpu),
		.fast_req_write(fast_req_write),
		.fast_req_burst4(fast_req_burst4),
		.fast_req_addr(fast_req_addr),
		.fast_req_ben(fast_req_ben),
		.fast_req_wdata(fast_req_wdata),
		.fast_resp_valid(fast_q_valid),
		.fast_resp_rdata(fast_q[63:32]),
		.fast_resp_rdata_lo(fast_q[31:0]),
		.br_req_valid(br_req_valid),
		.br_req_ready(br_req_ready && !br_pending),
		.br_req_write(br_req_write),
		.br_req_rmw(br_req_rmw),
		.br_req_size(br_req_size),
		.br_req_addr(br_req_addr),
		.br_req_wdata(br_req_wdata),
		.br_req_fc(br_req_fc),
		.br_req_iack_level(br_req_iack_level),
		.br_resp_valid(reply_valid),
		.br_resp_rdata(reply_q[41:10]),
		.br_resp_berr(reply_q[9]),
		.br_resp_tas_trap(reply_q[8]),
		.br_resp_iack_vector(reply_q[7:0]),
		.local_active(cache_local_active),
		.ic_hit_cnt(ic_hit_cnt),
		.ic_miss_cnt(ic_miss_cnt),
		.dc_hit_cnt(dc_hit_cnt),
		.dc_miss_cnt(dc_miss_cnt),
		.smc_snoop_cnt(smc_snoop_cnt),
		.if_pc_i(p2_if_pc),
		.if_hit_consume_i(p2_if_consume),
		.if_w_hit_o(p2_if_w_hit),
		.if_l_hit_o(p2_if_l_hit),
		.if_word_o(p2_if_word),
		.if_long_o(p2_if_long),
		.dlb_fast_hit_o(p2_dlb_hit),
		.dlb_fast_rdata_o(p2_dlb_rdata),
		.if_set_nxt_i(p2_if_set_nxt),
		.req_set_nxt_i(p2_req_set_nxt),
		.req_valid_nxt_i(p2_req_valid_nxt)
	);
	cpu68ec030 u_cpu(
		.clk(core_clk),
		.cpu_reset_n(core_reset_n),
		.slave_reset_i(core_slave_reset),
		.compat_68000_frame(COMPAT_68000_ERR_FRAME),
		.cpu_ipl_level(core_cpu_ipl_level),
		.req_valid(cpu_req_valid),
		.req_ready(cpu_req_ready),
		.req_write(cpu_req_write),
		.req_rmw(cpu_req_rmw),
		.req_size(cpu_req_size),
		.req_addr(cpu_req_addr),
		.req_wdata(cpu_req_wdata),
		.req_fc(cpu_req_fc),
		.req_iack_level(cpu_req_iack_level),
		.resp_valid(cpu_resp_valid),
		.resp_rdata(cpu_resp_rdata),
		.resp_berr(cpu_resp_berr),
		.resp_tas_trap(cpu_resp_tas_trap),
		.resp_iack_vector(cpu_resp_iack_vector),
		.cpu_double_bus_fault(cpu_double_bus_fault),
		.cpu_reset_instr(cpu_reset_instr),
		.halted_o(cpu_halted),
		.cacr_o(cacr_val),
		.caar_o(caar_val),
		.icache_clear_all(icache_clear_all),
		.icache_clear_entry(icache_clear_entry),
		.dcache_clear_all(dcache_clear_all),
		.dcache_clear_entry(dcache_clear_entry),
		.if_pc_o(p2_if_pc),
		.if_w_hit_i(p2_if_w_hit),
		.if_l_hit_i(p2_if_l_hit),
		.if_word_i(p2_if_word),
		.if_long_i(p2_if_long),
		.if_hit_consume_o(p2_if_consume),
		.if_hit_pc_o(p2_if_hit_pc),
		.dlb_fast_hit_i(p2_dlb_hit),
		.dlb_fast_rdata_i(p2_dlb_rdata),
		.if_set_nxt_o(p2_if_set_nxt),
		.req_set_nxt_o(p2_req_set_nxt),
		.req_valid_nxt_o(p2_req_valid_nxt)
	);
	wire unused_status = &{1'b0, sdram_refresh_cnt, resp_space, resp_cacheable_i, resp_cacheable_d, resp_serialized, bus_granted, rom_req_valid, rom_req_addr, br_fast_req_valid, br_fast_req_write, br_fast_req_addr, br_fast_req_ben, br_fast_req_wdata, fm_configured, tm_configured, sd_configured, tm_base, sd_base, cpu_halted, ic_hit_cnt, ic_miss_cnt, dc_hit_cnt, dc_miss_cnt, smc_snoop_cnt, hb_lock, hb_phase_err, hb_ratio};
	reg [21:0] fault_blink_cnt = 22'd0;
	always @(posedge bus_clk)
		if (!ext_por_n)
			fault_blink_cnt <= 22'd0;
		else
			fault_blink_cnt <= fault_blink_cnt + 22'd1;
	always @(*)
		if (!sdram_init_done || passive_mode)
			led = 1'b0;
		else if (core_halted)
			led = fault_blink_cnt[21];
		else
			led = hb_led;
endmodule
