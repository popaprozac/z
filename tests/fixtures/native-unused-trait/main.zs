import console from "std/console";
import { Map } from "std/collections";
import { Failure, Plain } from "./contract.zs";

// Neither trait has an implementor in this program, and each still gets its
// vtable layout, so every type its requirements name is emitted.
trait Local {
  function pairs(): Array<Option<Map<i32, String>>>;
}

function main(): i32 {
  const value = Plain({ name: "plain" });
  const failure = Failure({ code: 3 });
  console.log(`${value.name} ${failure.code}`);
  return 0;
}
