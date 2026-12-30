#ifndef Z_NATIVE_BYTE_BUFFERS_H
#define Z_NATIVE_BYTE_BUFFERS_H

#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

typedef struct ZBufStore {
  unsigned char kept[64];
  size_t count;
} ZBufStore;

static inline int zbuf_sum(const unsigned char *data, size_t length) {
  int total = 0;
  for (size_t index = 0; index < length; index += 1) total += data[index];
  return total;
}

// As Windows does: a 32-bit count, and no `const` on what it only reads.
static inline int zbuf_sum32(unsigned char *data, uint32_t count) { return zbuf_sum(data, count); }

// As SQLite does: a signed count.
static inline int zbuf_first(const void *data, int count) {
  return count == 0 ? -1 : ((const unsigned char *)data)[0];
}

static inline uint8_t zbuf_tiny(const char *data, uint8_t count) { return count == 0 ? 0 : (uint8_t)data[count - 1]; }

static inline void zbuf_fill(void *to, size_t room, unsigned char value) { memset(to, value, room); }

// Fills what fits, and says how much it wrote.
static inline int zbuf_read(ZBufStore *store, void *to, uint32_t room, uint32_t *wrote) {
  *wrote = store->count < room ? (uint32_t)store->count : room;
  memcpy(to, store->kept, *wrote);
  return 0;
}

static inline void zbuf_mix(const unsigned char *left, size_t left_count, unsigned char *right, size_t right_count) {
  for (size_t index = 0; index < right_count && index < left_count; index += 1) right[index] ^= left[index];
}

static inline ZBufStore *zbuf_open(const unsigned char *data, size_t length) {
  if (length > sizeof(((ZBufStore *)0)->kept)) return NULL;
  ZBufStore *store = (ZBufStore *)calloc(1, sizeof(ZBufStore));
  if (store == NULL) abort();
  if (length > 0) memcpy(store->kept, data, length);
  store->count = length;
  return store;
}

static inline void zbuf_close(ZBufStore *store) { free(store); }

// As sysctlbyname does: `length` brings the room, and takes the size away.
static inline int zbuf_take(ZBufStore *store, void *to, size_t *length) {
  size_t room = *length;
  *length = store->count;
  if (room < store->count) return 1;
  memcpy(to, store->kept, store->count);
  return 0;
}

// As Windows does: a 32-bit length, here one the function leaves alone.
static inline int zbuf_mark(unsigned char *to, uint32_t *length) {
  if (*length > 0) to[*length - 1] = 77;
  return (int)*length;
}

static inline void zbuf_pinch(char *to, uint8_t *length) { if (*length > 0) to[0] = 1; *length = 1; }

static inline int zbuf_put(ZBufStore *store, const void *data, int count, int mode) {
  if (mode != 7 || count > (int)sizeof(store->kept)) return 3;
  memcpy(store->kept, data, (size_t)count);
  store->count = (size_t)count;
  return 0;
}

#define ZBUF_COPY 7

#endif
