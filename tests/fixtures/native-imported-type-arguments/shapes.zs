import { thread } from "std/thread";

export struct Pair<T> { value: T; count: i32; }

@thread(main)
export class Cell<T> {
  private value: T;
  constructor(value: T) { this.value = value; }
  function get(): T { return this.value; }
  function with<U>(other: U): Pair<U> { return Pair<U>({ value: other, count: 1 }); }
}

@thread(main)
export trait Source<T> { function next(): T; }

export function pairOf<T>(value: T): Pair<T> { return Pair<T>({ value, count: 2 }); }
export function valueOf<T>(pair: Pair<T>): T { return pair.value; }
