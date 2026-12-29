---
title: Linux and GTK
description: Build a GTK program from its C headers, with reference counts, widget types, and signals handled.
sidebar:
  order: 9
---

GTK is a C library with objects in it. The header has the functions, but not who
frees an object, which widget is which, or what a signal handler receives. You
say those once in a [`.zd` file](/interop/z-declaration-contracts/), and your
program reads like any other Z:

```z
import gtk from "gtk/gtk.h";

function main(): i32 {
  const app = gtk.gtk_application_new("com.example.counter", gtk.G_APPLICATION_DEFAULT_FLAGS);

  gtk.g_signal_connect_data(app, "activate", move (app) => {
    const window = gtk.gtk_application_window_new(app);
    gtk.gtk_window_set_title(window, "Counter");

    const button = gtk.gtk_button_new_with_label("Click me");
    let clicks = 0;
    gtk.g_signal_connect_data(button, "clicked", move (button) => {
      clicks = clicks + 1;
      gtk.gtk_button_set_label(button, `Clicked ${clicks} times`);
    }, gtk.G_CONNECT_DEFAULT);

    gtk.gtk_window_set_child(window, button);
    gtk.gtk_window_present(window);
  }, gtk.G_CONNECT_DEFAULT);

  return gtk.g_application_run(app, 0, null);
}
```

Nothing here is freed by hand. The button is released when its last owner lets
go, and the closure goes with it.

## Find the library

Name the package in `z.json`. `pkg-config` supplies the paths and flags, which
differ between distributions:

```json
{
  "target": {
    "name": "counter",
    "entry": "main.zs",
    "platforms": {
      "linux": { "pkgConfig": ["gtk4"] }
    }
  }
}
```

Install `pkg-config` and your distribution's GTK 4 development package first.

## Say who owns what

GTK counts references, and it has three answers to "is this one mine?". Put the
right one on each function that returns an object:

```z
declare module "gtk/gtk.h" {
  export type GtkWidget {
    share g_object_ref;
    claim g_object_ref_sink;
    deinit g_object_unref;
  }

  // A new widget belongs to nobody until someone takes it.
  export function gtk_button_new_with_label(label: _): GtkButton {
    unclaimed;
  }

  // GTK keeps its windows itself.
  export function gtk_application_window_new(in application: _): GtkWindow {
    borrowed;
  }

  export function gtk_window_set_child(in window: _, in child: _): _;
}
```

| Fact | Use it when | What Z does |
| --- | --- | --- |
| `owned;` | The caller gets a reference ("transfer full") | Takes it over |
| `borrowed;` | Something else keeps the object ("transfer none") | Takes a reference of its own |
| `unclaimed;` | A constructor returns a new widget, which GTK calls floating | Claims it, as a container would |

After that, `copy` takes a reference and the end of a value's life releases one.
A widget can sit in a class, an array, or a closure like any other value. A
function that returns such an object without one of these lines is an error.

## Say what extends what

C has only casts between a `GtkButton` and a `GtkWidget`. Declare the relation,
and how to ask an object what it is:

```z
export type GtkWindow extends GtkWidget {
  when g_type_check_instance_is_a(this, gtk_window_get_type());
}
export type GtkButton extends GtkWidget {
  when g_type_check_instance_is_a(this, gtk_button_get_type());
}
```

A `GtkButton` then goes wherever a `GtkWidget` is wanted. The way back is a
question, so a wrong guess can't turn into a bad cast:

```z
const child = gtk.gtk_window_get_child(window);
if (child instanceof gtk.GtkButton) {
  gtk.gtk_button_set_label(child, "Save");
}
```

`gtk_button_new_with_label` returns a `GtkWidget *` in C. Its line above says
`GtkButton`, and Z asks the object once when it arrives.

## Connect a signal

GTK erases a handler's type and takes the signal as text. Declare the function
once for each signal you use:

