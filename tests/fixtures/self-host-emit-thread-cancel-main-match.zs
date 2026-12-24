import console from "std/console";
import { Channel, SyncSender } from "std/channel";
import { delay } from "std/time";
import { thread } from "std/thread";

struct MatchFrameResource {
  message: String;

  @thread(any)
  deinit {
    console.log(`released ${this.message}`);
  }
}

enum Route {
  publish MatchFrameResource,
  idle,
}

function duplicate(in value: String): String {
  return value.copyBytes(0, value.byteLength);
}

function identity(route: Route): Route {
  return route;
}

@thread(main)
async function publish(route: Route, entered: SyncSender<boolean>): i32 {
  match (identity(route)) {
    publish(staged) => {
      console.log("entered match main segment");
      // Tells main the arm holds its payload, so the cancel finds it parked
      // in the delay below rather than racing the hop that brings it here.
      const signalled = attempt entered.send(true);
      await delay(1000);
      console.log("unexpected match continuation resume");
      return staged.message.byteLength == 0 ? 1 : 42;
    }
    idle => {
      return 0;
    }
  }
}

@thread(main)
async function main(): i32 {
  const { sender, receiver } = Channel<boolean>.bounded(1);
  const entered = sender.sync();
  const waiting = receiver.sync();
  const worker = thread.spawn(async move (): i32 => {
    const resource = MatchFrameResource({
      message: duplicate("match payload frame"),
    });
    const route = Route.publish(move resource);
    return await publish(move route, entered);
  });
  // The receive blocks, so it runs on its own thread: awaiting that thread
  // keeps main's executor free to run the arm the worker hops onto it.
  const gate = thread.spawn(move (): boolean => {
    return match (waiting.receive()) {
      some(_) => true;
      none => false;
    };
  });
  const ready = await gate;
  await worker.cancel();
  return ready ? 0 : 1;
}
