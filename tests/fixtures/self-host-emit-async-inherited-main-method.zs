import { thread } from "std/thread";

@thread(main)
async function loadValue(): i32 {
  return 42;
}

@thread(main)
readonly class MainModel {
  async function load(): i32 {
    return await loadValue();
  }
}

@thread(main)
async function main(): i32 {
  const model = new MainModel({});
  const value = await model.load();
  return value - 42;
}
