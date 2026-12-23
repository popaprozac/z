export class Counter {
  count: i32;
  overload constructor(count: i32) { this.count = count; }
  overload constructor(name: String) { this.count = i32(name.byteLength); }
  private overload constructor(name: String, hidden: boolean) { this.count = -1; }
  overload function add(by: i32): i32 { return this.count + by; }
  overload function add(name: String): i32 { return this.count + i32(name.byteLength); }
  overload static function start(count: i32): Counter { return new Counter(count); }
  overload static function start(name: String): Counter { return new Counter(name); }
}
