#include "shared.h"
static inline double b_sum(ZPoint point) { return point.x + point.y; }
static inline double b_area(ZBox box) { return box.size.x * box.size.y; }
static inline int b_on(ZMode mode) { return mode == ZModeOn; }
