#ifndef Z_FOREIGN_HANDLE_TEMPORARIES_H
#define Z_FOREIGN_HANDLE_TEMPORARIES_H
#include <stdlib.h>
typedef struct ZPen { int width; } ZPen;
typedef struct ZNode { int references; int value; struct ZNode *child; } ZNode;
typedef struct ZInk { int *drops; int length; } ZInk;
static int z_pens_closed = 0;
static int z_nodes_live = 0;
static int z_inks_freed = 0;
static inline ZPen *pen_open(int width) {
  ZPen *pen = malloc(sizeof *pen);
  pen->width = width;
  return pen;
}
static inline ZPen *pen_find(int width) { return width > 0 ? pen_open(width) : NULL; }
static inline void pen_close(ZPen *pen) { z_pens_closed += 1; free(pen); }
static inline int pen_width(ZPen *pen) { return pen ? pen->width : -1; }
static inline int pen_check(ZPen *pen, int width) { return pen->width == width ? 0 : pen->width; }
static inline int pens_closed(void) { return z_pens_closed; }
static inline ZNode *node_new(int value) {
  ZNode *node = calloc(1, sizeof *node);
  node->references = 1;
  node->value = value;
  z_nodes_live += 1;
  return node;
}
static inline void *node_ref(void *node) { ((ZNode *)node)->references += 1; return node; }
static inline void node_unref(void *shared) {
  ZNode *node = shared;
  node->references -= 1;
  if (node->references > 0) return;
  if (node->child) node_unref(node->child);
  free(node);
  z_nodes_live -= 1;
}
static inline void node_add(ZNode *parent, ZNode *child) { parent->child = node_ref(child); }
static inline int node_child(ZNode *parent) { return parent->child->value; }
static inline int nodes_live(void) { return z_nodes_live; }
static inline ZInk ink_new(int length) {
  ZInk ink = { malloc(sizeof(int) * (size_t)length), length };
  return ink;
}
static inline void ink_free(ZInk ink) { z_inks_freed += 1; free(ink.drops); }
static inline int ink_length(ZInk ink) { return ink.length; }
static inline int ink_length_at(const ZInk *ink) { return ink->length; }
static inline int inks_freed(void) { return z_inks_freed; }
#endif
