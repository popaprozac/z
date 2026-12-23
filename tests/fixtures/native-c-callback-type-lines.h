#ifndef Z_TEST_NATIVE_C_CALLBACK_TYPE_LINES_H
#define Z_TEST_NATIVE_C_CALLBACK_TYPE_LINES_H

#include <stddef.h>
#include <stdint.h>

/* GLib-style spellings: a context through gpointer, an int boolean. */
typedef void *z_tl_pointer;
typedef int32_t z_tl_boolean;

/* Opaque to the importer: the implementation below reads private storage. */
typedef struct ZTlContext ZTlContext;
typedef struct ZTlItem ZTlItem;
typedef struct ZTlButton ZTlButton;
/* A complete record the release receives and ignores, as GClosure. */
typedef struct ZTlClosure { int32_t ref_count; } ZTlClosure;

struct z_tl_context_storage { int32_t id; };
struct z_tl_item_storage { int32_t value; };
struct z_tl_button_storage { int32_t id; };
static struct z_tl_context_storage z_tl_default_context = { 5 };
static struct z_tl_item_storage z_tl_item = { 40 };
static struct z_tl_button_storage z_tl_button = { 7 };
static ZTlClosure z_tl_closure = { 1 };

static inline ZTlContext *z_tl_context_default(void) { return (ZTlContext *)&z_tl_default_context; }
/* NULL means the default context, as in g_main_context_iteration. */
static inline int32_t z_tl_context_iterate(ZTlContext *context, int32_t block) {
  struct z_tl_context_storage *storage = context ? (struct z_tl_context_storage *)context : &z_tl_default_context;
  return storage->id * 10 + block + (context ? 0 : 100);
}
static inline int32_t z_tl_item_value(ZTlItem *item) { return ((struct z_tl_item_storage *)item)->value; }
static inline ZTlButton *z_tl_button_get(void) { return (ZTlButton *)&z_tl_button; }
static inline int32_t z_tl_button_id(ZTlButton *button) { return ((struct z_tl_button_storage *)button)->id; }

/* The header leaves the item's nullability unstated. */
typedef int32_t (*ZTlVisit)(ZTlItem *item, void *data);
static inline int32_t z_tl_visit(ZTlVisit visit, void *data, int32_t pass_null) {
  return visit(pass_null ? NULL : (ZTlItem *)&z_tl_item, data);
}

/* An erased callback type and a two-parameter release, as GCallback and
   GClosureNotify in g_signal_connect_data. */
typedef void (*ZTlCallback)(void);
typedef void (*ZTlClosureNotify)(z_tl_pointer data, ZTlClosure *closure);
static ZTlCallback z_tl_handler = 0;
static z_tl_pointer z_tl_data = 0;
static ZTlClosureNotify z_tl_notify = 0;
static inline void z_tl_connect(ZTlButton *instance, ZTlCallback handler, z_tl_pointer data, ZTlClosureNotify notify) {
  (void)instance;
  z_tl_handler = handler;
  z_tl_data = data;
  z_tl_notify = notify;
}
static inline z_tl_boolean z_tl_emit(void) {
  return ((z_tl_boolean (*)(ZTlButton *, z_tl_pointer))z_tl_handler)((ZTlButton *)&z_tl_button, z_tl_data);
}
static inline int32_t z_tl_disconnect(void) {
  ZTlClosureNotify notify = z_tl_notify;
  z_tl_pointer data = z_tl_data;
  z_tl_handler = 0;
  z_tl_data = 0;
  z_tl_notify = 0;
  if (notify) notify(data, &z_tl_closure);
  return z_tl_closure.ref_count;
}

#endif
