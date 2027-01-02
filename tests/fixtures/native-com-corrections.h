// Objects in the shape that Windows headers give COM's to C, with the calls
// that a header alone describes wrong: a result or an argument that may be
// null, a success code that matters, more than one output, and a struct that
// might be an array.
#pragma once
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

typedef int32_t HRESULT;
typedef uint32_t ULONG;
typedef int32_t BOOL;
typedef wchar_t WCHAR;
typedef WCHAR *LPWSTR;
typedef const WCHAR *LPCWSTR;
typedef struct _GUID {
  uint32_t Data1;
  uint16_t Data2;
  uint16_t Data3;
  uint8_t Data4[8];
} GUID;
typedef GUID IID;
#define REFIID const IID *
typedef struct HICON__ *HICON;
typedef struct NodeArea { double left; double right; } NodeArea;
typedef const NodeArea *LPCNODEAREA;

typedef struct IUnknown IUnknown;
typedef struct INode INode;
typedef struct INode2 INode2;
typedef struct IStartedHandler IStartedHandler;
typedef struct IPaintHandler IPaintHandler;

typedef struct IUnknownVtbl {
  HRESULT (*QueryInterface)(IUnknown *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(IUnknown *This);
  ULONG (*Release)(IUnknown *This);
} IUnknownVtbl;
struct IUnknown { const struct IUnknownVtbl *lpVtbl; };

// Windows' own headers write a direction before each parameter.
typedef struct INodeVtbl {
  HRESULT (*QueryInterface)(INode *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(INode *This);
  ULONG (*Release)(INode *This);
  /* [propget] */ HRESULT (*get_Name)(INode *This, /* [retval][out] */ LPWSTR *name);
  HRESULT (*put_Name)(INode *This, /* [in] */ LPCWSTR name);
  HRESULT (*get_Parent)(INode *This, /* [retval][out] */ INode **parent);
  HRESULT (*put_Parent)(INode *This, /* [in, unique] */ INode *parent);
  HRESULT (*get_Icon)(INode *This, HICON *icon);
  HRESULT (*put_Icon)(INode *This, HICON icon, // or null for none
    LPCWSTR description);
  HRESULT (*Refresh)(INode *This);
  HRESULT (*Next)(INode *This, ULONG *value);
  HRESULT (*GetHeader)(INode *This, ULONG index, LPWSTR *name, LPWSTR *value);
  HRESULT (*Measure)(INode *This, double *width, BOOL *wide, INode **widest);
  ULONG (*CountOwners)(INode *This, INode *);
} INodeVtbl;
struct INode { const struct INodeVtbl *lpVtbl; };

typedef struct INode2Vtbl {
  HRESULT (*QueryInterface)(INode2 *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(INode2 *This);
  ULONG (*Release)(INode2 *This);
  HRESULT (*get_Name)(INode2 *This, LPWSTR *name);
  HRESULT (*put_Name)(INode2 *This, LPCWSTR name);
  HRESULT (*get_Parent)(INode2 *This, INode **parent);
  HRESULT (*put_Parent)(INode2 *This, INode *parent);
  HRESULT (*get_Icon)(INode2 *This, HICON *icon);
  HRESULT (*put_Icon)(INode2 *This, HICON icon, LPCWSTR description);
  HRESULT (*Refresh)(INode2 *This);
  HRESULT (*Next)(INode2 *This, ULONG *value);
  HRESULT (*GetHeader)(INode2 *This, ULONG index, LPWSTR *name, LPWSTR *value);
  HRESULT (*Measure)(INode2 *This, double *width, BOOL *wide, INode **widest);
  ULONG (*CountOwners)(INode2 *This, INode *);
  HRESULT (*get_Depth)(INode2 *This, ULONG *depth);
  void (*SetArea)(INode2 *This, const NodeArea *area);
  HRESULT (*Clip)(INode2 *This, LPCNODEAREA area, double *size);
  HRESULT (*Tell)(INode2 *This, LPCWSTR name, IStartedHandler *handler);
} INode2Vtbl;
struct INode2 { const struct INode2Vtbl *lpVtbl; };

typedef struct IStartedHandlerVtbl {
  HRESULT (*QueryInterface)(IStartedHandler *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(IStartedHandler *This);
  ULONG (*Release)(IStartedHandler *This);
  HRESULT (*Invoke)(IStartedHandler *This, HRESULT errorCode, INode *node);
} IStartedHandlerVtbl;
struct IStartedHandler { const struct IStartedHandlerVtbl *lpVtbl; };

// A painter that was stopped has no node. It always has a brush and an icon.
typedef struct IPaintHandlerVtbl {
  HRESULT (*QueryInterface)(IPaintHandler *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(IPaintHandler *This);
  ULONG (*Release)(IPaintHandler *This);
  HRESULT (*Invoke)(IPaintHandler *This, INode *node, IUnknown *brush, HICON icon, LPCWSTR note);
} IPaintHandlerVtbl;
struct IPaintHandler { const struct IPaintHandlerVtbl *lpVtbl; };

static const IID IID_IUnknown = { 0, 0, 0, { 0, 0, 0, 0, 0, 0, 0, 1 } };
static const IID IID_IStartedHandler = { 0, 0, 0, { 0, 0, 0, 0, 0, 0, 0, 2 } };

static int node_objects = 0;
static int node_texts = 0;

static inline int node_live_objects(void) { return node_objects; }
static inline int node_live_texts(void) { return node_texts; }

static inline void CoTaskMemFree(void *memory) {
  if (memory != NULL) node_texts -= 1;
  free(memory);
}

static inline LPWSTR node_text(LPCWSTR text) {
  const size_t size = (wcslen(text) + 1) * sizeof(WCHAR);
  LPWSTR result = (LPWSTR)malloc(size);
  memcpy(result, text, size);
  node_texts += 1;
  return result;
}

typedef struct Node {
  const struct INode2Vtbl *table;
  ULONG owners;
  LPWSTR name;
  INode *parent;
  HICON icon;
  ULONG steps;
  BOOL fresh;
  NodeArea area;
} Node;

static inline Node *node_of(INode2 *This) { return (Node *)(void *)This; }

static inline HRESULT node_query(INode2 *This, REFIID riid, void **ppvObject) {
  (void)This;
  (void)riid;
  *ppvObject = NULL;
  return (HRESULT)0x80004002u;
}
static inline ULONG node_add(INode2 *This) { return ++node_of(This)->owners; }
static inline ULONG node_release(INode2 *This) {
  Node *self = node_of(This);
  const ULONG owners = --self->owners;
  if (owners == 0) {
    if (self->parent != NULL) self->parent->lpVtbl->Release(self->parent);
    CoTaskMemFree(self->name);
    free(self);
    node_objects -= 1;
  }
  return owners;
}
static inline HRESULT node_get_name(INode2 *This, LPWSTR *name) {
  *name = node_text(node_of(This)->name);
  return 0;
}
// Null text takes the name away.
static inline HRESULT node_put_name(INode2 *This, LPCWSTR name) {
  CoTaskMemFree(node_of(This)->name);
  node_of(This)->name = node_text(name == NULL ? L"unnamed" : name);
  return 0;
}
static inline HRESULT node_get_parent(INode2 *This, INode **parent) {
  *parent = node_of(This)->parent;
  if (*parent != NULL) (*parent)->lpVtbl->AddRef(*parent);
  return 0;
}
static inline HRESULT node_put_parent(INode2 *This, INode *parent) {
  Node *self = node_of(This);
  if (parent != NULL) parent->lpVtbl->AddRef(parent);
  if (self->parent != NULL) self->parent->lpVtbl->Release(self->parent);
  self->parent = parent;
  return 0;
}
static inline HRESULT node_get_icon(INode2 *This, HICON *icon) {
  *icon = node_of(This)->icon;
  return 0;
}
static inline HRESULT node_put_icon(INode2 *This, HICON icon, LPCWSTR description) {
  if (description[0] == 0) return (HRESULT)0x80070057u;
  node_of(This)->icon = icon;
  return 0;
}
// S_FALSE: it succeeded, and there was nothing to do.
static inline HRESULT node_refresh(INode2 *This) {
  Node *self = node_of(This);
  const BOOL fresh = self->fresh;
  self->fresh = 1;
  return fresh;
}
// S_FALSE at the end of the list, which leaves `value` alone.
static inline HRESULT node_next(INode2 *This, ULONG *value) {
  Node *self = node_of(This);
  if (self->steps == 2) return 1;
  self->steps += 1;
  *value = self->steps * 10;
  return 0;
}
// Past the end it still gives a name, which the caller must free.
static inline HRESULT node_get_header(INode2 *This, ULONG index, LPWSTR *name, LPWSTR *value) {
  (void)This;
  *name = node_text(index == 0 ? L"Größe" : L"past the end");
  *value = NULL;
  if (index > 0) return (HRESULT)0x8000000Bu;
  *value = node_text(L"12 😀");
  return 0;
}
static inline HRESULT node_measure(INode2 *This, double *width, BOOL *wide, INode **widest) {
  Node *self = node_of(This);
  *widest = NULL;
  if (self->parent == NULL) return (HRESULT)0x80004005u;
  *width = 2.5;
  *wide = 7;
  self->parent->lpVtbl->AddRef(self->parent);
  *widest = self->parent;
  return 0;
}
static inline ULONG node_count_owners(INode2 *This, INode *other) {
  return other == NULL ? node_of(This)->owners : ((Node *)(void *)other)->owners;
}
static inline HRESULT node_get_depth(INode2 *This, ULONG *depth) {
  const INode *parent = node_of(This)->parent;
  *depth = 0;
  while (parent != NULL) {
    *depth += 1;
    parent = ((const Node *)(const void *)parent)->parent;
  }
  return 0;
}
static inline void node_set_area(INode2 *This, const NodeArea *area) { node_of(This)->area = *area; }
// What both areas cover, unless that is nothing.
static inline HRESULT node_clip(INode2 *This, LPCNODEAREA area, double *size) {
  NodeArea *own = &node_of(This)->area;
  if (area->right <= own->left) return (HRESULT)0x80070057u;
  if (area->left > own->left) own->left = area->left;
  if (area->right < own->right) own->right = area->right;
  *size = own->right - own->left;
  return 0;
}
// Renames it, and tells the handler when there is one.
static inline HRESULT node_tell(INode2 *This, LPCWSTR name, IStartedHandler *handler) {
  const HRESULT named = node_put_name(This, name);
  if (named < 0 || handler == NULL) return named;
  return handler->lpVtbl->Invoke(handler, 0, (INode *)(void *)This);
}
static const struct INode2Vtbl node_table = {
  node_query, node_add, node_release, node_get_name, node_put_name, node_get_parent, node_put_parent,
  node_get_icon, node_put_icon, node_refresh, node_next, node_get_header, node_measure,
  node_count_owners, node_get_depth, node_set_area, node_clip, node_tell,
};

static inline HRESULT CreateNode(LPCWSTR name, INode2 **node) {
  static int icon = 0;
  Node *self = (Node *)calloc(1, sizeof(Node));
  self->table = &node_table;
  self->owners = 1;
  self->name = node_text(name);
  self->icon = (HICON)(void *)&icon;
  node_objects += 1;
  *node = (INode2 *)(void *)self;
  return 0;
}

static inline BOOL node_is_icon(HICON icon) { return icon != NULL; }

static inline HRESULT MeasureArea(const NodeArea *const area, double scale, double *size) {
  *size = (area->right - area->left) * scale;
  return 0;
}

// The node itself when it has the name, or its parent. Null when neither has.
static inline HRESULT FindNode(LPCWSTR name, INode *from, INode **found) {
  *found = NULL;
  while (from != NULL && wcscmp(((Node *)(void *)from)->name, name) != 0) from = ((Node *)(void *)from)->parent;
  if (from == NULL) return 0;
  from->lpVtbl->AddRef(from);
  *found = from;
  return 0;
}

// As a library starts: null for each thing it decides itself.
static inline HRESULT StartNode(LPCWSTR folder, LPCWSTR data, INode *options, IStartedHandler *handler) {
  INode2 *node = NULL;
  if (folder != NULL) return (HRESULT)0x80070057u;
  if (data[0] == 0) return handler->lpVtbl->Invoke(handler, (HRESULT)0x80070057u, NULL);
  CreateNode(data, &node);
  if (options != NULL) node->lpVtbl->put_Parent(node, options);
  const HRESULT answer = handler->lpVtbl->Invoke(handler, 0, (INode *)(void *)node);
  node->lpVtbl->Release(node);
  return answer;
}

static inline HRESULT TellNode(INode *node, IStartedHandler *handler) {
  return handler == NULL ? 0 : handler->lpVtbl->Invoke(handler, 0, node);
}

// It paints the node, then stops. With `forgets` it leaves out the brush too.
static inline HRESULT PaintNode(INode *node, BOOL forgets, IPaintHandler *handler) {
  IUnknown *brush = (IUnknown *)(void *)node;
  const HICON icon = ((Node *)(void *)node)->icon;
  const HRESULT answer = handler->lpVtbl->Invoke(handler, node, brush, icon, L"painted");
  if (answer < 0) return answer;
  return handler->lpVtbl->Invoke(handler, NULL, forgets ? NULL : brush, icon, NULL);
}
