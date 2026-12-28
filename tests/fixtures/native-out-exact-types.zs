// `out` and `inout` hand over the variable itself: what may pass, and what a
// null check still proves after the call.
import Foundation from "Foundation/Foundation.h";
import console from "std/console";
import objc from "std/objc";

trait Shape { function side(): i32; }
struct Square implements Shape { size: i32; function side(): i32 { return this.size; } }
struct Circle implements Shape { round: i32; function side(): i32 { return 0 - this.round; } }

function clear(out link: Foundation.NSURL | null): void { link = null; }

function load(out link: Foundation.NSURL | null, name: Foundation.NSString): boolean {
  link = Foundation.NSURL.fileURLWithPath(name);
  return true;
}

function move(inout link: Foundation.NSURL): void {
  link = Foundation.NSURL.fileURLWithPath("/moved");
}

function show(in link: Foundation.NSURL): void {
  const path = link.path;
  if (path != null) console.log(`${path}`);
}

function replace(inout shape: Shape): void { shape = Circle({ round: 9 }); }
function fill(inout items: Slice<i32>): void { items[0] = 7; }

function checks(): void {
  let link: Foundation.NSURL | null;
  if (load(out link, "/one") && link != null) {
    show(link);
    move(inout link);
    show(link);
    clear(out link);
    console.log(`cleared ${link == null}`);
  }
  if (link == null) console.log("null after the if");
  const loaded = load(out link, "/two");
  if (link == null) return;
  show(link);
  let turn = 0;
  while (turn < 3) {
    if (link != null) {
      show(link);
      clear(out link);
    } else {
      const again = load(out link, "/again");
    }
    turn = turn + 1;
  }
  console.log(`after the loop ${link == null}`);
  const back = load(out link, "/kept");
  if (link != null) {
    const later = move (): void => { show(link); };
    clear(out link);
    later();
  }
}

function main(): i32 {
  objc.pool((): void => { checks(); });
  let shape: Shape = Square({ size: 3 });
  if (shape instanceof Square) {
    console.log(`square ${shape.size}`);
    replace(inout shape);
    console.log(`side ${shape.side()}`);
  }
  let items = Array<i32>(1, 2);
  fill(inout items);
  console.log(`items ${items[0]} ${items[1]}`);
  return 0;
}
