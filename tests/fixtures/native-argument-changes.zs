// A call, an operator, or a template keeps what an earlier part lent it until
// it is done. What was copied first, or isn't used, may change meanwhile.
import console from "std/console";

struct Tally { count: i32; names: Array<String>; }

class Channel {
  sent: i32;
  function send(inout this): String {
    this.sent = this.sent + 1;
    return `sent ${this.sent}`;
  }
}

class Page {
  channel: Channel;
  log: Array<String>;
  function open(inout this): void {
    this.log.push(this.channel.send());
    this.log.push(this.channel.send());
    lent(this.log[0], this.channel.send());
  }
}

function text(n: i32): String { return `name ${n}`; }

function bump(inout n: i32): i32 {
  n = n + 1;
  return n;
}

function put(inout names: Array<String>): String {
  names = Array<String>(text(9));
  return text(7);
}

function add(inout names: Array<String>): String {
  names.push(text(names.length == 1 ? 2 : 3));
  return text(4);
}

function swap(inout channel: Channel): Channel {
  const old = channel;
  channel = new Channel({ sent: 0 });
  return old;
}

function numbers(left: i32, right: i32): void { console.log(`${left} ${right}`); }
function own(left: String, right: String): void { console.log(`${left}, ${right}`); }
function lent(in left: String, right: String): void { console.log(`${left}, ${right}`); }

function main(): i32 {
  let n = 1;
  numbers(n, bump(inout n));
  console.log(`${n} ${bump(inout n)} ${bump(inout n)}`);
  console.log(n, bump(inout n));
  if (n + bump(inout n) == 11) console.log("added in order");

  let names = Array<String>(text(1));
  own(copy names[0], put(inout names));
  const other = text(5);
  lent(other, put(inout names));
  if (names[0] == other || add(inout names) == other) console.log("not reached");
  console.log(`${names.length} names`);

  // Other fields of the same struct.
  let tally = Tally({ count: 1, names: Array<String>(text(1)) });
  lent(tally.names[0], text(bump(inout tally.count)));

  // A method of an object in another field.
  const page = new Page({ channel: new Channel({ sent: 0 }), log: Array<String>() });
  page.open();

  // `==` keeps the object it read first.
  let channel = new Channel({ sent: 0 });
  if (channel == swap(inout channel)) console.log("the old channel");

  // In its own statement, as the error suggests.
  const added = add(inout names);
  lent(names[0], added);
  return 0;
}
