import console from "std/console";
import { sleep } from "std/time";
import { thread } from "std/thread";
import native from "../../tests/fixtures/darwin-main-loop.h";

@thread(main)
function stopMainLoop(): void {
  console.log("placed child is running on the Darwin main run loop");
  native.z_test_stop_main_loop();
}

async function main(): i32 {
  const worker = thread.spawn((): void => {
    sleep(25);

    task stopMainLoop();
  });

  native.z_test_run_main_loop();
  await worker;
  return 0;
}
