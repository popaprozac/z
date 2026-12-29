// A worker's arrow body and a `withLock` one make and release what they lend.
import console from "std/console";
import { Mutex } from "std/sync";
import { thread } from "std/thread";

function size(in text: String): usize {
  return text.byteLength;
}

function twice(in text: String): String {
  return `${text}, ${text}`;
}

function show(in text: String): void {
  console.log(text);
}

readonly class Label {
  text: String;
}

readonly class Tag {
  label: Label;
}

function print(in label: Label): usize {
  console.log(label.text);
  return label.text.byteLength;
}

async function main(): i32 {
  const n = 7;
  const counted = thread.spawn(move (): usize => size(`a worker's own text, number ${n}`));
  console.log(await counted);
  const doubled = thread.spawn(move (): String => twice(`doubled text, number ${n}`));
  const text = await doubled;
  console.log(text);
  const shown = thread.spawn(move (): void => show(`shown text, number ${n}`));
  await shown;

  const tag = new Tag({ label: new Label({ text: `label number ${n}` }) });
  const printed = thread.spawn(move (): usize => print(tag.label));
  console.log(await printed);

  const count = Mutex<i32>(2);
  console.log(count.withLock((in value): usize => size(`text made under the lock, ${n} and ${value}`)));
  const locked = count.withLock((in value): String => twice(`under the lock ${value}`));
  console.log(locked);
  console.log(count.withLock((in value): usize => print(tag.label)));
  return 0;
}
