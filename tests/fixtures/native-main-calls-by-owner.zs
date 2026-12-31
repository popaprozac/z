// `await` and `task` of a `@thread(main)` call from a worker run it on
// thread.main whoever writes them: a generic function, a method of a generic
// type, a generic method, or a method of a class that threads can share calling
// another through `this`. The caller evaluates the arguments, and each value is
// released once.
import console from "std/console";
import { AsyncGenerator } from "std/iteration";
import { thread } from "std/thread";
import { TaskScope } from "std/async";
import { delay } from "std/time";

@raw(c)
function onMain(): i32 {
  extern int pthread_main_np(void);
  return pthread_main_np();
}

struct CallError {
  code: i32;
}

struct Token {
  name: String;

  deinit {
    console.log(`released ${this.name}`);
  }
}

@thread(main)
async function where(): i32 {
  return onMain();
}

@thread(main)
function whereNow(): i32 {
  return onMain();
}

@thread(main)
function show<T>(value: T): i32 {
  return onMain();
}

@thread(main)
function join(first: String, in second: String, inout count: i32): String {
  count = count + onMain();
  return `${first}-${second}`;
}

@thread(main)
async function check(value: i32): i32 throws CallError {
  if (value < 0) throw CallError({ code: value - onMain() });
  return value + onMain();
}

@thread(main)
function find(name: String, present: boolean): Option<Token> {
  if (!present) return Option<Token>.none;
  return Option.some(Token({ name: `${name} ${onMain()}` }));
}

// Runs where the call is written, before the hop.
function argument(name: String): String {
  console.log(`argument ${name} on main ${onMain()}`);
  return name;
}

async function free<T>(value: T): i32 {
  const started = task where();
  const first = await whereNow();
  return first * 10 + await started;
}

async function passed<T>(value: T): i32 {
  return await show<T>(move value);
}

async function each<T>(value: T, count: i32): AsyncGenerator<i32> {
  let index: i32 = 0;
  while (index < count) {
    const at = await where();
    yield at * 10 + index;
    index = index + 1;
  }
}

class Box<T> {
  value: T;

  async function tail(): i32 {
    return await where();
  }

  async function joined(): String {
    let count: i32 = 5;
    const second = "b";
    const text = await join(argument("a"), second, inout count);
    return `${text} ${count}`;
  }

  async function checked(value: i32): i32 throws CallError {
    return try await check(value);
  }

  async function found(name: String): i32 {
    const some = await find(copy name, true);
    const none = await find(move name, false);
    match (in some) {
      some(token) => console.log(`found ${token.name}`);
      none => console.log("found nothing");
    }
    match (in none) {
      some(token) => console.log(`found ${token.name}`);
      none => console.log("found nothing");
    }
    return await whereNow();
  }

  async function convert<U>(other: U): i32 {
    const own = await whereNow();
    return own * 10 + await show<U>(move other);
  }
}

@thread(main)
class View {
  title: String;

  function refresh(): i32 {
    return onMain() * 10 + i32(this.title.byteLength);
  }
}

// Main's own object, reached from a function that may run on any thread.
async function refreshed(view: View): i32 {
  return await view.refresh() + i32(await view.title.byteLength);
}

readonly class Service {
  id: i32;

  @thread(main)
  async function publish(): i32 {
    return onMain() * 10 + this.id;
  }

  @thread(main)
  function read(value: i32): i32 {
    return onMain() * value;
  }

  async function tail(): i32 {
    return await this.publish();
  }

  async function direct(): i32 {
    return await this.read(5);
  }

  async function several(values: Array<i32>): i32 {
    const started = task this.publish();
    let total: i32 = 0;
    for (const value of values) {
      total = total + await this.read(value);
    }
    return total * 100 + await started;
  }
}

// A delay ahead of any branch and a join after one need no frame, so both
// branches may declare a name.
@thread(main)
async function joinedPast(ready: boolean): i32 {
  await delay(1);
  const jobs = new TaskScope();
  jobs.schedule(thread.main, async move (): void => { console.log("job"); });
  if (ready) {
    const note = "ready";
    console.log(note);
  } else {
    const note = "not ready";
    console.log(note);
  }
  await jobs.close();
  return onMain();
}

async function drain(source: AsyncGenerator<i32>): i32 {
  let stream = move source;
  let total: i32 = 0;
  let running = true;
  while (running) {
    match (await stream.next()) {
      some(value) => total = total + value;
      none => running = false;
    }
  }
  return total;
}

@thread(main)
async function main(): i32 {
  const here = new Box<i32>({ value: 1 });
  const text = await here.joined();
  console.log(text);
  console.log(`from main ${await free<i32>(1)} ${await here.tail()}`);
  const view = new View({ title: "view" });
  console.log(`view ${await refreshed(view)}`);
  const worker = thread.spawn(async move (): i32 => {
    console.log(`function ${await free<i32>(1)} ${await passed<String>("text")} ${await drain(each<i32>(1, 2))}`);
    const numbers = new Box<i32>({ value: 1 });
    const tokens = new Box<Token>({ value: Token({ name: "box" }) });
    console.log(`type ${await numbers.tail()} ${await tokens.tail()}`);
    const joined = await numbers.joined();
    console.log(joined);
    const right = attempt await numbers.checked(4);
    const wrong = attempt await tokens.checked(-4);
    match (right) {
      success(value) => console.log(`checked ${value}`);
      failure(error) => console.log(`failed ${error.code}`);
    }
    match (wrong) {
      success(value) => console.log(`checked ${value}`);
      failure(error) => console.log(`failed ${error.code}`);
    }
    console.log(`option ${await tokens.found("token")}`);
    console.log(`method ${await numbers.convert<String>("text")} ${await tokens.convert<i32>(1)}`);
    const service = new Service({ id: 1 });
    console.log(`this ${await service.tail()} ${await service.direct()} ${await service.several(Array<i32>(1, 2, 3))}`);
    const named = await service.publish();
    console.log(`named ${named} ${await view.refresh()}`);
    console.log(`joined ${await joinedPast(true)} ${await joinedPast(false)}`);
    return 0;
  });
  return await worker;
}
