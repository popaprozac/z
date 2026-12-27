import console from "std/console";
import Shared from "native-shared-handles.h";

class Holder {
  object: Shared.ZSharedObject;
}

function references(in object: Shared.ZSharedObject): i32 {
  return Shared.z_shared_references(in object);
}

function run(): void {
  // An unclaimed object is claimed, an owned one adopted, and a borrowed one
  // gets Z's own reference beside its container's.
  const floating = Shared.z_shared_new_floating(1);
  const full = Shared.z_shared_new_full(2);
  const kept = Shared.z_shared_keep(3);
  console.log(`${references(in floating)} ${references(in full)} ${references(in kept)}`);

  // Copies take references; every copy stays usable.
  const copied = floating;
  const holder = new Holder({ object: full });
  let objects = Array<Shared.ZSharedObject>();
  objects.push(floating);
  objects.push(kept);
  console.log(`${references(in copied)} ${references(in holder.object)} ${references(in kept)}`);

  // A nullable borrowed result takes a reference only when there is one.
  const missing = Shared.z_shared_find(9);
  if (missing == null) console.log("missing");
  const found = Shared.z_shared_find(3);
  if (found != null) console.log(`found ${Shared.z_shared_value(in found)} ${references(in kept)}`);

  // The container lets go; Z's references keep the object alive.
  Shared.z_shared_drop_kept();
  console.log(`${Shared.z_shared_value(in objects[1])} ${references(in kept)} ${Shared.z_shared_live_count()}`);
}

function hold(): void {
  const held = Shared.z_shared_held();
  console.log(`held ${references(in held)}`);
}

function main(): i32 {
  run();
  // A borrowed object that is still unclaimed stays so: it is not Z's to take.
  hold();
  console.log(`left ${Shared.z_shared_held_references()}`);
  console.log(`live ${Shared.z_shared_live_count()}`);
  return 0;
}
