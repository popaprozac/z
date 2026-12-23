// An async method of a generic class awaits another async method of the same
// class: each instance starts that call through a function type only the
// instance spells (once an internal compiler error). By `try await`, as a
// tail and before another suspension, by `attempt await`, without an error
// type, through `task`, and awaiting a generic function; beside the
// non-generic twin and a generic class from another module.
import console from "std/console";
import { scheduler } from "std/async";
import { Cache, Problem } from "./cache.zs";

async function fetchAny<T>(value: T, key: i32): T throws Problem {
  await scheduler.yield();
  if (key < 0) throw Problem({ code: key });
  return value;
}

class Store<T> {
  value: T;
  ok: boolean;

  async function load(key: i32): T throws Problem {
    await scheduler.yield();
    if (!this.ok) throw Problem({ code: key });
    return copy this.value;
  }

  async function refresh(): T throws Problem {
    return try await this.load(1);
  }

  async function reload(): T throws Problem {
    const value = try await this.load(2);
    await scheduler.yield();
    return value;
  }

  async function check(): i32 {
    const ran = attempt await this.load(3);
    match (ran) {
      success(_) => return 0;
      failure(problem) => return problem.code;
    }
  }

  async function started(): T throws Problem {
    const pending = task this.load(4);
    await scheduler.yield();
    return try await pending;
  }

  async function fetched(): T throws Problem {
    return try await fetchAny<T>(copy this.value, this.ok ? 5 : -5);
  }

  async function peek(scale: u16): T {
    await scheduler.yield();
    return copy this.value;
  }

  async function look(): T {
    return await this.peek(1);
  }
}

class Plain {
  value: i32;
  ok: boolean;

  async function load(key: u8): i32 throws Problem {
    await scheduler.yield();
    if (!this.ok) throw Problem({ code: 8 });
    return this.value;
  }

  async function refresh(): i32 throws Problem {
    return try await this.load(8);
  }
}

function report(in ran: Result<i32, Problem>): void {
  match (in ran) {
    success(value) => console.log(`ok ${value}`);
    failure(problem) => console.log(`failed ${problem.code}`);
  }
}

function reportText(in ran: Result<String, Problem>): void {
  match (in ran) {
    success(value) => console.log(`ok ${value}`);
    failure(problem) => console.log(`failed ${problem.code}`);
  }
}

async function main(): i32 {
  const numbers = new Store<i32>({ value: 3, ok: true });
  const broken = new Store<i32>({ value: 0, ok: false });
  const refreshed = attempt await numbers.refresh();
  report(in refreshed);
  const unrefreshed = attempt await broken.refresh();
  report(in unrefreshed);
  const reloaded = attempt await numbers.reload();
  report(in reloaded);
  const unreloaded = attempt await broken.reload();
  report(in unreloaded);
  const checked = await numbers.check();
  const unchecked = await broken.check();
  console.log(`check ${checked} ${unchecked}`);
  const started = attempt await numbers.started();
  report(in started);
  const unstarted = attempt await broken.started();
  report(in unstarted);
  const fetched = attempt await numbers.fetched();
  report(in fetched);
  const unfetched = attempt await broken.fetched();
  report(in unfetched);
  const looked = await numbers.look();
  console.log(`look ${looked}`);
  const texts = new Store<String>({ value: "text", ok: true });
  const missing = new Store<String>({ value: "gone", ok: false });
  const textRefreshed = attempt await texts.refresh();
  reportText(in textRefreshed);
  const textUnrefreshed = attempt await missing.refresh();
  reportText(in textUnrefreshed);
  const textReloaded = attempt await texts.reload();
  reportText(in textReloaded);
  const textUnreloaded = attempt await missing.reload();
  reportText(in textUnreloaded);
  const textChecked = await texts.check();
  const textUnchecked = await missing.check();
  console.log(`check ${textChecked} ${textUnchecked}`);
  const textStarted = attempt await texts.started();
  reportText(in textStarted);
  const textUnstarted = attempt await missing.started();
  reportText(in textUnstarted);
  const textFetched = attempt await texts.fetched();
  reportText(in textFetched);
  const textUnfetched = attempt await missing.fetched();
  reportText(in textUnfetched);
  const textLooked = await texts.look();
  console.log(`look ${textLooked}`);
  const plain = new Plain({ value: 7, ok: true });
  const plainBroken = new Plain({ value: 0, ok: false });
  const plainRefreshed = attempt await plain.refresh();
  report(in plainRefreshed);
  const plainUnrefreshed = attempt await plainBroken.refresh();
  report(in plainUnrefreshed);
  const warm = new Cache<i32>({ value: 9, ok: true });
  const cold = new Cache<String>({ value: "cold", ok: false });
  const warmRefreshed = attempt await warm.refresh();
  report(in warmRefreshed);
  const coldRefreshed = attempt await cold.refresh();
  reportText(in coldRefreshed);
  return 0;
}
