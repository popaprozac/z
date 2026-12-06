import console from "std/console";

trait Read<T> { function get(): T; }

struct Fixed<T> implements Read<T> {
  value: T;
  function get(): T { return copy this.value; }
}

struct Button { title: Read<String>; count: Read<i32>; }

// A literal that infers its type arguments boxes as that instance when a
// field or an Array element widens it to a trait value.
function main(): i32 {
  const button = Button({ title: Fixed({ value: `Hel${"lo"}` }), count: Fixed({ value: 3 }) });
  const shown = Array<Read<String>>(Fixed({ value: "x" }), Fixed({ value: "y" }));
  console.log(`${button.title.get()} ${button.count.get()} ${shown[0].get()}${shown[1].get()}`);
  return 0;
}