```z
export function g_signal_connect_data(
  in instance: GtkButton,
  detailed_signal: "clicked",
  move c_handler: _,
  data: _,
  destroy_data: _,
  connect_flags: _
): _ {
  callback c_handler {
    context data;
    deinit destroy_data;
    thread caller;
    invoked repeatedly;
    type (in button: GtkButton, data: _) => void;
  }
}
```

You pass the object, the signal, and a closure. Z fills in `data` and
`destroy_data`, and frees the closure when GTK drops the connection. A signal
that you haven't declared is a compile-time error that lists the ones you have.

Z can't check the `type` line against the header, which doesn't have the
handler's type. Copy it from GTK's documentation.

## Share the main thread

`g_application_run` keeps the main thread until the program ends. If other
threads or tasks call `@thread(main)` functions, tell GLib's loop when that work
is ready:

```z
import glib from "glib-unix.h";
import { thread } from "std/thread";

function shareMainThread(): void {
  match (thread.mainWakeDescriptor()) {
    some(descriptor) => {
      glib.g_unix_fd_add_full(0, descriptor, glib.G_IO_IN, move (fd, condition): i32 => {
        thread.drainMain();
        return 1; // keep watching
      });
    }
    none => {}
  }
}
```

The descriptor becomes readable when main has something to do, and `drainMain`
does it. Call `shareMainThread` before `g_application_run`. The `.zd` is
`glib-unix.h.zd`:

```z
declare module "glib-unix.h" {
  export function g_unix_fd_add_full(
    priority: _,
    fd: _,
    condition: _,
    move function: _,
    user_data: _,
    notify: _
  ): _ {
    callback function {
      context user_data;
      deinit notify;
      thread caller;
      invoked repeatedly;
    }
  }
}
```

## The whole declaration file

<details>
<summary>The <code>gtk.h.zd</code> for the program at the top</summary>

```z
declare module "gtk/gtk.h" {
  export type GApplication {
    share g_object_ref;
    deinit g_object_unref;
  }
  export type GtkApplication extends GApplication;

  export type GtkWidget {
    share g_object_ref;
    claim g_object_ref_sink;
    deinit g_object_unref;
  }
  export type GtkWindow extends GtkWidget {
    when g_type_check_instance_is_a(this, gtk_window_get_type());
  }
  export type GtkButton extends GtkWidget {
    when g_type_check_instance_is_a(this, gtk_button_get_type());
  }

  export function gtk_application_new(application_id: _, flags: _): _ {
    owned;
  }
  export function g_application_run(in application: _, argc: _, argv: null): _;

  // GTK keeps its windows itself.
  export function gtk_application_window_new(in application: _): GtkWindow {
    borrowed;
  }
  export function gtk_window_set_title(in window: _, title: _): _;
  export function gtk_window_set_child(in window: _, in child: _): _;
  export function gtk_window_get_child(in window: _): _ | null {
    borrowed;
  }
  export function gtk_window_present(in window: _): _;

  // A new widget belongs to nobody until someone takes it.
  export function gtk_button_new_with_label(label: _): GtkButton {
    unclaimed;
  }
  export function gtk_button_set_label(in button: _, label: _): _;

  export function g_signal_connect_data(
    in instance: GtkApplication,
    detailed_signal: "activate",
    move c_handler: _,
    data: _,
    destroy_data: _,
    connect_flags: _
  ): _ {
    callback c_handler {
      context data;
      deinit destroy_data;
      thread caller;
      invoked repeatedly;
      type (in application: GtkApplication, data: _) => void;
    }
  }
  export function g_signal_connect_data(
    in instance: GtkButton,
    detailed_signal: "clicked",
    move c_handler: _,
    data: _,
    destroy_data: _,
    connect_flags: _
  ): _ {
    callback c_handler {
      context data;
      deinit destroy_data;
      thread caller;
      invoked repeatedly;
      type (in button: GtkButton, data: _) => void;
    }
  }
}
```

</details>

## What doesn't work yet

- An object that GTK returns through an `out` parameter.
- Holding a widget in an async function that waits.
- Subclassing a GObject in Z. Connect signals instead, or write the class in C.

Next: [C++ interop](/interop/cpp/).
