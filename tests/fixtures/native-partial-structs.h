#pragma once
#include <stddef.h>
#include <stdint.h>

/* It holds its own size, which tells an old library from a new program. */
typedef struct _Timing {
  uint32_t bytes;
  uint32_t rate;
  const char *label;
  void (*changed)(void *data);
  double scale;
  uint64_t history[4];
} Timing;

static inline int timing_read(Timing *timing) {
  if (timing->bytes != sizeof(Timing)) return 1;
  if (timing->label != NULL || timing->changed != NULL) return 2;
  for (int index = 0; index < 4; index += 1) if (timing->history[index] != 0) return 3;
  if (timing->rate == 0) timing->rate = 60;
  timing->label = "read";
  return 0;
}

static inline int timing_was_read(const Timing *timing) { return timing->label != NULL; }

typedef enum Border { BORDER_THIN = 1, BORDER_WIDE = 2 } Border;

typedef struct _Corner {
  uint16_t size;
  int32_t x;
  int32_t y;
} Corner;

typedef struct _Panel {
  int32_t width;
  int32_t height;
  Border border;
  Corner corner;
  void *owner;
} Panel;

static inline int64_t panel_area(Panel panel) {
  return panel.owner == NULL ? (int64_t)panel.width * panel.height : -1;
}

static inline Panel panel_wider(Panel panel, int32_t by) {
  panel.width += by;
  return panel;
}

static inline int corner_size(const Corner *corner) { return corner->size == sizeof(Corner); }
