---
title: Windows and COM
description: Call Windows functions and COM objects from their C headers, with text, ownership, and errors handled.
sidebar:
  order: 8
---

Z reads Windows' own C headers, as it does any other. A COM interface in such a
header needs no wrapper and no generated binding: its methods are ready to call.

```z
import WebView2 from "WebView2.h";

function openStart(in web: WebView2.ICoreWebView2): String throws WebView2.HRESULT {
  try web.Navigate("https://z-language.com/");
  const settings = try web.get_Settings();
  try settings.put_IsStatusBarEnabled(false);
  return try web.get_Source();
}
```

## What Z does for each call

| In the header | In Z |
| --- | --- |
| A COM object | An owned value: a copy calls `AddRef`, and the last use calls `Release` |
| `HRESULT` | A negative code is thrown, so you call it with `try` or `attempt` |
| A last parameter that the call fills | The result of the call |
| `LPCWSTR`, `LPWSTR *` | A `String`, converted between UTF-8 and UTF-16 |
| `HSTRING`, `BSTR` | A `String`, made and freed for you |
| `BOOL` | `boolean` |

A success code other than `S_OK`, such as `S_FALSE`, is dropped. An object that
comes back as null after a success is thrown as `E_POINTER`, so an object you
receive is never null unless a `.zd` line says that it may be.

Functions that return `HRESULT` follow the same rules:

```z
import com from "objbase.h";

function nameOf(in moniker: com.IMoniker): String throws com.HRESULT {
  const context = try com.CreateBindCtx(0);
  return try moniker.GetDisplayName(context, moniker);
}
```

## Ask for another interface

`instanceof` calls `QueryInterface`. Inside the block, the name has the interface
you asked for:

```z
if (web instanceof WebView2.ICoreWebView2_3) {
  try web.TrySuspend((status, suspended) => {});
}
```

An interface that extends another passes wherever the other is expected, without
a check.

## Create an object

Many Windows calls let you choose the interface of the object they give. In C
that takes an interface id and a `void **`. In Z you name the interface, and both
are gone:

```z
import shell from "shobjidl.h";

const inThisProcess: u32 = 1; // CLSCTX_INPROC_SERVER

function saveShortcut(in target: String): void throws shell.HRESULT {
  const link = try shell.CoCreateInstance<shell.IShellLinkW>(shell.CLSID_ShellLink, null, inThisProcess);
  try link.SetPath(target);
}
```

Where the result goes to a place with a type, that type is enough. With an
`IObjectArray` named `links`:

```z
const first: shell.IShellLinkW = try links.GetAt(0);
```

- The object is asked for the interface. If it doesn't have it, the call throws,
  usually `E_NOINTERFACE`.
- Ids such as `CLSID_ShellLink` are constants that you can pass on. Their values
  are in Windows' `uuid` library, so add it to `link.libraries` in `z.json`.
- The `null` says that no outer object is involved. It needs a line in a `.zd`
  file, `shobjidl.h.zd` here:

```z
declare module "shobjidl.h" {
  export function CoCreateInstance(rclsid: _, pUnkOuter: null, dwClsContext: _): _;
}
```

## Listen to events

Where a method takes an event handler, pass a closure. Z builds the COM object
around it:

```z
const token = try web.add_NavigationStarting((sender, args) => {
  const address = try args.get_Uri();
  if (address != "https://z-language.com/") try args.put_Cancel(true);
});

try web.remove_NavigationStarting(token);
```

- The closure lives until the object lets go of it. Use `sender` inside instead
  of capturing `web`, or the two keep each other alive.
- An `HRESULT` that the closure throws goes back to the caller.
- The objects it receives are lent. `copy` one to keep it.
- Only the thread that gave the closure may call it. A call from another thread
  stops the program with the method's name.

## Say what the header can't

Some facts are only in the documentation, such as whether a result may be null.
Put them in a [`.zd` file](/interop/z-declaration-contracts/) beside your source,
one line for each method:

```z
declare module "WebView2.h" {
  // A request without a body has no content.
  export function ICoreWebView2WebResourceRequest.get_Content(): _ | null;

  // Two outputs.
  export function ICoreWebView2HttpHeadersCollectionIterator.GetCurrentHeader(
    out name: _,
    out value: _
  ): void throws _;
}
```

## Files and other text

`std/fs` and `std/process` take UTF-8 paths and arguments and pass them to
Windows as UTF-16, so `größe` and `日本` work as file names. An ordinary Windows
function that takes an `LPCWSTR` accepts a `String` too.

## What doesn't work yet

- A method that takes a `VARIANT` or a buffer of characters or bytes. The rest of
  its interface stays usable, and a call to it says which argument is the reason.
- **A method whose last parameter is an array.** The header doesn't say so, and Z
  passes room for one value. Don't call one of these.
- Sending a COM object to another thread, or holding one in an async function
  that waits.
- A program that imports a C++ header as well has no COM methods.
- WinUI 3 has no C headers of its own, so Z can't read it directly.

:::note[Cost model]
A method call is one call through the interface's own table. Text is converted
for the call, and a handler is one small object. Z adds no lookup and no runtime
library.
:::

Next: [Linux and GTK](/interop/linux-and-gtk/).
