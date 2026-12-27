import console from "std/console";
import { thread } from "std/thread";
import native from "./native-callback-threads.h";

class Total {
  value: i32;

  deinit {
    console.log(`released ${this.value}`);
  }
}

function twice(in visit: (value: i32) => i32): i32 {
  return native.z_ct_visit(visit) + native.z_ct_visit(visit);
}

function keep(): void {
  let total = new Total({ value: 0 });
  native.z_ct_on_event(move (value: i32): i32 => {
    total.value = total.value + value;
    return total.value;
  });
}

function here(): void {
  keep();
  console.log(`${native.z_ct_fire(2)} ${native.z_ct_fire(3)}`);
  native.z_ct_drop();

  native.z_ct_on_plain_event(move (value: i32): i32 => value * 10);
  console.log(`${native.z_ct_fire(4)}`);
  native.z_ct_drop();

  const add = (value: i32): i32 => value + 10;
  console.log(`${twice(add)}`);

  let seen = 0;
  const during = native.z_ct_visit((value: i32): i32 => {
    seen = seen + value;
    return seen;
  });
  console.log(`${during} ${seen}`);
}

// `thread any` is not checked, also beside others of the same function type.
function anywhere(): void {
  native.z_ct_on_any_event(move (value: i32): i32 => {
    console.log(`any ${value}`);
    return value;
  });
  native.z_ct_fire_elsewhere();
  native.z_ct_drop_elsewhere();
}

function elsewhere(): i32 {
  native.z_ct_on_event(move (value: i32): i32 => value + 1);
  const fired = native.z_ct_fire(6);
  native.z_ct_drop();
  return fired + native.z_ct_visit((value: i32): i32 => value * 3);
}

// Each callback stays on the thread that gave it, main or not.
async function main(): i32 {
  here();
  anywhere();
  const worker = thread.spawn(move (): i32 => elsewhere());
  console.log(`${await worker}`);
  return 0;
}
