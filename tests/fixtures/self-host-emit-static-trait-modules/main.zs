import {
  Context,
  Lifecycle,
  LifecycleAdapter,
  LifecycleError,
  adapt,
} from "./contract.zs";
import console from "std/console";
import { thread } from "std/thread";

struct PrivateLifecycle implements Lifecycle {
  marker: String;

  @thread(main)
  function start(in context: Context): void
    throws LifecycleError {}

  deinit {
    console.log(`released ${this.marker}`);
  }
}

function main(): i32 {
  const adapter: LifecycleAdapter = adapt(PrivateLifecycle({
    marker: "owned",
  }));
  const context = Context({ name: "probe" });
  return match (adapter.invoke(in context)) {
    success => 0;
    failure(_) => 1;
  };
}
