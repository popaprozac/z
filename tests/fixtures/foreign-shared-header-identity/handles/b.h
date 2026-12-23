#include "shared.h"
static inline ZObject *b_make(int value) { return z_object_new(value); }
static inline int b_value(ZObject *object) { return object->value; }
static inline int b_live(void) { return z_object_live; }
