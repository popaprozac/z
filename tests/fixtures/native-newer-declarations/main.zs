import native from "./newer.h";
import console from "std/console";
import { delay } from "std/time";

function run(body: () => i32): i32 { return body(); }

// A name of one's own: `available` is a word only right after `if`.
function available(count: i32): boolean { return count > 0; }

function classes(): void {
  if available (native.ZNGlass) {
    const glass = native.ZNGlass.alloc().init();
    console.log(`glass ${glass.tint(4)}`);
  } else {
    console.log("no glass");
  }
  if available (native.ZNHologram) {
    console.log(`depth ${native.ZNHologram.depth()}`);
  } else {
    console.log("no hologram");
  }
}

function members(in lamp: native.ZNLamp): void {
  if available (native.ZNLamp.pulse) console.log(`pulse ${lamp.pulse(3)}`);
  if available (native.ZNLamp.warmth) {
    lamp.warmth = 7;
    // One check covers everything that is as old.
    console.log(`warmth ${lamp.warmth} ${native.zn_recent(1)}`);
  }
  if available (native.ZNLamp.hover) console.log(`hover ${lamp.hover(3)}`);
  else if available (native.zn_recent) console.log(`recent ${native.zn_recent(5)}`);
  else console.log("neither");
}

function nested(): void {
  if available (native.zn_recent) {
    if available (native.zn_future) {
      console.log(`future ${native.zn_future(1)} ${native.zn_recent(1)}`);
    } else {
      console.log(`not yet ${native.zn_recent(1)}`);
    }
    const kept = 40;
    // A closure is a C function of its own.
    console.log(`closure ${run(move (): i32 => native.zn_recent(kept))}`);
  }
}

async function waits(): i32 {
  let total = native.zn_plain(0);
  if available (native.zn_recent) {
    total = total + native.zn_recent(10);
    await delay(1);
    total = total + native.zn_recent(20);
  }
  return total;
}

async function main(): i32 {
  if (available(1)) console.log("a function of that name");
  classes();
  const lamp = native.ZNLamp.alloc().init();
  members(lamp);
  nested();
  const total = await waits();
  console.log(`waited ${total}`);
  return 0;
}
