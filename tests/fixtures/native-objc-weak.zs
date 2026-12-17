// Weak<T> of an Objective-C object: a native subclass, an imported class, a
// protocol value a callback receives, objc.Object, and an objc.Adapter.
// Upgrade succeeds while a strong reference lives and fails once the last
// one is released. Handles are copied into Option fields, arrays, and a
// native subclass's own field.
import AppKit from "AppKit/AppKit.h";
import native from "native-objc-weak.h";
import console from "std/console";
import objc from "std/objc";
import { thread } from "std/thread";

@thread(main)
class Panel extends AppKit.NSView {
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

@thread(main)
class Holder {
  panel: Option<Weak<Panel>>;
}

@thread(main)
function state(in watch: Weak<Panel>): i32 {
  match (attempt watch.upgrade()) {
    success(panel) => return 1;
    failure(_) => return 0;
  }
}

@thread(main)
function viewState(in watch: Weak<AppKit.NSView>): i32 {
  match (attempt watch.upgrade()) {
    success(view) => return 1;
    failure(_) => return 0;
  }
}

@thread(main)
function held(in holder: Holder): i32 {
  match (holder.panel) {
    some(watch) => return state(watch);
    none => return 2;
  }
}

@thread(main)
function makePanel(): Weak<Panel> {
  const panel = new Panel();
  const watch = weak panel;
  console.log(`alive ${state(watch)}`);
  return watch;
}

@thread(main)
function makeView(): Weak<AppKit.NSView> {
  const view = AppKit.NSView.alloc().initWithFrame(AppKit.NSMakeRect(0, 0, 1, 1));
  const watch = weak view;
  console.log(`alive ${viewState(watch)}`);
  return watch;
}

@thread(main)
function watchView(inout panel: Panel): void {
  const view = AppKit.NSView.alloc().initWithFrame(AppKit.NSMakeRect(0, 0, 1, 1));
  panel.watch(view);
  console.log(`peer ${panel.peerState()}`);
}

@thread(main)
class Handler implements native.ZWeakHandler {
  task: Option<Weak<native.ZWeakTask>>;
  tasks: Array<Weak<native.ZWeakTask>>;
  objects: Array<Weak<objc.Object>>;

  function start(inout this, in task: native.ZWeakTask): void as "start:" {
    const watch = weak task;
    console.log(`start ${taskState(watch)}`);
    this.tasks.push(weak task);
    const object: objc.Object = task;
    this.objects.push(weak object);
    this.task = Option.some(watch);
  }
}

@thread(main)
function taskState(in watch: Weak<native.ZWeakTask>): i32 {
  match (attempt watch.upgrade()) {
    success(task) => return task.value();
    failure(_) => return 0;
  }
}

@thread(main)
function objectState(in watch: Weak<objc.Object>): i32 {
  match (attempt watch.upgrade()) {
    success(object) => return 1;
    failure(_) => return 0;
  }
}

@thread(main)
function adapterState(in watch: Weak<objc.Adapter<native.ZWeakHandler>>): i32 {
  match (attempt watch.upgrade()) {
    success(adapter) => return 1;
    failure(_) => return 0;
  }
}

@thread(main)
function heldTask(in handler: Handler): i32 {
  match (handler.task) {
    some(watch) => return taskState(watch);
    none => return -1;
  }
}

@thread(main)
function lists(in handler: Handler): String {
  let alive: i32 = 0;
  for (const watch of handler.tasks) {
    if (taskState(watch) > 0) alive = alive + 1;
  }
  let objects: i32 = 0;
  for (const watch of handler.objects) {
    objects = objects + objectState(watch);
  }
  return `lists ${handler.tasks.length} ${alive} ${objects}`;
}

@thread(main)
function makeAdapter(): Weak<objc.Adapter<native.ZWeakHandler>> {
  const handler = new Handler({
    task: Option.none,
    tasks: Array<Weak<native.ZWeakTask>>(),
    objects: Array<Weak<objc.Object>>(),
  });
  const adapter = objc.adapt<native.ZWeakHandler>(handler);
  const watch = weak adapter;
  console.log(`adapter ${adapterState(watch)}`);
  return watch;
}

@thread(main)
function runProtocols(): void {
  const handler = new Handler({
    task: Option.none,
    tasks: Array<Weak<native.ZWeakTask>>(),
    objects: Array<Weak<objc.Object>>(),
  });
  const adapter = objc.adapt<native.ZWeakHandler>(handler);
  const driver = native.ZWeakDriver.alloc().init();
  driver.drive(adapter, keep: false);
  console.log(`dropped ${heldTask(handler)}`);
  driver.drive(adapter, keep: true);
  console.log(`kept ${heldTask(handler)}`);
  const summary = lists(handler);
  console.log(summary);
  const expired = makeAdapter();
  console.log(`adapter ${adapterState(expired)}`);
}

@thread(main)
function run(): i32 {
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
  runProtocols();
  return 0;
}

async function main(): i32 {
  return await run();
}
