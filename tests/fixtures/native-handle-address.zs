import console from "std/console";
import { scheduler } from "std/async";
import native from "native-handle-address.h";

// `usize.addressOf(in handle)` gives the address C sees for a native handle
// and leaves the handle borrowed: no retain, no consume, no move.

function isHotKey(in hotKey: native.ZAddressHotKeyRef, data: i64): boolean {
  return data.toBits() == u64(usize.addressOf(in hotKey));
}

class Registration {
  hotKey: native.ZAddressHotKeyRef;
  function matches(data: i64): boolean {
    return data.toBits() == u64(usize.addressOf(in this.hotKey));
  }
}

function borrowedTarget(): boolean {
  const target = native.z_address_application_target();
  return u64(usize.addressOf(in target)) == native.z_address_of_target(in target);
}

function ownedHotKeys(): i32 throws i32 {
  let j;
  let k;
  try native.z_address_register(1, out j);
  try native.z_address_register(2, out k);
  if (j == null || k == null) throw -1;
  const jData = native.z_address_event_data(in j);
  const kData = native.z_address_event_data(in k);
  const seen = u64(usize.addressOf(in j)) == native.z_address_of_hotkey(in j);
  // The handle is still owned and usable after its address is read.
  const again = usize.addressOf(j) == usize.addressOf(in j);
  console.log("hotkeys", seen, again, isHotKey(in j, jData), isHotKey(in k, kData), isHotKey(in j, kData));
  const registration = new Registration({ hotKey: move k });
  console.log("field", registration.matches(kData), registration.matches(jData));
  return native.z_address_unregistered_count();
}

function sharedHandle(): void {
  const shared = native.z_address_shared_create();
  const address = usize.addressOf(in shared);
  console.log("shared", u64(address) == native.z_address_of_shared(in shared),
    native.z_address_shared_references(in shared));
}

// Native async frames do not hold C handles across an await yet, so the
// handle is made after it.
async function inAsyncFrame(): boolean {
  await scheduler.yield();
  const target = native.z_address_application_target();
  const address = usize.addressOf(in target);
  return u64(address) == native.z_address_of_target(in target);
}

@thread(main)
function onMain(): boolean {
  const target = native.z_address_application_target();
  return u64(usize.addressOf(in target)) == native.z_address_of_target(in target);
}

async function main(): i32 {
  console.log("target", borrowedTarget());
  const owned = attempt ownedHotKeys();
  match (owned) {
    success(count) => console.log("unregistered inside", count);
    failure(status) => return status;
  }
  console.log("unregistered", native.z_address_unregistered_count());
  sharedHandle();
  console.log("async", await inAsyncFrame());
  console.log("main", onMain());
  console.log("unregistered", native.z_address_unregistered_count());
  return 0;
}
