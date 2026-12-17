import { delay } from "std/time";
import { Mutex, Once, OnceLifetime } from "std/sync";
import { thread } from "std/thread";

export struct RuntimeState {
  started: i32;
  completed: i32;
}

// Application is ordinary framework code. Its main-only presentation field
// determines lifecycle placement; its synchronized state remains usable from
// Z-managed workers.
export class Application {
  readonly name: String;
  readonly state: Mutex<RuntimeState>;

  @thread(main)
  status: String;

  function beginWork(): i32 {
    return this.state.withLock((inout state): i32 => {
      state.started = state.started + 1;
      return state.started;
    });
  }

  function finishWork(ticket: i32): void {
    this.state.withLock((inout state): void => {
      state.completed = ticket;
    });
  }

  function completedWork(): i32 {
    return this.state.withLock(
      (in state): i32 => state.completed
    );
  }

  @thread(main)
  function publish(inout this, ticket: i32): void {
    this.status = `Ready after background job ${ticket}`;
  }

  @thread(main)
  function currentStatus(): String {
    return copy this.status;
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

@thread(main)
export async function publishApplicationStatus(
  ticket: i32
): String throws i32 {
  // This suspends without occupying main, then resumes the remaining
  // application publication on main.
  await delay(1);
  if (ticket < 0) {
    throw -1;
  }
  const current = currentApplication();
  const presentation = current;

  // Both bindings retain one ARC identity. The synchronous mutable receiver
  // gets bounded exclusive access, then the alias is immediately usable again.
  current.publish(ticket);
  return presentation.currentStatus();
}
