import console from "std/console";
import objc from "std/objc";

// What an objc.pool body holds is released: the old values of captured
// variables it assigns, and its own locals, whether it runs to its end, returns
// early, or moves them on first.
class Count {
  value: i32;
  deinit { console.log(`released ${this.value}`); }
}

function take(count: Count): void { console.log(`took ${count.value}`); }

function takeText(text: String): void { console.log(`took ${text}`); }

function assigned(): void {
  let held = new Count({ value: 1 });
  let text = `a${1}`;
  objc.pool((): void => {
    held = new Count({ value: held.value + 1 });
    text = `${text}b`;
    held = new Count({ value: held.value + 1 });
  });
  console.log(`${held.value} ${text}`);
}

function ended(stop: boolean): void {
  objc.pool((): void => {
    const count = new Count({ value: 10 });
    const later = move (): i32 => count.value;
    if (stop) return;
    console.log(`end ${later()}`);
  });
}

function moved(go: boolean): void {
  objc.pool((): void => {
    const count = new Count({ value: 20 });
    const text = `text ${20}`;
    if (go) {
      take(move count);
      takeText(move text);
    }
    console.log("moved");
  });
}

function below(value: i32): i32 throws String {
  if (value > 1) throw `bad ${value}`;
  return value;
}

// A body that can throw and has no result succeeds by reaching its end.
function checked(value: i32): void throws String {
  try objc.pool((): void throws String => {
    const count = new Count({ value: 30 });
    console.log(`checked ${try below(value)} ${count.value}`);
  });
}

function attempted(value: i32): void {
  match (attempt checked(value)) {
    success => { console.log("fine"); }
    failure(error) => { console.log(error); }
  }
}

// A pool inside a closure that is kept uses what that closure captured.
function kept(): void {
  const count = new Count({ value: 40 });
  let seen = 0;
  const read = (extra: i32): void => {
    objc.pool((): void => { seen = seen + count.value + extra; });
  };
  read(1);
  read(2);
  console.log(`kept ${seen}`);
}

function main(): i32 {
  assigned();
  ended(false);
  ended(true);
  moved(true);
  moved(false);
  attempted(1);
  attempted(2);
  kept();
  return 0;
}
