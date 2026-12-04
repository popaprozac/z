import console from "std/console";
import { scheduler } from "std/async";
import { Channel, SyncSender } from "std/channel";
import { Signal, Opts, Hooks } from "./signal.zs";

// An Option of a class, a Weak, a function value, or a sending channel
// endpoint is shared like what it holds: reading, passing, spreading, or
// matching a stored one retains or lends it, and each Signal is released once.
function label(flag: Option<Signal>): i32 {
  return match (flag) {
    some(signal) => signal.id;
    none => 0;
  };
}

function upgraded(in handle: Weak<Signal>): i32 {
  return match (attempt handle.upgrade()) {
    success(signal) => signal.id;
    failure(_) => -1;
  };
}

function alive(watch: Option<Weak<Signal>>): i32 {
  return match (watch) {
    some(handle) => upgraded(handle);
    none => 0;
  };
}

function run(action: Option<() => i32>): i32 {
  return match (action) {
    some(call) => call();
    none => 0;
  };
}

function maker(id: i32): () => i32 {
  const signal = new Signal({ id: id });
  return move (): i32 => { return signal.id; };
}

struct Pipe {
  sink?: SyncSender<i32>;
}

function push(sink: Option<SyncSender<i32>>, value: i32): i32 {
  match (sink) {
    some(sender) => {
      const outcome = attempt sender.send(value);
      return match (outcome) {
        success => 1;
        failure(_) => 0;
      };
    }
    none => {
      return 0;
    }
  }
}

function call(f: () => i32): i32 {
  return f();
}

class Window {
  flag: Option<Signal>;
  function shown(): i32 {
    return label(this.flag);
  }
}

async function later(flag: Option<Signal>): i32 {
  await scheduler.yield();
  const kept = flag;
  await scheduler.yield();
  return label(kept) + label(flag);
}

async function main(): i32 {
  const opts = Opts({ plain: new Signal({ id: 1 }), flag: Option.some(new Signal({ id: 2 })) });
  const read = opts.flag;
  const alias = read;
  const spread = Opts({ ...opts });
  const matched = match (opts.flag) {
    some(signal) => signal.id;
    none => 0;
  };
  const window = new Window({ flag: Option.some(new Signal({ id: 3 })) });
  const total = await later(opts.flag);
  const unset = Opts({ plain: new Signal({ id: 4 }) });
  const missing = unset.flag;
  console.log(`${label(read)} ${label(alias)} ${label(spread.flag)} ${matched} ${window.shown()} ${total} ${label(missing)}`);
  const target = new Signal({ id: 5 });
  const hooks = Hooks({ watch: Option.some(weak target), action: Option.some(maker(6)) });
  const watch = hooks.watch;
  const action = hooks.action;
  const copied = Hooks({ ...hooks });
  console.log(`${alive(watch)} ${alive(copied.watch)} ${run(action)} ${run(copied.action)}`);
  // A move closure retains a shared Option it captures; the source stays usable.
  const kept = Option.some(new Signal({ id: 7 }));
  const viaClosure = call(move (): i32 => { return label(kept); });
  const handed = async move (): i32 => await later(move kept);
  const viaTask = await handed();
  console.log(`${viaClosure} ${label(kept)} ${viaTask}`);
  const { sender, receiver } = Channel<i32>.bounded(4);
  const pipe = Pipe({ sink: Option.some(sender.sync()) });
  const sink = pipe.sink;
  const copiedPipe = Pipe({ ...pipe });
  const pushed = push(sink, 20) + push(copiedPipe.sink, 22);
  const inbox = receiver.sync();
  const first = inbox.receive();
  const second = inbox.receive();
  const received = match (first) {
    some(item) => item;
    none => 0;
  } + match (second) {
    some(item) => item;
    none => 0;
  };
  console.log(`${pushed} ${received}`);
  return 0;
}
