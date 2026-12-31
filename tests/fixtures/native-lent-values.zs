// C borrows a value that the program never stored: a call's result, a sum, a
// comparison, a conversion, a struct, a named function and a `move` closure.
// It reads a constant that the header stores where that is, not a copy of it.
// Generic code holds what a header declares: a struct, a number type, an enum,
// and an object that C counts references to, which each copy takes one of.
import console from "std/console";
import callbacks from "callbacks.h";
import lent from "native-lent-values.h";
import shared_c from "native-shared-handles.h";

const seven: i32 = 7;

function plus(value: i32): i32 { return value + 1; }

struct Held<T> { value: T; }

class Shared<T> {
  value: T;

  function read(): T { return copy this.value; }
}

function same<T>(value: T): T { return value; }

function count<T>(in values: Array<T>): usize { return values.length; }

function some<T>(value: T): Option<T> { return Option.some(value); }

function twice<T>(in value: T): Array<T> { return Array<T>(copy value, copy value); }

function applied(change: (value: i32) => i32): i32 { return change(2); }

function next(value: i32): i32 {
  console.log(`next ${value}`);
  return value + 1;
}

function objects(): void {
  const kept = new Shared<shared_c.ZSharedObject>({ value: shared_c.z_shared_new_full(5) });
  const read = kept.read();
  const more = twice(in read);
  const references = shared_c.z_shared_references(read);
  console.log(`${shared_c.z_shared_value(more[1])} ${references}`);
}

function main(): i32 {
  const five: i32 = 5;
  const numbers = `${lent.z_lent_look(lent.z_lent_number(4))} ${lent.z_lent_look(five + 1)} ${lent.z_lent_look(-five)}`;
  console.log(numbers);
  const once = `${lent.z_lent_look(next(6))} ${lent.z_lent_look(five > 1 ? next(7) : next(8))}`;
  console.log(once);
  const others = `${lent.z_lent_yes(five > 4)} ${lent.z_lent_real(f64(five) / 2.0)} ${lent.z_lent_sum(lent.z_lent_pair(20))}`;
  console.log(others);
  const constants = `${lent.z_lent_is_limit(lent.z_lent_limit)} ${lent.z_lent_look(lent.Z_LENT_MACRO)} ${lent.z_lent_look(seven)}`;
  console.log(constants);
  const calls = `${callbacks.z_apply_context_i32(41, plus)} ${callbacks.z_apply_context_twice_i32(1, move (value) => value * five)} ${callbacks.z_apply_context_i32(6, in plus)} ${applied(move plus)}`;
  console.log(calls);
  let pairs = Array<lent.ZLentPair>();
  pairs.push(same(lent.z_lent_pair(3)));
  const held = Held<lent.ZLentPair>({ value: lent.z_lent_pair(5) });
  const shared = new Shared<lent.ZLentPair>({ value: lent.z_lent_pair(7) });
  const level = same(lent.z_lent_level(1));
  const generic = `${count(pairs)} ${pairs[0].right} ${held.value.right} ${shared.value.right} ${level == lent.Z_LENT_HIGH}`;
  console.log(generic);
  match (some(lent.z_lent_pair(9))) {
    some(pair) => console.log(`${pair.right}`);
    none => console.log("none");
  }
  const copies = twice(in pairs[0]);
  const levels = twice(in level);
  console.log(`${copies[1].right} ${levels[1] == lent.Z_LENT_HIGH}`);
  objects();
  console.log(`${shared_c.z_shared_live_count()}`);
  return 0;
}
