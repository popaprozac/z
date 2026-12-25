import AppKit from "AppKit/AppKit.h";
import console from "std/console";
import { thread } from "std/thread";

@thread(main)
export class Owner {
  value: i32;
  constructor(value: i32) { this.value = value; }
}

// One body, checked against NSControl, for every class that extends it.
@thread(main)
export class Tracked<Base: AppKit.NSControl> extends Base {
  private hits: i32;
  private label: String;
  private size: AppKit.NSSize;
  private peer: AppKit.NSView | null;
  private owner: Option<Weak<Owner>>;

  constructor(peer: AppKit.NSView | null, width: f64) {
    super.initWithFrame(AppKit.NSMakeRect(0, 0, width, 1));
    this.hits = 0;
    this.label = "new";
    this.size = AppKit.NSMakeSize(width, 2);
    this.peer = peer;
    this.owner = Option.none;
  }

  override function setHidden(inout this, value: boolean): void as "setHidden:" {
    this.hits = this.hits + 1;
    super.setHidden(value);
  }

  function hitCount(): i32 { return this.hits; }
  function rename(inout this, label: String): void { this.label = label; }
  function name(): String { return `${this.label}:${this.hits}`; }
  function area(): f64 { return this.size.width * this.size.height; }
  function hasPeer(): boolean { return this.peer != null; }

  function own(inout this, in owner: Owner): void { this.owner = Option.some(weak owner); }
  function ownerValue(): i32 {
    return match (in this.owner) {
      some(handle) => match (attempt handle.upgrade()) { success(value) => value.value; failure(_) => -1; }
      none => -2;
    };
  }

  // The superclass by its parameter, and another object of the same instance.
  function itself(): Base { return this; }
  function sameAs(in other: Base): boolean { return this == other; }
  function twin(width: f64): Tracked<Base> { return new Tracked<Base>(this, width); }

  // A new Objective-C method whose parameter is the superclass.
  function follow(in other: Base): void as "followControl:" { other.setHidden(true); }

  deinit { console.log(`gone ${this.size.width}`); }
}
