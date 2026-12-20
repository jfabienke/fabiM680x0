# Top-level entrypoints for fabiM680x0.

.PHONY: help check docs test-gates sim lpf bench-host bench-m68k synth-ecp5 synth-u50c build-ecp5 clean

help:
	@echo "fabiM680x0 targets:"
	@echo "  make check        Run docs link check + build-gate unit tests + 9 RTL sims + host benchmarks"
	@echo "  make docs         Verify 0 broken Markdown relative links and 0 stale pre-RTL claims"
	@echo "  make test-gates   Run fail-closed toolchain/report unit & negative tests"
	@echo "  make sim          Run fail-closed runner tests + LPF check + all 9 RTL testbenches"
	@echo "  make lpf          Validate Base64 Rev C 115-ball LPF constraints against top-level RTL"
	@echo "  make bench-host   Build and verify host reference benchmark digests against golden.json"
	@echo "  make bench-m68k   Cross-compile all 7 bare-metal 68030 binaries (requires m68k toolchain)"
	@echo "  make synth-ecp5   Synthesize fabim68k_top for Lattice ECP5-25F with Yosys"
	@echo "  make build-ecp5   Full fail-closed ECP5 flow (yosys -> nextpnr-ecp5 -> ecppack -> floorplan)"
	@echo "  make synth-u50c   Synthesize mxrt_personality for UltraScale+ and verify macro counts"
	@echo "  make clean        Remove build outputs"

check: docs test-gates sim bench-host

docs:
	python3 tools/check_docs.py

test-gates:
	python3 -m unittest discover -s toolchains -p "test_*.py" -v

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
	yosys -q -l build/ecp5/yosys.log -s toolchains/yosys-nextpnr/synth_ecp5.ys
	@test -s build/ecp5/fabim68k_top.json
	@grep -q "ABC: Networks are equivalent." build/ecp5/yosys.log

build-ecp5:
	bash toolchains/yosys-nextpnr/build_base64.sh

synth-u50c:
	mkdir -p build/u50c
	yosys -q -l build/u50c/yosys.log -s toolchains/fabifpga/synth_u50c.ys
	python3 toolchains/fabifpga/check_u50c_synth.py \
		--log build/u50c/yosys.log \
		--json-netlist build/u50c/mxrt_personality.json \
		--out-report build/u50c/synth_report.json

clean:
	$(MAKE) -C sim clean
	$(MAKE) -C benchmarks clean
	rm -rf build
