// `Map.update` changes an entry in one lookup: the closure is lent the value
// that is there, or the starting value, which is stored when it returns.
import console from "std/console";
import { Map } from "std/collections";

struct Group {
  lines: Array<String>;
  total: i32;
}

function empty(): Group { return Group({ lines: Array<String>(), total: 0 }); }

function price(in what: String, cents: i32): i32 throws String {
  if (cents < 0) throw `no price for ${what}`;
  return cents;
}

class Page {
  title: String;
  visits: i32;

  function visit(inout this): i32 {
    this.visits = this.visits + 1;
    return this.visits;
  }

  deinit { console.log(`gone: ${this.title}`); }
}

class Site {
  hits: Map<String, i32>;
  pages: Map<String, Page>;
  bills: Map<String, Group>;
  total: i32;

  function hit(inout this, in path: String): i32 {
    this.total = this.total + 1;
    return this.hits.update(path, 0, (inout n): i32 => { n = n + 1; return n * 10 + this.total; });
  }

  function open(inout this, in path: String): i32 {
    return this.pages.update(path, new Page({ title: copy path, visits: 0 }), (inout page): i32 => page.visit());
  }

  // A closure that throws on a new key adds nothing.
  function charge(inout this, in who: String, in what: String, cents: i32): i32 throws String {
    return try this.bills.update(who, empty(), (inout bill): i32 throws String => {
      bill.lines.push(copy what);
      const add = try price(what, cents);
      bill.total = bill.total + add;
      return bill.total;
    });
  }
}

function showCharge(inout site: Site, in who: String, in what: String, cents: i32): void {
  match (attempt site.charge(who, what, cents)) {
    success(total) => console.log(`${who} owes ${total}`);
    failure(error) => console.log(error);
  }
}

function main(): i32 {
  let counts = Map<String, i32>();
  let groups = Map<String, Group>();
  let ids = Map<String, usize>();
  const words = Array<String>("apple", "bean", "apple", "corn", "beet", "apple", "bean");
  for (const word of words) {
    counts.update(word, 0, (inout n): void => { n = n + 1; });
    groups.update(word.copyBytes(0, 1), empty(), (inout group): void => {
      group.lines.push(copy word);
      group.total = group.total + 1;
    });
    const id = ids.update(word, ids.length, (in id): usize => id);
    console.log(`${word} is ${id}`);
  }
  for (const { key, value } of counts) { console.log(`${key} ${value}`); }
  for (const { key, value } of groups) { console.log(`${key}: ${value.total}, last ${value.lines[value.lines.length - 1]}`); }

  // What the closure captures works as in any closure that runs right away.
  let log = Array<String>();
  let step = 1;
  const label = `label ${step}`;
  const seen = groups.update("a", empty(), (inout group): i32 => {
    log.push(copy group.lines[0]);
    step = step + group.total;
    return step;
  });
  groups.update("z", empty(), move (inout group): void => { group.lines.push(move label); });
  console.log(`${seen} ${step} ${log[0]} ${groups.length}`);

  let site = new Site({
    hits: Map<String, i32>(), pages: Map<String, Page>(), bills: Map<String, Group>(), total: 0,
  });
  console.log(`${site.hit("home")} ${site.hit("news")} ${site.hit("home")}`);
  console.log(`${site.open("home")}`);
  console.log(`${site.open("home")}`);
  showCharge(inout site, "ada", "tea", 300);
  showCharge(inout site, "bob", "air", -1);
  showCharge(inout site, "ada", "sky", -1);
  showCharge(inout site, "ada", "pie", 200);
  console.log(`${site.bills.length} bill`);
  match (site.bills.get("ada")) {
    some(bill) => console.log(`${bill.total} for ${bill.lines.length} lines`);
    none => console.log("no bill");
  }
  return 0;
}
