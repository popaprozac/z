// Objective-C methods that report failure through an `NSError **`, which Z reads
// as `throws`, and the objects that methods fill through other pointers.
import library from "native-objc-errors.h";
import console from "std/console";
import objc from "std/objc";
import { delay } from "std/time";

function told(in label: String, in error: library.NSError): void {
  console.log(`${label}: ${error.domain} ${error.code} ${error.localizedDescription}`);
}

// Passes the error on.
function openAll(in book: library.Book, first: i32, second: i32): i32 throws library.NSError {
  try book.open(first);
  try book.open(second);
  return 2;
}

function pages(in book: library.Book, number: i32): i32 throws library.NSError {
  const page = try book.page(number);
  return page.number;
}

function use(in book: library.Book, in thin: library.Book): void {
  match (attempt openAll(book, 1, 3)) {
    success(count) => console.log(`opened ${count}`);
    failure(error) => told("open", error);
  }
  match (attempt openAll(book, 1, 4)) {
    success(count) => console.log(`opened ${count}`);
    failure(error) => told("open", error);
  }
  match (attempt pages(book, 2)) {
    success(number) => console.log(`page ${number}`);
    failure(error) => told("page", error);
  }
  match (attempt pages(book, 12)) {
    success(number) => console.log(`page ${number}`);
    failure(error) => told("page", error);
  }
  match (attempt book.close()) {
    success => console.log("closed");
    failure(error) => told("close", error);
  }
  match (attempt thin.close()) {
    success => console.log("closed");
    failure(error) => told("close", error);
  }
  match (attempt book.burn()) {
    success => console.log("burned");
    failure(error) => told("burn", error);
  }
}

function fill(in book: library.Book, in thin: library.Book): void {
  let page: library.Page | null = null;
  let note: library.NSString | null = null;
  match (attempt book.take(out page, note: out note)) {
    success => console.log("took");
    failure(error) => told("take", error);
  }
  if (page != null) console.log(`filled ${page.number}`);
  if (note != null) console.log(`note ${note}`);
  match (attempt thin.take(out page, note: null)) {
    success => console.log("took");
    failure(error) => told("take", error);
  }
  console.log(`peek ${book.peek(out page)} ${book.peek(null)}`);
  if (page != null) console.log(`peeked ${page.number}`);
  console.log(`peek ${thin.peek(out page)}`);
  if (page == null) console.log("nothing there");
  book.last(out page);
  if (page != null) console.log(`last ${page.number}`);
}

function plain(in book: library.Book, in thin: library.Book): void {
  let error: library.NSError | null = null;
  console.log(`open ${book.isOpen(out error)} ${error == null}`);
  console.log(`open ${thin.isOpen(out error)} ${error == null}`);
  console.log(`count ${book.count(out error)} ${error == null}`);
  // The one that reports its error wins over the older one.
  match (attempt book.find(4)) {
    success(page) => console.log(`found ${page.number}`);
    failure(problem) => told("find", problem);
  }
  // Without labels, the method with exactly these arguments.
  console.log(`saved ${book.save(1, true)}`);
  match (attempt book.save(1, options: 6)) {
    success => console.log("saved");
    failure(problem) => told("save", problem);
  }
  book.review(move (notes: library.NSDictionary, problem: library.NSError | null): void => {
    console.log(`notes ${notes.count}`);
    if (problem != null) told("review", problem);
  });
}

async function two(book: library.Book, number: i32): i32 throws library.NSError {
  const first = try book.page(number);
  await delay(1);
  const second = try book.page(number + 1);
  return first.number + second.number;
}

// The older method keeps its override, though calls mean the other one.
@thread(main)
class Strict extends library.Reader {
  constructor() { super.init(); }
  override function check(value: i32): boolean as "check:" { return value == 1; }
}

@thread(main)
async function main(): i32 {
  objc.pool((): void => {
    match (attempt library.Book.bookWithPages(3)) {
      success(book) => {
        match (attempt library.Book.alloc().initWithPages(1)) {
          success(thin) => {
            use(book, thin);
            fill(book, thin);
            plain(book, thin);
          }
          failure(error) => told("thin", error);
        }
      }
      failure(error) => told("book", error);
    }
    match (attempt library.Book.bookWithPages(0)) {
      success(_) => console.log("an empty book");
      failure(error) => told("empty", error);
    }
    match (attempt library.Book.alloc().initWithPages(0)) {
      success(_) => console.log("an empty book");
      failure(error) => told("empty", error);
    }
  });
  console.log(`alive ${library.Page.alive}`);
  for (const number of [1, 3]) {
    const book = match (attempt library.Book.bookWithPages(3)) {
      success(made) => made;
      failure(_) => { return 1; }
    };
    match (attempt await two(book, number)) {
      success(sum) => console.log(`sum ${sum}`);
      failure(error) => told("two", error);
    }
  }
  const strict = new Strict();
  console.log(`strict ${strict.run()}`);
  match (attempt strict.verify(0)) {
    success => console.log("verified");
    failure(error) => told("verify", error);
  }
  return 0;
}
