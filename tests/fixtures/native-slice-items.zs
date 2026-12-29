import console from "std/console";

// Replacing an item through a Slice releases what was there, as it does
// through the list itself.

function text(n: i32): String {
  return `text ${n}, long enough to be on the heap`;
}

class Ticket {
  n: i32;

  deinit {
    console.log(`released ${this.n}`);
  }
}

function ticket(n: i32): Ticket {
  return new Ticket({ n });
}

struct Row {
  name: String;
  ticket: Ticket;
}

function replace(inout tickets: Slice<Ticket>): void {
  tickets[0] = ticket(3);
  console.log("replaced an object");
  tickets[1] = tickets[0];
  console.log("replaced with another item");
}

function rename(inout names: Slice<String>, n: i32): void {
  names[0] = text(n);
}

function replaceRow(inout rows: Slice<Row>): void {
  rows[0] = Row({ name: text(5), ticket: ticket(5) });
  console.log("replaced a struct");
  rows[0].ticket = ticket(6);
  console.log("replaced a field");
}

function empty(inout seats: Slice<Option<Ticket>>): void {
  seats[0] = Option<Ticket>.none;
  console.log("emptied");
}

function put<T>(inout items: Slice<T>, value: T): void {
  items[0] = value;
}

function sell(n: i32): Ticket throws String {
  if (n == 0) throw "sold out";
  return ticket(n);
}

function buy(inout tickets: Slice<Ticket>, n: i32): void throws String {
  tickets[0] = try sell(n);
}

function main(): i32 {
  let tickets = Array<Ticket>(ticket(1), ticket(2));
  replace(inout tickets);
  let names = Array<String>(text(1), text(2));
  rename(inout names, 7);
  console.log(names[0]);
  let rows = Array<Row>(Row({ name: text(4), ticket: ticket(4) }));
  replaceRow(inout rows);
  let seats = Array<Option<Ticket>>(Option.some(ticket(8)));
  empty(inout seats);
  let one = Array<Ticket>(ticket(9));
  put(inout one, ticket(10));
  match (attempt buy(inout one, 11)) {
    success => { console.log("bought"); }
    failure(problem) => { console.log(problem); }
  }
  match (attempt buy(inout one, 0)) {
    success => { console.log("bought"); }
    failure(problem) => { console.log(problem); }
  }
  console.log("done");
  return 0;
}
