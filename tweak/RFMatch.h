// Reflex - Copyright (C) 2026 stefanncm
// Licensed under the GNU General Public License v3.0 or later. See LICENSE.
//
// Image matching on RGBA8 buffers (4 bytes per pixel).
#pragma once
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// Similarity 0..1 between the template and the screen area with its top-left at (px, py).
// 1 = identical. Pixels outside the screen count as different.
double rf_match_at(const uint8_t *scr, int sw, int sh, const uint8_t *tpl, int tw, int th, int px, int py);

// Best place for the template inside the area (ax, ay, aw, ah) of the screen.
// Returns the similarity there and its top-left in *outX, *outY.
double rf_match_search(const uint8_t *scr, int sw, int sh, const uint8_t *tpl, int tw, int th,
                       int ax, int ay, int aw, int ah, int *outX, int *outY);

#ifdef __cplusplus
}
#endif
