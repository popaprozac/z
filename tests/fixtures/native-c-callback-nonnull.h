#ifndef Z_TEST_NATIVE_C_CALLBACK_NONNULL_H
#define Z_TEST_NATIVE_C_CALLBACK_NONNULL_H

#include <stddef.h>
#include <stdint.h>

/* Clang's nullability marks the callback's handle non-null; a header that
   uses it annotates every pointer. */
typedef struct ZCbItem ZCbItem;
typedef int32_t (*ZCbItemCheck)(ZCbItem *_Nonnull item, void *_Nullable context);

struct z_cb_item_storage { int value; };
static struct z_cb_item_storage z_cb_items[2] = { {5}, {9} };

static inline int z_cb_item_value(const ZCbItem *_Nonnull item) {
  return ((const struct z_cb_item_storage *)item)->value;
}

/* A negative index breaks the header's promise and passes NULL. */
static inline int32_t z_cb_item_check(int32_t index, ZCbItemCheck _Nonnull check, void *_Nullable context) {
  return check(index < 0 ? (ZCbItem *_Nonnull)NULL : (ZCbItem *)&z_cb_items[index], context);
}

#endif
