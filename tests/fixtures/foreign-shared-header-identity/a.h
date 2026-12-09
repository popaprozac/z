#include "shared.h"
static inline ZPoint a_make(void) { ZPoint point = { 1, 2 }; return point; }
static inline ZBox a_box(void) { ZBox box = { { 1, 2 }, { 3, 4 } }; return box; }
static inline ZMode a_mode(void) { return ZModeOn; }
