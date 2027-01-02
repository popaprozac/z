import console from "std/console";
import { Mutex } from "std/sync";
import { thread } from "std/thread";

// A closure written as one expression gives its caller a value of its own, as
// `{ return <body>; }` does: a worker moves a captured value out, and a shared
// object is given with a reference. `Note` says when its last one goes.
class Note {
  title: String;
  constructor(title: String) {
    this.title = title;
  }
  deinit {
    console.log(`closed ${this.title}`);
  }
}

readonly class Page {
  title: String;
  constructor(title: String) {
    this.title = title;
  }
}

struct Line { text: String; width: i32; }
struct Shelf { note: Note; }
enum Kind { plain, named String, }

function text(name: String): String {
  return `${name} is long enough to live on the heap`;
}

function twice(in work: () => Note): Note {
  const first = work();
  return work();
}

async function later(work: async () => Note): Note {
  const first = await work();
  return await work();
}

function shared(): void {
  const note = new Note("stored");
  const give = (): Note => note;
  const one = give();
  const two = give();
  console.log(`${one.title} ${two.title} ${note.title}`);
}

function fields(): void {
  const shelf = Shelf({ note: new Note("field") });
  const notes = Array<Note>(new Note("first"), new Note("second"));
  const wide = notes.length > 1;
  const field = twice((): Note => shelf.note);
  const item = twice((): Note => notes[1]);
  const chosen = twice((): Note => wide ? notes[0] : shelf.note);
  console.log(`${field.title} ${item.title} ${chosen.title}`);
}

function failing(): void {
  const note = new Note("kept");
  const give = (fail: boolean): Note throws String => note;
  match (attempt give(false)) {
    success(found) => console.log(found.title);
    failure(error) => console.log(error);
  }
  const some = Option<Note>.some(note);
  const option = (): Option<Note> => some;
  const first = option();
  match (option()) {
    some(found) => console.log(`${found.title} again`);
    none => console.log("none");
  }
}

function given(): void {
  const pass = (note: Note): Note => note;
  const lent = (in note: Note): Note => note;
  const note = pass(new Note("passed"));
  const again = lent(note);
  console.log(`${note.title} ${again.title}`);
}

function locked(): void {
  const lock = Mutex<Shelf>(Shelf({ note: new Note("locked") }));
  const note = lock.withLock((inout shelf): Note => shelf.note);
  const again = lock.withLock((inout shelf): Note => note);
  console.log(`${note.title} ${again.title}`);
}

async function waiting(): void {
  const note = new Note("awaited");
  const back = await later(async move (): Note => note);
  console.log(back.title);
}

async function workers(): void {
  const title = text("String");
  const titled = thread.spawn(move (): String => title);
  const numbers = Array<i32>(1, 2, 3);
  const listed = thread.spawn(move (): Array<i32> => numbers);
  const line = Line({ text: text("Line"), width: 7 });
  const lined = thread.spawn(move (): Line => line);
  const kind = Kind.named(text("Kind"));
  const sorted = thread.spawn(move (): Kind => kind);
  const page = new Page(text("Page"));
  const paged = thread.spawn(move (): Page throws String => page);
  const left = text("left");
  const right = text("right");
  const long = left.byteLength > right.byteLength;
  const picked = thread.spawn(move (): String => long ? left : right);
  const unread = text("unread");
  const ignored = thread.spawn(move (): String => unread);

  const titleBack = await titled;
  const listBack = await listed;
  const lineBack = await lined;
  console.log(titleBack);
  console.log(`${listBack.length} ${listBack[0]} ${listBack[2]}`);
  console.log(`${lineBack.text} ${lineBack.width}`);
  match (await sorted) {
    plain => console.log("plain");
    named(name) => console.log(name);
  }
  match (attempt await paged) {
    success(back) => console.log(`${back.title}, ${page.title}`);
    failure(error) => console.log(error);
  }
  const pick = await picked;
  console.log(pick);
}

async function main(): i32 {
  shared();
  fields();
  failing();
  given();
  locked();
  await waiting();
  await workers();
  return 0;
}
