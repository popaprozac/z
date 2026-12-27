#ifndef Z_TEST_NATIVE_C_OWNERSHIP_AND_TEXT_H
#define Z_TEST_NATIVE_C_OWNERSHIP_AND_TEXT_H

#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* A counted object, and functions that own what they are given. */
typedef struct ZCoObject { int32_t references; } ZCoObject;

static inline ZCoObject *z_co_ref(ZCoObject *object) { object->references += 1; return object; }
static inline void z_co_unref(ZCoObject *object) { if (--object->references == 0) free(object); }
static inline ZCoObject *z_co_object(void) {
  ZCoObject *object = (ZCoObject *)malloc(sizeof *object);
  if (object == NULL) abort();
  object->references = 1;
  return object;
}
static inline int32_t z_co_references(const ZCoObject *object) { return object->references; }
static inline void z_co_take(ZCoObject *object) { z_co_unref(object); }
static inline void z_co_take_maybe(ZCoObject *object) { if (object != NULL) z_co_unref(object); }
static inline const char *z_co_label(const ZCoObject *object) { (void)object; return "label"; }

static inline void z_co_show(ZCoObject *object, void (*shown)(ZCoObject *object, void *data), void *data) {
  shown(object, data);
}

/* Text the library keeps, and text the caller frees. */
static inline const char *z_co_name(void) { return "name"; }
static inline char *z_co_made(void) {
  char *text = (char *)malloc(5);
  if (text == NULL) abort();
  memcpy(text, "made", 5);
  return text;
}
static inline int32_t z_co_length(const char *text) { return (int32_t)strlen(text); }

__attribute__((format(printf, 1, 2)))
static inline void z_co_print(const char *format, ...) {
  va_list arguments;
  va_start(arguments, format);
  vprintf(format, arguments);
  va_end(arguments);
  fflush(stdout);
}

static int32_t z_co_steps = 0;
static inline double z_co_step(double by) { z_co_steps += 1; return z_co_steps * by; }

#endif
