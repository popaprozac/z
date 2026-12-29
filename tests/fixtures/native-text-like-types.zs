import console from "std/console";

// Text that reads like a type, or whose last bytes cut a character, in a
// program with a type parameter.
function countOf<T>(in values: Array<T>): usize {
  return values.length;
}

function main(): i32 {
  const numbers = Array<i32>(1, 2);
  const greeting = "日本語のテキスト";
  const place = "x[3]";
  const table = "Map<String, Missing>";
  console.log(`${greeting} ${place} ${table} ${countOf(numbers)}`);
  console.log(`héllo 日本 😀! x[3] ${countOf(numbers)} Set<Missing>`);
  console.log(`Missing[4]${greeting}`);
  return 0;
}
