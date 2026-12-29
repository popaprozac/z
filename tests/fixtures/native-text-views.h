#pragma once
#include <stddef.h>
#include <string.h>

static inline size_t text_size(const char *text) { return strlen(text); }

static inline size_t text_sizes(const char *left, const char *right) {
  return strlen(left) * 100 + strlen(right);
}

// Gives a pointer into the text it was given.
static inline const char *text_after(const char *text, const char *mark) {
  const char *found = strstr(text, mark);
  return found == NULL ? "" : found + strlen(mark);
}
