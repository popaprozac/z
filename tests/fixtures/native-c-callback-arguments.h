#ifndef Z_TEST_NATIVE_C_CALLBACK_ARGUMENTS_H
#define Z_TEST_NATIVE_C_CALLBACK_ARGUMENTS_H

#include <stddef.h>
#include <stdint.h>

/* Opaque to the importer: the implementation below reads private storage. */
typedef struct ZCbThing ZCbThing;
typedef struct ZCbOpaque *ZCbOpaqueRef;
/* A context spelled through a typedef, as GLib's gpointer. */
typedef void *z_cb_pointer;
typedef enum ZCbKind { Z_CB_SMALL = 1, Z_CB_LARGE = 2 } ZCbKind;

typedef void (*ZCbVisitor)(const ZCbThing *thing, void *context);
/* The context comes first, as in sqlite3_exec and Expat. */
typedef int32_t (*ZCbRowCallback)(z_cb_pointer context, int32_t count, ZCbKind kind, ZCbOpaqueRef ref);
typedef int32_t (*ZCbCheck)(ZCbThing *thing, void *context);
typedef void (*ZCbRelease)(void *context);

struct z_cb_thing_storage { int value; };
struct z_cb_opaque_storage { int id; };
static struct z_cb_thing_storage z_cb_things[3] = { {10}, {20}, {12} };
static struct z_cb_opaque_storage z_cb_opaque = { 7 };
static ZCbCheck z_cb_saved_check = 0;
static void *z_cb_saved_context = 0;
static ZCbRelease z_cb_saved_release = 0;

static inline int z_cb_thing_value(const ZCbThing *thing) {
  return ((const struct z_cb_thing_storage *)thing)->value;
}

static inline int z_cb_opaque_id(ZCbOpaqueRef ref) {
  return ((struct z_cb_opaque_storage *)ref)->id;
}

static inline void z_cb_visit(ZCbVisitor visitor, void *context) {
  for (int index = 0; index < 3; index++) visitor((const ZCbThing *)&z_cb_things[index], context);
  visitor(NULL, context);
}

static inline int32_t z_cb_rows(z_cb_pointer context, ZCbRowCallback callback) {
  return callback(context, 2, Z_CB_LARGE, (ZCbOpaqueRef)&z_cb_opaque)
    + callback(context, 1, Z_CB_SMALL, NULL);
}

static inline void z_cb_watch(ZCbCheck check, void *context, ZCbRelease release) {
  z_cb_saved_check = check;
  z_cb_saved_context = context;
  z_cb_saved_release = release;
}

static inline void z_cb_watch_any(ZCbCheck check, void *context, ZCbRelease release) {
  z_cb_watch(check, context, release);
}

static inline int32_t z_cb_fire(int32_t index) {
  if (!z_cb_saved_check) return -1;
  return z_cb_saved_check(index < 0 ? NULL : (ZCbThing *)&z_cb_things[index], z_cb_saved_context);
}

static inline void z_cb_unwatch(void) {
  ZCbRelease release = z_cb_saved_release;
  void *context = z_cb_saved_context;
  z_cb_saved_check = 0;
  z_cb_saved_context = 0;
  z_cb_saved_release = 0;
  if (release) release(context);
}

#endif
