import console from "std/console";
import { Map } from "std/collections";

// A class's `deinit` can use what its object holds as any method can: lists,
// maps, closures, and objects with a `deinit` of their own.

class Page {
  title: String;
  lines: Array<String>;

  deinit {
    console.log(`closing ${this.title}, first line ${this.lines[0]}`);
    for (const line of this.lines) {
      console.log(line);
    }
  }
}

class Book {
  page: Page;
  sizes: i32[3];
  words: Map<String, i32>;

  constructor(title: String) {
    this.page = new Page({ title, lines: Array<String>("one", "two") });
    this.sizes = [4, 5, 6];
    this.words = Map<String, i32>();
    this.words.set("word", 7);
  }

  deinit {
    let total = 0;
    for (const size of this.sizes) {
      total = total + size;
    }
    for (const { key, value } of this.words) {
      total = total + value;
      console.log(key);
    }
    let kept = Array<i32>();
    kept.push(total);
    kept.push(this.sizes[1]);
    const last = kept[kept.length - 1];
    console.log(`closing the book: ${total}, ${last}, ${this.page.lines[1]}`);
  }
}

@thread(main)
class Window {
  names: Array<String>;

  deinit {
    for (const name of this.names) {
      console.log(`window ${name}`);
    }
  }
}

@thread(main)
function show(): void {
  const window = new Window({ names: Array<String>("left", "right") });
  console.log(`${window.names.length}`);
}

function main(): i32 {
  const book = new Book("notes");
  console.log(book.page.title);
  show();
  return 0;
}
