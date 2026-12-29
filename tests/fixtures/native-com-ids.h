// Calls that give the interface their caller asks for, in the shape of Windows'
// headers: the id of the interface, then an untyped pointer.
#pragma once
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

typedef int32_t HRESULT;
typedef uint32_t ULONG;
typedef uint32_t UINT;
typedef uint32_t DWORD;
typedef int32_t BOOL;
typedef void *LPVOID;
typedef wchar_t *LPWSTR;
typedef struct _GUID {
  uint32_t Data1;
  uint16_t Data2;
  uint16_t Data3;
  uint8_t Data4[8];
} GUID;
typedef GUID IID;
typedef GUID CLSID;
typedef GUID KNOWNFOLDERID;
#define REFGUID const GUID *const
#define REFIID const IID *const
#define REFCLSID const IID *const
#define REFKNOWNFOLDERID const KNOWNFOLDERID *const

typedef struct IUnknown IUnknown;
typedef struct IShape IShape;
typedef struct INamed INamed;
typedef struct IShapeList IShapeList;
typedef struct ISecret ISecret;

typedef struct IUnknownVtbl {
  HRESULT (*QueryInterface)(IUnknown *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(IUnknown *This);
  ULONG (*Release)(IUnknown *This);
} IUnknownVtbl;
struct IUnknown { const struct IUnknownVtbl *lpVtbl; };

typedef struct IShapeVtbl {
  HRESULT (*QueryInterface)(IShape *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(IShape *This);
  ULONG (*Release)(IShape *This);
  HRESULT (*get_Sides)(IShape *This, UINT *sides);
} IShapeVtbl;
struct IShape { const struct IShapeVtbl *lpVtbl; };

// Only a square has it, at an address of its own.
typedef struct INamedVtbl {
  HRESULT (*QueryInterface)(INamed *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(INamed *This);
  ULONG (*Release)(INamed *This);
  HRESULT (*get_Name)(INamed *This, LPWSTR *name);
} INamedVtbl;
struct INamed { const struct INamedVtbl *lpVtbl; };

typedef struct IShapeListVtbl {
  HRESULT (*QueryInterface)(IShapeList *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(IShapeList *This);
  ULONG (*Release)(IShapeList *This);
  HRESULT (*Add)(IShapeList *This, IUnknown *item);
  HRESULT (*GetAt)(IShapeList *This, UINT index, REFIID riid, void **ppv);
  HRESULT (*Begin)(IShapeList *This, UINT *slots, REFIID riid, void **ppv);
  HRESULT (*Counts)(IShapeList *This, REFCLSID kind, UINT *count);
  // An array of ids, as far as the header says.
  HRESULT (*CountsAny)(IShapeList *This, const GUID *kinds, UINT size, UINT *count);
  // The pointer isn't last.
  HRESULT (*Swap)(IShapeList *This, REFIID riid, void **ppv, UINT index);
} IShapeListVtbl;
struct IShapeList { const struct IShapeListVtbl *lpVtbl; };

// The header has no id for it.
typedef struct ISecretVtbl {
  HRESULT (*QueryInterface)(ISecret *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(ISecret *This);
  ULONG (*Release)(ISecret *This);
  HRESULT (*Tell)(ISecret *This);
} ISecretVtbl;
struct ISecret { const struct ISecretVtbl *lpVtbl; };

// Windows keeps the values in a library. Here they follow.
extern const IID IID_IUnknown;
extern const IID IID_IShape;
extern const IID IID_INamed;
extern const IID IID_IShapeList;
extern const CLSID CLSID_Square;
extern const CLSID CLSID_Triangle;
extern const KNOWNFOLDERID FOLDERID_Shapes;
const IID IID_IUnknown = { 0, 0, 0, { 0, 0, 0, 0, 0, 0, 0, 1 } };
const IID IID_IShape = { 0, 0, 0, { 0, 0, 0, 0, 0, 0, 0, 2 } };
const IID IID_INamed = { 0, 0, 0, { 0, 0, 0, 0, 0, 0, 0, 3 } };
const IID IID_IShapeList = { 0, 0, 0, { 0, 0, 0, 0, 0, 0, 0, 4 } };
const CLSID CLSID_Square = { 4, 0, 0, { 0 } };
const CLSID CLSID_Triangle = { 3, 0, 0, { 0 } };
const KNOWNFOLDERID FOLDERID_Shapes = { 70, 0, 0, { 0 } };

static int shape_objects = 0;
static int shape_texts = 0;
static inline int shapes_live(void) { return shape_objects + shape_texts; }

static inline void CoTaskMemFree(void *memory) {
  if (memory != NULL) shape_texts -= 1;
  free(memory);
}
static inline LPWSTR shape_text(const wchar_t *text) {
  const size_t size = (wcslen(text) + 1) * sizeof(wchar_t);
  LPWSTR result = (LPWSTR)malloc(size);
  memcpy(result, text, size);
  shape_texts += 1;
  return result;
}

typedef struct Shape {
  const struct IShapeVtbl *table;
  const struct INamedVtbl *named;
  ULONG owners;
  UINT sides;
} Shape;

static inline Shape *shape_of_name(INamed *This) {
  return (Shape *)(void *)((char *)(void *)This - offsetof(Shape, named));
}
static inline HRESULT shape_give(Shape *self, REFIID riid, void **ppv) {
  const int asked = riid->Data4[7];
  *ppv = asked == 1 || asked == 2 ? (void *)self : asked == 3 && self->sides == 4 ? (void *)&self->named : NULL;
  if (*ppv == NULL) return (HRESULT)0x80004002u;
  self->owners += 1;
  return 0;
}
static inline ULONG shape_drop(Shape *self) {
  const ULONG owners = --self->owners;
  if (owners == 0) {
    free(self);
    shape_objects -= 1;
  }
  return owners;
}
static inline HRESULT shape_query(IShape *This, REFIID riid, void **ppv) { return shape_give((Shape *)(void *)This, riid, ppv); }
static inline ULONG shape_add(IShape *This) { return ++((Shape *)(void *)This)->owners; }
static inline ULONG shape_release(IShape *This) { return shape_drop((Shape *)(void *)This); }
static inline HRESULT shape_sides(IShape *This, UINT *sides) {
  *sides = ((Shape *)(void *)This)->sides;
  return 0;
}
static inline HRESULT name_query(INamed *This, REFIID riid, void **ppv) { return shape_give(shape_of_name(This), riid, ppv); }
static inline ULONG name_add(INamed *This) { return ++shape_of_name(This)->owners; }
static inline ULONG name_release(INamed *This) { return shape_drop(shape_of_name(This)); }
static inline HRESULT name_get(INamed *This, LPWSTR *name) {
  (void)This;
  *name = shape_text(L"square");
  return 0;
}
static const struct IShapeVtbl shape_table = { shape_query, shape_add, shape_release, shape_sides };
static const struct INamedVtbl name_table = { name_query, name_add, name_release, name_get };

typedef struct ShapeList {
  const struct IShapeListVtbl *table;
  ULONG owners;
  UINT length;
  IUnknown *items[4];
} ShapeList;

static inline HRESULT list_query(IShapeList *This, REFIID riid, void **ppv) {
  const int asked = riid->Data4[7];
  *ppv = asked == 1 || asked == 4 ? This : NULL;
  if (*ppv == NULL) return (HRESULT)0x80004002u;
  ((ShapeList *)(void *)This)->owners += 1;
  return 0;
}
static inline ULONG list_add_owner(IShapeList *This) { return ++((ShapeList *)(void *)This)->owners; }
static inline ULONG list_release(IShapeList *This) {
  ShapeList *self = (ShapeList *)(void *)This;
  const ULONG owners = --self->owners;
  if (owners == 0) {
    for (UINT index = 0; index < self->length; index += 1) self->items[index]->lpVtbl->Release(self->items[index]);
    free(self);
    shape_objects -= 1;
  }
  return owners;
}
static inline HRESULT list_add(IShapeList *This, IUnknown *item) {
  ShapeList *self = (ShapeList *)(void *)This;
  if (self->length == 4) return (HRESULT)0x8007000eu;
  item->lpVtbl->AddRef(item);
  self->items[self->length++] = item;
  return 0;
}
static inline HRESULT list_get(IShapeList *This, UINT index, REFIID riid, void **ppv) {
  ShapeList *self = (ShapeList *)(void *)This;
  *ppv = NULL;
  if (index >= self->length) return (HRESULT)0x80070057u;
  return self->items[index]->lpVtbl->QueryInterface(self->items[index], riid, ppv);
}
static inline HRESULT list_begin(IShapeList *This, UINT *slots, REFIID riid, void **ppv) {
  *slots = 4 - ((ShapeList *)(void *)This)->length;
  return list_query(This, riid, ppv);
}
static inline HRESULT list_counts(IShapeList *This, REFCLSID kind, UINT *count) {
  ShapeList *self = (ShapeList *)(void *)This;
  *count = 0;
  for (UINT index = 0; index < self->length; index += 1) {
    if (((Shape *)(void *)self->items[index])->sides == kind->Data1) *count += 1;
  }
  return 0;
}
static inline HRESULT list_counts_any(IShapeList *This, const GUID *kinds, UINT size, UINT *count) {
  *count = 0;
  for (UINT index = 0; index < size; index += 1) {
    UINT found = 0;
    (void)list_counts(This, &kinds[index], &found);
    *count += found;
  }
  return 0;
}
static inline HRESULT list_swap(IShapeList *This, REFIID riid, void **ppv, UINT index) {
  return list_get(This, index, riid, ppv);
}
static const struct IShapeListVtbl list_table = {
  list_query, list_add_owner, list_release, list_add, list_get, list_begin, list_counts, list_counts_any, list_swap,
};

static inline HRESULT CreateShape(REFCLSID rclsid, IUnknown *outer, DWORD context, REFIID riid, LPVOID *ppv) {
  *ppv = NULL;
  if (outer != NULL || context != 1) return (HRESULT)0x80070057u;
  Shape *self = (Shape *)calloc(1, sizeof(*self));
  *self = (Shape){ &shape_table, &name_table, 1, rclsid->Data1 };
  shape_objects += 1;
  const HRESULT status = shape_give(self, riid, ppv);
  shape_drop(self);
  return status;
}
static inline HRESULT CreateShapeList(REFIID riid, void **ppv) {
  ShapeList *self = (ShapeList *)calloc(1, sizeof(*self));
  self->table = &list_table;
  self->owners = 1;
  shape_objects += 1;
  const HRESULT status = list_query((IShapeList *)(void *)self, riid, ppv);
  list_release((IShapeList *)(void *)self);
  return status;
}
// Succeeds without an object when nothing has the number of sides.
static inline HRESULT FindShape(UINT sides, REFIID riid, void **ppv) {
  *ppv = NULL;
  return sides == 3 ? CreateShape(&CLSID_Triangle, NULL, 1, riid, ppv) : 0;
}
static inline HRESULT SearchShape(UINT sides, REFIID riid, void **ppv) { return FindShape(sides, riid, ppv); }
static inline HRESULT CountFolder(REFKNOWNFOLDERID rfid, UINT *count) {
  *count = rfid->Data1;
  return 0;
}
