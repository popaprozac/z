import console from "std/console";
import { thread } from "std/thread";

@thread(main)
function report(answer: i32): void {
  console.log(`main placement received ${answer}`);
}

async function main(): i32 {
  const worker = thread.spawn((): void => {
    const answer = 42;

    task report(answer);
  });

  console.log("main task awaits worker without blocking the main executor");
  await worker;
  console.log("worker and its structured main child completed");
  return 0;
}
