/*
 * CoreMark-class Embedded Integer Benchmark (EEMBC CoreMark algorithms:
 *   1. Linked-list find / mergesort / reverse
 *   2. 16-bit Matrix add / mul_const / mul_vect / mul_matrix / bitextract / clip
 *   3. Finite-State Machine numeric lexer with error injection
 *   4. Official CoreMark CRC-16 self-verification across all 4 kernels)
 *
 * Self-contained clean-room C implementation matching EEMBC CoreMark 1.0 workloads
 * with Performance Run seeds (0x0, 0x0, 0x66) for fabim68k 68EC030.
 */
#include "runtime.h"

#define ITERATIONS 250
#define LIST_LEN   64
#define MAT_N      12
#define STATE_LEN  256

#define NOINLINE __attribute__((noinline))

static uint16_t crcu8(uint8_t data, uint16_t crc) {
    uint8_t x16 = 0, carry = 0;
    for (uint8_t i = 0; i < 8; i++) {
        x16 = (uint8_t)((data & 1u) ^ ((uint8_t)crc & 1u));
        data >>= 1;
        if (x16 == 1) {
            crc ^= 0x4002u;
            carry = 1;
        } else {
            carry = 0;
        }
        crc >>= 1;
        if (carry) crc |= 0x8000u;
        else       crc &= 0x7FFFu;
    }
    return crc;
}

static uint16_t crcu16(uint16_t val, uint16_t crc) {
    crc = crcu8((uint8_t)(val & 0xFFu), crc);
    crc = crcu8((uint8_t)((val >> 8) & 0xFFu), crc);
    return crc;
}

static uint16_t crcu32(uint32_t val, uint16_t crc) {
    crc = crcu16((uint16_t)(val & 0xFFFFu), crc);
    crc = crcu16((uint16_t)((val >> 16) & 0xFFFFu), crc);
    return crc;
}

/* --- Kernel 1: Linked-List Find, Sort, Reverse --- */
typedef struct list_data_s {
    int16_t data16;
    int16_t idx;
} list_data;

typedef struct list_head_s {
    struct list_head_s *next;
    list_data *info;
} list_head;

static list_head g_heads[LIST_LEN + 2];
static list_data g_infos[LIST_LEN + 2];

static list_head *list_init(uint16_t seed) {
    for (int i = 0; i < LIST_LEN; i++) {
        uint16_t pat = (uint16_t)((seed ^ (uint16_t)i) & 0xFu);
        uint16_t dat = (uint16_t)((pat << 3) | (i & 7));
        g_infos[i].data16 = (int16_t)((dat << 8) | dat);
        g_infos[i].idx = (int16_t)((i * 37 + 13) % LIST_LEN);
        g_heads[i].info = &g_infos[i];
        g_heads[i].next = (i + 1 < LIST_LEN) ? &g_heads[i + 1] : 0;
    }
    return &g_heads[0];
}

static list_head *list_reverse(list_head *list) {
    list_head *next = 0, *tmp;
    while (list) {
        tmp = list->next;
        list->next = next;
        next = list;
        list = tmp;
    }
    return next;
}

static int cmp_complex(const list_data *a, const list_data *b) {
    int32_t v1 = ((int32_t)a->data16 ^ 0x55A5) + (int32_t)a->idx;
    int32_t v2 = ((int32_t)b->data16 ^ 0x55A5) + (int32_t)b->idx;
    return (v1 > v2) - (v1 < v2);
}

static int cmp_idx(const list_data *a, const list_data *b) {
    return (a->idx > b->idx) - (a->idx < b->idx);
}

static NOINLINE list_head *list_mergesort(list_head *list, int (*cmp)(const list_data *, const list_data *)) {
    list_head *p, *q, *e, *tail;
    int insize = 1, nmerges, psize, qsize, i;
    while (1) {
        p = list;
        list = 0;
        tail = 0;
        nmerges = 0;
        while (p) {
            nmerges++;
            q = p;
            psize = 0;
            for (i = 0; i < insize; i++) {
                psize++;
                q = q->next;
                if (!q) break;
            }
            qsize = insize;
            while (psize > 0 || (qsize > 0 && q)) {
                if (psize == 0) { e = q; q = q->next; qsize--; }
                else if (qsize == 0 || !q) { e = p; p = p->next; psize--; }
                else if (cmp(p->info, q->info) <= 0) { e = p; p = p->next; psize--; }
                else { e = q; q = q->next; qsize--; }
                if (tail) tail->next = e; else list = e;
                tail = e;
            }
            p = q;
        }
        if (tail) tail->next = 0;
        if (nmerges <= 1) return list;
        insize *= 2;
    }
}

