// Objects in the shape that Windows headers give COM's to C: a struct that
// holds only a pointer to a table of functions, and a count of its owners.
#pragma once
#include <stddef.h>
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
typedef WCHAR *BSTR;
typedef unsigned char BYTE;
// As Windows' rpcndr.h has it, beside the `bool` of C.
typedef unsigned char boolean;
typedef struct _GUID {
  uint32_t Data1;
  uint16_t Data2;
  uint16_t Data3;
  uint8_t Data4[8];
} GUID;
typedef GUID IID;
#define REFIID const IID *

typedef struct HWND__ *HWND;
typedef enum PageColor { PageColor_Light = 0, PageColor_Dark = 1 } PageColor;
typedef struct PageBounds {
  int32_t width;
  int32_t height;
} PageBounds;

typedef struct IUnknown IUnknown;
typedef struct IPageSettings IPageSettings;
typedef struct IPageSettings2 IPageSettings2;
typedef struct IPage IPage;
typedef struct IPagePrinter IPagePrinter;

typedef struct IUnknownVtbl {
  HRESULT (*QueryInterface)(IUnknown *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(IUnknown *This);
  ULONG (*Release)(IUnknown *This);
} IUnknownVtbl;
struct IUnknown { const struct IUnknownVtbl *lpVtbl; };

typedef struct IPageSettingsVtbl {
  HRESULT (*QueryInterface)(IPageSettings *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(IPageSettings *This);
  ULONG (*Release)(IPageSettings *This);
  HRESULT (*get_AreDevToolsEnabled)(IPageSettings *This, BOOL *enabled);
  HRESULT (*put_AreDevToolsEnabled)(IPageSettings *This, BOOL enabled);
} IPageSettingsVtbl;
struct IPageSettings { const struct IPageSettingsVtbl *lpVtbl; };

typedef struct IPageSettings2Vtbl {
  HRESULT (*QueryInterface)(IPageSettings2 *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(IPageSettings2 *This);
  ULONG (*Release)(IPageSettings2 *This);
  HRESULT (*get_AreDevToolsEnabled)(IPageSettings2 *This, BOOL *enabled);
  HRESULT (*put_AreDevToolsEnabled)(IPageSettings2 *This, BOOL enabled);
  HRESULT (*get_UserAgent)(IPageSettings2 *This, LPWSTR *userAgent);
  HRESULT (*put_UserAgent)(IPageSettings2 *This, LPCWSTR userAgent);
} IPageSettings2Vtbl;
struct IPageSettings2 { const struct IPageSettings2Vtbl *lpVtbl; };

typedef struct IPageVtbl {
  HRESULT (*QueryInterface)(IPage *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(IPage *This);
  ULONG (*Release)(IPage *This);
  HRESULT (*get_Settings)(IPage *This, IPageSettings **settings);
  HRESULT (*put_Settings)(IPage *This, IPageSettings *settings);
  HRESULT (*get_Opener)(IPage *This, IPage **opener);
  HRESULT (*get_Zoom)(IPage *This, double *zoom);
  HRESULT (*put_Zoom)(IPage *This, double zoom);
  HRESULT (*get_Color)(IPage *This, PageColor *color);
  HRESULT (*put_Color)(IPage *This, PageColor color);
  HRESULT (*get_Bounds)(IPage *This, PageBounds *bounds);
  HRESULT (*put_Bounds)(IPage *This, PageBounds bounds);
  HRESULT (*get_Window)(IPage *This, HWND *window);
  HRESULT (*Navigate)(IPage *This, LPCWSTR address);
  HRESULT (*get_Address)(IPage *This, LPWSTR *address);
  HRESULT (*Reload)(IPage *This);
  ULONG (*CountVisits)(IPage *This);
  BOOL (*HasVisited)(IPage *This, LPCWSTR address);
} IPageVtbl;
struct IPage { const struct IPageVtbl *lpVtbl; };

// Neither extends IPage nor is extended by it. A page has one all the same.
// Windows marks each function of a table with its calling convention, which
// clang then writes after the parameters. Every platform has this one.
typedef struct IPagePrinterVtbl {
  HRESULT (__attribute__((swiftcall)) *QueryInterface)(IPagePrinter *This, REFIID riid, void **ppvObject);
  ULONG (__attribute__((swiftcall)) *AddRef)(IPagePrinter *This);
  ULONG (__attribute__((swiftcall)) *Release)(IPagePrinter *This);
  HRESULT (__attribute__((swiftcall)) *Print)(IPagePrinter *This, const ULONG copies);
  ULONG (__attribute__((swiftcall)) *CountPrinted)(IPagePrinter *This);
} IPagePrinterVtbl;
struct IPagePrinter { const struct IPagePrinterVtbl *lpVtbl; };

// What Z leaves out, for it would be read wrong: buffers that the caller
// owns, a BSTR, which is freed another way, and a second output. No IID either.
typedef struct IPageBuffers IPageBuffers;
typedef struct IPageBuffersVtbl {
  HRESULT (*QueryInterface)(IPageBuffers *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(IPageBuffers *This);
  ULONG (*Release)(IPageBuffers *This);
  HRESULT (*CopyTitle)(IPageBuffers *This, LPWSTR title);
  HRESULT (*CopyPixels)(IPageBuffers *This, ULONG size, BYTE *pixels);
  HRESULT (*get_Name)(IPageBuffers *This, BSTR *name);
  HRESULT (*GetSize)(IPageBuffers *This, ULONG *width, ULONG *height);
} IPageBuffersVtbl;
struct IPageBuffers { const struct IPageBuffersVtbl *lpVtbl; };

static const IID IID_IUnknown = { 0, 0, 0, { 0, 0, 0, 0, 0, 0, 0, 1 } };
static const IID IID_IPageSettings = { 0, 0, 0, { 0, 0, 0, 0, 0, 0, 0, 2 } };
static const IID IID_IPageSettings2 = { 0, 0, 0, { 0, 0, 0, 0, 0, 0, 0, 3 } };
static const IID IID_IPage = { 0, 0, 0, { 0, 0, 0, 0, 0, 0, 0, 4 } };
static const IID IID_IPagePrinter = { 0, 0, 0, { 0, 0, 0, 0, 0, 0, 0, 5 } };

static int page_objects = 0;
static int page_texts = 0;

static inline int page_live_objects(void) { return page_objects; }
static inline int page_live_texts(void) { return page_texts; }

static inline void CoTaskMemFree(void *memory) {
  if (memory != NULL) page_texts -= 1;
  free(memory);
}

static inline LPWSTR page_text(LPCWSTR text) {
  const size_t size = (wcslen(text) + 1) * sizeof(WCHAR);
  LPWSTR result = (LPWSTR)malloc(size);
  memcpy(result, text, size);
  page_texts += 1;
  return result;
}

typedef struct PageSettings {
  const struct IPageSettings2Vtbl *table;
  ULONG owners;
  BOOL dev_tools;
  BOOL old;
  LPWSTR agent;
} PageSettings;

static inline HRESULT settings_query(IPageSettings2 *This, REFIID riid, void **ppvObject) {
  PageSettings *self = (PageSettings *)(void *)This;
  if (riid->Data4[7] > (self->old ? 2 : 3)) {
    *ppvObject = NULL;
    return (HRESULT)0x80004002u;
  }
  self->owners += 1;
  *ppvObject = self;
  return 0;
}
static inline ULONG settings_add(IPageSettings2 *This) { return ++((PageSettings *)(void *)This)->owners; }
static inline ULONG settings_release(IPageSettings2 *This) {
  PageSettings *self = (PageSettings *)(void *)This;
  const ULONG owners = --self->owners;
  if (owners == 0) {
    CoTaskMemFree(self->agent);
    free(self);
    page_objects -= 1;
  }
  return owners;
}
static inline HRESULT settings_get_dev_tools(IPageSettings2 *This, BOOL *enabled) {
  *enabled = ((PageSettings *)(void *)This)->dev_tools;
  return 0;
}
static inline HRESULT settings_put_dev_tools(IPageSettings2 *This, BOOL enabled) {
  ((PageSettings *)(void *)This)->dev_tools = enabled;
  return 0;
}
static inline HRESULT settings_get_agent(IPageSettings2 *This, LPWSTR *userAgent) {
  *userAgent = page_text(((PageSettings *)(void *)This)->agent);
  return 0;
}
static inline HRESULT settings_put_agent(IPageSettings2 *This, LPCWSTR userAgent) {
  PageSettings *self = (PageSettings *)(void *)This;
  if (userAgent[0] == 0) return (HRESULT)0x80070057u;
  CoTaskMemFree(self->agent);
  self->agent = page_text(userAgent);
  return 0;
}
static const struct IPageSettings2Vtbl settings_table = {
  settings_query, settings_add, settings_release, settings_get_dev_tools,
  settings_put_dev_tools, settings_get_agent, settings_put_agent,
};

// Its printer has an address of its own, as an object with more than one table
// does, so asking for it gives another pointer.
typedef struct Page {
  const struct IPageVtbl *table;
  const struct IPagePrinterVtbl *printer;
  ULONG owners;
  IPageSettings *settings;
  LPWSTR address;
  double zoom;
  PageColor color;
  PageBounds bounds;
  ULONG visits;
  ULONG printed;
} Page;

static inline HRESULT page_query(IPage *This, REFIID riid, void **ppvObject) {
  Page *self = (Page *)(void *)This;
  const int asked = riid->Data4[7];
  *ppvObject = asked == 1 || asked == 4 ? (void *)self : asked == 5 ? (void *)&self->printer : NULL;
  if (*ppvObject == NULL) return (HRESULT)0x80004002u;
  self->owners += 1;
  return 0;
}
static inline ULONG page_add(IPage *This) { return ++((Page *)(void *)This)->owners; }
static inline ULONG page_release(IPage *This) {
  Page *self = (Page *)(void *)This;
  const ULONG owners = --self->owners;
  if (owners == 0) {
    self->settings->lpVtbl->Release(self->settings);
    CoTaskMemFree(self->address);
    free(self);
    page_objects -= 1;
  }
  return owners;
}
static inline HRESULT page_get_settings(IPage *This, IPageSettings **settings) {
  Page *self = (Page *)(void *)This;
  self->settings->lpVtbl->AddRef(self->settings);
  *settings = self->settings;
  return 0;
}
static inline HRESULT page_put_settings(IPage *This, IPageSettings *settings) {
  Page *self = (Page *)(void *)This;
  settings->lpVtbl->AddRef(settings);
  self->settings->lpVtbl->Release(self->settings);
  self->settings = settings;
  return 0;
}
// It succeeds and gives nothing.
static inline HRESULT page_get_opener(IPage *This, IPage **opener) {
  (void)This;
  *opener = NULL;
  return 0;
}
static inline HRESULT page_get_zoom(IPage *This, double *zoom) {
  *zoom = ((Page *)(void *)This)->zoom;
  return 0;
}
static inline HRESULT page_put_zoom(IPage *This, double zoom) {
  if (zoom <= 0) return (HRESULT)0x80070057u;
  ((Page *)(void *)This)->zoom = zoom;
  return 0;
}
static inline HRESULT page_get_color(IPage *This, PageColor *color) {
  *color = ((Page *)(void *)This)->color;
  return 0;
}
static inline HRESULT page_put_color(IPage *This, PageColor color) {
  ((Page *)(void *)This)->color = color;
  return 0;
}
static inline HRESULT page_get_bounds(IPage *This, PageBounds *bounds) {
  *bounds = ((Page *)(void *)This)->bounds;
  return 0;
}
static inline HRESULT page_put_bounds(IPage *This, PageBounds bounds) {
  ((Page *)(void *)This)->bounds = bounds;
  return 0;
}
static inline HRESULT page_get_window(IPage *This, HWND *window) {
  *window = (HWND)(void *)This;
  return 0;
}
static inline HRESULT page_navigate(IPage *This, LPCWSTR address) {
  Page *self = (Page *)(void *)This;
  CoTaskMemFree(self->address);
  self->address = page_text(address);
  self->visits += 1;
  return 0;
}
static inline HRESULT page_get_address(IPage *This, LPWSTR *address) {
  *address = page_text(((Page *)(void *)This)->address);
  return 0;
}
// S_FALSE: it succeeded, and there was nothing to do.
static inline HRESULT page_reload(IPage *This) {
  (void)This;
  return 1;
}
static inline ULONG page_count_visits(IPage *This) { return ((Page *)(void *)This)->visits; }
static inline BOOL page_has_visited(IPage *This, LPCWSTR address) {
  return wcscmp(((Page *)(void *)This)->address, address) == 0 ? 7 : 0;
}
static const struct IPageVtbl page_table = {
  page_query, page_add, page_release, page_get_settings, page_put_settings, page_get_opener,
  page_get_zoom, page_put_zoom, page_get_color, page_put_color, page_get_bounds, page_put_bounds,
  page_get_window, page_navigate, page_get_address, page_reload, page_count_visits, page_has_visited,
};

static inline IPage *printer_page(IPagePrinter *This) {
  return (IPage *)(void *)((char *)(void *)This - offsetof(Page, printer));
}
static inline __attribute__((swiftcall)) HRESULT printer_query(IPagePrinter *This, REFIID riid, void **ppvObject) {
  return page_query(printer_page(This), riid, ppvObject);
}
static inline __attribute__((swiftcall)) ULONG printer_add(IPagePrinter *This) { return page_add(printer_page(This)); }
static inline __attribute__((swiftcall)) ULONG printer_release(IPagePrinter *This) { return page_release(printer_page(This)); }
static inline __attribute__((swiftcall)) HRESULT printer_print(IPagePrinter *This, ULONG copies) {
  ((Page *)(void *)printer_page(This))->printed += copies;
  return 0;
}
static inline __attribute__((swiftcall)) ULONG printer_count(IPagePrinter *This) { return ((Page *)(void *)printer_page(This))->printed; }
static const struct IPagePrinterVtbl printer_table = {
  printer_query, printer_add, printer_release, printer_print, printer_count,
};

static inline IPageSettings *page_new_settings(BOOL old) {
  PageSettings *settings = (PageSettings *)calloc(1, sizeof(PageSettings));
  settings->table = &settings_table;
  settings->owners = 1;
  settings->old = old;
  settings->agent = page_text(L"Page");
  page_objects += 1;
  return (IPageSettings *)(void *)settings;
}

static inline HRESULT CreatePage(LPCWSTR address, BOOL old, IPage **page) {
  *page = NULL;
  if (address[0] == 0) return (HRESULT)0x80070057u;
  Page *self = (Page *)calloc(1, sizeof(Page));
  self->table = &page_table;
  self->printer = &printer_table;
  self->owners = 1;
  self->settings = page_new_settings(old);
  self->address = page_text(address);
  self->zoom = 1;
  page_objects += 1;
  *page = (IPage *)(void *)self;
  return 0;
}

static inline BOOL page_is_window(HWND window) { return window != NULL; }
static inline HRESULT CopyPageTitle(LPWSTR title) { title[0] = 0; return 0; }
