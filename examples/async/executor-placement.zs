// A @thread(main) callee runs on the main executor: `await` hops there and
// waits, and `task` starts a structured child there.

struct Counter {
  value: i32;
}

@thread(main)
function readStatus(value: i32): i32 {
  return value;
}

@thread(main)
async function loadStatus(value: i32): i32 {
  return value;
}

@thread(main)
function addFirst(inout counter: Counter, values: Array<i32>): i32 {
  counter.value = counter.value + values[0];
  return counter.value;
}

// Not marked, so it runs on its caller's executor and cannot assume main:
// each call to a @thread(main) callee is a hop.
async function collect(): i32 {
  let counter = Counter({ value: 0 });
  let values = Array<i32>();
  values.push(1);

  const hopped = await readStatus(20);

  const placedTask = task loadStatus(21);
  const placed = await placedTask;

  const captured = await addFirst(inout counter, move values);

  return hopped + placed + captured + counter.value - 43;
}

async function main(): i32 {
  return await collect();
}
