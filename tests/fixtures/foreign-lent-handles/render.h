#include "shared.h"
static inline int render_width(ZWindow *window) { return z_window_width(window); }
static inline int render_width_or(ZWindow *window, int other) { return window ? z_window_width(window) : other; }
static inline int render_size(ZCanvas *canvas) { return canvas->size; }
static inline int render_check(ZCanvas *canvas, int size) { return canvas->size == size ? 0 : canvas->size; }