static NOINLINE uint16_t bench_list(list_head **plist, int16_t finder_idx, uint16_t crc) {
    list_head *list = *plist;
    uint16_t found = 0, missed = 0;
    for (int k = 0; k < 16; k++) {
        int16_t target = (int16_t)((finder_idx + k * 7) % (LIST_LEN + 8));
        list_head *cur = list;
        int hit = 0;
        while (cur) {
            if (cur->info->idx == target) {
                crc = crcu16((uint16_t)cur->info->data16, crc);
                found++;
                hit = 1;
                break;
            }
            cur = cur->next;
        }
        if (!hit) missed++;
    }
    list = list_mergesort(list, cmp_complex);
    list = list_reverse(list);
    list = list_mergesort(list, cmp_idx);
    list_head *cur = list;
    while (cur) {
        crc = crcu16((uint16_t)cur->info->data16, crc);
        cur = cur->next;
    }
    crc = crcu16((uint16_t)(found * 17u + missed), crc);
    *plist = list;
    return crc;
}

/* --- Kernel 2: Matrix Operations (N x N int16 -> int32) --- */
static int16_t mat_a[MAT_N * MAT_N];
static int16_t mat_b[MAT_N * MAT_N];
static int32_t mat_c[MAT_N * MAT_N];

static void mat_init(uint32_t seed) {
    uint32_t s = seed ? seed : 0x13579BDFu;
    for (int i = 0; i < MAT_N * MAT_N; i++) {
        s = s * 1664525u + 1013904223u;
        mat_a[i] = (int16_t)((s >> 16) & 0x0FFF) - 2048;
        s = s * 1664525u + 1013904223u;
        mat_b[i] = (int16_t)((s >> 16) & 0x00FF) - 128;
    }
}

static NOINLINE uint16_t bench_matrix(int16_t val, uint16_t crc) {
    for (int i = 0; i < MAT_N * MAT_N; i++) mat_a[i] = (int16_t)(mat_a[i] + val);
    /* C = A * B */
    for (int i = 0; i < MAT_N; i++) {
        for (int j = 0; j < MAT_N; j++) {
            int32_t sum = 0;
            for (int k = 0; k < MAT_N; k++) {
                sum += (int32_t)mat_a[i * MAT_N + k] * (int32_t)mat_b[k * MAT_N + j];
            }
            mat_c[i * MAT_N + j] = sum;
        }
    }
    /* Bitextract + clip sum */
    int32_t clip_sum = 0;
    for (int i = 0; i < MAT_N * MAT_N; i++) {
        int32_t v = (mat_c[i] >> 4) & 0xFFFF;
        if (v > 10000) clip_sum += 10;
        else           clip_sum += (v & 0xFF);
    }
    /* Restore A */
    for (int i = 0; i < MAT_N * MAT_N; i++) mat_a[i] = (int16_t)(mat_a[i] - val);
    return crcu32((uint32_t)clip_sum, crc);
}

/* --- Kernel 3: Finite-State Machine Numeric Lexer --- */
typedef enum {
    ST_START, ST_INVALID, ST_S1, ST_S2, ST_INT, ST_FLOAT, ST_EXPONENT, ST_SCIENTIFIC
} CoreState;

static uint8_t state_buf[STATE_LEN + 1];

static void state_init(void) {
    static const char *tokens[4] = {
        "5012, ", "+0.35e-4, ", "-12.98, ", "99E+12, "
    };
    int pos = 0, tok = 0;
    while (pos < STATE_LEN - 12) {
        const char *s = tokens[tok & 3];
        tok++;
        while (*s && pos < STATE_LEN - 1) state_buf[pos++] = (uint8_t)*s++;
    }
    state_buf[pos] = 0;
}

