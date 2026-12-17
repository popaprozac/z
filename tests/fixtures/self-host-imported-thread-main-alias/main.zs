import { thread } from "std/thread";
import { Command, CommandAction } from "./api.zs";

@thread(main)
class Controller {
  value: i32;

  function read(): i32 {
    return this.value;
  }
}

@thread(main)
async function main(): i32 {
  const controller = new Controller({ value: 42 });
  const command = new Command({ value: 0 });
  const action: CommandAction = move (): void => {
    controller.read();
  };
  action();
  return command.value;
}
