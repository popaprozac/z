// The literal `null` for a block parameter the header declares `_Nullable`,
// also when an attribute macro is spelled before the block. Stage 0 requires
// an inline closure.
import native from "native-objc-null-block-arguments.h";
import console from "std/console";

function main(): i32 {
  const taker = native.ZBlockTaker.alloc().init();
  console.log(taker.optional(null), taker.attributed(5, handler: null));
  console.log(taker.optional((value): void => { console.log("got", value); }));
  console.log(taker.attributed(7, handler: (value): void => { console.log("got", value); }));
  console.log(taker.required((value): void => { console.log("got", value); }));
  return 0;
}
