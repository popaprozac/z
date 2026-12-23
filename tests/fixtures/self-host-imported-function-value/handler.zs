import { Message, State } from "./message.zs";
import { thread } from "std/thread";

export type PublicState = State;

export type Handler = @thread(main) (
  in message: Message,
  code: i32
) => void;

@thread(main)
export function handle(
  in message: Message,
  code: i32
): void {}

export function currentState(): PublicState {
  return State.running;
}
