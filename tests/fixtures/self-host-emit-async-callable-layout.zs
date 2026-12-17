import { thread } from "std/thread";

type AsyncHandler =
  @thread(any) async (in value: i32) => i32;

struct HandlerSlot {
  handler: AsyncHandler;
}

function main(): i32 {
  return 0;
}
