#include "res-shared.h"
static inline ZRes a_make(void) { ZRes res = { 7 }; return res; }
static inline void a_free(ZRes res) { (void)res; }
