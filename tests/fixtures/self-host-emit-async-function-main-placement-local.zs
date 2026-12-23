import console from "std/console";
import { delay } from "std/time";
import { thread } from "std/thread";

struct PendingPublish {
  message: String;

  @thread(any)
  deinit {
    console.log(`released ${this.message}`);
  }
}

struct Published {
  code: i32;
  message: String;

  deinit {
    console.log(`released result ${this.message}`);
  }
}

function duplicate(in value: String): String {
  return value.copyBytes(0, value.byteLength);
}

@thread(main)
async function publish(pending: PendingPublish): Published {
  await delay(1);
  console.log(`completed ${pending.message}`);
  return Published({
    code: 42,
    message: duplicate(pending.message),
  });
}

async function invoke(pending: PendingPublish): i32 {
  const published = await publish(pending);
  console.log(`observed ${published.message}`);
  return published.code == 42 ? 0 : 1;
}

@thread(main)
async function main(): i32 {
  return await invoke(PendingPublish({
    message: duplicate("free local publish"),
  }));
}
