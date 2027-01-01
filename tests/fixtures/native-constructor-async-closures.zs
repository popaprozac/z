import { scheduler, TaskScope } from "std/async";
import console from "std/console";
import { thread } from "std/thread";
import { delay } from "std/time";

// An async closure may be written in a constructor or a deinit, and either may
// schedule work.

class Note {
  name: String;
  constructor(name: String) { this.name = name; }
  deinit { console.log(`dropped ${this.name}`); }
}

// The closure keeps what it captured, and a `let` keeps its value between calls.
class Counter {
  step: async (by: i32) => i32;

  constructor(name: String) {
    const note = new Note(name);
    let total = 0;
    this.step = async move (by: i32): i32 => {
      await delay(1);
      total = total + by;
      console.log(`${note.name} ${total}`);
      return total;
    };
  }

  async function add(by: i32): i32 { return await this.step(by); }
}

class Worker {
  work: async () => i32;

  constructor() {
    this.work = async move (): i32 => {
      const job = thread.spawn(move (): i32 => 4);
      const answer = await job;
      return answer;
    };
  }

  async function run(): i32 { return await this.work(); }
}

class Jobs {
  tasks: TaskScope;

  constructor(name: String) {
    const tasks = new TaskScope();
    tasks.schedule(thread.main, move (): void => { console.log("plain"); });
    tasks.schedule(thread.main, async move (): void => {
      await delay(1);
      console.log(name);
    });
    this.tasks = tasks;
  }

  async function finish(): void { await this.tasks.close(); }
}

class Farewell {
  tasks: TaskScope;
  constructor(tasks: TaskScope) { this.tasks = tasks; }
  deinit {
    this.tasks.schedule(thread.main, async move (): void => {
      await scheduler.yield();
      console.log("farewell");
    });
  }
}

async function main(): i32 {
  {
    const counter = new Counter(`note ${1}`);
    const first = await counter.add(2);
    const second = await counter.add(3);
    console.log(`${first} ${second}`);
  }
  const worker = new Worker();
  const answer = await worker.run();
  console.log(answer);
  const jobs = new Jobs(`job ${1}`);
  await jobs.finish();
  const tasks = new TaskScope();
  {
    const farewell = new Farewell(tasks);
  }
  await tasks.close();
  console.log("end");
  return 0;
}
