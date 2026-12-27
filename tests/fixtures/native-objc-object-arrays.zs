// Objective-C objects of no particular class, kept in arrays: what a method
// returns as `id`, and what one returns as `id<Protocol>`, such as the token of
// a notification observer. An array owns the objects it holds.
import console from "std/console";
import objc from "std/objc";
import native from "./native-objc-object-arrays.h";

class Keeper {
  tokens: Array<objc.Object>;

  function keep(inout this, token: objc.Object): void { this.tokens.push(token); }
  function count(): usize { return this.tokens.length; }
}

function fill(inout items: Array<objc.Object>): void {
  const token: objc.Object = native.ZOAItem.token(1);
  items.push(token);
  items.push(native.ZOAItem.item(2));
  items.push(native.ZOAItem.item(3));
}

function arrays(): void {
  let items = Array<objc.Object>();
  // The pool lets go of what the methods returned, so only the array keeps it.
  objc.pool((): void => { fill(inout items); });
  objc.pool((): void => { items[0] = native.ZOAItem.item(4); });
  for (const item of items) { console.log(`holds ${native.ZOAItem.numberOf(item)}`); }
  match (items.pop()) {
    some(last) => console.log(`took ${native.ZOAItem.numberOf(last)}`);
    none => console.log("empty");
  }
  console.log(`left ${items.length}`);
}

function field(): void {
  let keeper = new Keeper({ tokens: Array<objc.Object>() });
  objc.pool((): void => {
    const token: objc.Object = native.ZOAItem.token(5);
    keeper.keep(token);
  });
  console.log(`kept ${keeper.count()}`);
}

function main(): i32 {
  arrays();
  field();
  console.log("done");
  return 0;
}
