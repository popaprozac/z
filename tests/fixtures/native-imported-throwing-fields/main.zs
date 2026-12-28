// A function that can't fail, given to a field that may throw, where the field
// belongs to a type from another file.
import console from "std/console";
import { View, Text, Column, Button, List, NotReady } from "./views.zs";

function text(item: () => String): Text { return Text({ value: item }); }
function hinted(item: () => String, hint: (length: i32) => i32): Text { return Text({ value: item, hint }); }
function column(item: () => String): Column {
  return Column({ children: Array<View>(Text({ value: copy item }), Text({ value: item })) });
}
function named(): String { return "named"; }
function late(): String throws NotReady { throw NotReady({ why: "late" }); }

function show(in view: View): void {
  match (attempt view.read()) {
    success(value) => { console.log(value); }
    failure(error) => { console.log(`not ready: ${error.why}`); }
  }
}

function main(): i32 {
  const suffix = `${1 + 1}`;
  const plain = text(move (): String => `plain ${suffix}`);
  show(plain);
  const both = hinted(move (): String => "both", (length: i32): i32 => length + 1);
  show(both);
  const stack = column(move (): String => "stacked");
  for (const child of stack.children) { show(child); }
  show(Text({ value: named }));
  show(Text({ value: late }));

  let changed = text(move (): String => "before");
  const next = move (): String => "after";
  changed.value = next;
  show(changed);

  const title = move (): String => "title";
  let button = new Button(title);
  const press = move (): i32 => 3;
  button.presses.push(press);
  match (attempt button.title()) { success(value) => { console.log(value); } failure(_) => {} }
  match (attempt button.presses[0]()) { success(value) => { console.log(`pressed ${value}`); } failure(_) => {} }

  const list = List<String>({ row: (item: () => String): View => Text({ value: item }) });
  const row = list.row(move (): String => "row");
  show(row);
  return 0;
}
