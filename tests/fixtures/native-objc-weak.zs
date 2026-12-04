// Weak<T> of an Objective-C class, both a native subclass and an imported
// class: upgrade succeeds while a strong reference lives and fails once the
// last one is released. Handles are copied into an Option field, an array,
// and a native subclass's own field.
import AppKit from "AppKit/AppKit.h";
import console from "std/console";
import { thread } from "std/thread";

class Panel extends AppKit.NSView on thread.main {
  private peer: Option<Weak<AppKit.NSView>>;

  constructor() {
    super.initWithFrame(AppKit.NSMakeRect(0, 0, 10, 10));
    this.peer = Option.none;
  }

  function watch(inout this, in view: AppKit.NSView): void {
    this.peer = Option.some(weak view);
  }

  function peerState(): i32 {
    match (in this.peer) {
      some(handle) => return viewState(handle);
      none => return 2;
    }
  }
}

class Holder on thread.main {
  panel: Option<Weak<Panel>>;
}

function state(in watch: Weak<Panel>): i32 on thread.main {
  match (attempt watch.upgrade()) {
    success(panel) => return 1;
    failure(_) => return 0;
  }
}

function viewState(in watch: Weak<AppKit.NSView>): i32 on thread.main {
  match (attempt watch.upgrade()) {
    success(view) => return 1;
    failure(_) => return 0;
  }
}

function held(in holder: Holder): i32 on thread.main {
  match (holder.panel) {
    some(watch) => return state(watch);
    none => return 2;
  }
}

function makePanel(): Weak<Panel> on thread.main {
  const panel = new Panel();
  const watch = weak panel;
  console.log(`alive ${state(watch)}`);
  return watch;
}

function makeView(): Weak<AppKit.NSView> on thread.main {
  const view = AppKit.NSView.alloc().initWithFrame(AppKit.NSMakeRect(0, 0, 1, 1));
  const watch = weak view;
  console.log(`alive ${viewState(watch)}`);
  return watch;
}

function watchView(inout panel: Panel): void on thread.main {
  const view = AppKit.NSView.alloc().initWithFrame(AppKit.NSMakeRect(0, 0, 1, 1));
  panel.watch(view);
  console.log(`peer ${panel.peerState()}`);
}

function run(): i32 on thread.main {
  const expiredPanel = makePanel();
  const expiredView = makeView();
  console.log(`expired ${state(expiredPanel)} ${viewState(expiredView)}`);
  const panel = new Panel();
  const holder = new Holder({ panel: Option.some(weak panel) });
  const copies = [weak panel, weak panel];
  const view = AppKit.NSView.alloc().initWithFrame(AppKit.NSMakeRect(0, 0, 1, 1));
  const viewWatch = weak view;
  const empty = new Holder({ panel: Option<Weak<Panel>>.none });
  console.log(`held ${held(holder)} ${state(copies[1])} ${viewState(viewWatch)} ${held(empty)}`);
  let host = new Panel();
  console.log(`peer ${host.peerState()}`);
  watchView(inout host);
  console.log(`peer ${host.peerState()}`);
  return 0;
}

async function main(): i32 {
  return await on thread.main run();
}
