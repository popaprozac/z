import { Once, OnceLifetime, OnceState } from "std/sync";
import { thread } from "std/thread";
import console from "std/console";

class Engine {
  readonly name: String;

  @thread(any)
  deinit { console.log(`released ${this.name}`); }
}

const owned = Once<Engine>();
const stored = Once<Engine>();

// The guard stored by value in a class and in a struct: destroying the
// aggregate closes its cell and releases the published value.
class App { lifetime: OnceLifetime<Engine>; }
struct Session { lifetime: OnceLifetime<Engine>; }

function run(): void {
  const app = new App({ lifetime: owned.initialize(new Engine({ name: "app" })) });
  const session = Session({ lifetime: stored.initialize(new Engine({ name: "session" })) });
  const first = owned.get();
  const second = stored.get();
  console.log(`${first.name} ${second.name}`);
}

function main(): i32 {
  run();
  if (owned.state() != OnceState.closed || stored.state() != OnceState.closed) return 1;
  console.log("closed");
  return 0;
}
