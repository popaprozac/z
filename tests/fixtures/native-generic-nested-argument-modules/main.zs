import console from "std/console";
import { Cell, Pod } from "./lib.zs";

// A generic aggregate declared in another module, instantiated with this
// module's types inside another type argument: the declaring module lays
// Todo and Item out for Cell<Array<Todo>> and the rest.
class Todo {
  title: String;
}

struct Item {
  n: i32;
}

function main(): i32 {
  const todos = new Cell<Array<Todo>>({ value: Array<Todo>(new Todo({ title: "a" })) });
  todos.replace(Array<Todo>(new Todo({ title: "b" }), new Todo({ title: "c" })));
  console.log(`${todos.value.length} ${todos.value[1].title}`);

  const maybe = new Cell<Option<Todo>>({ value: Option.some(new Todo({ title: "d" })) });
  const title = match (in maybe.value) {
    some(todo) => copy todo.title;
    none => "none";
  };
  console.log(title);

  const items = Pod<Array<Item>>({ value: Array<Item>(Item({ n: 4 }), Item({ n: 5 })) });
  console.log(`${items.value[0].n + items.value[1].n}`);
  return 0;
}
