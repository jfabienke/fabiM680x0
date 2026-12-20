# Reproducible bare-metal 68030 & host-reference benchmark builds for fabiM680x0.
#
# Targets:
#   make host          Build and verify host reference binaries (uses host C compiler)
#   make m68k          Cross-compile all 7 bare-metal 68030 .elf/.bin images (requires m68k-elf-gcc)
#   make clean         Remove generated build outputs

HOST_CC      ?= cc
M68K_PREFIX  ?= m68k-elf-
M68K_GCC     ?= $(M68K_PREFIX)gcc
M68K_AS      ?= $(M68K_PREFIX)as
M68K_LD      ?= $(M68K_PREFIX)ld
M68K_OBJCOPY ?= $(M68K_PREFIX)objcopy
M68K_SIZE    ?= $(M68K_PREFIX)size

M68K_CFLAGS  ?= -m68030 -msoft-float -O2 -ffreestanding -fno-builtin -fno-pic -I.
BUILD        := build

HOST_PROGS   := dhrystone coremark raytracer crypto_lz4 forth
M68K_PROGS   := dhrystone coremark raytracer crypto_lz4 forth isa_cache_torture monitor_shell

.PHONY: all host host-check m68k clean

all: m68k

$(BUILD):
	mkdir -p $(BUILD)

# ---- Host reference builds (portable ANSI C reference digests) ----
host: $(BUILD) $(addprefix $(BUILD)/,$(addsuffix _host,$(HOST_PROGS)))

$(BUILD)/%_host: %.c runtime.h | $(BUILD)
	$(HOST_CC) -O2 -DHOST_REF -I. $< -o $@

host-check: host
	python3 check_host_digests.py $(HOST_PROGS)

M68K_LIBGCC  ?= $(shell $(M68K_GCC) -m68030 -msoft-float -print-libgcc-file-name 2>/dev/null)

# ---- Bare-metal 68030 cross-compiled payloads ($0800_0000 Fast RAM entry) ----
m68k: $(BUILD) $(addprefix $(BUILD)/,$(addsuffix .bin,$(M68K_PROGS)))

$(BUILD)/crt0.o: crt0.S | $(BUILD)
	$(M68K_AS) -m68030 $< -o $@

$(BUILD)/%.s: %.c runtime.h | $(BUILD)
	$(M68K_GCC) $(M68K_CFLAGS) -S $< -o $@

$(BUILD)/%.o: $(BUILD)/%.s | $(BUILD)
	$(M68K_AS) -m68030 $< -o $@

$(BUILD)/%.elf: $(BUILD)/crt0.o $(BUILD)/%.o link.ld
	$(M68K_LD) -T link.ld $(BUILD)/crt0.o $(BUILD)/$*.o $(M68K_LIBGCC) -o $@

$(BUILD)/%.bin: $(BUILD)/%.elf
	$(M68K_OBJCOPY) -O binary $< $@
	$(M68K_SIZE) $<

clean:
	rm -rf $(BUILD)
