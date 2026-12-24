#ifndef Z_FOREIGN_LENT_HANDLES_H
#define Z_FOREIGN_LENT_HANDLES_H
#include <stdlib.h>
/* Opaque, as SDL_Window is: every importer sees a handle, not its fields. */
typedef struct ZWindow ZWindow;
struct ZWindowData { int width; };
/* Its fields are in the header, as FILE's are on macOS, so an importer that
   doesn't release it sees a struct. */
typedef struct ZCanvasData { int size; } ZCanvas;
static int z_closed = 0;
static int z_piped_closed = 0;
static inline ZWindow *z_window_new(int width) {
  struct ZWindowData *window = malloc(sizeof *window);
  window->width = width;
  return (ZWindow *)window;
}
static inline int z_window_width(const ZWindow *window) {
  return ((const struct ZWindowData *)window)->width;
}
#endif
