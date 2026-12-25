// High-speed Verilator differential test runner for SingleStepTests/680x0 (m68k)
// Reads binary test packets on stdin, executes each single instruction on cpu68ec030
// via a clean architectural 68k setup stub + RTE, and checks all registers, SR, PC, and RAM.
#include "Vtb_sst_top.h"
#include "verilated.h"
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

static constexpr uint32_t RAM_SIZE = 16u * 1024u * 1024u; // 24-bit address space
static constexpr uint32_t STUB_PC  = 0x00FF0000u;
static constexpr uint32_t STUB_REG = 0x00FF0100u;
static constexpr uint32_t STUB_SSP = 0x00FFFE00u;

static uint8_t ram[RAM_SIZE];
static uint8_t stub_mem[512];

static inline void put_be16(uint8_t* p, uint16_t v) {
    p[0] = uint8_t(v >> 8);
    p[1] = uint8_t(v & 0xFF);
}
static inline void put_be32(uint8_t* p, uint32_t v) {
    p[0] = uint8_t(v >> 24);
    p[1] = uint8_t((v >> 16) & 0xFF);
    p[2] = uint8_t((v >> 8) & 0xFF);
    p[3] = uint8_t(v & 0xFF);
}

static bool read_exact(void* dst, size_t n) {
    return fread(dst, 1, n, stdin) == n;
}

struct TestState {
    uint32_t d[8];
    uint32_t a[7];
    uint32_t usp, ssp, pc;
    uint16_t sr;
    std::vector<std::pair<uint32_t, uint8_t>> mem;
};

static bool read_state(TestState& s) {
    if (!read_exact(s.d, sizeof(s.d))) return false;
    if (!read_exact(s.a, sizeof(s.a))) return false;
    if (!read_exact(&s.usp, 4)) return false;
    if (!read_exact(&s.ssp, 4)) return false;
    if (!read_exact(&s.pc, 4)) return false;
    if (!read_exact(&s.sr, 2)) return false;
    uint32_t nmem = 0;
    if (!read_exact(&nmem, 4)) return false;
    s.mem.resize(nmem);
    for (uint32_t i = 0; i < nmem; ++i) {
        uint32_t addr = 0;
        uint8_t val = 0;
        if (!read_exact(&addr, 4) || !read_exact(&val, 1)) return false;
        s.mem[i] = {addr & 0x00FFFFFFu, val};
    }
    return true;
}

static uint32_t mem_read(const uint8_t* base, uint32_t off, uint8_t sz, uint32_t mask) {
    if (sz == 0) {
        return base[off & mask];
    } else if (sz == 1) {
        return (uint32_t(base[off & mask]) << 8) | uint32_t(base[(off + 1) & mask]);
    } else {
        return (uint32_t(base[off & mask]) << 24) |
               (uint32_t(base[(off + 1) & mask]) << 16) |
               (uint32_t(base[(off + 2) & mask]) << 8) |
               uint32_t(base[(off + 3) & mask]);
    }
}

static void mem_write(uint8_t* base, uint32_t off, uint8_t sz, uint32_t val, uint32_t mask) {
    if (sz == 0) {
        base[off & mask] = uint8_t(val & 0xFF);
    } else if (sz == 1) {
        base[off & mask] = uint8_t((val >> 8) & 0xFF);
        base[(off + 1) & mask] = uint8_t(val & 0xFF);
    } else {
        base[off & mask] = uint8_t((val >> 24) & 0xFF);
        base[(off + 1) & mask] = uint8_t((val >> 16) & 0xFF);
        base[(off + 2) & mask] = uint8_t((val >> 8) & 0xFF);
        base[(off + 3) & mask] = uint8_t(val & 0xFF);
    }
}

