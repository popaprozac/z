// Windows' two texts with a length, HSTRING and BSTR, as its headers give them
// to C, and handles that a call with an HRESULT fills in.
#pragma once
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

typedef int32_t HRESULT;
typedef uint32_t ULONG;
typedef uint32_t UINT32;
typedef wchar_t WCHAR;
typedef const WCHAR *LPCWSTR;
typedef struct _GUID {
  uint32_t Data1;
  uint16_t Data2;
  uint16_t Data3;
  uint8_t Data4[8];
} GUID;
typedef GUID IID;
#define REFIID const IID *

typedef struct HSTRING__ HSTRING__;
typedef HSTRING__ *HSTRING;
typedef WCHAR *BSTR;
typedef struct PEN__ *PEN;
typedef void *STAMP;

// Windows' declarations, and an app's own functions in their place, which its
// header names so with macros. Nothing defines the first three.
HRESULT WindowsCreateString(LPCWSTR text, UINT32 length, HSTRING *made);
LPCWSTR WindowsGetStringRawBuffer(HSTRING text, UINT32 *length);
HRESULT WindowsDeleteString(HSTRING text);

struct HSTRING__ {
  UINT32 length;
  WCHAR characters[1];
};
struct PEN__ {
  ULONG width;
};

static int label_texts = 0;
static int label_handles = 0;
static int label_objects = 0;

static inline int live_texts(void) { return label_texts; }
static inline int live_handles(void) { return label_handles; }
static inline int live_labels(void) { return label_objects; }

// An empty text is null.
static inline HRESULT own_create_string(LPCWSTR text, UINT32 length, HSTRING *made) {
  *made = NULL;
  if (length == 0) return 0;
  *made = (HSTRING)malloc(sizeof(HSTRING__) + length * sizeof(WCHAR));
  (*made)->length = length;
  memcpy((*made)->characters, text, length * sizeof(WCHAR));
  (*made)->characters[length] = 0;
  label_texts += 1;
  return 0;
}
static inline LPCWSTR own_string_buffer(HSTRING text, UINT32 *length) {
  if (length != NULL) *length = text == NULL ? 0 : text->length;
  return text == NULL ? L"" : text->characters;
}
static inline HRESULT own_delete_string(HSTRING text) {
  if (text != NULL) label_texts -= 1;
  free(text);
  return 0;
}
#define WindowsCreateString own_create_string
#define WindowsGetStringRawBuffer own_string_buffer
#define WindowsDeleteString own_delete_string

// The length stands before the characters.
static inline BSTR SysAllocStringLen(LPCWSTR text, UINT32 length) {
  uint64_t *made = (uint64_t *)malloc(sizeof(uint64_t) + (length + 1) * sizeof(WCHAR));
  BSTR characters = (BSTR)(void *)(made + 1);
  *made = length;
  memcpy(characters, text, length * sizeof(WCHAR));
  characters[length] = 0;
  label_texts += 1;
  return characters;
}
static inline UINT32 SysStringLen(BSTR text) {
  return text == NULL ? 0 : (UINT32)((uint64_t *)(void *)text)[-1];
}
static inline void SysFreeString(BSTR text) {
  if (text == NULL) return;
  label_texts -= 1;
  free((uint64_t *)(void *)text - 1);
}

typedef struct ILabel ILabel;
typedef struct IRenamedHandler IRenamedHandler;

