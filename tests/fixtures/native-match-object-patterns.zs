import console from "std/console";

// An object pattern in a match arm: `ready({ status, body: text })` names
// fields of the payload. The names read the payload in place; the payload
// stays the owner, and a consuming match releases it when the arm ends.

class Tracker {
  label: String;

  deinit {
    console.log(`released ${this.label}`);
  }
}

struct Response {
  status: i32;
  body: String;
  tracker: Tracker;
}

struct Point { x: i32; y: i32; }

class Account {
  owner: String;
  balance: i32;
}

enum State {
  ready Response,
  moved Point,
  held Account,
  empty,
}

function make(status: i32, in body: String): State {
  return State.ready({ status, body: `${body} body`, tracker: new Tracker({ label: `tracker ${status}` }) });
}

// Borrowed: the subject keeps its payload.
function inspect(in state: State): i32 {
  return match (in state) {
    ready({ status }) => status;
    moved({ x, y }) => x * 10 + y;
    held({ balance }) => balance;
    empty => 0;
  };
}

function describe(in state: State): String {
  return match (in state) {
    ready({ status: code, body }) => `${code}: ${body}`;
    moved({ y: second, x: first }) => `${first},${second}`;
    held({ owner, balance }) => `${owner} has ${balance}`;
    empty => "empty";
  };
}

// Consuming: the payload is released when the arm ends, whatever the arm
// named.
function consume(state: State): i32 {
  const result = match (state) {
    ready({ status: code, body }) => {
      console.log(`consuming ${code} ${body}`);
      select code;
    }
    moved({ x }) => x;
    held({ balance }) => balance;
    empty => -1;
  };
  console.log("consumed");
  return result;
}

// A copy of a named field outlives the payload.
function keep(state: State): String {
  return match (state) {
    ready({ body }) => copy body;
    moved({ x }) => `x ${x}`;
    held({ owner }) => copy owner;
    empty => "nothing";
  };
}

// A statement match, an early return from an arm, and an Option payload.
function first(points: Option<Point>, state: State): i32 {
  match (in points) {
    some({ x, y }) => {
      if (x > y) return x;
    }
    none => {}
  }
  match (state) {
    ready({ status }) => {
      if (status > 300) return status;
      console.log(`ordinary ${status}`);
    }
    moved({ y }) => return y;
    held({ balance }) => return balance;
    empty => {}
  }
  return 0;
}

function main(): i32 {
  const ready = make(200, "ok");
  const moved = State.moved({ x: 4, y: 2 });
  const held = State.held(new Account({ owner: "ada", balance: 75 }));
  console.log(`inspect ${inspect(ready)} ${inspect(moved)} ${inspect(held)} ${inspect(State.empty)}`);
  const readyText = describe(ready);
  const movedText = describe(moved);
  const heldText = describe(held);
  console.log(`${readyText} | ${movedText} | ${heldText}`);

  const created = consume(make(201, "created"));
  const point = consume(State.moved({ x: 9, y: 9 }));
  const nothing = consume(State.empty);
  console.log(`consume ${created} ${point} ${nothing}`);

  const kept = keep(make(202, "accepted"));
  console.log(`kept ${kept}`);
  const owner = keep(State.held(new Account({ owner: "bo", balance: 1 })));
  console.log(`kept ${owner}`);

  const wide = first(Option.some(Point({ x: 5, y: 1 })), make(100, "skipped"));
  const missing = first(Option.some(Point({ x: 1, y: 5 })), make(404, "missing"));
  const plain = first(Option.none, make(204, "none"));
  const lifted = first(Option.none, State.moved({ x: 1, y: 8 }));
  console.log(`first ${wide} ${missing} ${plain} ${lifted}`);
  console.log("end");
  return 0;
}
