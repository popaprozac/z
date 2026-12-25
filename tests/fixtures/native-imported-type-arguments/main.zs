// Two files that import one header name the same types: a generic type over
// one of them is one type in both.
import AppKit from "AppKit/AppKit.h";
import console from "std/console";
import { thread } from "std/thread";
import { Numbered, button, cell, pair, repeated, source, tagOf } from "./make.zs";
import { Cell, Pair, Source, pairOf, valueOf } from "./shapes.zs";

@thread(main)
function main(): i32 {
  const made: Pair<AppKit.NSButton> = pair();
  const own = pairOf(button(5));
  console.log(`${made.value.tag} ${valueOf(made).tag} ${tagOf(own)}`);

  const theirs: Cell<AppKit.NSButton> = cell();
  const ours = new Cell<AppKit.NSButton>(button(6));
  const here = theirs.with(button(7));
  const there = repeated(ours);
  console.log(`${theirs.get().tag} ${ours.get().tag} ${here.value.tag} ${there.value.tag}`);

  let sources = Array<Source<AppKit.NSButton>>();
  sources.push(source());
  sources.push(new Numbered(8));
  for (const each of sources) { console.log(`${each.next().tag}`); }

  let pairs = Array<Pair<AppKit.NSButton>>();
  pairs.push(pair());
  pairs.push(pairOf(button(9)));
  const last: Option<Pair<AppKit.NSButton>> = pairs.pop();
  console.log(`${pairs.length} ${match (last) { some(found) => found.value.tag; none => isize(0); }}`);
  return 0;
}
