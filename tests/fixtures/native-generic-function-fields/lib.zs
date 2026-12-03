export class Cell<T> {
  value: T;
  equals: (in previous: T, in next: T) => boolean;

  function peek(): T {
    return copy this.value;
  }
}
