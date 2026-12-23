#include "shared.h"
static inline ZObject *a_make(int value) { return z_object_new(value); }
static inline int a_value(ZObject *object) { return object->value; }
static inline int a_live(void) { return z_object_live; }
