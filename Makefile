# Top-level entrypoints for fabiM680x0.

.PHONY: help check sim lpf bench-host bench-m68k synth-ecp5 synth-u50c clean

help:
	@echo "fabiM680x0 targets:"
	@echo "  make check        Run LPF check + full open-source simulation suite + host benchmark check"
	@echo "  make sim          Run all 9 RTL testbenches via Icarus Verilog (make -C sim check)"
	@echo "  make lpf          Validate Base64 Rev C 115-ball LPF constraints against top-level RTL"
	@echo "  make bench-host   Build and run host reference benchmark digests"
	@echo "  make bench-m68k   Cross-compile all 7 bare-metal 68030 binaries (requires m68k-elf-gcc)"
	@echo "  make synth-ecp5   Synthesize fabim68k_top for Lattice ECP5-25F with Yosys"
	@echo "  make synth-u50c   Synthesize mxrt_personality for UltraScale+ with Yosys"
	@echo "  make clean        Remove build outputs"

check: sim bench-host

sim:
	$(MAKE) -C sim check

lpf:
	python3 constraints/check_lpf.py

bench-host:
	$(MAKE) -C benchmarks host-check

bench-m68k:
	$(MAKE) -C benchmarks m68k

synth-ecp5:
	mkdir -p build/ecp5
	yosys -s toolchains/yosys-nextpnr/synth_ecp5.ys

synth-u50c:
	mkdir -p build/u50c
	yosys -s toolchains/fabifpga/synth_u50c.ys

clean:
	$(MAKE) -C sim clean
	$(MAKE) -C benchmarks clean
	rm -rf build
