import console from "std/console";
import { Mutex } from "std/sync";
import { thread } from "std/thread";

// A closure may give its own local the name of one outside it. What another
// closure captures by that name is still the outer one.

struct Gone {}
enum Kind { plain, primary }

function rank(kind: Kind): i32 {
  match (kind) {
    plain => return 1;
    primary => return 2;
  }
}

function functionAndEnum(tint: Option<() => i32 throws Gone>): () => i32 throws Gone {
  const kindOf: () => Kind throws Gone = (): Kind => Kind.primary;
  const kind = kindOf;
  const color: () => i32 throws Gone = move (): i32 => {
    match (in tint) {
      some(read) => return try read();
      none => {
        const kind = try kindOf();
        return rank(kind);
      }
    }
  };
  return move (): i32 => {
    const own = try kind();
    const number = try color();
    return rank(own) * 10 + number;
  };
}

function numberAndText(): () => String {
  const size = 4;
  const label = move (): String => {
    const size = "wide";
    return copy size;
  };
  return move (): String => {
    const text = label();
    return `${text} ${size}`;
  };
}

function optionAndNumber(name: Option<String>): () => String {
  const given = name;
  const count = move (): i32 => {
    const given = 3;
    return given;
  };
  return move (): String => {
    const number = count();
    match (in given) {
      some(text) => return `${text} ${number}`;
      none => return `none ${number}`;
    }
  };
}

struct Pair {
  left: i32;
  right: String;
}

function takenApart(): () => String {
  const { left, right } = Pair({ left: 7, right: "seven" });
  const swapped = move (): String => {
    const { left: right, right: left } = Pair({ left: 8, right: "eight" });
    return `${left} ${right}`;
  };
  return move (): String => {
    const other = swapped();
    return `${left} ${right} ${other}`;
  };
}

// Only the outer `total` may change, whatever another closure calls its own.
function counting(): i32 {
  let total = 0;
  const fixed = (): i32 => {
    const total = 5;
    return total;
  };
  const add = (): void => {
    total = total + fixed();
  };
  add();
  add();
  return total;
}

async function onAnotherThread(): i32 {
  const step = 6;
  const word = move (): String => {
    const step = "stair";
    return copy step;
  };
  const worker = thread.spawn(move (): i32 => step * 2);
  const found = await worker;
  const said = word();
  console.log(said);
  return found;
}

// The other way around: a closure inside this one has a local of the same name.
function underLock(): i32 {
  const size = 4;
  const box = Mutex<i32>(1);
  return box.withLock((inout value: i32): i32 => {
    const inner = (): i32 => {
      const size = 9;
      return size;
    };
    const twice = (size: i32): i32 => { return size * 2; };
    value = value + size;
    return value + inner() + twice(100);
  });
}

async function inWorker(size: i32): i32 {
  const worker = thread.spawn(move (): i32 => {
    const inner = move (): i32 => {
      const size = 9;
      return size;
    };
    const twice = move (size: i32): i32 => size * 2;
    return inner() + size + twice(100);
  });
  return await worker;
}

async function main(): i32 {
  const read = functionAndEnum(Option.none);
  match (attempt read()) {
    success(number) => console.log(`kinds ${number}`);
    failure(gone) => console.log("gone");
  }
  const text = numberAndText();
  const wide = text();
  console.log(wide);
  const named = optionAndNumber(Option.some("named"));
  const counted = named();
  console.log(counted);
  const apart = takenApart();
  const pieces = apart();
  console.log(pieces);
  console.log(`total ${counting()}`);
  const doubled = await onAnotherThread();
  console.log(`thread ${doubled}`);
  console.log(`lock ${underLock()}`);
  const added = await inWorker(4);
  console.log(`worker ${added}`);
  return 0;
}
