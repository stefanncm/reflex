// Reflex - Copyright (C) 2026 stefanncm
// Licensed under the GNU General Public License v3.0 or later. See LICENSE.
//
// Template matching by mean absolute colour difference (sum of |dR|+|dG|+|dB|).
// The caller hands in small, downscaled images, so a brute-force search is fast enough.
#include "RFMatch.h"
#include <stdlib.h>
#include <limits.h>

static inline int absdiff(int a, int b) { return a > b ? a - b : b - a; }

// Sum of colour differences, giving up early once it passes `limit`.
// Template pixels with alpha < 128 were erased by the mask: they are skipped.
static uint64_t sad_at(const uint8_t *scr, int sw, const uint8_t *tpl, int tw, int th, int px, int py, uint64_t limit) {
    uint64_t sum = 0;
    for (int y = 0; y < th; y++) {
        const uint8_t *s = scr + ((size_t)(py + y) * sw + px) * 4;
        const uint8_t *t = tpl + (size_t)y * tw * 4;
        for (int x = 0; x < tw; x++, s += 4, t += 4)
            if (t[3] >= 128) sum += absdiff(s[0], t[0]) + absdiff(s[1], t[1]) + absdiff(s[2], t[2]);
        if (sum > limit) return sum;
    }
    return sum;
}

// how many template pixels take part (not erased)
static uint64_t used_pixels(const uint8_t *tpl, int tw, int th) {
    uint64_t n = 0;
    for (size_t i = 0, all = (size_t)tw * th; i < all; i++) if (tpl[i * 4 + 3] >= 128) n++;
    return n;
}

double rf_match_at(const uint8_t *scr, int sw, int sh, const uint8_t *tpl, int tw, int th, int px, int py) {
    if (!scr || !tpl || tw <= 0 || th <= 0) return 0;
    if (px < 0 || py < 0 || px + tw > sw || py + th > sh) {
        // clip to the screen; the part outside counts as fully different
        int x0 = px < 0 ? 0 : px, y0 = py < 0 ? 0 : py;
        int x1 = px + tw > sw ? sw : px + tw, y1 = py + th > sh ? sh : py + th;
        if (x1 <= x0 || y1 <= y0) return 0;
        uint64_t sum = 0, inside = 0;
        for (int y = y0; y < y1; y++)
            for (int x = x0; x < x1; x++) {
                const uint8_t *s = scr + ((size_t)y * sw + x) * 4;
                const uint8_t *t = tpl + ((size_t)(y - py) * tw + (x - px)) * 4;
                if (t[3] < 128) continue;
                sum += absdiff(s[0], t[0]) + absdiff(s[1], t[1]) + absdiff(s[2], t[2]);
                inside++;
            }
        uint64_t all = used_pixels(tpl, tw, th);
        if (!all) return 0;
        sum += (all - inside) * 765;
        return 1.0 - (double)sum / ((double)all * 765.0);
    }
    uint64_t all = used_pixels(tpl, tw, th);
    if (!all) return 0;
    uint64_t sum = sad_at(scr, sw, tpl, tw, th, px, py, UINT64_MAX);
    return 1.0 - (double)sum / ((double)all * 765.0);
}

double rf_match_search(const uint8_t *scr, int sw, int sh, const uint8_t *tpl, int tw, int th,
                       int ax, int ay, int aw, int ah, int *outX, int *outY) {
    if (outX) *outX = ax;
    if (outY) *outY = ay;
    if (!scr || !tpl || tw <= 0 || th <= 0) return 0;
    if (ax < 0) { aw += ax; ax = 0; }
    if (ay < 0) { ah += ay; ay = 0; }
    if (ax + aw > sw) aw = sw - ax;
    if (ay + ah > sh) ah = sh - ay;
    int maxX = ax + aw - tw, maxY = ay + ah - th;
    if (maxX < ax || maxY < ay) return 0;
    uint64_t all = used_pixels(tpl, tw, th);
    if (!all) return 0;
    uint64_t best = UINT64_MAX;
    int bx = ax, by = ay;
    for (int y = ay; y <= maxY; y++)
        for (int x = ax; x <= maxX; x++) {
            uint64_t s = sad_at(scr, sw, tpl, tw, th, x, y, best);
            if (s < best) { best = s; bx = x; by = y; if (s == 0) goto done; }
        }
done:
    if (outX) *outX = bx;
    if (outY) *outY = by;
    return 1.0 - (double)best / ((double)all * 765.0);
}
