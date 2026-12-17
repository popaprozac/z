import { thread } from "std/thread";

@thread(main)
export class Item {
  value: i32;

  internal function read(): i32 {
    return this.value;
  }
}
