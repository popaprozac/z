#ifndef Z_TEST_NATIVE_CALLBACK_SHARED_HANDLES_H
#define Z_TEST_NATIVE_CALLBACK_SHARED_HANDLES_H

#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>

/* A counted object whose functions carry clang's nullability marks. */
typedef struct ZChObject { int32_t references; } ZChObject;

static inline void *_Nonnull z_ch_ref(void *_Nonnull object) {
  ((ZChObject *)object)->references += 1;
  return object;
}
static inline void z_ch_unref(void *_Nonnull object) {
  if (--((ZChObject *)object)->references == 0) free(object);
}
static inline ZChObject *_Nonnull z_ch_object(void) {
  ZChObject *object = (ZChObject *)malloc(sizeof *object);
  if (object == NULL) abort();
  object->references = 1;
  return object;
}
static inline int32_t z_ch_references(const ZChObject *_Nonnull object) { return object->references; }
static inline ZChObject *_Nullable z_ch_parent(ZChObject *_Nonnull object) { (void)object; return NULL; }

typedef void (*ZChCallback)(void);
typedef void (*ZChHandler)(ZChObject *_Nullable object, void *_Nullable data);
static inline void z_ch_on(
  ZChObject *_Nonnull object, ZChHandler _Nonnull handler, void *_Nullable data,
  void (*_Nonnull release)(void *_Nullable data)
) {
  handler(object, data);
  handler(object, data);
  release(data);
}
static inline void z_ch_on_erased(
  void *_Nonnull object, ZChCallback _Nonnull handler, void *_Nullable data,
  void (*_Nonnull release)(void *_Nullable data)
) {
  ((void (*)(ZChObject *, void *))handler)((ZChObject *)object, data);
  release(data);
}

/* A handle with one owner, lent to a visitor. */
typedef struct ZChFile ZChFile;
struct z_ch_file_storage { int32_t closed; };
static struct z_ch_file_storage z_ch_file = { 0 };
static inline ZChFile *_Nonnull z_ch_open(void) { return (ZChFile *)&z_ch_file; }
static inline void z_ch_close(ZChFile *_Nonnull file) { ((struct z_ch_file_storage *)file)->closed += 1; }
static inline int32_t z_ch_closed(void) { return z_ch_file.closed; }
static inline void z_ch_visit(
  ZChFile *_Nonnull file, void (*_Nonnull visit)(ZChFile *_Nonnull file, void *_Nullable data), void *_Nullable data
) { visit(file, data); }

#endif
