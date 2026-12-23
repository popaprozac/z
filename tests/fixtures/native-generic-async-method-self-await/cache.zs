import { scheduler } from "std/async";

export struct Problem { code: i32; }

// Imported generic class whose async method awaits its own.
export class Cache<T> {
  value: T;
  ok: boolean;

  async function fetch(key: i64): T throws Problem {
    await scheduler.yield();
    if (!this.ok) throw Problem({ code: 9 });
    return copy this.value;
  }

  async function refresh(): T throws Problem {
    return try await this.fetch(9);
  }
}
