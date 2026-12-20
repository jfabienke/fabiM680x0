# Standalone fabiM680x0 simulation suite (Icarus Verilog + Python 3).
# No proprietary vendor tools or external device databases required.

ROOT   := ..
BUILD  := build
IVERILOG ?= iverilog
VVP      ?= vvp
PYTHON   ?= python3

CPU_RTL := \
	$(ROOT)/rtl/cpu/cpu68ec030_alu.v \
	$(ROOT)/rtl/cpu/m68k_dsp_mul16.v \
	$(ROOT)/rtl/cpu/cpu68ec030_muldiv.v \
	$(ROOT)/rtl/cpu/m68k_regfile_ebr.v \
	$(ROOT)/rtl/cpu/m68k_decode_rom.v \
	$(ROOT)/rtl/cpu/cpu68ec030.v

CACHE_RTL := $(ROOT)/rtl/cache/m68k_cache_subsys.v

MEM_RTL := \
	$(ROOT)/rtl/memory/amiga_addr_decode.v \
	$(ROOT)/rtl/memory/sdram_ctrl.v

BASE64_SHELL := \
	$(ROOT)/platforms/base64/clk_heartbeat.v \
	$(ROOT)/platforms/base64/turbomem_diag_rom.v \
	$(ROOT)/platforms/base64/spisd_periph.v \
	$(ROOT)/platforms/base64/zorro2_subsys.v \
	$(ROOT)/platforms/base64/m68k_bus_bridge.v \
	$(ROOT)/platforms/base64/fabim68k_top.v

U50C_RTL := \
	$(ROOT)/rtl/memory/amiga_addr_decode.v \
	$(CPU_RTL) \
	$(CACHE_RTL) \
	$(ROOT)/rtl/memory/m68k_fastram_uram128k.v \
	$(ROOT)/platforms/u50c/fabim68k_u50_sys.v \
	$(ROOT)/platforms/u50c/mxrt_personality.v

.PHONY: all check lpf heartbeat bridge step3 zorro2 cpu step4 step5 cache-races u50c-boot clean

all: check

check: lpf heartbeat bridge step3 zorro2 cpu step4 step5 cache-races u50c-boot

$(BUILD):
	mkdir -p $(BUILD)

lpf:
	$(PYTHON) $(ROOT)/constraints/check_lpf.py

heartbeat: $(BUILD)
	$(IVERILOG) -g2012 -Wno-timescale -s tb_clk_heartbeat -o $(BUILD)/tb_clk_heartbeat.vvp \
		$(ROOT)/platforms/base64/clk_heartbeat.v tb_clk_heartbeat.sv
	$(VVP) $(BUILD)/tb_clk_heartbeat.vvp

bridge: $(BUILD)
	$(IVERILOG) -g2012 -Wno-timescale -s tb_m68k_bus_bridge -o $(BUILD)/tb_m68k_bus_bridge.vvp \
		amiga_bus_pkg.sv $(ROOT)/rtl/memory/amiga_addr_decode.v $(ROOT)/platforms/base64/m68k_bus_bridge.v tb_m68k_bus_bridge.sv
	$(VVP) $(BUILD)/tb_m68k_bus_bridge.vvp

step3: $(BUILD)
	$(IVERILOG) -g2012 -Wno-timescale -s tb_step3_sdram_rom -o $(BUILD)/tb_step3_sdram_rom.vvp \
		amiga_bus_pkg.sv $(MEM_RTL) $(ROOT)/platforms/base64/m68k_bus_bridge.v \
		$(ROOT)/platforms/base64/step3_sdram_rom_bist.sv $(ROOT)/platforms/base64/step3_sdram_rom_top.sv \
		tb_step3_sdram_rom.sv
	$(VVP) $(BUILD)/tb_step3_sdram_rom.vvp

zorro2: $(BUILD)
	$(IVERILOG) -g2012 -Wno-timescale -s tb_zorro2_autoconfig -o $(BUILD)/tb_zorro2_autoconfig.vvp \
		amiga_bus_pkg.sv $(ROOT)/rtl/memory/amiga_addr_decode.v $(ROOT)/platforms/base64/m68k_bus_bridge.v \
		$(ROOT)/platforms/base64/turbomem_diag_rom.v $(ROOT)/platforms/base64/spisd_periph.v \
		$(ROOT)/platforms/base64/zorro2_subsys.v tb_zorro2_autoconfig.sv
	$(VVP) $(BUILD)/tb_zorro2_autoconfig.vvp

cpu: $(BUILD)
	$(IVERILOG) -g2012 -Wno-timescale -s tb_cpu68ec030 -o $(BUILD)/tb_cpu68ec030.vvp \
		amiga_bus_pkg.sv $(ROOT)/rtl/memory/amiga_addr_decode.v $(CPU_RTL) tb_cpu68ec030.sv
	$(VVP) $(BUILD)/tb_cpu68ec030.vvp

step4: $(BUILD)
	$(IVERILOG) -g2012 -Wno-timescale -s tb_step4_boot -o $(BUILD)/tb_step4_boot.vvp \
		$(MEM_RTL) $(CPU_RTL) $(CACHE_RTL) $(BASE64_SHELL) sim_primitives.v tb_step4_boot.sv
	$(VVP) $(BUILD)/tb_step4_boot.vvp

step5: $(BUILD)
	$(IVERILOG) -g2012 -Wno-timescale -s tb_step5_cache -o $(BUILD)/tb_step5_cache.vvp \
		$(MEM_RTL) $(CPU_RTL) $(CACHE_RTL) $(BASE64_SHELL) sim_primitives.v tb_step5_cache.sv
	$(VVP) $(BUILD)/tb_step5_cache.vvp

cache-races: $(BUILD)
	$(IVERILOG) -g2012 -Wno-timescale -s tb_cache_races -o $(BUILD)/tb_cache_races.vvp \
		$(ROOT)/rtl/memory/amiga_addr_decode.v $(CACHE_RTL) tb_cache_races.v
	$(VVP) $(BUILD)/tb_cache_races.vvp

u50c-boot: $(BUILD)
	$(IVERILOG) -g2012 -Wno-timescale -s tb_u50c_boot -o $(BUILD)/tb_u50c_boot.vvp \
		$(U50C_RTL) tb_u50c_boot.v
	(cd $(ROOT) && $(VVP) sim/$(BUILD)/tb_u50c_boot.vvp)

clean:
	rm -rf $(BUILD)
