/*
 * Category 3b: Bare-Metal 68EC030 Monitor & Mini-OS Shell running on fabim68k.
 * Reads newline-delimited commands from host input buffer ($0801_C000) and executes:
 *   info                  - prints CPU persona, CACR, VBR, live cycle & cache counters
 *   poke <addr> <val32>   - writes 32-bit word to memory
 *   peek <addr>           - reads 32-bit word from memory
 *   hexdump <addr> <len>  - hex+ASCII dump of Fast RAM / Chip RAM / ROM
 *   crc <addr> <len>      - computes IEEE CRC-32 of memory range
 *   runcode <addr>        - executes live 68k machine code at <addr> (returns D0)
 *   sieve <n>             - runs Sieve of Eratosthenes up to n and reports cycles
 */
#include "runtime.h"

static uint32_t parse_hex(const char *s) {
    if (s[0] == '0' && (s[1] == 'x' || s[1] == 'X')) s += 2;
    else if (s[0] == '$') s += 1;
    uint32_t v = 0;
    while (*s) {
        char c = *s++;
        if (c >= '0' && c <= '9') v = (v << 4) | (uint32_t)(c - '0');
        else if (c >= 'a' && c <= 'f') v = (v << 4) | (uint32_t)(c - 'a' + 10);
        else if (c >= 'A' && c <= 'F') v = (v << 4) | (uint32_t)(c - 'A' + 10);
        else break;
    }
    return v;
}

static uint32_t parse_dec(const char *s) {
    uint32_t v = 0;
    while (*s >= '0' && *s <= '9') { v = v * 10u + (uint32_t)(*s - '0'); s++; }
    return v;
}

static uint8_t sieve_flags[4096];

static uint32_t run_sieve(uint32_t limit) {
    if (limit >= sizeof(sieve_flags)) limit = sizeof(sieve_flags) - 1u;
    memset(sieve_flags, 1, limit + 1u);
    sieve_flags[0] = 0;
    sieve_flags[1] = 0;
    for (uint32_t p = 2; p * p <= limit; p++) {
        if (sieve_flags[p]) {
            for (uint32_t m = p * p; m <= limit; m += p) sieve_flags[m] = 0;
        }
    }
    uint32_t cnt = 0;
    for (uint32_t i = 2; i <= limit; i++) if (sieve_flags[i]) cnt++;
    return cnt;
}

