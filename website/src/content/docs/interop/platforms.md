---
title: Platforms
description: What macOS, Windows, and Linux each ask of a native program, and what Z does about it.
sidebar:
  order: 6
---

Z has no layer of its own over the operating system. You call AppKit, Win32, or
GTK from its real headers. Each of them asks for things that C leaves to you, and
those demands have shaped the language as much as any design goal.

## macOS

| The platform asks for | In Z |
| --- | --- |
| Objects that are retained and released | [An owned value](/interop/objective-c/): a copy retains, and the last use releases |
| UI work on the main thread only | [`@thread(main)`](/interop/objective-c/#main-thread-requirements-enter-the-type-system), checked when you compile. `await` moves the call to main |
| Failures through a last `NSError **` | [A method that throws](/interop/objective-c/#methods-that-report-an-nserror) |
| Callbacks as blocks, selectors, and delegates | Closures, [`objc.connect`](/interop/objective-c/#own-targetaction-connections), and [Z classes that implement a protocol](/interop/objective-c/#implement-imported-protocols) |

## Windows

| The platform asks for | In Z |
| --- | --- |
| `AddRef` and `Release` on every COM object | [An owned value](/interop/windows-and-com/#what-z-does-for-each-call) that counts for you |
| A check of every `HRESULT` | A call that throws |
| UTF-16 text | A `String`, converted for the call |
| An interface id and a `void **` for a new object | [The interface as a type](/interop/windows-and-com/#create-an-object) |
| Event handlers that are COM objects themselves | [A closure](/interop/windows-and-com/#listen-to-events) |

## Linux

| The platform asks for | In Z |
| --- | --- |
| References counted by hand, with new widgets that belong to nobody yet | [Facts in a `.zd`](/interop/linux-and-gtk/#say-who-owns-what) that Z then follows |
| Casts between a widget and its base type | [`extends`](/interop/linux-and-gtk/#say-what-extends-what), and a check for the way back |
| Signal handlers whose types depend on the signal's name | [One declaration for each signal](/interop/linux-and-gtk/#connect-a-signal) |
| Paths and flags that differ between distributions | `pkgConfig` in [`z.json`](/language-tour/modules-and-exports/) |

## The main thread's event loop

A desktop program gives its main thread to an event loop. Tasks and threads can
still call `@thread(main)` functions, because Z runs that work from inside the
loop:

- **macOS:** through the main dispatch queue, which AppKit's loop already runs.
- **Windows:** through a message, so any loop that dispatches messages runs it,
  including the ones inside menus and dialogs.
- **Linux:** there is no single loop to join, so you
  [connect yours](/interop/linux-and-gtk/#share-the-main-thread).

## One program for several platforms

`@if` keeps a declaration only where its condition holds. The others are dropped
before their imports are looked up, so a header that exists on one platform is
never opened on another:

```z
import { target } from "std/target";

@if(target.macos)
export { openWindow } from "./macos/window.zs";
@if(target.windows)
export { openWindow } from "./windows/window.zs";
@if(target.linux)
export { openWindow } from "./linux/window.zs";
```

Libraries that differ by platform go under `platforms` in
[`z.json`](/language-tour/modules-and-exports/).

macOS has had the most use by far. The [project status](/reference/status/) says
what is tested where.

Next: [Objective-C interop](/interop/objective-c/).
