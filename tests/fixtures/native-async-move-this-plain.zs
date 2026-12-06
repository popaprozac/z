// An async main with only awaits (not a general frame) awaits a `move this`
// method of a struct that owns nothing: the blocking helper has no deinit
// to call for it.
import console from "std/console";

async function pause(): i32 { return 1; }

struct Job {
  id: i32;
  async function finish(move this): i32 {
    const step = await pause();
    return this.id + step;
  }
  async function quick(move this): i32 {
    return this.id * 2;
  }
}

async function main(): i32 {
  const first = Job({ id: 4 });
  const n = await first.finish();
  const second = Job({ id: 5 });
  const m = await second.quick();
  console.log(`${n} ${m}`);
  return 0;
}
