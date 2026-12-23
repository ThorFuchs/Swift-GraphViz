// SPDX-License-Identifier: Apache-2.0
// C interface of the Swift-GraphViz Rust bridge. Input buffers are borrowed for
// the duration of a call; every returned object is owned by Rust and released
// with gvz_result_free. No call unwinds across this boundary.
#ifndef GRAPHVIZ_BRIDGE_H
#define GRAPHVIZ_BRIDGE_H
#include <stddef.h>
#include <stdint.h>

typedef struct GVZResult GVZResult;

typedef struct GVZRenderOptions {
    uint32_t engine;           /* 0 dot (default), 1 dot, 2 neato, 3 fdp, 4 sfdp, 5 twopi, 6 circo, 7 osage, 8 patchwork;
                                  the graph's layout attribute takes precedence */
    uint64_t maximum_length;   /* source bytes */
    uint32_t maximum_nodes;
    uint32_t maximum_edges;
    double maximum_dimension;  /* width and height of the drawing, in points */
} GVZRenderOptions;

enum {
    GVZ_STATUS_OK = 0,
    GVZ_STATUS_INVALID_INPUT = 1,
    GVZ_STATUS_LIMIT_EXCEEDED = 2,
    GVZ_STATUS_RENDER_FAILED = 3,
    GVZ_STATUS_INTERNAL = 4,
};

/* "graphviz <version> (graphviz-pure <version>)", static. */
const char *gvz_version(void);

/* Renders UTF-8 DOT source to SVG. Never returns NULL. */
GVZResult *gvz_render(const uint8_t *source, size_t length, const GVZRenderOptions *options);
/* Preview. Same input policy and ownership as gvz_render. On success
   returns UTF-8 json0, up to 16 MiB. The caller must validate geometry and
   maximum_dimension. The SVG buffer is empty and SVG size is zero. */
GVZResult *gvz_layout(const uint8_t *source, size_t length, const GVZRenderOptions *options);
const uint8_t *gvz_result_layout_json(const GVZResult *result);
size_t gvz_result_layout_json_length(const GVZResult *result);
uint32_t gvz_result_status(const GVZResult *result);
/* The SVG on success; UTF-8, not NUL-terminated. */
const uint8_t *gvz_result_svg(const GVZResult *result);
size_t gvz_result_svg_length(const GVZResult *result);
/* The reason on failure; UTF-8, not NUL-terminated. */
const uint8_t *gvz_result_message(const GVZResult *result);
size_t gvz_result_message_length(const GVZResult *result);
/* Graphviz warnings on success, one per line; UTF-8, not NUL-terminated. */
const uint8_t *gvz_result_warnings(const GVZResult *result);
size_t gvz_result_warnings_length(const GVZResult *result);
/* The 1-based line and column of the problem, or 0 when unknown. */
void gvz_result_position(const GVZResult *result, uint32_t *line, uint32_t *column);
/* The drawing's size in points. */
void gvz_result_size(const GVZResult *result, double *width, double *height);
void gvz_result_free(GVZResult *result);

#endif
