import console from "std/console";

// A closure's function-typed parameter is a local: handed on to a named
// function, relayed, stored, or read through a generic field, it is that
// value, never a module function of the same name.

function item(): i32 {
  return 1;
}

function show(get: () => i32): String {
  return `${get()}`;
}

function relay(get: () => i32): String {
  return show(get);
}

function read<T>(get: () => T): T {
  return get();
}

function each(row: (get: () => i32) => String): String {
  return row(() => 7);
}

struct Holder {
  read: () => i32;
}

struct Each<T> {
  value: T;
  row: (get: () => T) => String;
}

function render<T>(each: Each<T>): String {
  const value = copy each.value;
  return each.row(move (): T => copy value);
}

@thread(main)
function showMain(get: @thread(main) () => i32): String {
  return `${get()}`;
}

@thread(main)
function eachMain(row: @thread(main) (get: @thread(main) () => i32) => String): String {
  return row(() => 9);
}

async function eachAsync(row: async (get: () => i32) => String): String {
  return await row(() => 8);
}

@thread(main)
async function main(): i32 {
  const direct = each((get: () => i32): String => show(get));
  const block = each((get: () => i32): String => {
    const shown = show(get);
    return `${shown}!`;
  });
  const relayed = each((get: () => i32): String => relay(get));
  const generic = each((get: () => i32): String => `${read(get)}`);
  const stored = each((get: () => i32): String => {
    const holder = Holder({ read: get });
    const kept = holder.read;
    return `${kept()}`;
  });
  const field = render(Each<i32>({ value: 5, row: (get: () => i32): String => show(get) }));
  const placed = eachMain((get: @thread(main) () => i32): String => showMain(get));
  const awaited = await eachAsync(async (get: () => i32): String => show(get));
  // The parameter shadows the module function `item`.
  const shadowed = each((item: () => i32): String => show(item));
  const named = show(item);
  console.log(`${direct} ${block} ${relayed} ${generic} ${stored} ${field} ${placed} ${awaited} ${shadowed} ${named}`);
  return 0;
}
