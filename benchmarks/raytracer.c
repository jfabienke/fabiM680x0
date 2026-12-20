/*
 * Fixed-Point 3D Raytracer for bare-metal fabim68k (68EC030).
 * Renders a 128x64 RGB565 (16 KB) reflective 3-sphere + Amiga checkerboard scene
 * with hard shadows, Phong specular highlights, 1-bounce reflections, and sky gradient
 * directly into Fast RAM ($0801_8000) for PCIe readback and PNG export!
 */
#include "runtime.h"

#define W 128
#define H 64
#define FP_SHIFT 10
#define FP_ONE   (1 << FP_SHIFT)
#define FP_INF   (1 << 28)

typedef struct { int32_t x, y, z; } Vec3;

static inline int32_t fmul(int32_t a, int32_t b) {
    return (int32_t)(((int64_t)a * (int64_t)b) >> FP_SHIFT);
}

static inline int32_t fdiv(int32_t a, int32_t b) {
    if (b == 0) return (a >= 0) ? FP_INF : -FP_INF;
    return (int32_t)(((int64_t)a << FP_SHIFT) / (int64_t)b);
}

static uint32_t isqrt64(uint64_t n) {
    uint64_t x = n, y = (x + 1u) >> 1;
    if (n == 0) return 0;
    /* Fast initial guess using leading bit */
    int sh = 0;
    uint64_t t = n;
    while (t > 1u) { t >>= 2; sh++; }
    x = 1ULL << sh;
    x = (x + n / x) >> 1;
    for (int i = 0; i < 6; i++) {
        y = (x + n / x) >> 1;
        if (y >= x) break;
        x = y;
    }
    return (uint32_t)x;
}

static inline int32_t fsqrt(int32_t a) {
    if (a <= 0) return 0;
    return (int32_t)isqrt64((uint64_t)(uint32_t)a << FP_SHIFT);
}

static inline Vec3 vadd(Vec3 a, Vec3 b) { return (Vec3){a.x + b.x, a.y + b.y, a.z + b.z}; }
static inline Vec3 vsub(Vec3 a, Vec3 b) { return (Vec3){a.x - b.x, a.y - b.y, a.z - b.z}; }
static inline Vec3 vscale(Vec3 a, int32_t s) { return (Vec3){fmul(a.x, s), fmul(a.y, s), fmul(a.z, s)}; }
static inline int32_t vdot(Vec3 a, Vec3 b) { return fmul(a.x, b.x) + fmul(a.y, b.y) + fmul(a.z, b.z); }

static Vec3 vnorm(Vec3 a) {
    int32_t d = vdot(a, a);
    int32_t l = fsqrt(d);
    if (l <= 1) return (Vec3){0, FP_ONE, 0};
    int32_t inv = fdiv(FP_ONE, l);
    return vscale(a, inv);
}

typedef struct {
    Vec3 center;
    int32_t radius;
    int32_t r2;
    Vec3 color;   /* 0..FP_ONE */
    int32_t refl; /* 0..FP_ONE */
} Sphere;

static const Sphere spheres[3] = {
    /* Center chrome/gold hero sphere */
    { {  0,      (int32_t)(0.15 * FP_ONE), (int32_t)(3.2 * FP_ONE) },
      (int32_t)(1.05 * FP_ONE), (int32_t)(1.1025 * FP_ONE),
      { (int32_t)(0.95 * FP_ONE), (int32_t)(0.75 * FP_ONE), (int32_t)(0.25 * FP_ONE) },
      (int32_t)(0.55 * FP_ONE) },
    /* Left ruby red sphere */
    { { (int32_t)(-1.85 * FP_ONE), (int32_t)(-0.15 * FP_ONE), (int32_t)(2.7 * FP_ONE) },
      (int32_t)(0.75 * FP_ONE), (int32_t)(0.5625 * FP_ONE),
      { (int32_t)(0.92 * FP_ONE), (int32_t)(0.16 * FP_ONE), (int32_t)(0.18 * FP_ONE) },
      (int32_t)(0.35 * FP_ONE) },
    /* Right emerald/cyan sphere */
    { { (int32_t)(1.75 * FP_ONE), (int32_t)(-0.20 * FP_ONE), (int32_t)(2.6 * FP_ONE) },
      (int32_t)(0.70 * FP_ONE), (int32_t)(0.4900 * FP_ONE),
      { (int32_t)(0.15 * FP_ONE), (int32_t)(0.82 * FP_ONE), (int32_t)(0.92 * FP_ONE) },
      (int32_t)(0.45 * FP_ONE) },
};

