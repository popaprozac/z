import { thread } from "std/thread";

@thread(main)
readonly class Presenter {
  value: i32;
}

@thread(main)
async function main(): i32 {
  const presenter = new Presenter({ value: 42 });
  const worker = thread.spawn(move (): i32 => presenter.value);
  return await worker;
}