static void build_stub(const TestState& init) {
    memset(stub_mem, 0, sizeof(stub_mem));
    // Register table at STUB_REG (offset 0x100): D0..D7, A0..A6
    for (int i = 0; i < 8; ++i) put_be32(stub_mem + 0x100 + i * 4, init.d[i]);
    for (int i = 0; i < 7; ++i) put_be32(stub_mem + 0x120 + i * 4, init.a[i]);

    // Code at STUB_PC (offset 0x000):
    uint8_t* p = stub_mem;
    // MOVEM.L (STUB_REG).L, D0-D7/A0-A6  -> 4CF9 7FFF 00FF0100
    put_be16(p, 0x4CF9); p += 2;
    put_be16(p, 0x7FFF); p += 2;
    put_be32(p, STUB_REG); p += 4;
    // MOVEA.L #init.usp, A7 -> 2E7C <usp>
    put_be16(p, 0x2E7C); p += 2;
    put_be32(p, init.usp); p += 4;
    // MOVE.L A7, USP -> 4E67
    put_be16(p, 0x4E67); p += 2;
    // MOVEA.L #init.ssp, A7 -> 2E7C <ssp>
    put_be16(p, 0x2E7C); p += 2;
    put_be32(p, init.ssp); p += 4;
    // MOVE.W #0x0000, -(A7) -> 3F3C 0000 (68030 8-byte Format $0 RTE frame: SR@0, PC@2, FMT@6)
    put_be16(p, 0x3F3C); p += 2;
    put_be16(p, 0x0000); p += 2;
    // MOVE.L #init.pc, -(A7) -> 2F3C <pc>
    put_be16(p, 0x2F3C); p += 2;
    put_be32(p, init.pc); p += 4;
    // MOVE.W #(init.sr & 0xA71F), -(A7) -> clear 68030-only M(12)/T0(14) bits for 68000 tests
    put_be16(p, 0x3F3C); p += 2;
    put_be16(p, init.sr & 0xA71Fu); p += 2;
    // RTE -> 4E73
    put_be16(p, 0x4E73); p += 2;
}

