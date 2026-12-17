import { thread } from "std/thread";

type Handler = @thread(main) () => i32;

struct PublishError {
  code: i32;
}

type FallibleHandler = @thread(main) () => void throws PublishError;

@thread(main)
class Controller {
  value: i32;

  function read(): i32 {
    return this.value;
  }
}

struct Registry {
  handler: Handler;
}

struct Application {
  registry: Registry = createRegistry();
}

struct Lifecycle {
  handler: FallibleHandler;

  @thread(main)
  function run(): void throws PublishError {
    try this.handler();
  }
}

@thread(main)
function direct(): i32 {
  return 42;
}

@thread(any)
function anywhere(): i32 {
  return 42;
}

@thread(main)
function createRegistry(): Registry {
  return Registry({ handler: direct });
}

@thread(main)
function warm(): void throws PublishError {
  return;
}

@thread(main)
function main(): i32 {
  const application = Application();
  if (application.registry.handler() != 42) return 1;

  const controller = new Controller({ value: 42 });
  const captured: Handler = move () => controller.read();
  const registry = Registry({ handler: captured });
  if (registry.handler() != 42) return 2;

  const named: Handler = direct;
  if (named() != 42) return 3;

  const stronger: Handler = anywhere;
  if (stronger() != 42) return 4;

  let controllers = Array<Controller>();
  controllers.push(new Controller({ value: 42 }));
  const stored: Controller = controllers[0];
  if (stored.read() != 42) return 5;

  const lifecycle = Lifecycle({ handler: warm });
  const lifecycleResult = attempt lifecycle.run();
  return match (lifecycleResult) {
    success => 0;
    failure(error) => error.code;
  };
}
