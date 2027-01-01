import console from "std/console";
import { TaskScope, scheduler } from "std/async";
import { thread } from "std/thread";
import { delay } from "std/time";

class Note {
  name: String;
  constructor(name: String) { this.name = name; }
  deinit { console.log(`drop ${this.name}`); }
}

async function slow(name: String): i32 {
  const note = new Note(name);
  await delay(60000);
  console.log("ran to its end");
  return 1;
}

async function quick(): i32 {
  await delay(1);
  return 1;
}

// A returned timer or yield waits too, then releases what the function holds.
async function pauses(early: boolean): void {
  const kept = new Note("what a timer kept");
  if (early) return await delay(1);
  console.log("not reached");
}

async function yields(): void {
  const kept = new Note("what a yield kept");
  return await scheduler.yield();
}

// A returned cancel waits for the task's own cleanup first.
async function last(): void {
  const kept = new Note("a local");
  const work = task slow("a task");
  await scheduler.yield();
  return await work.cancel();
}

async function early(now: boolean): void {
  const first = task slow("the first task");
  const second = task slow("the second task");
  await scheduler.yield();
  if (now) {
    const inner = new Note("a block's local");
    await second.cancel();
    return await first.cancel();
  }
  console.log("not reached");
}

async function ofWorker(): void {
  const work = thread.spawn(async move (): i32 => await quick());
  return await work.cancel();
}

async function cancelsScope(): void {
  const jobs = new TaskScope();
  jobs.schedule(thread.main, async move (): void => { const done = await slow("a scope's job"); });
  await delay(5);
  return await jobs.cancel();
}

async function closesScope(): void {
  const jobs = new TaskScope();
  jobs.schedule(thread.main, async move (): void => {
    await delay(1);
    console.log("a job ran");
  });
  return await jobs.close();
}

class Desk {
  constructor() {}
  async function clear(): void {
    const work = task slow("a method's task");
    await scheduler.yield();
    return await work.cancel();
  }
  // A method of one's own may be called cancel, and needs no await.
  function cancel(): i32 { return 4; }
}

async function main(): i32 {
  await pauses(true);
  await yields();
  await last();
  await early(true);
  await ofWorker();
  await cancelsScope();
  await closesScope();
  const desk = new Desk();
  await desk.clear();
  console.log(`own ${desk.cancel()}`);
  const clear = async (): void => {
    const work = task slow("a closure's task");
    await scheduler.yield();
    return await work.cancel();
  };
  await clear();
  return 0;
}
