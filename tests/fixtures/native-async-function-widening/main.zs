import console from "std/console";
import { scheduler } from "std/async";
import { thread } from "std/thread";
import { delay } from "std/time";
import steps from "./steps.zs";
import { count } from "./steps.zs";

// An async function that cannot fail, given where the same function type plus
// `throws E` is expected: a named, imported, or namespaced function and a
// function value, as an argument, local, field, element, payload, and return.
// Each call awaits the function's own task and succeeds with its result,
// moved once; cancelling the call cancels that task.
enum NotReady { loading }

struct Parcel {
  id: i32;
  deinit { console.log(`released ${this.id}`); }
}

struct Job {
  work: async () => i32 throws NotReady;
}

class Panel {
  work: async () => i32 throws NotReady;
  constructor(work: async () => i32 throws NotReady) { this.work = work; }
}

type Shared = @thread(any) async (value: i32) => String;
type SharedThrows = @thread(any) async (value: i32) => String throws NotReady;

async function six(): i32 {
  return 6;
}

async function settle(): void {
  await scheduler.yield();
  console.log("settled");
}

async function label(): String {
  await scheduler.yield();
  return `label ${1}`;
}

async function parcel(): Parcel {
  await scheduler.yield();
  return Parcel({ id: 1 });
}

async function maybe(): Option<String> {
  return Option.some(`maybe ${2}`);
}

async function deliver(parcel: Parcel, in to: String, times: i32): String {
  await scheduler.yield();
  return `${to} ${parcel.id} ${times}`;
}

async function sleep(parcel: Parcel): i32 {
  const inner = Parcel({ id: parcel.id + 100 });
  await delay(60000);
  return inner.id;
}

async function run(name: String, work: async () => i32 throws NotReady): void {
  match (attempt await work()) {
    success(value) => console.log(`${name} ${value}`);
    failure(_) => console.log(`${name} failed`);
  }
}

async function once(work: async () => i32 throws NotReady): i32 throws NotReady {
  return try await work();
}

async function relay(work: async () => i32 throws NotReady): i32 throws NotReady {
  return try await once(work);
}

async function runVoid(work: async () => void throws NotReady): void {
  match (attempt await work()) {
    success => console.log("void done");
    failure(_) => console.log("void failed");
  }
}

async function runParcel(work: async () => Parcel throws NotReady): void {
  match (attempt await work()) {
    success(value) => console.log(`parcel ${value.id}`);
    failure(_) => console.log("parcel failed");
  }
}

async function runDeliver(work: async (parcel: Parcel, in to: String, times: i32) => String throws NotReady): void {
  const to = "door";
  match (attempt await work(Parcel({ id: 9 }), in to, 3)) {
    success(value) => console.log(value);
    failure(_) => console.log("deliver failed");
  }
}

async function runOption(work: Option<async () => i32 throws NotReady>): void {
  match (work) {
    some(found) => await run("option", found);
    none => console.log("no work");
  }
}

async function result<T>(work: async () => T throws NotReady): Option<T> {
  match (attempt await work()) {
    success(value) => return Option.some(value);
    failure(_) => return Option<T>.none;
  }
}

async function onWorker(work: SharedThrows): String throws NotReady {
  const worker = thread.spawn(async move (): String throws NotReady => {
    return try await work(5);
  });
  return try await worker;
}

async function start(work: async (parcel: Parcel) => i32 throws NotReady, id: i32): i32 throws NotReady {
  return try await work(Parcel({ id }));
}

function widen(work: async () => i32): async () => i32 throws NotReady {
  return work;
}

async function values(): void {
  const parcel = Parcel({ id: 70 });
  const stored: async () => i32 = async move (): i32 => parcel.id;
  await run("stored", stored);
  await run("returned", widen(stored));
  const plain = Array<async () => i32>(six, stored);
  await run("element", plain[1]);
  let wide = Array<async () => i32 throws NotReady>(stored, steps.fetch);
  wide.push(stored);
  wide.push(steps.fetch);
  for (const item of wide) {
    await run("wide element", item);
  }
  const job = Job({ work: stored });
  await run("field", job.work);
  const panel = new Panel(six);
  panel.work = stored;
  await run("class field", panel.work);
  let local: async () => i32 throws NotReady = six;
  await run("local", local);
  local = stored;
  await run("assigned", local);
  await runOption(Option.some(stored));
  await runOption(Option.some(count));
  const unused: async () => i32 throws NotReady = stored;
}

async function cancelled(): void {
  const named = task start(sleep, 1);
  await delay(2);
  await named.cancel();
  console.log("cancelled named");
  const base = Parcel({ id: 50 });
  const stored: async (parcel: Parcel) => i32 = async move (parcel: Parcel): i32 => {
    await delay(60000);
    return base.id + parcel.id;
  };
  const held = task start(stored, 2);
  await delay(2);
  await held.cancel();
  console.log("cancelled value");
}

async function main(): i32 {
  await run("named", six);
  await run("imported", count);
  await run("namespaced", steps.fetch);
  match (attempt await relay(steps.fetch)) {
    success(value) => console.log(`relayed ${value}`);
    failure(_) => console.log("relay failed");
  }
  await runVoid(settle);
  await runParcel(parcel);
  await runDeliver(deliver);
  match (await result(label)) {
    some(text) => console.log(text);
    none => console.log("no label");
  }
  match (await result(maybe)) {
    some(found) => {
      match (found) {
        some(text) => console.log(text);
        none => console.log("empty");
      }
    }
    none => console.log("no result");
  }
  await values();
  const prefix = `worker ${1}`;
  const shared: Shared = async move (value: i32): String => `${prefix} ${value}`;
  match (attempt await onWorker(shared)) {
    success(text) => console.log(text);
    failure(_) => console.log("worker failed");
  }
  await cancelled();
  return 0;
}
