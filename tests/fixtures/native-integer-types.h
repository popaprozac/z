#ifndef Z_NATIVE_INTEGER_TYPES_H
#define Z_NATIVE_INTEGER_TYPES_H

#include <stdint.h>
#include <stdlib.h>
#include <string.h>

// Windows' shapes: `long` types behind names of their own, pointers to them
// named too, and a handle filled through a named pointer type.
typedef long ZintStatus;
typedef unsigned long ZintCount;
typedef ZintCount *ZintCountPointer;
struct ZintReader__ { ZintCount left; };
typedef struct ZintReader__ *ZintReader;
typedef ZintReader ZintAnyReader;
typedef ZintAnyReader *ZintReaderPointer;

// As `DWORD` in a header that declares Windows' names for other systems too:
// the system that compiles the C may give it another type.
#ifdef ZINT_OTHER_SYSTEM
typedef unsigned long ZintMark;
#else
typedef uint32_t ZintMark;
#endif
typedef ZintMark *ZintMarkPointer;
static inline int zint_mark(int value, ZintMark *mark, ZintMarkPointer next) {
  *mark = (ZintMark)value;
  *next = (ZintMark)value + 1;
  return 1;
}

static inline ZintCount zint_count(int value) { return (ZintCount)value; }
static inline long long zint_wide(int value) { return value; }

static inline ZintStatus zint_open(ZintCount left, void *reserved, ZintReaderPointer reader) {
  (void)reserved;
  *reader = NULL;
  if (left == 0) return 5;
  *reader = (ZintReader)calloc(1, sizeof(struct ZintReader__));
  if (*reader == NULL) abort();
  (*reader)->left = left;
  return 0;
}

static inline int zint_close(ZintAnyReader reader) { free(reader); return 1; }

static inline ZintStatus zint_read(ZintReader reader, void *to, ZintCount room, ZintCountPointer count) {
  if (reader->left == 0) return 6;
  *count = reader->left < room ? reader->left : room;
  memset(to, 7, *count);
  reader->left -= *count;
  return 0;
}

// Leaves the output alone when it fails, as many functions do.
static inline int zint_half(ZintCount value, unsigned long *half) {
  if (value % 2 != 0) return 0;
  *half = value / 2;
  return 1;
}

static inline void zint_twice(long long *value) { *value *= 2; }
static inline int zint_check(const int *value) { return *value == 4 ? 0 : 1; }
static inline int zint_same(const long long *value, const unsigned long *count) { return *value == (long long)*count; }

// As `RECT` and `LPRECT`: a struct with a second name, and a name for a pointer
// to it. One function borrows the pointer, others fill the struct and change it.
typedef struct tagZintArea { ZintCount width; ZintCount height; } ZintArea, *ZintAreaPointer;
static inline int zint_empty(ZintAreaPointer area) { return area->width == 0; }
static inline int zint_area(ZintReader reader, ZintAreaPointer area) {
  area->width = reader->left;
  area->height = 2;
  return 1;
}
static inline void zint_widen(ZintAreaPointer area) { area->width += 1; }

// Numbers whose values a library holds, as this header does for its own. The
// last may change, so it isn't a constant.
extern const ZintCount zint_most;
extern const ZintMark zint_first_mark;
extern const double zint_ratio;
extern int zint_opened;
const ZintCount zint_most = 40;
const ZintMark zint_first_mark = 7;
const double zint_ratio = 1.5;
int zint_opened = 0;

#endif
