import console from "std/console";
import { thread } from "std/thread";
import { delay } from "std/time";

// A block that waits for its workers and tasks releases what blocks inside it
// declared as any other block does: when they end, each time they run.
struct Ticket {
  name: String;

  deinit {
    console.log(`released ${this.name}`);
  }
}

function ticket(name: String, n: i32): Ticket {
  return Ticket({ name: `${name} ${n}` });
}

async function number(n: i32): i32 {
  await delay(1);
  return n;
}

async function risky(n: i32): i32 throws String {
  await delay(1);
  if (n > 0) throw `failed ${n}`;
  return n;
}

async function inLoops(): void {
  let pass = 0;
  while (pass < 2) {
    const job = task number(1);
    const outer = ticket("outer", pass);
    let n = 0;
    while (n < 2) {
      const inner = ticket("inner", n);
      n = n + 1;
      if (n == 1) continue;
      console.log(`${outer.name}, ${inner.name}`);
    }
    if (pass == 0) {
      const once = ticket("once", pass);
      await delay(1);
      console.log(once.name);
    }
    console.log("end of pass");
    pass = pass + 1;
  }
}

async function replaced(): void {
  let kept = ticket("kept", 0);
  let pass = 1;
  while (pass < 3) {
    const job = thread.spawn(move (): i32 => 1);
    kept = ticket("kept", pass);
    pass = pass + 1;
  }
  console.log(`still ${kept.name}`);
}

// Each block that waits releases what it declared before the one around it.
async function leaveTwo(stop: boolean): void {
  let pass = 0;
  while (pass < 2) {
    const before = ticket("before", pass);
    if (pass < 2) {
      const first = task number(1);
      const around = ticket("around", pass);
      if (around.name.byteLength > 0) {
        const between = ticket("between", pass);
        if (between.name.byteLength > 0) {
          const second = task number(2);
          const within = ticket("within", pass);
          if (within.name.byteLength > 0) {
            const deepest = ticket("deepest", pass);
            pass = pass + 1;
            if (stop) break;
            continue;
          }
        }
      }
    }
    console.log("not reached");
  }
  console.log("left");
}

async function failInside(): void {
  let n = 0;
  while (n < 2) {
    const result = attempt async scope {
      const opened = ticket("opened", n);
      if (opened.name.byteLength > 0) {
        const used = ticket("used", n);
        console.log(`${try await risky(n)}`);
      }
      select n + 10;
    };
    match (result) {
      success(value) => console.log(`gave ${value}`);
      failure(reason) => console.log(reason);
    }
    n = n + 1;
  }
}

async function selectInside(): i32 {
  const size = async scope {
    const opened = ticket("opened", 5);
    let n = 0;
    while (n < 3) {
      const tried = ticket("tried", n);
      if (await number(n) == 1) select n + 20;
      n = n + 1;
    }
    select 0;
  };
  return size;
}

async function main(): i32 {
  await inLoops();
  await replaced();
  await leaveTwo(false);
  await leaveTwo(true);
  await failInside();
  console.log(`${await selectInside()}`);
  return 0;
}
