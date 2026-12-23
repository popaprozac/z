import console from "std/console";
import { thread } from "std/thread";

type Callback = @thread(main) () => i32;

@thread(main)
function initial(): i32 { return 20; }
@thread(main)
function replacement(): i32 { return 22; }

struct Value {
  callback: Callback;

  @thread(main)
  static function create(): Value {
    return Value({ callback: initial });
  }

  @thread(main)
  function reset(inout this): void {
    this.callback = replacement;
  }
}

@thread(main)
class Controller {
  callback: Callback;

  constructor() { this.callback = initial; }

  function reset(inout this): void {
    this.callback = replacement;
  }
}

@thread(main)
function main(): i32 {
  let value = Value.create();
  const controller = new Controller();
  if (value.callback() + controller.callback() != 40) return 1;
  value.reset();
  controller.reset();
  if (value.callback() + controller.callback() != 44) return 2;
  console.log("callbacks reset");
  return 0;
}
