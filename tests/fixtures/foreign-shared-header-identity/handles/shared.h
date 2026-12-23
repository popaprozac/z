#ifndef Z_FOREIGN_SHARED_HANDLE_H
#define Z_FOREIGN_SHARED_HANDLE_H
#include <stdlib.h>
typedef struct ZObject { int references; int value; } ZObject;
static int z_object_live = 0;
static inline ZObject *z_object_new(int value) {
  ZObject *object = malloc(sizeof *object);
  object->references = 1;
  object->value = value;
  z_object_live += 1;
  return object;
}
static inline void *z_object_ref(void *object) { ((ZObject *)object)->references += 1; return object; }
static inline void *z_object_ref_other(void *object) { return z_object_ref(object); }
static inline void z_object_unref(void *object) {
  ZObject *shared = (ZObject *)object;
  shared->references -= 1;
  if (shared->references == 0) { z_object_live -= 1; free(shared); }
}
#endif
