// An object that calls handlers back, in the shape that Windows headers give
// COM's to C. A handler is an object of the caller's with one method, Invoke.
#pragma once
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>
#if !defined(_WIN32)
#include <pthread.h>
#endif

typedef int32_t HRESULT;
typedef uint32_t ULONG;
typedef int32_t BOOL;
typedef wchar_t WCHAR;
typedef const WCHAR *LPCWSTR;
typedef WCHAR *LPWSTR;
typedef struct _GUID {
  uint32_t Data1;
  uint16_t Data2;
  uint16_t Data3;
  uint8_t Data4[8];
} GUID;
typedef GUID IID;
#define REFIID const IID *

typedef struct EventToken { int64_t value; } EventToken;
typedef enum ViewReason { ViewReason_Link = 0, ViewReason_Typed = 1 } ViewReason;

typedef struct IUnknown IUnknown;
typedef struct IView IView;
typedef struct IVisitArgs IVisitArgs;
typedef struct IVisitHandler IVisitHandler;
typedef struct ICloseHandler ICloseHandler;
typedef struct IScriptHandler IScriptHandler;
typedef struct ICaptureHandler ICaptureHandler;

typedef struct IUnknownVtbl {
  HRESULT (*QueryInterface)(IUnknown *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(IUnknown *This);
  ULONG (*Release)(IUnknown *This);
} IUnknownVtbl;
struct IUnknown { struct IUnknownVtbl *lpVtbl; };

typedef struct IVisitArgsVtbl {
  HRESULT (*QueryInterface)(IVisitArgs *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(IVisitArgs *This);
  ULONG (*Release)(IVisitArgs *This);
  HRESULT (*get_Address)(IVisitArgs *This, LPWSTR *address);
  HRESULT (*put_Cancel)(IVisitArgs *This, BOOL cancel);
} IVisitArgsVtbl;
struct IVisitArgs { struct IVisitArgsVtbl *lpVtbl; };

typedef struct IVisitHandlerVtbl {
  HRESULT (*QueryInterface)(IVisitHandler *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(IVisitHandler *This);
  ULONG (*Release)(IVisitHandler *This);
  HRESULT (*Invoke)(IVisitHandler *This, IView *sender, IVisitArgs *args);
} IVisitHandlerVtbl;
struct IVisitHandler { struct IVisitHandlerVtbl *lpVtbl; };

// An event without details passes null for them.
typedef struct ICloseHandlerVtbl {
  HRESULT (*QueryInterface)(ICloseHandler *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(ICloseHandler *This);
  ULONG (*Release)(ICloseHandler *This);
  HRESULT (*Invoke)(ICloseHandler *This, IView *sender, IUnknown *args);
} ICloseHandlerVtbl;
struct ICloseHandler { struct ICloseHandlerVtbl *lpVtbl; };

typedef struct IScriptHandlerVtbl {
  HRESULT (*QueryInterface)(IScriptHandler *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(IScriptHandler *This);
  ULONG (*Release)(IScriptHandler *This);
  HRESULT (*Invoke)(IScriptHandler *This, HRESULT errorCode, LPCWSTR result, BOOL changed, ViewReason reason);
} IScriptHandlerVtbl;
struct IScriptHandler { struct IScriptHandlerVtbl *lpVtbl; };

// What comes with a failed status is missing. This one has no IID.
typedef struct ICaptureHandlerVtbl {
  HRESULT (*QueryInterface)(ICaptureHandler *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(ICaptureHandler *This);
  ULONG (*Release)(ICaptureHandler *This);
  HRESULT (*Invoke)(ICaptureHandler *This, HRESULT errorCode, IView *capture);
} ICaptureHandlerVtbl;
struct ICaptureHandler { struct ICaptureHandlerVtbl *lpVtbl; };

typedef struct IViewVtbl {
  HRESULT (*QueryInterface)(IView *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(IView *This);
  ULONG (*Release)(IView *This);
  HRESULT (*add_Visiting)(IView *This, IVisitHandler *handler, EventToken *token);
  HRESULT (*remove_Visiting)(IView *This, EventToken token);
  HRESULT (*add_Closed)(IView *This, ICloseHandler *handler, EventToken *token);
  HRESULT (*Visit)(IView *This, LPCWSTR address);
  HRESULT (*Close)(IView *This);
  HRESULT (*RunScript)(IView *This, LPCWSTR script, IScriptHandler *handler);
  HRESULT (*Capture)(IView *This, BOOL fails, ICaptureHandler *handler);
} IViewVtbl;
struct IView { struct IViewVtbl *lpVtbl; };

static const IID IID_IView = { 0, 0, 0, { 0, 0, 0, 0, 0, 0, 0, 2 } };
static const IID IID_IVisitHandler = { 0, 0, 0, { 0, 0, 0, 0, 0, 0, 0, 3 } };
static const IID IID_ICloseHandler = { 0, 0, 0, { 0, 0, 0, 0, 0, 0, 0, 4 } };
static const IID IID_IScriptHandler = { 0, 0, 0, { 0, 0, 0, 0, 0, 0, 0, 5 } };

static int view_objects = 0;
static inline int view_live_objects(void) { return view_objects; }
static inline void CoTaskMemFree(void *memory) { free(memory); }

static inline LPWSTR view_text(LPCWSTR text) {
  const size_t size = (wcslen(text) + 1) * sizeof(WCHAR);
  LPWSTR result = (LPWSTR)malloc(size);
  memcpy(result, text, size);
  return result;
}

typedef struct VisitArgs {
  struct IVisitArgsVtbl *table;
  ULONG owners;
  LPCWSTR address;
  BOOL cancelled;
} VisitArgs;

static inline HRESULT args_query(IVisitArgs *This, REFIID riid, void **ppvObject) {
  (void)This;
  (void)riid;
  *ppvObject = NULL;
  return (HRESULT)0x80004002u;
}
static inline ULONG args_add(IVisitArgs *This) { return ++((VisitArgs *)(void *)This)->owners; }
static inline ULONG args_release(IVisitArgs *This) { return --((VisitArgs *)(void *)This)->owners; }
static inline HRESULT args_get_address(IVisitArgs *This, LPWSTR *address) {
  *address = view_text(((VisitArgs *)(void *)This)->address);
  return 0;
}
static inline HRESULT args_put_cancel(IVisitArgs *This, BOOL cancel) {
  ((VisitArgs *)(void *)This)->cancelled = cancel;
  return 0;
}
static struct IVisitArgsVtbl args_table = {
  args_query, args_add, args_release, args_get_address, args_put_cancel,
};

// It keeps one handler of each kind. Removing one lets go of it at once, also
// from inside its own call.
typedef struct View {
  struct IViewVtbl *table;
  ULONG owners;
  IVisitHandler *visiting;
  ICloseHandler *closed;
} View;

static inline HRESULT view_query(IView *This, REFIID riid, void **ppvObject) {
  *ppvObject = riid->Data4[7] <= 2 ? This : NULL;
  if (*ppvObject == NULL) return (HRESULT)0x80004002u;
  ((View *)(void *)This)->owners += 1;
  return 0;
}
static inline ULONG view_add(IView *This) { return ++((View *)(void *)This)->owners; }
static inline ULONG view_release(IView *This) {
  View *self = (View *)(void *)This;
  const ULONG owners = --self->owners;
  if (owners == 0) {
    if (self->visiting != NULL) self->visiting->lpVtbl->Release(self->visiting);
    if (self->closed != NULL) self->closed->lpVtbl->Release(self->closed);
    free(self);
    view_objects -= 1;
  }
  return owners;
}

// A handler must answer to its own interface and to IUnknown, and to no other.
// This header has no IID_IUnknown, so the id comes from the handler's own code.
static inline HRESULT view_add_visiting(IView *This, IVisitHandler *handler, EventToken *token) {
  View *self = (View *)(void *)This;
  const IID unknown = { 0, 0, 0, { 0xC0, 0, 0, 0, 0, 0, 0, 0x46 } };
  void *found = NULL;
  void *other = NULL;
  if (self->visiting != NULL) return (HRESULT)0x80070057u;
  if (handler->lpVtbl->QueryInterface(handler, &unknown, &found) != 0 || found != handler) return (HRESULT)0x8000FFFFu;
  handler->lpVtbl->Release(handler);
  if (handler->lpVtbl->QueryInterface(handler, &IID_IView, &other) != (HRESULT)0x80004002u || other != NULL) return (HRESULT)0x8000FFFFu;
  if (handler->lpVtbl->QueryInterface(handler, &IID_IVisitHandler, &found) != 0) return (HRESULT)0x8000FFFFu;
  self->visiting = (IVisitHandler *)found;
  token->value = 7;
  return 0;
}
static inline HRESULT view_remove_visiting(IView *This, EventToken token) {
  View *self = (View *)(void *)This;
  IVisitHandler *handler = self->visiting;
  if (token.value != 7 || handler == NULL) return (HRESULT)0x80070057u;
  self->visiting = NULL;
  handler->lpVtbl->Release(handler);
  return 0;
}
static inline HRESULT view_add_closed(IView *This, ICloseHandler *handler, EventToken *token) {
  View *self = (View *)(void *)This;
  handler->lpVtbl->AddRef(handler);
  self->closed = handler;
  token->value = 8;
  return 0;
}
// S_FALSE when a handler cancelled it. What a handler answers comes back.
static inline HRESULT view_visit(IView *This, LPCWSTR address) {
  View *self = (View *)(void *)This;
  VisitArgs args = { &args_table, 1, address, 0 };
  if (self->visiting == NULL) return 0;
  const HRESULT answer = self->visiting->lpVtbl->Invoke(self->visiting, This, (IVisitArgs *)(void *)&args);
  if (args.owners != 1) abort();
  if (answer < 0) return answer;
  return args.cancelled ? (HRESULT)0x800704C7u : 0;
}
static inline HRESULT view_close(IView *This) {
  View *self = (View *)(void *)This;
  return self->closed == NULL ? 0 : self->closed->lpVtbl->Invoke(self->closed, This, NULL);
}
static inline HRESULT view_run_script(IView *This, LPCWSTR script, IScriptHandler *handler) {
  (void)This;
  if (script[0] == 0) return handler->lpVtbl->Invoke(handler, (HRESULT)0x80070057u, NULL, 0, ViewReason_Link);
  if (script[0] == L'!') return (HRESULT)0x80070057u;
  return handler->lpVtbl->Invoke(handler, 0, script, 7, ViewReason_Typed);
}
static inline HRESULT view_capture(IView *This, BOOL fails, ICaptureHandler *handler) {
  return handler->lpVtbl->Invoke(handler, fails ? (HRESULT)0x80004005u : 0, fails ? NULL : This);
}
static struct IViewVtbl view_table = {
  view_query, view_add, view_release, view_add_visiting, view_remove_visiting,
  view_add_closed, view_visit, view_close, view_run_script, view_capture,
};

static inline HRESULT CreateView(IView **view) {
  View *self = (View *)calloc(1, sizeof(View));
  self->table = &view_table;
  self->owners = 1;
  view_objects += 1;
  *view = (IView *)(void *)self;
  return 0;
}

// As a plain function of a library does it: the answer comes to a handler.
static inline HRESULT CreateViewLater(LPCWSTR name, ICaptureHandler *handler) {
  IView *view = NULL;
  if (name[0] == 0) return (HRESULT)0x80070057u;
  CreateView(&view);
  const HRESULT answer = handler->lpVtbl->Invoke(handler, 0, view);
  view->lpVtbl->Release(view);
  return answer;
}

#if !defined(_WIN32)
static inline void *view_visit_elsewhere(void *view) {
  view_visit((IView *)view, L"view://elsewhere");
  return NULL;
}
static inline HRESULT VisitElsewhere(IView *view) {
  pthread_t thread;
  pthread_create(&thread, NULL, view_visit_elsewhere, view);
  pthread_join(thread, NULL);
  return 0;
}
#endif
