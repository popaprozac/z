import AppKit from "AppKit/AppKit.h";
import console from "std/console";
import { thread } from "std/thread";

@thread(main)
export trait Counting {
  function count(): i32;
  function add(inout this, by: i32): void;
  function label(in prefix: String): String;
  function setHidden(inout this, value: boolean): void;
}

@thread(main)
export class Tracked<Base: AppKit.NSControl> extends Base implements Counting {
  private hits: i32;

  constructor(hits: i32) {
    super.initWithFrame(AppKit.NSMakeRect(0, 0, 1, 1));
    this.hits = hits;
  }

  function count(): i32 { return this.hits; }
  function add(inout this, by: i32): void { this.hits = this.hits + by; }
  function label(in prefix: String): String { return `${prefix}${this.hits}`; }

  // Objective-C calls this one too, so a call through the trait is a message.
  override function setHidden(inout this, value: boolean): void as "setHidden:" {
    this.hits = this.hits + 100;
    super.setHidden(value);
  }
}

// AppKit doesn't autorelease a responder, so it goes when its last holder does.
@thread(main)
export class Responder extends AppKit.NSResponder implements Counting {
  private hits: i32;
  constructor(hits: i32) { super.init(); this.hits = hits; }
  function count(): i32 { return this.hits; }
  function add(inout this, by: i32): void { this.hits = this.hits + by; }
  function label(in prefix: String): String { return `${prefix}responder ${this.hits}`; }
  function setHidden(inout this, value: boolean): void { this.hits = 0; }
  deinit { console.log(`gone ${this.hits}`); }
}

@thread(main)
export class Plain implements Counting {
  private hits: i32;
  constructor(hits: i32) { this.hits = hits; }
  function count(): i32 { return this.hits; }
  function add(inout this, by: i32): void { this.hits = this.hits + by; }
  function label(in prefix: String): String { return `${prefix}plain ${this.hits}`; }
  function setHidden(inout this, value: boolean): void { this.hits = this.hits + 1; }
}
