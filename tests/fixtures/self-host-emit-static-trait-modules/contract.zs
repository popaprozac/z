import { thread } from "std/thread";

export struct Context {
  name: String;
}

export struct LifecycleError {
  message: String;
}

export trait Lifecycle {
  @thread(main)
  function start(in context: Context): void
    throws LifecycleError;
}

export type LifecycleHook = @thread(main) (
  in context: Context
) => Result<void, LifecycleError>;

export readonly class LifecycleAdapter {
  hook: LifecycleHook;

  @thread(main)
  function invoke(in context: Context): Result<void, LifecycleError>
 {
    return this.hook(in context);
  }
}

@thread(main)
export function adapt<T: Lifecycle>(
  service: T
): LifecycleAdapter {
  const hook: LifecycleHook = move (
    in context: Context
  ): Result<void, LifecycleError> => attempt service.start(in context);
  return new LifecycleAdapter({ hook });
}
