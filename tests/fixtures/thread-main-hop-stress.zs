import console from "std/console";
import { thread } from "std/thread";

// Workers keep awaiting hops to thread.main, directly and through a relay, so
// a hop often completes on main while its worker is registering as the waiter.

@thread(main)
function bump(value: i32): i32 {
  return value + 1;
}

@thread(main)
async function settle(value: i32): i32 {
  return value + 1;
}

async function relay(value: i32): i32 {
  return await bump(value);
}

async function churn(rounds: i32): i32 {
  let total: i32 = 0;
  let round: i32 = 0;
  while (round < rounds) {
    total = await bump(total);
    total = await settle(total);
    total = await relay(total);
    round = round + 1;
  }
  return total;
}

async function main(): i32 {
  const first = thread.spawn(async (): i32 => await churn(2000));
  const second = thread.spawn(async (): i32 => await churn(2000));
  const direct = thread.spawn(async (): i32 => {
    let total: i32 = 0;
    let round: i32 = 0;
    while (round < 2000) {
      total = await bump(total);
      total = await settle(total);
      total = await relay(total);
      round = round + 1;
    }
    return total;
  });
  const nested = thread.spawn(async (): i32 => {
    const inner = thread.spawn(async (): i32 => await churn(2000));
    return await inner;
  });
  const sum = await first + await second + await direct + await nested;
  console.log(`total ${sum}`);
  return 0;
}
