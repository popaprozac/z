import { Once } from "std/sync";
import { thread } from "std/thread";

export class Application {
  value: i32;

  @thread(main)
  marker: i32;

  @thread(main)
  function increment(inout this): void {
    this.value = this.value + 1;
  }

  @thread(main)
  function read(): i32 {
    return this.value;
  }
}

const application = Once<Application>();
const previewApplicationCell = Once<Application>();

export function currentApplication(): Application {
  return application.get();
}

export function previewApplication(): Application {
  return previewApplicationCell.get();
}
