#ifndef Z_TEST_NATIVE_C_CALLBACK_SIGNAL_OVERLOADS_H
#define Z_TEST_NATIVE_C_CALLBACK_SIGNAL_OVERLOADS_H

#include <stdint.h>
#include <string.h>

/* GObject-style spellings: every instance and context is a gpointer. */
typedef void *z_so_pointer;
typedef int32_t z_so_boolean;

/* Opaque to the importer: the implementation below reads private storage. */
typedef struct ZSoButton ZSoButton;
typedef struct ZSoWindow ZSoWindow;
typedef struct ZSoClosure { int32_t ref_count; } ZSoClosure;

struct z_so_widget_storage { int32_t id; };
static struct z_so_widget_storage z_so_button_storage = { 7 };
static struct z_so_widget_storage z_so_window_storage = { 9 };
static ZSoClosure z_so_closure = { 1 };

static inline ZSoButton *z_so_button(void) { return (ZSoButton *)&z_so_button_storage; }
static inline ZSoWindow *z_so_window(void) { return (ZSoWindow *)&z_so_window_storage; }
static inline int32_t z_so_button_id(ZSoButton *button) { return ((struct z_so_widget_storage *)button)->id; }
static inline int32_t z_so_window_id(ZSoWindow *window) { return ((struct z_so_widget_storage *)window)->id; }

/* As g_signal_connect_data: the handler's real type depends on the signal. */
typedef void (*ZSoCallback)(void);
typedef void (*ZSoClosureNotify)(z_so_pointer data, ZSoClosure *closure);
struct z_so_handler {
  int32_t signal;
  z_so_pointer instance;
  ZSoCallback handler;
  z_so_pointer data;
  ZSoClosureNotify notify;
};
static struct z_so_handler z_so_handlers[4];
static int32_t z_so_handler_count = 0;

static inline uint64_t z_so_signal_connect(
  z_so_pointer instance,
  const char *detailed_signal,
  ZSoCallback handler,
  z_so_pointer data,
  ZSoClosureNotify destroy_data,
  int32_t flags
) {
  (void)flags;
  int32_t signal = strcmp(detailed_signal, "clicked") == 0 ? 1
    : strcmp(detailed_signal, "close-request") == 0 ? 2 : 0;
  z_so_handlers[z_so_handler_count] = (struct z_so_handler){ signal, instance, handler, data, destroy_data };
  z_so_handler_count += 1;
  return (uint64_t)z_so_handler_count;
}

static inline struct z_so_handler *z_so_find(int32_t signal) {
  for (int32_t index = 0; index < z_so_handler_count; index += 1) {
    if (z_so_handlers[index].signal == signal) return &z_so_handlers[index];
  }
  return 0;
}

static inline int32_t z_so_emit_clicked(void) {
  struct z_so_handler *found = z_so_find(1);
  if (!found) return 0;
  ((void (*)(ZSoButton *, z_so_pointer))found->handler)((ZSoButton *)found->instance, found->data);
  return 1;
}

static inline z_so_boolean z_so_emit_close_request(void) {
  struct z_so_handler *found = z_so_find(2);
  if (!found) return -1;
  return ((z_so_boolean (*)(ZSoWindow *, z_so_pointer))found->handler)((ZSoWindow *)found->instance, found->data);
}

/* Releases every handler, as destroying the instances would. */
static inline int32_t z_so_disconnect_all(void) {
  int32_t released = 0;
  for (int32_t index = 0; index < z_so_handler_count; index += 1) {
    if (z_so_handlers[index].notify) {
      z_so_handlers[index].notify(z_so_handlers[index].data, &z_so_closure);
      released += 1;
    }
  }
  z_so_handler_count = 0;
  return released;
}

#endif
