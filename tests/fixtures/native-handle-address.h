#ifndef Z_TEST_NATIVE_HANDLE_ADDRESS_H
#define Z_TEST_NATIVE_HANDLE_ADDRESS_H

#include <stdint.h>
#include <stdlib.h>

/* Carbon's shapes: an event target the library owns and lends, and a hotkey
   reference the caller owns until it unregisters it. A fired hotkey event
   names its reference only by address, typed as an integer, as AppKit's
   NSEvent.data1 does. */
typedef struct ZAddressTarget ZAddressTarget;
typedef struct ZAddressHotKey *ZAddressHotKeyRef;

/* GObject's shape: a reference-counted object taken and released through
   `void *`, as g_object_ref and g_object_unref are. */
typedef struct ZAddressShared ZAddressShared;

struct ZAddressTarget {
  int unused;
};

struct ZAddressHotKey {
  int id;
};

struct ZAddressShared {
  int references;
};

static ZAddressTarget z_address_application = { 0 };
static int z_address_unregistered = 0;

static inline ZAddressTarget *z_address_application_target(void) {
  return &z_address_application;
}

static inline int z_address_register(int id, ZAddressHotKeyRef *output) {
  ZAddressHotKeyRef hotKey = (ZAddressHotKeyRef)malloc(sizeof(struct ZAddressHotKey));
  if (hotKey == NULL) return -1;
  hotKey->id = id;
  *output = hotKey;
  return 0;
}

static inline void z_address_unregister(ZAddressHotKeyRef hotKey) {
  z_address_unregistered += 1;
  free(hotKey);
}

static inline long z_address_event_data(ZAddressHotKeyRef hotKey) {
  return (long)(intptr_t)hotKey;
}

static inline ZAddressShared *z_address_shared_create(void) {
  ZAddressShared *shared = (ZAddressShared *)malloc(sizeof(ZAddressShared));
  if (shared == NULL) abort();
  shared->references = 1;
  return shared;
}

static inline void *z_address_retain(void *value) {
  ((ZAddressShared *)value)->references += 1;
  return value;
}

static inline void z_address_release(void *value) {
  ZAddressShared *shared = (ZAddressShared *)value;
  shared->references -= 1;
  if (shared->references == 0) free(shared);
}

static inline int z_address_shared_references(const ZAddressShared *shared) {
  return shared->references;
}

/* The addresses C sees, to compare with Z's. */
static inline unsigned long long z_address_of_target(const ZAddressTarget *target) {
  return (unsigned long long)(uintptr_t)target;
}

static inline unsigned long long z_address_of_hotkey(ZAddressHotKeyRef hotKey) {
  return (unsigned long long)(uintptr_t)hotKey;
}

static inline unsigned long long z_address_of_shared(const ZAddressShared *shared) {
  return (unsigned long long)(uintptr_t)shared;
}

static inline int z_address_unregistered_count(void) {
  return z_address_unregistered;
}

#endif
