@thread(main);
import console from "std/console";
import native from "./native-object-headers.h";

class Seen { count: i32; }

function main(): i32 {
  const seen = new Seen({ count: 0 });
  const object = native.z_oh_object();
  native.z_oh_on(object, "clicked", move (clicked) => { seen.count = seen.count + 1; });
  console.log(`seen ${seen.count}`);
  console.log(`${native.z_oh_length("four")} ${native.z_oh_lent_length("three")}`);
  console.log(`${String.from(native.z_oh_name(object))} ${String.from(native.z_oh_nickname(object))}`);
  return 0;
}
