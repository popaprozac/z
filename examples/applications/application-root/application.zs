import { Mutex, Once, OnceLifetime } from "std/sync";
import { thread } from "std/thread";

export struct ApplicationState {
  revision: i32;
}

export class Application {
  readonly name: String;
  readonly state: Mutex<ApplicationState>;

  @thread(main)
  windowId: i32;

  function revision(): i32 {
    return this.state.withLock(
      (in value): i32 => value.revision
    );
  }

  @thread(main)
  function currentWindowId(): i32 {
    return this.windowId;
  }
}

const application = Once<Application>();

@thread(main)
export function initializeApplication(
  value: Application
): OnceLifetime<Application> {
  return application.initialize(move value);
}

export function currentApplication(): Application {
  return application.get();
}
