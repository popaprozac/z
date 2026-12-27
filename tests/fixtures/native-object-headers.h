#ifndef Z_TEST_NATIVE_OBJECT_HEADERS_H
#define Z_TEST_NATIVE_OBJECT_HEADERS_H

#include <stdint.h>
#include <string.h>

/* As GLib: C text through a typedef, and an object that starts with its parent. */
typedef char z_oh_char;
typedef struct ZOhObject { int32_t references; int32_t id; } ZOhObject;
typedef struct ZOhWidget { ZOhObject parent; int32_t width; } ZOhWidget;
typedef struct ZOhLabel { ZOhWidget parent; const z_oh_char *text; } ZOhLabel;

static ZOhObject z_oh_object_storage = { 1, 7 };

static inline void *z_oh_ref(void *object) { ((ZOhObject *)object)->references += 1; return object; }
static inline void z_oh_unref(void *object) { ((ZOhObject *)object)->references -= 1; }
static inline ZOhObject *z_oh_object(void) { return &z_oh_object_storage; }
static inline int32_t z_oh_label_size(const ZOhLabel *label) { return label ? 1 : 0; }

/* Text in each place it can stand. */
static inline int32_t z_oh_length(const z_oh_char *text) { return (int32_t)strlen(text); }
static inline int32_t z_oh_lent_length(const z_oh_char *text) { return (int32_t)strlen(text); }
static inline const z_oh_char *z_oh_name(const ZOhObject *object) { return object ? "object" : ""; }
static inline z_oh_char *z_oh_nickname(const ZOhObject *object) { static z_oh_char name[] = "obj"; return object ? name : name + 3; }

typedef void (*ZOhCallback)(void);
static inline void z_oh_on(
  void *instance, const z_oh_char *signal, ZOhCallback handler, void *data, void (*release)(void *data)
) {
  if (strcmp(signal, "clicked") == 0) ((void (*)(ZOhObject *, void *))handler)((ZOhObject *)instance, data);
  release(data);
}

#endif
