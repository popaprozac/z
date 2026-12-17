import { thread } from "std/thread";

export type FrameworkAction = @thread(main) () => void;

@thread(main)
export class FrameworkCommand {
  readonly value: i32;
}
