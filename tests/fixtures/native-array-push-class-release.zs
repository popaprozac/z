import console from "std/console";

class Plain {
  value: i32;

  deinit {
    console.log(`drop ${this.value}`);
  }
}

class Stack {
  items: Array<Plain>;

  function push(inout this, item: Plain): void {
    this.items.push(item);
  }
}

function pushLast(): void {
  const held = new Plain({ value: 1 });
  let list = Array<Plain>();
  list.push(held);
  console.log(`last ${list.length}`);
}

function pushThenUse(): void {
  const held = new Plain({ value: 2 });
  let list = Array<Plain>();
  list.push(held);
  list.push(held);
  console.log(`used ${list.length} ${held.value}`);
}

function pushThroughMethod(): void {
  const held = new Plain({ value: 3 });
  let stack = new Stack({ items: Array<Plain>() });
  stack.push(held);
  console.log(`method ${stack.items.length}`);
}

function pushInLoop(): void {
  let list = Array<Plain>();
  let index: i32 = 0;
  while (index < 2) {
    const held = new Plain({ value: 10 + index });
    list.push(held);
    index = index + 1;
  }
  console.log(`loop ${list.length}`);
}

function main(): i32 {
  pushLast();
  pushThenUse();
  pushThroughMethod();
  pushInLoop();
  return 0;
}
