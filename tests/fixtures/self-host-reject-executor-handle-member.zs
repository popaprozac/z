import { thread } from "std/thread";

class Application {
  readonly name: String;

  @thread(main)
  windowId: i32;

  @thread(main)
  function windowValue(): i32 {
    return this.windowId;
  }
}

struct RouteContext {
  application: Application;
}

function contextFor(in application: Application): RouteContext {
  return RouteContext({ application });
}

function inspect(in context: RouteContext): i32 {
  return context.application.windowValue();
}

@thread(main)
function main(): i32 {
  const application = new Application({ name: "Z", windowId: 7 });
  const context = contextFor(application);
  return inspect(in context);
}