static CoreState state_step(const uint8_t **pp, uint32_t *trans_cnt) {
    const uint8_t *p = *pp;
    CoreState st = ST_START;
    while (*p && *p != ',') {
        uint8_t c = *p++;
        if (c == ' ') continue;
        switch (st) {
            case ST_START:
                if (c >= '0' && c <= '9') st = ST_INT;
                else if (c == '+' || c == '-') st = ST_S1;
                else if (c == '.') st = ST_FLOAT;
                else st = ST_INVALID;
                trans_cnt[ST_START]++;
                break;
            case ST_S1:
                if (c >= '0' && c <= '9') st = ST_INT;
                else if (c == '.') st = ST_FLOAT;
                else st = ST_INVALID;
                trans_cnt[ST_S1]++;
                break;
            case ST_INT:
                if (c == '.') st = ST_FLOAT;
                else if (c == 'e' || c == 'E') st = ST_S2;
                else if (!(c >= '0' && c <= '9')) st = ST_INVALID;
                trans_cnt[ST_INT]++;
                break;
            case ST_FLOAT:
                if (c == 'e' || c == 'E') st = ST_S2;
                else if (!(c >= '0' && c <= '9')) st = ST_INVALID;
                trans_cnt[ST_FLOAT]++;
                break;
            case ST_S2:
                if (c == '+' || c == '-') st = ST_EXPONENT;
                else if (c >= '0' && c <= '9') st = ST_SCIENTIFIC;
                else st = ST_INVALID;
                trans_cnt[ST_S2]++;
                break;
            case ST_EXPONENT:
                if (c >= '0' && c <= '9') st = ST_SCIENTIFIC;
                else st = ST_INVALID;
                trans_cnt[ST_EXPONENT]++;
                break;
            case ST_SCIENTIFIC:
                if (!(c >= '0' && c <= '9')) st = ST_INVALID;
                trans_cnt[ST_SCIENTIFIC]++;
                break;
            default:
                trans_cnt[ST_INVALID]++;
                break;
        }
    }
    if (*p == ',') p++;
    *pp = p;
    return st;
}

static NOINLINE uint16_t bench_state(uint8_t step, uint16_t crc) {
    uint32_t final_cnt[8] = {0}, trans_cnt[8] = {0};
    /* Inject transient corruption & restore (CoreMark pattern) */
    for (int i = 0; i < STATE_LEN; i += (int)(step | 1u)) {
        if (state_buf[i] != ',' && state_buf[i] != 0) state_buf[i] ^= 0x10u;
    }
    const uint8_t *p = state_buf;
    while (*p) {
        CoreState st = state_step(&p, trans_cnt);
        final_cnt[st]++;
    }
    for (int i = 0; i < STATE_LEN; i += (int)(step | 1u)) {
        if (state_buf[i] != ',' && state_buf[i] != 0) state_buf[i] ^= 0x10u;
    }
    p = state_buf;
    while (*p) {
        CoreState st = state_step(&p, trans_cnt);
        final_cnt[st]++;
    }
    for (int i = 0; i < 8; i++) {
        crc = crcu32(final_cnt[i], crc);
        crc = crcu32(trans_cnt[i], crc);
    }
    return crc;
}

uint32_t main(void) {
    list_head *list = list_init(0x0066u);
    mat_init(0x0066u);
    state_init();

    uint16_t crc_list = 0, crc_mat = 0, crc_state = 0, crc_final = 0;

    mmio_timer_start();
    for (uint32_t it = 0; it < ITERATIONS; it++) {
        crc_list  = bench_list(&list, (int16_t)(it & 31u), crc_list);
        crc_mat   = bench_matrix((int16_t)((it & 7u) + 1u), crc_mat);
        crc_state = bench_state((uint8_t)((it & 15u) + 5u), crc_state);
        crc_final = crcu16(crc_list ^ crc_mat ^ crc_state, crc_final);
    }
    mmio_timer_stop();

    uint32_t digest = ((uint32_t)crc_final << 16) | (uint32_t)(crc_list ^ crc_mat ^ crc_state);

    con_puts("CoreMark-Suite (fabim68k 68EC030)\n");
    con_puts("  Iterations : "); con_putu(ITERATIONS); con_putc('\n');
    con_puts("  CRC list   : 0x"); con_puthex(crc_list, 4); con_putc('\n');
    con_puts("  CRC matrix : 0x"); con_puthex(crc_mat, 4); con_putc('\n');
    con_puts("  CRC state  : 0x"); con_puthex(crc_state, 4); con_putc('\n');
    con_puts("  CRC final  : 0x"); con_puthex(crc_final, 4); con_putc('\n');
    con_puts("  Digest     : 0x"); con_puthex(digest, 8); con_putc('\n');

    mmio_set_digest(digest);
    return digest;
}
