import console from "std/console";

// A block-bodied async closure in a local with a written type: the closure's
// body is lifted into its own function, and later uses of the local still
// find the local's declared type (once an internal compiler error).
function keep(run: async (in x: i32) => i32): void {}

function main(): i32 {
  const offset: i32 = 5;
  const add: async (in x: i32) => i32 = async move (in x: i32): i32 => {
    return x + offset;
  };
  keep(add);
  const copied = add;
  keep(copied);
  const label: String = "kept";
  console.log(label);
  return 0;
}
