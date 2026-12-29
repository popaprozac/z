import console from "std/console";
import { Map } from "std/collections";

type Name = String;
type Count = i32;
type Ready = boolean;

struct Row {
  count: Count;
  ready: Ready;
}

// A view of an aliased number is read like one of the number, and so is a
// number found in a Map.
function main(): i32 {
  const counts = Array<Count>(3, 4);
  const seen = view counts[1];
  const sum: Count = seen;
  console.log(`${seen * seen} ${-seen} ${seen > 3} ${sum}`);

  const row = Row({ count: 5, ready: true });
  const count = view row.count;
  const ready = view row.ready;
  if (ready) { console.log(`${count + 1} ${!ready}`); }

  let ages = Map<Name, Count>();
  ages.set("ada", 36);
  match (ages.get("ada")) {
    some(age) => {
      const twice = move (): i32 => age + age;
      console.log(`${twice()} ${age < 40}`);
    }
    none => console.log("missing");
  }
  return 0;
}
