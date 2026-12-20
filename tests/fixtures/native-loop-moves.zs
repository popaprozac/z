import console from "std/console";

function take(text: String): usize {
  return text.byteLength;
}

function inspect(in text: String): usize {
  return text.byteLength;
}

function main(): i32 {
  let total: usize = 0;
  // Assigned again before the next iteration starts.
  let text = "one";
  let count = 0;
  while (count < 3) {
    total = total + take(text);
    text = "again";
    count = count + 1;
  }
  // Copied, never moved.
  const kept = "kept";
  const values = [1, 2];
  for (const value of values) {
    total = total + take(copy kept);
  }
  // Moved only on the path that leaves the loop.
  count = 0;
  while (count < 3) {
    count = count + 1;
    if (count == 2) {
      total = total + take(kept);
      break;
    }
    total = total + inspect(in kept);
  }
  // Moved and assigned again before it continues.
  let label = "label";
  count = 0;
  while (count < 3) {
    count = count + 1;
    if (count == 2) {
      total = total + take(label);
      label = "relabeled";
      continue;
    }
    total = total + inspect(in label);
  }
  // Assigned before its first use in each iteration.
  let fresh: String;
  count = 0;
  while (count < 2) {
    fresh = "fresh";
    total = total + take(fresh);
    count = count + 1;
  }
  // Moved in a match arm that breaks.
  const found = "found";
  for (const value of values) {
    const hit = value == 2 ? Option<i32>.some(value) : Option<i32>.none;
    match (hit) {
      some(_) => {
        total = total + take(found);
        break;
      }
      none => {}
    }
    total = total + inspect(in found);
  }
  console.log(`${total} ${label}`);
  return 0;
}
