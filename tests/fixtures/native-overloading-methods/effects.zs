// Async, throwing, `inline`, `cold`, and thread-bound members of one set.
import console from "std/console";
import { scheduler } from "std/async";
import { thread } from "std/thread";

struct Bad { code: i32; }

class Service {
  n: i32;
  overload constructor(n: i32) { this.n = n; }
  overload constructor(n: i32, limit: i32) throws Bad {
    if (n > limit) throw Bad({ code: n });
    this.n = n;
  }
  overload async function get(x: i32): i32 { await scheduler.yield(); return this.n + x; }
  overload async function get(in x: String): String throws Bad {
    await scheduler.yield();
    if (x.byteLength == 0) throw Bad({ code: 3 });
    return `got ${x}`;
  }
  overload static async function open(x: i32): i32 { await scheduler.yield(); return x * 3; }
  overload static async function open(x: String): i32 { return 1; }
  overload function parse(x: i32): i32 throws Bad { if (x < 0) throw Bad({ code: 1 }); return x; }
  overload function parse(x: String): i32 { return i32(x.byteLength); }
  overload inline function fast(x: i32): i32 { return x + 1; }
  overload cold function fast(x: String): i32 { return 9; }
  // An inline member may call another member of its set.
  overload inline function fast(x: i32, y: i32): i32 { return this.fast(x) * y; }
}

@thread(main)
class View {
  n: i32;
  overload constructor(n: i32) { this.n = n; }
  overload constructor() { this.n = 50; }
  overload function draw(x: i32): i32 { return this.n + x; }
  @thread(any) overload function draw(x: String): i32 { return 5; }
  overload static function make(x: i32): i32 { return x; }
  @thread(any) overload static function make(x: String): i32 { return 6; }
}

function total(service: Service, x: i32): i32 throws Bad { return try service.parse(x) + service.parse("four"); }

function outcome(service: Service, x: i32): String {
  return match (attempt total(service, x)) { success(value) => `${value}`; failure(error) => `bad ${error.code}`; };
}

function limited(n: i32): String {
  return match (attempt new Service(n, 10)) { success(service) => `made ${service.n}`; failure(error) => `over ${error.code}`; };
}

// Code that may run on any thread reaches only the `@thread(any)` members.
function anywhere(): i32 { return View.make("s"); }

export async function runEffects(): void {
  const service = new Service(10);
  const empty = "";
  const word = "word";
  const failed = attempt await service.get(empty);
  const fetched = attempt await service.get(word);
  const missed = match (failed) { success(_) => 0; failure(error) => error.code; };
  const found = match (fetched) { success(value) => value; failure(_) => "none"; };
  console.log(`${await service.get(1)} ${missed} ${found} ${await Service.open(4)} ${await Service.open("a")}`);
  console.log(`${outcome(service, 4)} ${outcome(service, -4)} ${limited(4)} ${limited(11)}`);
  console.log(`${service.fast(3)} ${service.fast("x")} ${service.fast(3, 5)}`);
}

@thread(main)
export function runOnMain(): void {
  const view = new View(1);
  const wide = new View();
  const make: @thread(main) (x: i32) => i32 = View.make;
  console.log(`${view.draw(2)} ${wide.draw("s")} ${wide.draw(1)} ${View.make(4)} ${anywhere()} ${make(12)}`);
}