static inline void tick(Vtb_sst_top* top) {
    top->clk = 0;
    top->eval();
    top->clk = 1;
    top->eval();
}

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    auto* top = new Vtb_sst_top;
    top->compat_68000_frame = 1;
    top->req_ready = 1;
    top->resp_valid = 0;
    top->resp_rdata = 0;
    top->resp_berr = 0;
    top->resp_tas_trap = 0;

    uint32_t max_print_fails = 5;
    if (argc > 1) max_print_fails = uint32_t(atoi(argv[1]));

    uint64_t total = 0, passed = 0, failed = 0, timeouts = 0;
    uint32_t name_len = 0;
    std::vector<uint32_t> touched_addrs;
    touched_addrs.reserve(1024);

    while (read_exact(&name_len, 4)) {
        std::string name(name_len, '\0');
        if (name_len > 0 && !read_exact(&name[0], name_len)) break;
        TestState init, fin;
        if (!read_state(init) || !read_state(fin)) break;
        ++total;

        // Load test RAM (clear only previously touched addresses)
        for (uint32_t a : touched_addrs) ram[a] = 0;
        touched_addrs.clear();
        for (auto [a, v] : init.mem) {
            ram[a] = v;
            touched_addrs.push_back(a);
        }
        // Save the 8 bytes below init.ssp that the stub's 68030 Format-$0 RTE push temporarily touches
        uint8_t saved_stk[8];
        for (int i = 0; i < 8; ++i) saved_stk[i] = ram[(init.ssp - 8 + i) & 0x00FFFFFFu];

        build_stub(init);

        // Reset CPU (3 cycles)
        top->cpu_reset_n = 0;
        top->req_ready = 1;
        top->resp_valid = 0;
        for (int i = 0; i < 3; ++i) tick(top);
        top->cpu_reset_n = 1;

        bool in_stub = true;
        bool started_instr = false;
        bool done_instr = false;
        int decode_entries = 0;
        uint8_t prev_state = 0;
        uint32_t last_prog_addr = init.pc & 0x00FFFFFFu;
        bool resp_pending = false;
        uint32_t resp_data = 0;

        // Step until stub finishes RTE and the single target instruction retires
        for (int cyc = 0; cyc < 500; ++cyc) {
            top->resp_valid = resp_pending ? 1 : 0;
            top->resp_rdata = resp_data;
            resp_pending = false;

            top->clk = 0;
            top->eval();

            // Detect entry to target instruction: first instruction fetch at init.pc!
            if (in_stub && top->req_valid && !top->req_write &&
                (top->req_fc == 2 || top->req_fc == 6) &&
                (top->req_addr & 0x00FFFFFFu) == (init.pc & 0x00FFFFFFu)) {
                // Restore the 8 bytes below init.ssp that stub pushed/popped
                for (int i = 0; i < 8; ++i) ram[(init.ssp - 8 + i) & 0x00FFFFFFu] = saved_stk[i];
                in_stub = false;
                started_instr = true;
                decode_entries = 0;
                prev_state = top->obs_state;
            } else if (started_instr) {
                if (top->obs_state == 4 && prev_state != 4) {
                    ++decode_entries;
                    if (decode_entries >= 2) {
                        // Target instruction retired and next opcode has entered S_DECODE!
                        // Do NOT tick further (rf_obs already forwards any pending RF write).
                        done_instr = true;
                        break;
                    }
                }
                if (top->obs_halted || top->obs_dbf) {
                    done_instr = true;
                    break;
                }
                prev_state = top->obs_state;
            }

            // Handle bus request (1-cycle response)
            if (top->req_valid && top->req_ready) {
                uint32_t addr = top->req_addr & 0x00FFFFFFu;
                uint8_t sz = top->req_size;
                if (!in_stub && !top->req_write && (top->req_fc == 2 || top->req_fc == 6)) {
                    last_prog_addr = addr;
                }
                if (top->req_write) {
                    if (!in_stub) {
                        for (int b = 0; b < (sz == 0 ? 1 : sz == 1 ? 2 : 4); ++b)
                            touched_addrs.push_back((addr + b) & 0x00FFFFFFu);
                    }
                    mem_write(ram, addr, sz, top->req_wdata, 0x00FFFFFFu);
                    resp_pending = true;
                    resp_data = 0;
                } else {
                    if (in_stub && addr < 8) {
                        uint8_t vec[8];
                        put_be32(vec, STUB_SSP);
                        put_be32(vec + 4, STUB_PC);
                        resp_data = mem_read(vec, addr, sz, 7);
                    } else if (in_stub && addr >= STUB_PC && addr < STUB_PC + sizeof(stub_mem)) {
                        resp_data = mem_read(stub_mem, addr - STUB_PC, sz, 511);
                    } else {
                        resp_data = mem_read(ram, addr, sz, 0x00FFFFFFu);
                    }
                    resp_pending = true;
                }
            }

            top->clk = 1;
            top->eval();
        }

        if (!done_instr) {
            ++timeouts;
            ++failed;
            if (failed <= max_print_fails) {
                printf("TIMEOUT: %s (in_stub=%d state=%u pc=%08x)\n",
                       name.c_str(), int(in_stub), top->obs_state, top->obs_pc);
            }
            continue;
        }

        uint32_t got_d[8] = {top->obs_d0, top->obs_d1, top->obs_d2, top->obs_d3,
                             top->obs_d4, top->obs_d5, top->obs_d6, top->obs_d7};
        uint32_t got_a[7] = {top->obs_a0, top->obs_a1, top->obs_a2, top->obs_a3,
                             top->obs_a4, top->obs_a5, top->obs_a6};
        uint32_t got_pc  = (decode_entries >= 2) ? last_prog_addr : (top->obs_pc & 0x00FFFFFFu);
        uint16_t got_sr  = top->obs_sr & 0xA71Fu; // 68000 architectural SR bits
        uint16_t exp_sr  = fin.sr & 0xA71Fu;
        uint32_t got_usp = top->obs_usp;
        uint32_t got_ssp = top->obs_isp;

        std::string diffs;
        char buf[128];
        for (int i = 0; i < 8; ++i) {
            if (got_d[i] != fin.d[i]) {
                snprintf(buf, sizeof(buf), " D%d=%08x/%08x", i, got_d[i], fin.d[i]);
                diffs += buf;
            }
        }
        for (int i = 0; i < 7; ++i) {
            if (got_a[i] != fin.a[i]) {
                snprintf(buf, sizeof(buf), " A%d=%08x/%08x", i, got_a[i], fin.a[i]);
                diffs += buf;
            }
        }
        if (got_usp != fin.usp) {
            snprintf(buf, sizeof(buf), " USP=%08x/%08x", got_usp, fin.usp);
            diffs += buf;
        }
        if (got_ssp != fin.ssp) {
            snprintf(buf, sizeof(buf), " SSP=%08x/%08x", got_ssp, fin.ssp);
            diffs += buf;
        }
        if (got_sr != exp_sr) {
            snprintf(buf, sizeof(buf), " SR=%04x/%04x", got_sr, exp_sr);
            diffs += buf;
        }
        if (got_pc != (fin.pc & 0x00FFFFFFu)) {
            snprintf(buf, sizeof(buf), " PC=%06x/%06x", got_pc, fin.pc & 0x00FFFFFFu);
            diffs += buf;
        }
        int mem_err = 0;
        for (auto [a, exp_v] : fin.mem) {
            if (ram[a] != exp_v) {
                if (mem_err < 3) {
                    snprintf(buf, sizeof(buf), " [%06x]=%02x/%02x", a, ram[a], exp_v);
                    diffs += buf;
                }
                ++mem_err;
            }
        }

        if (diffs.empty()) {
            ++passed;
        } else {
            ++failed;
            if (failed <= max_print_fails) {
                printf("FAIL: %s ->%s\n", name.c_str(), diffs.c_str());
            }
        }
    }

    printf("SUMMARY total=%llu passed=%llu failed=%llu timeouts=%llu\n",
           (unsigned long long)total, (unsigned long long)passed,
           (unsigned long long)failed, (unsigned long long)timeouts);
    delete top;
    return failed == 0 ? 0 : 1;
}
