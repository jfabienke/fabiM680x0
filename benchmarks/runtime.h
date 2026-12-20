#ifndef FABIM68K_RUNTIME_H
#define FABIM68K_RUNTIME_H

#include <stdint.h>
#include <stddef.h>

#ifdef HOST_REF
#include <stdio.h>
#include <string.h>
static uint8_t host_out_buf[16384];
static uint8_t host_in_buf[8192];
static uint32_t host_in_size = 0;
static uint32_t host_fake_cyc = 1000;
static inline void mmio_timer_start(void) {}
static inline void mmio_timer_stop(void) {}
static inline void mmio_set_digest(uint32_t d) { printf("[HOST_DIGEST] 0x%08x\n", d); }
static inline uint32_t mmio_cycles(void) { return host_fake_cyc += 17; }
static inline uint32_t mmio_ic_hit(void) { return 0; }
static inline uint32_t mmio_dc_hit(void) { return 0; }
static inline uint32_t mmio_ic_miss(void) { return 0; }
static inline uint32_t mmio_dc_miss(void) { return 0; }
static inline uint32_t mmio_smc(void) { return 0; }
static inline uint8_t *shared_out_buf(void) { return host_out_buf; }
static inline uint32_t host_in_len(void) { return host_in_size; }
static inline const uint8_t *host_in_data(void) { return host_in_buf; }
static inline void con_putc(char c) { putchar(c); }
#else
#define MMIO_VERDICT   (*(volatile uint32_t *)0x00F00000u)
#define MMIO_DIGEST    (*(volatile uint32_t *)0x00F00004u)
#define MMIO_TIMER_CTL (*(volatile uint32_t *)0x00F00008u)
#define MMIO_CYC_FREE  (*(volatile uint32_t *)0x00F0000Cu)
#define MMIO_BOOT_MODE (*(volatile uint32_t *)0x00F00010u)
#define MMIO_IC_HIT    (*(volatile uint32_t *)0x00F00014u)
#define MMIO_DC_HIT    (*(volatile uint32_t *)0x00F00018u)
#define MMIO_IC_MISS   (*(volatile uint32_t *)0x00F0001Cu)
#define MMIO_DC_MISS   (*(volatile uint32_t *)0x00F00020u)
#define MMIO_SMC       (*(volatile uint32_t *)0x00F00024u)

#define SHARED_OUT_ADDR  0x08018000u
#define HOST_IN_ADDR     0x0801C000u
#define CONSOLE_LEN_ADDR 0x0801E000u
#define CONSOLE_BUF_ADDR 0x0801E004u
#define CONSOLE_MAX_LEN  8180u

static inline void mmio_timer_start(void) { MMIO_TIMER_CTL = 1u; }
static inline void mmio_timer_stop(void)  { MMIO_TIMER_CTL = 2u; }
static inline void mmio_set_digest(uint32_t d) { MMIO_DIGEST = d; }
static inline uint32_t mmio_cycles(void)  { return MMIO_CYC_FREE; }
static inline uint32_t mmio_ic_hit(void)  { return MMIO_IC_HIT; }
static inline uint32_t mmio_dc_hit(void)  { return MMIO_DC_HIT; }
static inline uint32_t mmio_ic_miss(void) { return MMIO_IC_MISS; }
static inline uint32_t mmio_dc_miss(void) { return MMIO_DC_MISS; }
static inline uint32_t mmio_smc(void)     { return MMIO_SMC; }
static inline uint8_t *shared_out_buf(void) { return (uint8_t *)SHARED_OUT_ADDR; }
static inline uint32_t host_in_len(void) { return *(volatile uint32_t *)HOST_IN_ADDR; }
static inline const uint8_t *host_in_data(void) { return (const uint8_t *)(HOST_IN_ADDR + 4u); }

static inline void con_putc(char c) {
    volatile uint32_t *lp = (volatile uint32_t *)CONSOLE_LEN_ADDR;
    uint32_t n = *lp;
    if (n < CONSOLE_MAX_LEN) {
        ((volatile uint8_t *)CONSOLE_BUF_ADDR)[n] = (uint8_t)c;
        *lp = n + 1u;
    }
}

void *memcpy(void *dst, const void *src, size_t n) {
    uint8_t *d = (uint8_t *)dst;
    const uint8_t *s = (const uint8_t *)src;
    while (n--) *d++ = *s++;
    return dst;
}
void *memset(void *dst, int c, size_t n) {
    uint8_t *d = (uint8_t *)dst;
    while (n--) *d++ = (uint8_t)c;
    return dst;
}
int memcmp(const void *a, const void *b, size_t n) {
    const uint8_t *p = (const uint8_t *)a, *q = (const uint8_t *)b;
    while (n--) {
        if (*p != *q) return (int)*p - (int)*q;
        p++; q++;
    }
    return 0;
}
size_t strlen(const char *s) {
    size_t n = 0;
    while (s[n]) n++;
    return n;
}
char *strcpy(char *dst, const char *src) {
    char *r = dst;
    while ((*dst++ = *src++) != 0) {}
    return r;
}
int strcmp(const char *a, const char *b) {
    while (*a && (*a == *b)) { a++; b++; }
    return (int)(uint8_t)*a - (int)(uint8_t)*b;
}
#endif

static inline void con_puts(const char *s) {
    while (*s) con_putc(*s++);
}

static inline void con_putu(uint32_t v) {
    char buf[12];
    int i = 0;
    if (v == 0) { con_putc('0'); return; }
    while (v > 0) { buf[i++] = (char)('0' + (v % 10u)); v /= 10u; }
    while (i > 0) con_putc(buf[--i]);
}

static inline void con_puti(int32_t v) {
    if (v < 0) { con_putc('-'); con_putu((uint32_t)(-v)); }
    else con_putu((uint32_t)v);
}

static inline void con_puthex(uint32_t v, int digits) {
    static const char hex[] = "0123456789abcdef";
    for (int i = digits - 1; i >= 0; i--) {
        con_putc(hex[(v >> (i * 4)) & 0xFu]);
    }
}

static inline uint32_t sw_crc32(const uint8_t *data, size_t len) {
    uint32_t c = 0xFFFFFFFFu;
    for (size_t i = 0; i < len; i++) {
        c ^= data[i];
        for (int b = 0; b < 8; b++) {
            c = (c & 1u) ? ((c >> 1) ^ 0xEDB88320u) : (c >> 1);
        }
    }
    return ~c;
}

#endif
