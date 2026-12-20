/*
 * Bare-Metal Forth Interpreter / VM running on fabim68k (68EC030).
 * Supports colon definitions (: ... ;), IF/ELSE/THEN, DO/LOOP/I, BEGIN/UNTIL,
 * arithmetic (+ - * / MOD), comparisons (= < > 0=), stack ops (DUP DROP SWAP OVER ROT),
 * and output (. CR EMIT). Executes host-uploaded Forth script from $0801_C000
 * (or built-in demo script if input buffer is empty) and prints results to $0801_E000.
 */
#include "runtime.h"

#define MAX_STACK  128
#define MAX_RSTACK 64
#define MAX_WORDS  64
#define MAX_CODE   2048

typedef enum {
    OP_LIT = 1, OP_ADD, OP_SUB, OP_MUL, OP_DIV, OP_MOD,
    OP_EQ, OP_LT, OP_GT, OP_ZEQ,
    OP_DUP, OP_DROP, OP_SWAP, OP_OVER, OP_ROT,
    OP_DOT, OP_CR, OP_EMIT,
    OP_JZ, OP_JMP, OP_DO, OP_LOOP, OP_I,
    OP_CALL, OP_RET
} Op;

typedef struct {
    char name[20];
    int32_t addr;
} Word;

static Word dict[MAX_WORDS];
static int n_words = 0;
static int32_t code[MAX_CODE];
static int cp = 0;

static int32_t ds[MAX_STACK];
static int sp = 0;
static int32_t rs[MAX_RSTACK];
static int rsp = 0;
static uint32_t out_hash = 0x811C9DC5u;

static inline void push(int32_t v) { if (sp < MAX_STACK) ds[sp++] = v; }
static inline int32_t pop(void) { return (sp > 0) ? ds[--sp] : 0; }
static inline void rpush(int32_t v) { if (rsp < MAX_RSTACK) rs[rsp++] = v; }
static inline int32_t rpop(void) { return (rsp > 0) ? rs[--rsp] : 0; }

static int find_word(const char *s) {
    for (int i = n_words - 1; i >= 0; i--) {
        if (strcmp(dict[i].name, s) == 0) return i;
    }
    return -1;
}

static int parse_int(const char *s, int32_t *out) {
    int neg = 0;
    if (*s == '-') { neg = 1; s++; }
    if (!*s) return 0;
    int32_t v = 0;
    while (*s) {
        if (*s < '0' || *s > '9') return 0;
        v = v * 10 + (*s - '0');
        s++;
    }
    *out = neg ? -v : v;
    return 1;
}

static void emit_op(int32_t op) { if (cp < MAX_CODE) code[cp++] = op; }

static void run_vm(int32_t ip) {
    int32_t a, b, c;
    while (ip >= 0 && ip < cp) {
        int32_t op = code[ip++];
        switch (op) {
            case OP_LIT:  push(code[ip++]); break;
            case OP_ADD:  b = pop(); a = pop(); push(a + b); break;
            case OP_SUB:  b = pop(); a = pop(); push(a - b); break;
            case OP_MUL:  b = pop(); a = pop(); push(a * b); break;
            case OP_DIV:  b = pop(); a = pop(); push(b ? a / b : 0); break;
            case OP_MOD:  b = pop(); a = pop(); push(b ? a % b : 0); break;
            case OP_EQ:   b = pop(); a = pop(); push(a == b ? -1 : 0); break;
            case OP_LT:   b = pop(); a = pop(); push(a < b ? -1 : 0); break;
            case OP_GT:   b = pop(); a = pop(); push(a > b ? -1 : 0); break;
            case OP_ZEQ:  a = pop(); push(a == 0 ? -1 : 0); break;
            case OP_DUP:  a = pop(); push(a); push(a); break;
            case OP_DROP: (void)pop(); break;
            case OP_SWAP: b = pop(); a = pop(); push(b); push(a); break;
            case OP_OVER: b = pop(); a = pop(); push(a); push(b); push(a); break;
            case OP_ROT:  c = pop(); b = pop(); a = pop(); push(b); push(c); push(a); break;
            case OP_DOT:
                a = pop();
                out_hash = (out_hash ^ (uint32_t)a) * 16777619u;
                con_puti(a); con_putc(' ');
                break;
            case OP_CR:   con_putc('\n'); break;
            case OP_EMIT: a = pop(); con_putc((char)(a & 0x7F)); break;
            case OP_JZ:   a = code[ip++]; if (pop() == 0) ip = a; break;
            case OP_JMP:  ip = code[ip]; break;
            case OP_DO:   b = pop(); a = pop(); rpush(a); rpush(b); break; /* limit, idx */
            case OP_LOOP:
                a = code[ip++];
                b = rpop() + 1; /* idx + 1 */
                c = rpop();     /* limit */
                if (b < c) { rpush(c); rpush(b); ip = a; }
                break;
            case OP_I:    push(rsp > 0 ? rs[rsp - 1] : 0); break;
            case OP_CALL: a = code[ip++]; rpush(ip); ip = a; break;
            case OP_RET:
                if (rsp == 0) return;
                ip = rpop();
                break;
            default: return;
        }
    }
}