typedef struct ILabelVtbl {
  HRESULT (*QueryInterface)(ILabel *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(ILabel *This);
  ULONG (*Release)(ILabel *This);
  HRESULT (*get_Text)(ILabel *This, HSTRING *value);
  HRESULT (*put_Text)(ILabel *This, HSTRING value);
  HRESULT (*get_Length)(ILabel *This, UINT32 *value);
  HRESULT (*get_Note)(ILabel *This, BSTR *value);
  HRESULT (*put_Note)(ILabel *This, BSTR value);
  HRESULT (*Join)(ILabel *This, HSTRING first, LPCWSTR middle, BSTR last, HSTRING *joined);
  HRESULT (*Split)(ILabel *This, UINT32 at, HSTRING *head, HSTRING *tail);
  HRESULT (*Rename)(ILabel *This, HSTRING text, IRenamedHandler *handler);
  ULONG (*Draw)(ILabel *This, PEN pen);
  HRESULT (*MakePen)(ILabel *This, ULONG width, PEN *pen);
} ILabelVtbl;
struct ILabel { const struct ILabelVtbl *lpVtbl; };

typedef struct IRenamedHandlerVtbl {
  HRESULT (*QueryInterface)(IRenamedHandler *This, REFIID riid, void **ppvObject);
  ULONG (*AddRef)(IRenamedHandler *This);
  ULONG (*Release)(IRenamedHandler *This);
  HRESULT (*Invoke)(IRenamedHandler *This, ILabel *sender, HSTRING before, BSTR note);
} IRenamedHandlerVtbl;
struct IRenamedHandler { const struct IRenamedHandlerVtbl *lpVtbl; };

static const IID IID_IUnknown = { 0, 0, 0, { 0, 0, 0, 0, 0, 0, 0, 1 } };

typedef struct Label {
  const struct ILabelVtbl *table;
  ULONG owners;
  HSTRING text;
  BSTR note;
} Label;

static inline Label *label_of(ILabel *This) { return (Label *)(void *)This; }

static inline HRESULT label_copy(HSTRING text, HSTRING *copied) {
  UINT32 length = 0;
  LPCWSTR characters = WindowsGetStringRawBuffer(text, &length);
  return WindowsCreateString(characters, length, copied);
}
static inline HRESULT label_query(ILabel *This, REFIID riid, void **ppvObject) {
  (void)This;
  (void)riid;
  *ppvObject = NULL;
  return (HRESULT)0x80004002u;
}
static inline ULONG label_add(ILabel *This) { return ++label_of(This)->owners; }
static inline ULONG label_release(ILabel *This) {
  Label *self = label_of(This);
  const ULONG owners = --self->owners;
  if (owners == 0) {
    WindowsDeleteString(self->text);
    SysFreeString(self->note);
    free(self);
    label_objects -= 1;
  }
  return owners;
}
static inline HRESULT label_get_text(ILabel *This, HSTRING *value) {
  return label_copy(label_of(This)->text, value);
}
// A text of one character is refused, after the caller made it.
static inline HRESULT label_put_text(ILabel *This, HSTRING value) {
  if (value != NULL && value->length == 1) return (HRESULT)0x80070057u;
  WindowsDeleteString(label_of(This)->text);
  return label_copy(value, &label_of(This)->text);
}
static inline HRESULT label_get_length(ILabel *This, UINT32 *value) {
  WindowsGetStringRawBuffer(label_of(This)->text, value);
  return 0;
}
static inline HRESULT label_get_note(ILabel *This, BSTR *value) {
  const BSTR note = label_of(This)->note;
  *value = note == NULL ? NULL : SysAllocStringLen(note, SysStringLen(note));
  return 0;
}
static inline HRESULT label_put_note(ILabel *This, BSTR value) {
  SysFreeString(label_of(This)->note);
  label_of(This)->note = SysStringLen(value) == 0 ? NULL : SysAllocStringLen(value, SysStringLen(value));
  return 0;
}
static inline HRESULT label_join(ILabel *This, HSTRING first, LPCWSTR middle, BSTR last, HSTRING *joined) {
  WCHAR all[64];
  UINT32 length = 0;
  UINT32 size = 0;
  LPCWSTR characters = WindowsGetStringRawBuffer(first, &size);
  (void)This;
  if (size + wcslen(middle) + SysStringLen(last) > 64) return (HRESULT)0x8007000Eu;
  for (UINT32 index = 0; index < size; index++) all[length++] = characters[index];
  for (UINT32 index = 0; middle[index] != 0; index++) all[length++] = middle[index];
  for (UINT32 index = 0; index < SysStringLen(last); index++) all[length++] = last[index];
  return WindowsCreateString(all, length, joined);
}
// Past the end it gives the whole text and fails.
static inline HRESULT label_split(ILabel *This, UINT32 at, HSTRING *head, HSTRING *tail) {
  UINT32 length = 0;
  LPCWSTR characters = WindowsGetStringRawBuffer(label_of(This)->text, &length);
  *tail = NULL;
  WindowsCreateString(characters, at > length ? length : at, head);
  if (at > length) return (HRESULT)0x8000000Bu;
  return WindowsCreateString(characters + at, length - at, tail);
}
static inline HRESULT label_rename(ILabel *This, HSTRING text, IRenamedHandler *handler) {
  const HSTRING before = label_of(This)->text;
  label_of(This)->text = NULL;
  label_copy(text, &label_of(This)->text);
  const HRESULT answer = handler->lpVtbl->Invoke(handler, This, before, label_of(This)->note);
  WindowsDeleteString(before);
  return answer;
}
static inline HRESULT open_pen(ULONG width, PEN *pen) {
  *pen = NULL;
  if (width == 0) return (HRESULT)0x80070057u;
  *pen = (PEN)malloc(sizeof(**pen));
  (*pen)->width = width;
  label_handles += 1;
  return 0;
}
static inline void close_pen(PEN pen) {
  label_handles -= 1;
  free(pen);
}
static inline HRESULT label_make_pen(ILabel *This, ULONG width, PEN *pen) {
  (void)This;
  return open_pen(width, pen);
}
static inline ULONG label_draw(ILabel *This, PEN pen) {
  (void)This;
  return pen->width * 10;
}
static const struct ILabelVtbl label_table = {
  label_query, label_add, label_release, label_get_text, label_put_text, label_get_length,
  label_get_note, label_put_note, label_join, label_split, label_rename, label_draw, label_make_pen,
};

static inline HRESULT CreateLabel(HSTRING text, ILabel **label) {
  Label *self = (Label *)calloc(1, sizeof(Label));
  self->table = &label_table;
  self->owners = 1;
  label_copy(text, &self->text);
  label_objects += 1;
  *label = (ILabel *)(void *)self;
  return 0;
}

// A handle without a type of its own.
static inline HRESULT OpenStamp(ULONG number, STAMP *stamp) {
  ULONG *made = (ULONG *)malloc(sizeof(ULONG));
  *made = number;
  *stamp = made;
  label_handles += 1;
  return 0;
}
static inline HRESULT PressStamp(STAMP stamp, ULONG *pressed) {
  *pressed = *(ULONG *)stamp + 1;
  return 0;
}
static inline HRESULT CloseStamp(STAMP stamp) {
  label_handles -= 1;
  free(stamp);
  return 0;
}
