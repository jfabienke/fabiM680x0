# Standalone fabiM680x0 simulation suite (Icarus Verilog + Python 3).
# Every testbench uses $fatal(1, ...) on error AND runs through sim/run_sim.py
# so failures always propagate non-zero exit codes.

ROOT     := ..
BUILD    := build
IVERILOG ?= iverilog
VVP      ?= vvp
PYTHON   ?= python3
RUNNER   := $(PYTHON) run_sim.py --vvp $(VVP)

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

.PHONY: all check runner-tests lpf heartbeat bridge step3 zorro2 cpu step4 step5 step4-div3 step5-div3 cache-races u50c-boot clean

all: check

check: runner-tests lpf heartbeat bridge step3 zorro2 cpu step4 step5 step4-div3 step5-div3 cache-races u50c-boot

$(BUILD):
	mkdir -p $(BUILD)

runner-tests:
	$(PYTHON) -m unittest discover -s . -p "test_*.py" -v

lpf:
	$(PYTHON) $(ROOT)/constraints/check_lpf.py

heartbeat: $(BUILD)
	$(IVERILOG) -g2012 -Wno-timescale -s tb_clk_heartbeat -o $(BUILD)/tb_clk_heartbeat.vvp \
		$(ROOT)/platforms/base64/clk_heartbeat.v tb_clk_heartbeat.sv
	$(RUNNER) --suite tb_clk_heartbeat $(BUILD)/tb_clk_heartbeat.vvp

bridge: $(BUILD)
	$(IVERILOG) -g2012 -Wno-timescale -s tb_m68k_bus_bridge -o $(BUILD)/tb_m68k_bus_bridge.vvp \
		amiga_bus_pkg.sv $(ROOT)/rtl/memory/amiga_addr_decode.v $(ROOT)/platforms/base64/m68k_bus_bridge.v tb_m68k_bus_bridge.sv
	$(RUNNER) --suite tb_m68k_bus_bridge $(BUILD)/tb_m68k_bus_bridge.vvp

step3: $(BUILD)
	$(IVERILOG) -g2012 -Wno-timescale -s tb_step3_sdram_rom -o $(BUILD)/tb_step3_sdram_rom.vvp \
		amiga_bus_pkg.sv $(MEM_RTL) $(ROOT)/platforms/base64/m68k_bus_bridge.v \
		$(ROOT)/platforms/base64/step3_sdram_rom_bist.sv $(ROOT)/platforms/base64/step3_sdram_rom_top.sv \
		tb_step3_sdram_rom.sv
	$(RUNNER) --suite tb_step3_sdram_rom $(BUILD)/tb_step3_sdram_rom.vvp

zorro2: $(BUILD)
	$(IVERILOG) -g2012 -Wno-timescale -s tb_zorro2_autoconfig -o $(BUILD)/tb_zorro2_autoconfig.vvp \
		amiga_bus_pkg.sv $(ROOT)/rtl/memory/amiga_addr_decode.v $(ROOT)/platforms/base64/m68k_bus_bridge.v \
		$(ROOT)/platforms/base64/turbomem_diag_rom.v $(ROOT)/platforms/base64/spisd_periph.v \
		$(ROOT)/platforms/base64/zorro2_subsys.v tb_zorro2_autoconfig.sv
	$(RUNNER) --suite tb_zorro2_autoconfig $(BUILD)/tb_zorro2_autoconfig.vvp

cpu: $(BUILD)
	$(IVERILOG) -g2012 -Wno-timescale -s tb_cpu68ec030 -o $(BUILD)/tb_cpu68ec030.vvp \
		amiga_bus_pkg.sv $(ROOT)/rtl/memory/amiga_addr_decode.v $(CPU_RTL) tb_cpu68ec030.sv
	$(RUNNER) --suite tb_cpu68ec030 $(BUILD)/tb_cpu68ec030.vvp

step4: $(BUILD)
	$(IVERILOG) -g2012 -Wno-timescale -s tb_step4_boot -o $(BUILD)/tb_step4_boot.vvp \
		$(MEM_RTL) $(CPU_RTL) $(CACHE_RTL) $(BASE64_SHELL) sim_primitives.v tb_step4_boot.sv
	$(RUNNER) --suite tb_step4_boot --check-half $(BUILD)/tb_step4_boot.vvp

step5: $(BUILD)
	$(IVERILOG) -g2012 -Wno-timescale -s tb_step5_cache -o $(BUILD)/tb_step5_cache.vvp \
		$(MEM_RTL) $(CPU_RTL) $(CACHE_RTL) $(BASE64_SHELL) sim_primitives.v tb_step5_cache.sv
	$(RUNNER) --suite tb_step5_cache --check-half $(BUILD)/tb_step5_cache.vvp

step4-div3: $(BUILD)
	$(IVERILOG) -g2012 -Wno-timescale -P tb_step4_boot.CPU_DIV=3 -s tb_step4_boot -o $(BUILD)/tb_step4_boot_div3.vvp \
		$(MEM_RTL) $(CPU_RTL) $(CACHE_RTL) $(BASE64_SHELL) sim_primitives.v tb_step4_boot.sv
	$(RUNNER) --suite tb_step4_boot_div3 --check-half $(BUILD)/tb_step4_boot_div3.vvp

step5-div3: $(BUILD)
	$(IVERILOG) -g2012 -Wno-timescale -P tb_step5_cache.CPU_DIV=3 -s tb_step5_cache -o $(BUILD)/tb_step5_cache_div3.vvp \
		$(MEM_RTL) $(CPU_RTL) $(CACHE_RTL) $(BASE64_SHELL) sim_primitives.v tb_step5_cache.sv
	$(RUNNER) --suite tb_step5_cache_div3 --check-half $(BUILD)/tb_step5_cache_div3.vvp

cache-races: $(BUILD)
	$(IVERILOG) -g2012 -Wno-timescale -s tb_cache_races -o $(BUILD)/tb_cache_races.vvp \
		$(ROOT)/rtl/memory/amiga_addr_decode.v $(CACHE_RTL) tb_cache_races.v
	$(RUNNER) --suite tb_cache_races $(BUILD)/tb_cache_races.vvp

$(BUILD)/tb_u50c_boot.vvp: $(U50C_RTL) tb_u50c_boot.v | $(BUILD)
	$(IVERILOG) -g2012 -Wno-timescale -s tb_u50c_boot -o $@ $(U50C_RTL) tb_u50c_boot.v

u50c-boot: $(BUILD)/tb_u50c_boot.vvp
	$(RUNNER) --suite tb_u50c_boot --cwd $(ROOT) sim/$(BUILD)/tb_u50c_boot.vvp

clean:
	rm -rf $(BUILD)
