import console from "std/console";

// `if (c) { ... select a; } else { ... select b; }` where a value goes: as
// the value of a binding, each branch stores into it; as a returned value,
// each branch returns. A branch runs its own statements first and releases
// what it declared.

class Marker {
  label: String;

  deinit {
    console.log(`released ${this.label}`);
  }
}

enum Failure { negative }

enum Size { small, large }

function checked(value: i32): i32 throws Failure {
  if (value < 0) throw Failure.negative;
  return value * 2;
}

// A returned `if`, with an `else if` chain and a branch that has locals.
function describe(value: i32): String {
  return if (value == 10) {
    const marker = new Marker({ label: "ten" });
    const label = "ten";
    select label;
  } else if (value > 10) {
    select `large ${value}`;
  } else {
    select "small";
  };
}

// An owned value built in a branch moves into the binding.
function greeting(formal: boolean, in name: String): String {
  const text = if (formal) {
    const marker = new Marker({ label: `formal ${name}` });
    const title = `Dear ${name}`;
    select title;
  } else {
    select `hi ${name}`;
  };
  return `${text}!`;
}

// A mutable binding, a branch that returns, and one that propagates.
function scaled(value: i32, limit: i32): i32 throws Failure {
  let result = if (value > limit) {
    return limit;
  } else if (value == 0) {
    select 1 + (try checked(limit - 10));
  } else {
    select try checked(value);
  };
  result = result + 1;
  return result;
}

// Returned from a throwing function: a branch's value is the success.
function halved(value: i32): i32 throws Failure {
  return if (value % 2 == 0) {
    select value / 2;
  } else {
    select try checked(0 - value);
  };
}

// In a loop: one value per pass, released with the pass.
function total(in values: Array<i32>): i32 {
  let sum = 0;
  for (const value of values) {
    const marker = new Marker({ label: `pass ${value}` });
    const weight = if (value > 2) {
      if (value == 4) continue;
      if (value == 9) break;
      select value * 10;
    } else {
      select value;
    };
    sum = sum + weight;
  }
  return sum;
}

// Inside a loop value, and holding a `match` value.
function firstLarge(in values: Array<i32>, size: Size): i32 {
  const found = for (const value of values) {
    const bar = if (value > 2) {
      select match (size) {
        small => 3;
        large => 30;
      };
    } else {
      const base = match (size) {
        small => 1;
        large => 2;
      };
      select 100 + base;
    };
    if (value * 10 >= bar) {
      select value;
    }
  } else {
    select -1;
  };
  return found;
}

// As the value of a match arm: the arm gives the match what the branch
// gives, to a binding or as the function's result.
function graded(score: Option<i32>, in name: String): String {
  const grade = match (score) {
    some(points) => (if (points >= 90) {
      const marker = new Marker({ label: `top ${name}` });
      select `${name}: A`;
    } else if (points >= 50) {
      select `${name}: pass`;
    } else {
      select `${name}: retry`;
    });
    none => `${name}: absent`;
  };
  return grade;
}

function weight(size: Size, heavy: boolean): i32 {
  return match (size) {
    small => (if (heavy) {
      select 5;
    } else {
      select 1;
    });
    large => 50;
  };
}

function main(): i32 {
  const ten = describe(10);
  const large = describe(11);
  const small = describe(9);
  console.log(`${ten}, ${large}, ${small}`);

  const formal = greeting(true, "Ada");
  const casual = greeting(false, "Bo");
  console.log(`${formal} ${casual}`);

  let inputs = Array<i32>();
  inputs.push(50);
  inputs.push(0);
  inputs.push(7);
  inputs.push(-3);
  for (const input of inputs) {
    const outcome = attempt scaled(input, 20);
    match (outcome) {
      success(value) => console.log(`scaled ${input}: ${value}`);
      failure(_) => console.log(`scaled ${input}: failed`);
    }
  }
  const low = attempt scaled(0, 5);
  match (low) {
    success(value) => console.log(`scaled low: ${value}`);
    failure(_) => console.log("scaled low: failed");
  }

  const even = attempt halved(8);
  const odd = attempt halved(7);
  match (even) {
    success(value) => console.log(`halved ${value}`);
    failure(_) => console.log("halved failed");
  }
  match (odd) {
    success(value) => console.log(`halved ${value}`);
    failure(_) => console.log("halved failed");
  }

  const top = graded(Option.some(95), "ada");
  const pass = graded(Option.some(60), "bo");
  const retry = graded(Option.some(10), "cy");
  const absent = graded(Option.none, "di");
  console.log(`${top}, ${pass}, ${retry}, ${absent}`);
  console.log(`weight ${weight(Size.small, true)} ${weight(Size.small, false)} ${weight(Size.large, true)}`);

  let values = Array<i32>();
  values.push(1);
  values.push(3);
  values.push(4);
  values.push(2);
  values.push(9);
  values.push(5);
  const summed = total(values);
  console.log(`total ${summed}`);
  console.log(`first ${firstLarge(values, Size.small)} ${firstLarge(values, Size.large)}`);
  return 0;
}
