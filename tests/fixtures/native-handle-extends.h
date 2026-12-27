#ifndef Z_TEST_NATIVE_HANDLE_EXTENDS_H
#define Z_TEST_NATIVE_HANDLE_EXTENDS_H

#include <stdbool.h>
#include <stddef.h>
#include <stdlib.h>

/* GTK's shape: every object is a Part, C's constructors all return Part *,
   and the library can say at run time what an object is. */
typedef struct Part Part;
typedef struct Button Button;
typedef struct Toggle Toggle;
typedef struct Label Label;
typedef struct Plain Plain;

typedef enum PartKind { PART_PLAIN, PART_LABEL, PART_BUTTON, PART_TOGGLE } PartKind;

struct Part {
  int references;
  int floating;
  PartKind kind;
  int width;
  int presses;
};

static int part_live = 0;
static int part_questions = 0;

static inline void *part_ref(void *object) {
  ((Part *)object)->references += 1;
  return object;
}

static inline void *part_claim(void *object) {
  Part *part = (Part *)object;
  if (part->floating) part->floating = 0;
  else part->references += 1;
  return object;
}

static inline void part_unref(void *object) {
  Part *part = (Part *)object;
  part->references -= 1;
  if (part->references == 0) {
    part_live -= 1;
    free(part);
  }
}

static inline Part *part_new(PartKind kind, int width) {
  Part *part = (Part *)malloc(sizeof(Part));
  part->references = 1;
  part->floating = 1;
  part->kind = kind;
  part->width = width;
  part->presses = 0;
  part_live += 1;
  return part;
}

static inline int part_live_count(void) { return part_live; }
static inline int part_question_count(void) { return part_questions; }

static inline int button_type(void) { return PART_BUTTON; }

/* A Toggle is a Button too, as GObject's type check follows the parents. */
static inline bool part_is_a(const void *object, int type) {
  int kind = (int)((const Part *)object)->kind;
  part_questions += 1;
  return kind == type || (type == PART_BUTTON && kind == PART_TOGGLE);
}

static inline PartKind part_kind(const Part *part) { return part->kind; }
static inline int part_width(const Part *part) { return part->width; }
static inline void part_resize(Part *part, int width) { part->width = width; }
static inline int part_references(const Part *part) { return part->references; }

static inline Part *button_new(int width) { return part_new(PART_BUTTON, width); }
static inline Part *toggle_new(int width) { return part_new(PART_TOGGLE, width); }
static inline Part *label_new(int width) { return part_new(PART_LABEL, width); }
/* Says it is a button, and is not. */
static inline Part *button_impostor(void) { return part_new(PART_LABEL, 1); }
static inline Part *button_missing(void) { return NULL; }

static inline void button_press(Button *button) { ((Part *)button)->presses += 1; }
static inline int button_presses(const Button *button) { return ((const Part *)button)->presses; }
static inline int toggle_on(const Toggle *toggle) { return ((const Part *)toggle)->presses % 2; }

/* Keeps a reference of its own, as a container does. */
static Part *part_kept = NULL;
static inline void part_keep(Part *part) {
  if (part_kept != NULL) part_unref(part_kept);
  part_kept = part == NULL ? NULL : (Part *)part_claim(part);
}
static inline Part *part_current(void) { return part_kept; }

/* Consumes the caller's reference. */
static inline int part_close(Part *part) {
  int width = part->width;
  part_unref(part);
  return width;
}

typedef void (*PartVisit)(Part *part, void *data);
static inline void part_visit(Part *part, PartVisit visit, void *data) { visit(part, data); }

#endif
