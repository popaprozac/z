import console from "std/console";
import { AsyncGenerator, Generator } from "std/iteration";
import { delay } from "std/time";

// A value-producing `if` in an async function that suspends: its conditions
// and branches may await, and the value may be owned.

class Note {
  label: String;

  deinit {
    console.log(`released ${this.label}`);
  }
}

async function check(value: boolean): boolean {
  await delay(1);
  return value;
}

async function number(id: i32): i32 {
  await delay(1);
  console.log(`number ${id}`);
  return id;
}

async function pick(flagged: boolean): i32 {
  await delay(1);
  const chosen = if (flagged) {
    await delay(1);
    select 10;
  } else {
    select 20;
  };
  return chosen;
}

async function awaited(flagged: boolean): i32 {
  const chosen = if (await check(flagged)) {
    select await number(60);
  } else {
    select await number(61);
  };
  return chosen + 1;
}

async function chained(level: i32): i32 {
  await delay(1);
  let total = 0;
  const step = if (level == 0) {
    select 1;
  } else if (level == 1) {
    const extra = await number(5);
    select extra + 1;
  } else {
    select 3;
  };
  total = total + step;
  return total;
}

async function returned(flagged: boolean): i32 {
  await delay(1);
  return if (flagged) {
    const got = await number(7);
    select got * 2;
  } else {
    select 0;
  };
}

async function named(flagged: boolean): String {
  await delay(1);
  const name = if (flagged) {
    await delay(1);
    select "flagged";
  } else {
    select "plain";
  };
  return name;
}

async function noted(kind: i32): Note {
  await delay(1);
  const note = if (kind == 0) {
    await delay(1);
    select new Note({ label: "late" });
  } else {
    select new Note({ label: "other" });
  };
  console.log(`made ${note.label}`);
  return note;
}

// Declared inside a loop and inside a branch.
async function nested(rounds: i32): i32 {
  let total = 0;
  let round = 0;
  while (round < rounds) {
    await delay(1);
    const step = if (round == 1) {
      select await number(10);
    } else {
      select 1;
    };
    if (step > 0) {
      const doubled = if (step > 5) {
        select step * 2;
      } else {
        const more = await number(3);
        select step + more;
      };
      total = total + doubled;
    }
    round = round + 1;
  }
  return total;
}

async function stream(limit: i32): AsyncGenerator<i32> {
  let index = 0;
  while (index < limit) {
    const value = if (index == 0) {
      select await number(100);
    } else {
      select index;
    };
    yield value;
    index = index + 1;
  }
}

function plain(limit: i32): Generator<i32> {
  let index = 0;
  while (index < limit) {
    const value = if (index == 0) {
      select 100;
    } else {
      select index;
    };
    yield value;
    index = index + 1;
  }
}

function showPlain(): void {
  for (const value of plain(3)) {
    console.log(`plain ${value}`);
  }
}

async function main(): i32 {
  console.log(`pick ${await pick(true)} ${await pick(false)}`);
  console.log(`awaited ${await awaited(true)} ${await awaited(false)}`);
  console.log(`chained ${await chained(0)} ${await chained(1)} ${await chained(2)}`);
  console.log(`returned ${await returned(true)} ${await returned(false)}`);
  const first = await named(true);
  const second = await named(false);
  console.log(`${first} ${second}`);
  const late = await noted(0);
  const other = await noted(1);
  console.log(`${late.label} ${other.label}`);
  console.log(`nested ${await nested(3)}`);
  for await (const value of stream(3)) {
    console.log(`stream ${value}`);
  }
  showPlain();
  return 0;
}
