import { TaskScope } from "std/async";
import { Once, OnceLifetime } from "std/sync";
import { thread } from "std/thread";
import { delay } from "std/time";
import { host_show } from "./host.h";

// A library's work on the main thread: its host names that thread when it
// starts the library, and runs the work from its own loop. Native only.

@thread(main)
class Page {
  readonly tasks: TaskScope;
  constructor() { this.tasks = new TaskScope(); }
  deinit { host_show("page closed"); }
}

const page = Once<Page>();

@thread(main)
function startPage(): OnceLifetime<Page> {
  const made = new Page();
  // Still waiting at shutdown, which cancels it.
  made.tasks.schedule(thread.main, async move (): void => {
    await delay(120000);
    host_show("long job finished");
  });
  // Last: scheduling runs main's ready work, a timer that came due included.
  made.tasks.schedule(thread.main, async move (): void => await count(2));
  return page.initialize(made);
}

async function count(steps: i32): void {
  let step: i32 = 1;
  while (step <= steps) {
    await delay(50);
    host_show(`step ${step}`);
    step = step + 1;
  }
}

// Runs main's ready work. Returns the milliseconds until main's next timer,
// or -1.
@abi(c)
export function mainwork_drain(): i32 {
  return match (thread.drainMain()) {
    some(next) => next > 60000 ? 60000 : i32(next);
    none => -1;
  };
}

@thread(main)
function answerOnMain(): i32 {
  host_show("asked on main");
  return 7;
}

// Runs on a worker: the job and the call both run on main.
async function saveAndAsk(): i32 {
  const updates = new TaskScope();
  updates.schedule(thread.main, move (): void => host_show("saved"));
  await updates.close();
  const answer = await answerOnMain();
  host_show(`answer ${answer}`);
  return answer;
}

// Returns once its worker is done.
@abi(c)
export function mainwork_ask(): void {
  const worker = thread.spawn(async move (): i32 => await saveAndAsk());
}