static int next_tok(const char **p, char *buf, int maxlen) {
    const char *s = *p;
    while (*s && (*s == ' ' || *s == '\t' || *s == '\n' || *s == '\r')) s++;
    if (!*s) { *p = s; return 0; }
    if (*s == '(' && (s[1] == ' ' || s[1] == '\t')) {
        while (*s && *s != ')') s++;
        if (*s == ')') s++;
        *p = s;
        return next_tok(p, buf, maxlen);
    }
    int n = 0;
    while (*s && *s != ' ' && *s != '\t' && *s != '\n' && *s != '\r') {
        if (n < maxlen - 1) buf[n++] = *s;
        s++;
    }
    buf[n] = 0;
    *p = s;
    return 1;
}

static void eval_script(const char *src) {
    char tok[32];
    int compiling = 0;
    int32_t cstack[32];
    int csp = 0;
    const char *p = src;

    while (next_tok(&p, tok, sizeof(tok))) {
        if (strcmp(tok, ":") == 0) {
            if (!next_tok(&p, tok, sizeof(tok))) break;
            if (n_words < MAX_WORDS) {
                strcpy(dict[n_words].name, tok);
                dict[n_words].addr = cp;
                n_words++;
            }
            compiling = 1;
            continue;
        }
        if (strcmp(tok, ";") == 0) {
            emit_op(OP_RET);
            compiling = 0;
            continue;
        }
        if (compiling) {
            if (strcmp(tok, "IF") == 0) {
                emit_op(OP_JZ); cstack[csp++] = cp; emit_op(0);
            } else if (strcmp(tok, "ELSE") == 0) {
                emit_op(OP_JMP); int32_t j = cp; emit_op(0);
                int32_t prev = cstack[--csp];
                code[prev] = cp;
                cstack[csp++] = j;
            } else if (strcmp(tok, "THEN") == 0) {
                int32_t prev = cstack[--csp];
                code[prev] = cp;
            } else if (strcmp(tok, "DO") == 0) {
                emit_op(OP_DO); cstack[csp++] = cp;
            } else if (strcmp(tok, "LOOP") == 0) {
                emit_op(OP_LOOP); emit_op(cstack[--csp]);
            } else if (strcmp(tok, "BEGIN") == 0) {
                cstack[csp++] = cp;
            } else if (strcmp(tok, "UNTIL") == 0) {
                emit_op(OP_JZ); emit_op(cstack[--csp]);
            } else if (strcmp(tok, "+") == 0) emit_op(OP_ADD);
            else if (strcmp(tok, "-") == 0) emit_op(OP_SUB);
            else if (strcmp(tok, "*") == 0) emit_op(OP_MUL);
            else if (strcmp(tok, "/") == 0) emit_op(OP_DIV);
            else if (strcmp(tok, "MOD") == 0) emit_op(OP_MOD);
            else if (strcmp(tok, "=") == 0) emit_op(OP_EQ);
            else if (strcmp(tok, "<") == 0) emit_op(OP_LT);
            else if (strcmp(tok, ">") == 0) emit_op(OP_GT);
            else if (strcmp(tok, "0=") == 0) emit_op(OP_ZEQ);
            else if (strcmp(tok, "DUP") == 0) emit_op(OP_DUP);
            else if (strcmp(tok, "DROP") == 0) emit_op(OP_DROP);
            else if (strcmp(tok, "SWAP") == 0) emit_op(OP_SWAP);
            else if (strcmp(tok, "OVER") == 0) emit_op(OP_OVER);
            else if (strcmp(tok, "ROT") == 0) emit_op(OP_ROT);
            else if (strcmp(tok, ".") == 0) emit_op(OP_DOT);
            else if (strcmp(tok, "CR") == 0) emit_op(OP_CR);
            else if (strcmp(tok, "EMIT") == 0) emit_op(OP_EMIT);
            else if (strcmp(tok, "I") == 0) emit_op(OP_I);
            else {
                int w = find_word(tok);
                int32_t num;
                if (w >= 0) { emit_op(OP_CALL); emit_op(dict[w].addr); }
                else if (parse_int(tok, &num)) { emit_op(OP_LIT); emit_op(num); }
            }
        } else {
            /* Immediate execution via a tiny 1-shot snippet at cp */
            int32_t start = cp;
            int w = find_word(tok);
            int32_t num;
            if (w >= 0) {
                emit_op(OP_CALL); emit_op(dict[w].addr); emit_op(OP_RET);
                run_vm(start);
                cp = start;
            } else if (parse_int(tok, &num)) {
                push(num);
            } else if (strcmp(tok, ".") == 0) {
                int32_t a = pop();
                out_hash = (out_hash ^ (uint32_t)a) * 16777619u;
                con_puti(a); con_putc(' ');
            } else if (strcmp(tok, "CR") == 0) {
                con_putc('\n');
            }
        }
    }
}

