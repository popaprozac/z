import console from "std/console";
import json from "std/json";
import { Map } from "std/collections";
import { Generator } from "std/iteration";
import { Mutex } from "std/sync";
import { thread } from "std/thread";
import { delay } from "std/time";
import native from "native-header-macro-names.h";

// C replaces a macro wherever its name is written, so a word that a header
// defines (`far`, `near`, `small`, `interface`, `errno`) must not reach C as
// the name of a value, nor must one of C's own words (`int`, `signed`).

struct Range {
  near: i32;
  far: i32;
  errno: i32;
}

enum Reach {
  empty,
  far i32,
  near String,
}

enum Word {
  auto,
  register i32,
  volatile String,
}

class Lens {
  private far: i32;
  private interface: String;

  constructor(far: i32, interface: String) {
    this.far = far;
    this.interface = move interface;
  }

  function reach(near: i32): i32 {
    return this.far - near;
  }

  function label(): String {
    return copy this.interface;
  }
}

function measured(far: i32): i32 throws String {
  if (far < 0) throw "behind";
  return far;
}

function second<T>(far: T, near: i32): i32 {
  return near;
}

function steps(near: i32, far: i32): Generator<i32> {
  let errno = near;
  while (errno < far) {
    yield errno;
    errno = errno + 1;
  }
}

function told(in reach: Reach): String {
  return match (in reach) {
    empty => "empty";
    far(errno) => `far ${errno}`;
    near(interface) => `near ${interface}`;
  };
}

function values(): void {
  const int = 1;
  let signed = 2;
  signed = signed + int;
  const self = 4;
  const { near, far: small } = Range({ near: 5, far: 6, errno: 7 });
  console.log(`values ${int} ${signed} ${self} ${near} ${small} ${second("a", 8)}`);
  const lens = new Lens(9, "glass");
  console.log(`class ${lens.reach(near)} ${lens.label()}`);
  const empty = Reach.empty;
  const ahead = Reach.far(1);
  const beside = Reach.near("by");
  console.log(`enum ${told(empty)}, ${told(ahead)}, ${told(beside)}`);
  let far = 0;
  for (const errno of steps(1, 4)) {
    far = far * 10 + errno;
  }
  console.log(`generator ${far}`);
}

function collections(): void {
  let interface = Map<String, i32>();
  interface.set("one", 1);
  interface.set("two", 2);
  for (const { key: near, value: far } of interface) {
    console.log(`map ${near} ${far}`);
  }
  const small = Array<Range>(Range({ near: 1, far: 2, errno: 3 }));
  for (const { near, far, errno } of small) {
    console.log(`array ${near} ${far} ${errno}`);
  }
}

// Names of C types, some of which the function also writes out.
function types(): void {
  const size_t = 5;
  const uint8_t = "text";
  const Z_String = `${uint8_t} ${size_t}`;
  const z_mn_count = native.z_mn_next(4);
  console.log(`types ${size_t} ${uint8_t} ${Z_String} ${z_mn_count}`);
  let double = "";
  for (const word of [Word.auto, Word.register(3), Word.volatile("four")]) {
    const char = match (in word) {
      auto => "auto";
      register(value) => `register ${value}`;
      volatile(value) => `volatile ${value}`;
    };
    double = `${double} ${char}`;
  }
  console.log(`words${double}`);
}

// What a person or another program reads keeps the name that Z has.
function shown(): void {
  const range = Range({ near: 1, far: 2, errno: 3 });
  console.log(range);
  const reach = Reach.far(4);
  console.log(reach);
  match (attempt json.encode(in range)) {
    success(small) => {
      console.log(small);
      match (attempt json.decode<Range>(small)) {
        success(near) => console.log(`json ${near.near} ${near.far} ${near.errno}`);
        failure(far) => console.log(far.message);
      }
    }
    failure(errno) => console.log(errno.message);
  }
}

function closures(): void {
  const near = 10;
  let far = 1;
  const add = (errno: i32): i32 => errno + near;
  console.log(`closures ${add(1)} ${native.z_mn_each((small) => small + near)}`);
  const box = Mutex<i32>(2);
  far = box.withLock((inout errno: i32): i32 => {
    errno = errno + near;
    return errno;
  });
  console.log(`lock ${far}`);
  const missing = match (attempt measured(-1)) {
    success(near) => `${near}`;
    failure(interface) => copy interface;
  };
  console.log(`throws ${missing}`);
}

async function later(far: i32, interface: String): String {
  const near = far - 1;
  await delay(1);
  const range = Range({ near, far, errno: 3 });
  let small = 0;
  const reach = Reach.near("waited");
  match (reach) {
    near(errno) => {
      await delay(1);
      small = small + 1;
      console.log(`arm ${errno}`);
    }
    far(errno) => small = errno;
    empty => {}
  }
  for (const errno of [1, 2]) {
    await delay(1);
    small = small + errno;
  }
  const worker = thread.spawn(move (): i32 => near * 2);
  const errno = await worker;
  return `${interface} ${range.near} ${range.far} ${small} ${errno}`;
}

async function main(): i32 {
  values();
  collections();
  types();
  shown();
  closures();
  const waited = await later(6, "async");
  console.log(waited);
  return 0;
}
