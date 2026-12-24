#include "shared.h"
static inline ZWindow *pipe_open(int width) { return z_window_new(width); }
static inline void pipe_close(ZWindow *window) { z_piped_closed += 1; free(window); }
static inline int pipe_width(ZWindow *window) { return z_window_width(window); }
static inline int pipe_closed(void) { return z_piped_closed; }
