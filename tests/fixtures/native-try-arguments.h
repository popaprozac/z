#pragma once

#include <stdarg.h>
#include <stdio.h>
#include <string.h>

static inline int z_try_length(const char *text) { return text == NULL ? -1 : (int)strlen(text); }

static inline int z_try_both(const char *first, const char *second) {
  return z_try_length(first) * 100 + z_try_length(second);
}

static inline int z_try_format(const char *format, ...) {
  char buffer[128];
  va_list values;
  va_start(values, format);
  int length = vsnprintf(buffer, sizeof(buffer), format, values);
  va_end(values);
  return length;
}
