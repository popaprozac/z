#ifndef Z_TEST_NATIVE_TYPEDEF_HANDLES_H
#define Z_TEST_NATIVE_TYPEDEF_HANDLES_H

#include <stdlib.h>
#include <string.h>

/* Core Foundation's shape: a const struct pointer typedef, released through
   an untyped `const void *` function like CFRelease(CFTypeRef). */
typedef const void *ZTypedefAnyRef;
typedef const struct ZTypedefAllocator *ZTypedefAllocatorRef;
typedef const struct ZTypedefText *ZTypedefTextRef;

/* free's shape: a mutable struct pointer typedef released through `void *`. */
typedef struct ZTypedefBuffer *ZTypedefBufferRef;

struct ZTypedefText {
  int length;
};

struct ZTypedefBuffer {
  int capacity;
};

static int z_typedef_released = 0;

static inline ZTypedefTextRef z_typedef_text_create(
  ZTypedefAllocatorRef allocator,
  const char *text
) {
  (void)allocator;
  struct ZTypedefText *value = (struct ZTypedefText *)malloc(sizeof(struct ZTypedefText));
  if (value == NULL) return NULL;
  value->length = (int)strlen(text);
  return value;
}

static inline int z_typedef_text_length(ZTypedefTextRef text) {
  return text->length;
}

/* The same C type spelled without its typedef is the same Z handle. */
static inline int z_typedef_text_spelled_length(const struct ZTypedefText *text) {
  return text->length;
}

static inline void z_typedef_release(ZTypedefAnyRef value) {
  z_typedef_released += 1;
  free((void *)value);
}

static inline ZTypedefBufferRef z_typedef_buffer_create(int capacity) {
  ZTypedefBufferRef buffer = (ZTypedefBufferRef)malloc(sizeof(struct ZTypedefBuffer));
  if (buffer == NULL) return NULL;
  buffer->capacity = capacity;
  return buffer;
}

static inline int z_typedef_buffer_open(int capacity, ZTypedefBufferRef *output) {
  if (capacity < 0) return -1;
  *output = z_typedef_buffer_create(capacity);
  return *output == NULL ? -2 : 0;
}

static inline int z_typedef_buffer_capacity(ZTypedefBufferRef buffer) {
  return buffer->capacity;
}

static inline void z_typedef_buffer_free(void *buffer) {
  z_typedef_released += 10;
  free(buffer);
}

/* Native parameter names spelled like Z keywords. */
static inline int z_typedef_register(ZTypedefTextRef in, int scope, int select) {
  return in->length * 100 + scope * 10 + select;
}

/* A plain struct typedef with a typed release, whose reader borrows
   `const ZTypedefNode *`. */
typedef struct ZTypedefNode {
  int value;
} ZTypedefNode;

static inline ZTypedefNode *z_typedef_node_create(int value) {
  ZTypedefNode *node = (ZTypedefNode *)malloc(sizeof(ZTypedefNode));
  if (node != NULL) node->value = value;
  return node;
}

static inline int z_typedef_node_value(const ZTypedefNode *node) {
  return node->value;
}

static inline void z_typedef_node_free(ZTypedefNode *node) {
  z_typedef_released += 100;
  free(node);
}

/* GLib's shape: a mutable handle released through a `void *` typedef, like
   g_object_unref(gpointer). */
typedef void *ZTypedefPointer;

typedef struct ZTypedefObject {
  int value;
} ZTypedefObject;

static inline ZTypedefObject *z_typedef_object_new(int value) {
  ZTypedefObject *object = (ZTypedefObject *)malloc(sizeof(ZTypedefObject));
  if (object != NULL) object->value = value;
  return object;
}

static inline int z_typedef_object_value(ZTypedefObject *object) {
  return object->value;
}

static inline void z_typedef_object_unref(ZTypedefPointer object) {
  z_typedef_released += 1000;
  free(object);
}

static inline int z_typedef_released_count(void) {
  return z_typedef_released;
}

#endif