static const int32_t FLOOR_Y = (int32_t)(-0.90 * FP_ONE);

static int trace_hit(Vec3 ro, Vec3 rd, int32_t *t_out, Vec3 *n_out, Vec3 *col_out, int32_t *refl_out) {
    int hit = 0;
    int32_t best_t = FP_INF;
    int best_id = -1;

    for (int i = 0; i < 3; i++) {
        Vec3 oc = vsub(ro, spheres[i].center);
        int32_t b = vdot(oc, rd);
        int32_t c = vdot(oc, oc) - spheres[i].r2;
        int32_t disc = fmul(b, b) - c;
        if (disc > 0) {
            int32_t s = fsqrt(disc);
            int32_t t = -b - s;
            if (t > 20 && t < best_t) {
                best_t = t;
                best_id = i;
                hit = 1;
            }
        }
    }

    /* Floor plane y = FLOOR_Y */
    if (rd.y < -8) {
        int32_t tf = fdiv(FLOOR_Y - ro.y, rd.y);
        if (tf > 20 && tf < best_t && tf < (24 * FP_ONE)) {
            best_t = tf;
            best_id = 3;
            hit = 1;
        }
    }

    if (!hit) return 0;
    *t_out = best_t;
    Vec3 p = vadd(ro, vscale(rd, best_t));
    if (best_id < 3) {
        *n_out = vnorm(vsub(p, spheres[best_id].center));
        *col_out = spheres[best_id].color;
        *refl_out = spheres[best_id].refl;
    } else {
        *n_out = (Vec3){0, FP_ONE, 0};
        /* Amiga Boing red/cream checkerboard */
        int32_t gx = (p.x >= 0) ? (p.x >> FP_SHIFT) : ((p.x >> FP_SHIFT) - 1);
        int32_t gz = (p.z >= 0) ? (p.z >> FP_SHIFT) : ((p.z >> FP_SHIFT) - 1);
        if ((gx ^ gz) & 1) {
            *col_out = (Vec3){(int32_t)(0.92 * FP_ONE), (int32_t)(0.90 * FP_ONE), (int32_t)(0.84 * FP_ONE)};
        } else {
            *col_out = (Vec3){(int32_t)(0.85 * FP_ONE), (int32_t)(0.12 * FP_ONE), (int32_t)(0.12 * FP_ONE)};
        }
        *refl_out = (int32_t)(0.25 * FP_ONE);
    }
    return 1;
}

static int in_shadow(Vec3 p, Vec3 ldir) {
    Vec3 ro = vadd(p, vscale(ldir, 32));
    for (int i = 0; i < 3; i++) {
        Vec3 oc = vsub(ro, spheres[i].center);
        int32_t b = vdot(oc, ldir);
        int32_t c = vdot(oc, oc) - spheres[i].r2;
        int32_t disc = fmul(b, b) - c;
        if (disc > 0) {
            int32_t t = -b - fsqrt(disc);
            if (t > 20) return 1;
        }
    }
    return 0;
}

static Vec3 sky_color(Vec3 rd) {
    int32_t t = (rd.y + FP_ONE) >> 1;
    if (t < 0) t = 0;
    if (t > FP_ONE) t = FP_ONE;
    int32_t it = FP_ONE - t;
    return (Vec3){
        fmul(it, (int32_t)(0.75 * FP_ONE)) + fmul(t, (int32_t)(0.12 * FP_ONE)),
        fmul(it, (int32_t)(0.85 * FP_ONE)) + fmul(t, (int32_t)(0.28 * FP_ONE)),
        fmul(it, (int32_t)(0.98 * FP_ONE)) + fmul(t, (int32_t)(0.68 * FP_ONE))
    };
}

