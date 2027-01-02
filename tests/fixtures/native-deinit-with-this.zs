import console from "std/console";
import { Mutex } from "std/sync";

// A `deinit` may refer to its object in any way a method may. Each object
// still runs it once.
function called(in work: () => i32): i32 {
  return work();
}

function told(in work: () => void): void {
  work();
}

class Shelf {
  names: Array<String>;
  seen: Array<Weak<Desk>>;

  constructor() {
    this.names = Array<String>();
    this.seen = Array<Weak<Desk>>();
  }

  function add(inout this, desk: Desk): void {
    this.names.push(copy desk.name);
  }

  function watch(inout this, desk: Weak<Desk>): void {
    this.seen.push(move desk);
  }
}

function keptForACall(desk: Desk): i32 {
  const kept = desk;
  return kept.size;
}

class Desk {
  name: String;
  size: i32;
  shelf: Shelf;

  constructor(name: String, size: i32, shelf: Shelf) {
    this.name = move name;
    this.size = size;
    this.shelf = shelf;
  }

  function report(): void {
    const desk = this;
    console.log(`method ${desk.name}`);
  }

  deinit {
    const desk = this;
    console.log(`local ${desk.name}`);
    this.report();
    console.log(`call ${keptForACall(this)}`);

    console.log(`closure ${called((): i32 => this.size + 1)}`);
    console.log(`kept closure ${called(move (): i32 => desk.size + 2)}`);
    told((): void => {
      const size = called((): i32 => this.size * 2);
      console.log(`block ${this.name} ${size}`);
    });

    const total = Mutex<i32>(10);
    console.log(`lock ${total.withLock((inout value): i32 => value + this.size)}`);

    this.size = this.size + 1;
    console.log(`changed ${called((): i32 => this.size)}`);

    let shelf = this.shelf;
    shelf.add(desk);
    const watch = weak desk;
    shelf.watch(move watch);
  }
}

class Box<T> {
  value: T;
  name: String;

  constructor(value: T, name: String) {
    this.value = move value;
    this.name = move name;
  }

  deinit {
    const box = this;
    told((): void => console.log(`box ${box.name} ${this.name}`));
  }
}

struct Seat {
  row: i32;

  deinit {
    console.log(`seat ${called((): i32 => this.row * 3)}`);
  }
}

function main(): i32 {
  const shelf = new Shelf();
  {
    const desk = new Desk(`desk ${1}`, 4, shelf);
    console.log(`made ${desk.name}`);
  }
  for (const name of shelf.names) {
    console.log(`shelf ${name}`);
  }
  for (const desk of shelf.seen) {
    const text = match (attempt desk.upgrade()) {
      success(found) => `alive ${found.name}`;
      failure(expired) => "expired";
    };
    console.log(text);
  }
  {
    const box = new Box<i32>(7, `number ${1}`);
    const other = new Box<String>(`text ${2}`, `words`);
    const seat = Seat({ row: 5 });
    console.log(`${box.value} ${other.value} ${seat.row}`);
  }
  console.log("end");
  return 0;
}
