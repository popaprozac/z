export class Cell<T> {
  value: T;

  function replace(inout this, next: T): void {
    this.value = move next;
  }
}

export struct Pod<T> {
  value: T;
}