static Vec3 shade_ray(Vec3 ro, Vec3 rd, Vec3 ldir, int depth) {
    int32_t t, refl;
    Vec3 n, col;
    if (!trace_hit(ro, rd, &t, &n, &col, &refl)) {
        return sky_color(rd);
    }
    Vec3 p = vadd(ro, vscale(rd, t));
    int32_t amb = (int32_t)(0.18 * FP_ONE);
    int32_t diff = 0, spec = 0;
    if (!in_shadow(p, ldir)) {
        int32_t ndl = vdot(n, ldir);
        if (ndl > 0) {
            diff = ndl;
            Vec3 halfv = vnorm(vsub(ldir, rd));
            int32_t ndh = vdot(n, halfv);
            if (ndh > 0) {
                int32_t s2 = fmul(ndh, ndh);
                int32_t s4 = fmul(s2, s2);
                int32_t s8 = fmul(s4, s4);
                spec = fmul(s8, s8); /* spec^16 */
            }
        }
    }
    int32_t lit = amb + fmul(diff, (int32_t)(0.85 * FP_ONE));
    Vec3 local = {
        fmul(col.x, lit) + fmul(spec, (int32_t)(0.70 * FP_ONE)),
        fmul(col.y, lit) + fmul(spec, (int32_t)(0.70 * FP_ONE)),
        fmul(col.z, lit) + fmul(spec, (int32_t)(0.70 * FP_ONE))
    };
    if (depth > 0 && refl > 0) {
        int32_t dn = vdot(rd, n);
        Vec3 rdir = vsub(rd, vscale(n, dn << 1));
        Vec3 rcol = shade_ray(vadd(p, vscale(n, 24)), rdir, ldir, depth - 1);
        int32_t irefl = FP_ONE - refl;
        local.x = fmul(local.x, irefl) + fmul(rcol.x, refl);
        local.y = fmul(local.y, irefl) + fmul(rcol.y, refl);
        local.z = fmul(local.z, irefl) + fmul(rcol.z, refl);
    }
    return local;
}

static inline uint16_t to_rgb565(Vec3 c) {
    int32_t r = c.x, g = c.y, b = c.z;
    if (r < 0) r = 0; else if (r > FP_ONE) r = FP_ONE;
    if (g < 0) g = 0; else if (g > FP_ONE) g = FP_ONE;
    if (b < 0) b = 0; else if (b > FP_ONE) b = FP_ONE;
    uint16_t r5 = (uint16_t)((r * 31) >> FP_SHIFT);
    uint16_t g6 = (uint16_t)((g * 63) >> FP_SHIFT);
    uint16_t b5 = (uint16_t)((b * 31) >> FP_SHIFT);
    return (uint16_t)((r5 << 11) | (g6 << 5) | b5);
}

uint32_t main(void) {
    uint8_t *fb = shared_out_buf();
    Vec3 cam = { 0, (int32_t)(0.45 * FP_ONE), (int32_t)(-1.8 * FP_ONE) };
    Vec3 ldir = vnorm((Vec3){ (int32_t)(-0.6 * FP_ONE), (int32_t)(0.9 * FP_ONE), (int32_t)(-0.5 * FP_ONE) });

    mmio_timer_start();
    uint32_t off = 0;
    for (int y = 0; y < H; y++) {
        int32_t py = ((H / 2 - y) * FP_ONE) / (H / 2);
        for (int x = 0; x < W; x++) {
            int32_t px = ((x - W / 2) * FP_ONE) / (H / 2); /* 1:1 square pixels on 128x64 (2:1 aspect)! */
            Vec3 rd = vnorm((Vec3){ px, py, (int32_t)(1.65 * FP_ONE) });
            Vec3 c = shade_ray(cam, rd, ldir, 1);
            uint16_t p565 = to_rgb565(c);
            fb[off++] = (uint8_t)(p565 >> 8);
            fb[off++] = (uint8_t)(p565 & 0xFFu);
        }
    }
    mmio_timer_stop();

    uint32_t crc = sw_crc32(fb, W * H * 2);
    con_puts("Fixed-Point 3D Raytracer (fabim68k 68EC030)\n");
    con_puts("  Resolution : 128x64 RGB565 (16384 bytes @ $08018000)\n");
    con_puts("  Scene      : 3 reflective spheres + Amiga Boing floor + shadows + Phong\n");
    con_puts("  FB CRC-32  : 0x"); con_puthex(crc, 8); con_putc('\n');
    mmio_set_digest(crc);
    return crc;
}
