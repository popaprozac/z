#pragma once

#include <stdint.h>

// What the program's own locals are named after.
#define Z_CN_LIMIT 7
#define Z_CN_DOUBLED (Z_CN_LIMIT * 2)

enum { z_cn_ready = 3 };
static const int32_t z_cn_shared = 11;

static inline int32_t z_cn_answer(void) { return 42; }
static inline int32_t z_cn_twice(int32_t value) { return value * 2; }
static inline int32_t z_cn_moded(int32_t value, int32_t mode) { return value + mode; }
static inline int32_t z_cn_each(int32_t (*visit)(void *context, int32_t value), void *context) {
  return visit(context, 5);
}
