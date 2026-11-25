import console from "std/console";
import stdio from "stdio.h";

// C text in Z: a `cstring` written into a template, a string literal where
// C text is expected, `String.from` as an owned copy with a type, and a
// String a call returns lent to a C call and destroyed after it.

function label(): cstring {
  return "from call";
}

function made(count: i32): String {
  return `made ${count} and enough text to need storage`;
}

function main(): i32 {
  const boundary: cstring = "literal";
  const called = label();
  console.log(`${boundary}|${called}|${label()}`);

  const copied = String.from(called);
  console.log(copied);
  console.log(`copied=${copied} bytes=${copied.byteLength}`);

  stdio.puts(boundary);
  stdio.puts(made(1));
  stdio.printf("%s and %s\n", made(2), called);
  const held = made(3);
  stdio.puts(held);
  return 0;
}
