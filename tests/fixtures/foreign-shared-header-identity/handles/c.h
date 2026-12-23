#include "shared.h"
static inline ZObject *c_make(int value) { return z_object_new(value); }
static inline int c_value(ZObject *object) { return object->value; }
static inline int c_live(void) { return z_object_live; }