static void exec_line(char *line, uint32_t *session_hash) {
    char *argv[4] = {0, 0, 0, 0};
    int argc = 0;
    char *p = line;
    while (*p && argc < 4) {
        while (*p == ' ' || *p == '\t') p++;
        if (!*p || *p == '#') break;
        argv[argc++] = p;
        while (*p && *p != ' ' && *p != '\t') p++;
        if (*p) *p++ = 0;
    }
    if (argc == 0) return;

    con_puts("68030> ");
    for (int i = 0; i < argc; i++) {
        if (i) con_putc(' ');
        con_puts(argv[i]);
    }
    con_putc('\n');

    if (strcmp(argv[0], "info") == 0) {
        uint32_t cacr = 0, vbr = 0;
#ifndef HOST_REF
        __asm__ volatile ("movec %%cacr, %0\n\tmovec %%vbr, %1" : "=d"(cacr), "=d"(vbr));
#endif
        con_puts("  CPU=fabim68k 68EC030 (8KB I$/D$) CACR=0x"); con_puthex(cacr, 8);
        con_puts(" VBR=0x"); con_puthex(vbr, 8);
        con_puts(" CYC="); con_putu(mmio_cycles());
        con_puts(" IC_HIT="); con_putu(mmio_ic_hit());
        con_puts(" DC_HIT="); con_putu(mmio_dc_hit());
        con_putc('\n');
        *session_hash ^= (cacr ^ vbr);
    } else if (strcmp(argv[0], "poke") == 0 && argc >= 3) {
        uint32_t addr = parse_hex(argv[1]);
        uint32_t val  = parse_hex(argv[2]);
#ifndef HOST_REF
        *(volatile uint32_t *)(uintptr_t)addr = val;
#endif
        con_puts("  [0x"); con_puthex(addr, 8); con_puts("] <- 0x"); con_puthex(val, 8); con_putc('\n');
        *session_hash = (*session_hash * 33u) ^ val;
    } else if (strcmp(argv[0], "peek") == 0 && argc >= 2) {
        uint32_t addr = parse_hex(argv[1]);
        uint32_t val = 0;
#ifndef HOST_REF
        val = *(volatile uint32_t *)(uintptr_t)addr;
#endif
        con_puts("  [0x"); con_puthex(addr, 8); con_puts("] == 0x"); con_puthex(val, 8); con_putc('\n');
        *session_hash = (*session_hash * 33u) ^ val;
    } else if (strcmp(argv[0], "hexdump") == 0 && argc >= 3) {
        uint32_t addr = parse_hex(argv[1]);
        uint32_t len  = parse_dec(argv[2]);
        if (len > 64) len = 64;
        for (uint32_t off = 0; off < len; off += 16) {
            con_puts("  "); con_puthex(addr + off, 8); con_puts(": ");
            for (uint32_t j = 0; j < 16 && off + j < len; j++) {
                uint8_t b = 0;
#ifndef HOST_REF
                b = *(volatile uint8_t *)(uintptr_t)(addr + off + j);
#endif
                con_puthex(b, 2); con_putc(' ');
                *session_hash = (*session_hash * 31u) ^ b;
            }
            con_putc('\n');
        }
    } else if (strcmp(argv[0], "crc") == 0 && argc >= 3) {
        uint32_t addr = parse_hex(argv[1]);
        uint32_t len  = parse_dec(argv[2]);
        uint32_t c = 0;
#ifndef HOST_REF
        c = sw_crc32((const uint8_t *)(uintptr_t)addr, len);
#endif
        con_puts("  CRC32(0x"); con_puthex(addr, 8); con_puts(", ");
        con_putu(len); con_puts(") = 0x"); con_puthex(c, 8); con_putc('\n');
        *session_hash ^= c;
    } else if (strcmp(argv[0], "runcode") == 0 && argc >= 2) {
        uint32_t addr = parse_hex(argv[1]);
        uint32_t ret = 0;
#ifndef HOST_REF
        uint32_t (*fn)(void) = (uint32_t (*)(void))(uintptr_t)addr;
        ret = fn();
#endif
        con_puts("  JSR 0x"); con_puthex(addr, 8); con_puts(" -> D0=0x"); con_puthex(ret, 8); con_putc('\n');
        *session_hash = (*session_hash * 33u) ^ ret;
    } else if (strcmp(argv[0], "sieve") == 0 && argc >= 2) {
        uint32_t lim = parse_dec(argv[1]);
        uint32_t t0 = mmio_cycles();
        uint32_t cnt = run_sieve(lim);
        uint32_t dt = mmio_cycles() - t0;
        con_puts("  Primes <= "); con_putu(lim); con_puts(": "); con_putu(cnt);
        con_puts(" ("); con_putu(dt); con_puts(" cyc)\n");
        *session_hash = (*session_hash * 33u) ^ cnt;
    } else {
        con_puts("  unknown cmd\n");
    }
}

static const char DEFAULT_SESSION[] =
    "info\n"
    "poke 0x08019000 0x203C1337\n"
    "poke 0x08019004 0xBEEF4E75\n"
    "hexdump 0x08019000 16\n"
    "runcode 0x08019000\n"
    "poke 0x08019000 0x203C6803\n"
    "poke 0x08019004 0x00004E75\n"
    "runcode 0x08019000\n"
    "crc 0x00000000 256\n"
    "sieve 4000\n"
    "info\n";

uint32_t main(void) {
    char buf[4096];
    uint32_t ilen = host_in_len();
    if (ilen > 0 && ilen < sizeof(buf) - 1) {
        memcpy(buf, host_in_data(), ilen);
        buf[ilen] = 0;
    } else {
        strcpy(buf, DEFAULT_SESSION);
    }

    uint32_t hash = 0x68030001u;
    con_puts("=== fabim68k 68EC030 Bare-Metal Monitor Shell ===\n");
    mmio_timer_start();
    char *p = buf;
    while (*p) {
        char *nl = p;
        while (*nl && *nl != '\n' && *nl != '\r') nl++;
        char saved = *nl;
        *nl = 0;
        exec_line(p, &hash);
        if (!saved) break;
        p = nl + 1;
        while (*p == '\n' || *p == '\r') p++;
    }
    mmio_timer_stop();
    con_puts("Session hash: 0x"); con_puthex(hash, 8); con_putc('\n');
    mmio_set_digest(hash);
    return hash;
}
