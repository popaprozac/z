#ifndef Z_TEST_NATIVE_SHARED_HANDLES_H
#define Z_TEST_NATIVE_SHARED_HANDLES_H

#include <stdlib.h>

/* GObject's shape: a reference-counted object whose constructors may return
   a floating reference, with take, release, and claim functions that accept
   any object through `void *`, as g_object_ref, g_object_unref, and
   g_object_ref_sink accept gpointer. */
typedef struct ZSharedObject ZSharedObject;

struct ZSharedObject {
  int references;
  int floating;
  int value;
};

static int z_shared_live = 0;
/* A container's reference, as a GTK parent widget holds its children. */
static ZSharedObject *z_shared_kept = NULL;

static inline void *z_shared_ref(void *object) {
  ((ZSharedObject *)object)->references += 1;
  return object;
}

static inline void z_shared_unref(void *object) {
  ZSharedObject *shared = (ZSharedObject *)object;
  shared->references -= 1;
  if (shared->references == 0) {
    z_shared_live -= 1;
    free(shared);
  }
}

static inline void *z_shared_ref_sink(void *object) {
  ZSharedObject *shared = (ZSharedObject *)object;
  if (shared->floating) shared->floating = 0;
  else shared->references += 1;
  return object;
}

static inline ZSharedObject *z_shared_create(int value, int floating) {
  ZSharedObject *shared = (ZSharedObject *)malloc(sizeof(ZSharedObject));
  if (shared == NULL) abort();
  shared->references = 1;
  shared->floating = floating;
  shared->value = value;
  z_shared_live += 1;
  return shared;
}

/* gtk_label_new's shape: a floating reference the caller does not own. */
static inline ZSharedObject *z_shared_new_floating(int value) {
  return z_shared_create(value, 1);
}

/* g_file_new_for_path's shape: a full reference the caller owns. */
static inline ZSharedObject *z_shared_new_full(int value) {
  return z_shared_create(value, 0);
}

/* A getter: the container keeps its own reference. */
static inline ZSharedObject *z_shared_keep(int value) {
  if (z_shared_kept == NULL) z_shared_kept = z_shared_create(value, 0);
  return z_shared_kept;
}

static inline ZSharedObject *z_shared_find(int value) {
  if (z_shared_kept != NULL && z_shared_kept->value == value) return z_shared_kept;
  return NULL;
}

static inline int z_shared_drop_kept(void) {
  if (z_shared_kept == NULL) return 0;
  z_shared_unref(z_shared_kept);
  z_shared_kept = NULL;
  return 1;
}

/* A getter whose object no one has claimed yet: it is for the container. */
static ZSharedObject z_shared_static = { 1, 1, 8 };
static inline ZSharedObject *z_shared_held(void) { return &z_shared_static; }
static inline int z_shared_held_references(void) {
  return z_shared_static.floating ? z_shared_static.references : -1;
}

static inline int z_shared_value(ZSharedObject *object) {
  return object->value;
}

static inline int z_shared_references(ZSharedObject *object) {
  return object->references;
}

static inline int z_shared_live_count(void) {
  return z_shared_live;
}

#endif