static const char DEFAULT_SCRIPT[] =
    ": FIB ( n -- fib[n] ) DUP 2 < IF ELSE DUP 1 - FIB SWAP 2 - FIB + THEN ; "
    ": FACT ( n -- n! ) 1 SWAP 1 + 1 DO I * LOOP ; "
    ": GCD ( a b -- g ) BEGIN DUP 0= IF DROP -1 ELSE SWAP OVER MOD 0 THEN UNTIL ; "
    ": ISPRIME ( n -- f ) DUP 2 < IF DROP 0 ELSE DUP 2 = IF DROP 1 ELSE 1 SWAP DUP 2 DO DUP I MOD 0= IF SWAP DROP 0 SWAP THEN LOOP DROP THEN THEN ; "
    ": COUNTPRIMES ( lim -- cnt ) 0 SWAP 2 DO I ISPRIME IF 1 + THEN LOOP ; "
    "20 FIB . 12 FACT . 1071 462 GCD . 100 COUNTPRIMES . CR ";

uint32_t main(void) {
    char script_buf[4096];
    uint32_t ilen = host_in_len();
    const char *script = DEFAULT_SCRIPT;
    if (ilen > 0 && ilen < sizeof(script_buf) - 1) {
        memcpy(script_buf, host_in_data(), ilen);
        script_buf[ilen] = 0;
        script = script_buf;
    }

    con_puts("68EC030 Forth VM (fabim68k)\n");
    con_puts("  Output: ");
    mmio_timer_start();
    eval_script(script);
    mmio_timer_stop();
    con_puts("  Words defined: "); con_putu((uint32_t)n_words);
    con_puts(" | Bytecode cells: "); con_putu((uint32_t)cp);
    con_puts(" | Hash: 0x"); con_puthex(out_hash, 8); con_putc('\n');

    mmio_set_digest(out_hash);
    return out_hash;
}
