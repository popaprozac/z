import { thread } from "std/thread";

function refreshProject(): i32 {
  return 42;
}

@thread(main)
function publishApplicationStatus(ticket: i32): void {
  return;
}

async function main(): i32 {
  const observe: (in value: i32) => void = move (
    in value: i32
  ): void => {};
  observe(0);
  const work = thread.spawn(async (): i32 => {
    const ticket = refreshProject();
    await publishApplicationStatus(ticket);
    return ticket;
  });
  return await work;
}
