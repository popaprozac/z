#pragma once

#include <errno.h>
#include <stdint.h>

// Words that Windows' headers define, for a program built anywhere.
#ifndef far
#define far
#endif
#ifndef near
#define near
#endif
#ifndef small
#define small char
#endif
#ifndef interface
#define interface struct
#endif

static inline int32_t z_mn_each(int32_t (*visit)(void *context, int32_t value), void *context) {
  return visit(context, 5) + visit(context, 6);
}

typedef int32_t z_mn_count;

static inline z_mn_count z_mn_next(z_mn_count value) {
  return value + 1;
}
