#include "shared.h"
static inline ZWindow *video_open(int width) { return z_window_new(width); }
static inline ZWindow *video_find(int width) { return width > 0 ? z_window_new(width) : NULL; }
static inline void video_close(ZWindow *window) { z_closed += 1; free(window); }
static inline ZCanvas *video_canvas(int size) {
  ZCanvas *canvas = malloc(sizeof *canvas);
  canvas->size = size;
  return canvas;
}
static inline void video_canvas_free(ZCanvas *canvas) { z_closed += 10; free(canvas); }
static inline int video_closed(void) { return z_closed; }
