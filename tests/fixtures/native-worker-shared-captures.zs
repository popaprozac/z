import console from "std/console";
import { TaskScope } from "std/async";
import { Mutex } from "std/sync";
import { thread } from "std/thread";
import { delay } from "std/time";

// A worker that captures a shared value holds its own reference: the value is
// still there for its owner, and for other workers, once the worker has ended.
type Work = @thread(any) (value: i32) => i32;
type AsyncWork = @thread(any) async (value: i32) => i32;

readonly class Base {
  readonly value: i32;

  @thread(any)
  deinit {
    console.log(`released ${this.value}`);
  }
}

// A closure that moves its captured reference on leaves its owner holding its
// own, and both are released: `Base` ends with the last of them.
function movedInWorker(): Task<i32> {
  const base = new Base({ value: 1 });
  const work: Work = move (value: i32): i32 => value + base.value;
  return thread.spawn(move (): i32 => {
    const kept = move work;
    return kept(2);
  });
}

function movedInLock(in count: Mutex<i32>): i32 {
  const base = new Base({ value: 2 });
  const work: Work = move (value: i32): i32 => value + base.value;
  return count.withLock(move (inout value): i32 => {
    const kept = move work;
    value = kept(value);
    return value;
  });
}

function add(in count: Mutex<i32>, value: i32): i32 {
  return count.withLock((inout total): i32 => {
    total = total + value;
    return total;
  });
}

@thread(main)
async function main(): i32 {
  const base = 1;
  const work: Work = move (value: i32): i32 => value + base;
  let total = 0;
  let index = 0;
  while (index < 4) {
    const job = thread.spawn(move (): i32 => work(index));
    total = total + await job;
    index = index + 1;
  }
  const again = thread.spawn(move (): i32 => {
    const held = work;
    return held(10);
  });
  console.log(`sync ${total} ${await again} ${work(20)}`);

  const later: AsyncWork = async move (value: i32): i32 => value + base;
  const once = thread.spawn(async move (): i32 => await later(1));
  const twice = thread.spawn(async move (): i32 => await later(1) + await later(2));
  console.log(`async ${await once} ${await twice} ${await later(3)}`);

  const tasks = new TaskScope();
  const parked = tasks.schedule(thread.main, async (): void => { await delay(60000); });
  const accepted = thread.spawn(move (): boolean => parked.accepted);
  console.log(`accepted ${await accepted}`);
  const cancelled = thread.spawn(move (): boolean => parked.requestCancel());
  console.log(`cancelled ${await cancelled} ${parked.accepted} ${parked.requestCancel()}`);
  await tasks.close();

  const moved = movedInWorker();
  console.log(`worker ${await moved}`);
  const count: Mutex<i32> = Mutex(5);
  console.log(`lock ${movedInLock(count)}`);
  const first = thread.spawn(move (): i32 => add(count, 10));
  const second = thread.spawn(move (): i32 => add(count, 100));
  const sum = await first + await second;
  console.log(`mutex ${sum == 134 || sum == 224} ${add(count, 0)}`);
  return 0;
}
