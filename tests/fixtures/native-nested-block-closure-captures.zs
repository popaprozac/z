import console from "std/console";

// A closure lowered as a block (a block body, or one that propagates with
// `try`) inside an expression closure is completed apart from the outer
// closure's tree. What it captures from outside, the outer closure captures
// too and forwards. Stage 0 refuses closures in struct literals.

class Counter {
  n: i32;

  function get(): String throws String {
    if (this.n < 0) throw "negative";
    return `try ${this.n}`;
  }
}

struct Label {
  read: () => String;
}

struct Labeled {
  read: () => String;
  title: String;
}

struct Attempted {
  read: () => String throws String;
}

function main(): i32 {
  const count = new Counter({ n: 7 });
  const name = "owned";

  const build = move (): Label => Label({ read: move (): String => {
    const n = count.n;
    return `direct ${n}`;
  } });
  const built = build();
  const readBuilt = built.read;
  const builtText = readBuilt();
  console.log(builtText);

  // A direct capture follows the forwarded one; the outer closure also reads it.
  const ordered = move (): Labeled => Labeled({ read: move (): String => {
    const n = count.n;
    return `ordered ${n}`;
  }, title: `${count.n}` });
  const first = ordered();
  const readFirst = first.read;
  const firstText = readFirst();
  console.log(`${firstText} ${first.title}`);

  // The block closure reads the outer closure's parameter.
  const withParameter = move (prefix: String): Label => Label({ read: move (): String => {
    const n = count.n + 1;
    return `${prefix} ${n}`;
  } });
  const second = withParameter("param");
  const readSecond = second.read;
  const secondText = readSecond();
  console.log(secondText);

  // Forwarded through two expression closures.
  const outer = move (): () => Label => move (): Label => Label({ read: move (): String => {
    return `deep ${count.n + 2}`;
  } });
  const middle = outer();
  const third = middle();
  const readThird = third.read;
  const thirdText = readThird();
  console.log(thirdText);

  // A block closure inside a block closure.
  const blocky = move (): Label => {
    const extra = 3;
    return Label({ read: move (): String => {
      return `blocky ${count.n + extra}`;
    } });
  };
  const fourth = blocky();
  const readFourth = fourth.read;
  const fourthText = readFourth();
  console.log(fourthText);

  // A `try` body is lowered as a block too.
  const attempting = move (): Attempted => Attempted({ read: move (): String throws String => try count.get() });
  const attempted = attempting();
  const readAttempted = attempted.read;
  const attemptedText = match (attempt readAttempted()) {
    success(value) => value;
    failure(_) => "failed";
  };
  console.log(attemptedText);

  // The block closure's `name` is the outer closure's parameter, not the
  // local it shadows, which stays for the next builder.
  const shadowing = move (name: String): Label => Label({ read: move (): String => {
    return `shadow ${name}`;
  } });
  const shadowed = shadowing("parameter");
  const readShadowed = shadowed.read;
  const shadowedText = readShadowed();
  console.log(shadowedText);

  // A builder that runs twice gives each inner closure its own String, built
  // at run time so that freeing one of them twice would show.
  const stamped = `${name} ${count.n}`;
  const twice = move (): Label => {
    const own = copy stamped;
    return Label({ read: move (): String => {
      return `${own} ${count.n}`;
    } });
  };
  const a = twice();
  const b = twice();
  const readA = a.read;
  const readB = b.read;
  const textA = readA();
  const textB = readB();
  console.log(`${textA} ${textB}`);

  // A borrowing outer closure.
  const borrowing = (): Label => Label({ read: move (): String => {
    return `borrowing ${count.n}`;
  } });
  const c = borrowing();
  const readC = c.read;
  const textC = readC();
  console.log(textC);
  return 0;
}
