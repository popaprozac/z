import { Mutex, Once, OnceLifetime } from "std/sync";
import { thread } from "std/thread";

struct State {
  value: i32;
}

class Application {
  readonly state: Mutex<State>;

  @thread(main)
  published: i32;

  @thread(main)
  function publishedValue(): i32 {
    return this.published;
  }
}

const application = Once<Application>();

@thread(main)
function initializeApplication(
  value: Application
): OnceLifetime<Application> {
  return application.initialize(move value);
}

function currentApplication(): Application {
  return application.get();
}

@thread(main)
async function main(): i32 {
  const lifetime = initializeApplication(new Application({
    state: Mutex(State({ value: 42 })),
    published: 7,
  }));
  const job = thread.spawn(move (): i32 => {
    const current = currentApplication();
    return current.publishedValue();
  });
  return await job;
}
