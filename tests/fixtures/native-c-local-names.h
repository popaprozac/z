#pragma once

#include <stdint.h>

// What the program's own locals are named after. Z writes a local with a
// trailing `_`, so a name of the header's that ends in one is its name too.
#define Z_CN_LIMIT 7
#define Z_CN_DOUBLED (Z_CN_LIMIT * 2)

enum { z_cn_ready_ = 3 };
static const int32_t z_cn_shared_ = 11;

static inline int32_t z_cn_answer_(void) { return 42; }
static inline int32_t z_cn_twice_(int32_t value) { return value * 2; }
static inline int32_t z_cn_moded(int32_t value, int32_t mode) { return value + mode; }
static inline int32_t z_cn_each(int32_t (*visit)(void *context, int32_t value), void *context) {
  return visit(context, 5);
}
