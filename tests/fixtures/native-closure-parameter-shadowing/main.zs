import console from "std/console";

// A closure's parameters and locals are scoped to it, as the checker scopes
// them: inside, they hide any binding of the same name outside; outside, a
// sibling closure or the enclosing function never sees them.

const limit: i32 = 3;

function show(): i32 {
  return 1;
}

function twice(n: i32): i32 {
  return n * 2;
}

function apply(make: () => i32): i32 {
  return make();
}

function each(row: (at: () => i32) => i32): i32 {
  return row(() => 5);
}

function both(row: (show: () => i32, limit: () => i32) => i32): i32 {
  return row(() => 10, () => 20);
}

function run(items: () => Array<i32>, view: (item: () => i32) => i32): i32 {
  const all = items();
  const first = all[0];
  return view(move (): i32 => first);
}

// The closure's parameter hides the enclosing function's parameter.
function pick(at: String): String {
  const got = each((at: () => i32): i32 => at() + 1);
  return `${got} ${at}`;
}

// A local of a nested closure hides the enclosing function's parameter.
function nested(step: String): String {
  const got = apply((): i32 => {
    return apply((): i32 => {
      const step: () => i32 = (): i32 => 8;
      return step() * 2;
    });
  });
  return `${got} ${step}`;
}

export function main(): i32 {
  // A parameter named as a local of a sibling closure, unannotated or not.
  const sibling = run(
    move (): Array<i32> => {
      let all = Array<i32>();
      let at: i32 = 1;
      all.push(at);
      return all;
    },
    move (at) => twice(at()),
  );
  const unannotated = apply((): i32 => {
    const at = 1;
    return at;
  });
  const after = each((at: () => i32): i32 => at() * 2);
  // A parameter named as an earlier local of the enclosing function.
  const value: String = "outer";
  const shadowed = each((value: () => i32): i32 => value() + 3);
  // The same name in sibling closures with different types, and the
  // enclosing function's own binding of it read after both.
  const step: () => i32 = (): i32 => 30;
  const counted = apply((): i32 => {
    const step: i32 = 4;
    return step;
  });
  const called = apply((): i32 => {
    const step: () => i32 = (): i32 => 6;
    return step();
  });
  const outerStep = step();
  // Parameters named as a module function and a module constant.
  const modules = both((show: () => i32, limit: () => i32): i32 => show() + limit());
  const named = show() + limit;
  const picked = pick("p");
  const nestedText = nested("s");
  console.log(`${sibling} ${unannotated} ${after} ${shadowed} ${value}`);
  console.log(`${counted} ${called} ${outerStep} ${modules} ${named}`);
  console.log(`${picked} ${nestedText}`);
  return 0;
}
