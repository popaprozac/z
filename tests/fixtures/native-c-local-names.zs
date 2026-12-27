import console from "std/console";
import { delay } from "std/time";
import native from "native-c-local-names.h";

// A local may have the name of what the header declares, in every kind of body.

function parameter(z_cn_twice: i32, z_cn_ready: i32, z_cn_shared: i32): i32 {
  return native.z_cn_twice(z_cn_twice) + z_cn_ready * native.z_cn_ready + z_cn_shared * native.z_cn_shared;
}

function macros(Z_CN_LIMIT: i32): i32 {
  return native.z_cn_moded(Z_CN_LIMIT) * 100 + native.Z_CN_DOUBLED + native.Z_CN_LIMIT;
}

function generic<T>(value: T, z_cn_answer: i32): i32 {
  return z_cn_answer + native.z_cn_answer();
}

function throwing(z_cn_answer: i32): i32 throws i32 {
  throw z_cn_answer;
}

struct Pair {
  first: i32;
  second: i32;
}

class Counter {
  private z_cn_answer: i32;

  constructor(z_cn_answer: i32) {
    this.z_cn_answer = z_cn_answer + native.z_cn_answer();
  }

  function total(): i32 {
    const z_cn_answer = this.z_cn_answer;
    return z_cn_answer + native.z_cn_answer();
  }
}

// Only a local in capitals gets another C name: a method's is written both
// where it is declared and where it is called.
struct URL {
  HOST: String;

  static function OF(HOST: String): URL {
    return URL({ HOST });
  }

  function LEN(): usize {
    return this.HOST.byteLength;
  }
}

async function later(z_cn_answer: i32, NAME: String): String {
  await delay(1);
  return `${NAME}${z_cn_answer + native.z_cn_answer()}`;
}

function closures(): void {
  const z_cn_answer = 42;
  const caught = match (attempt throwing(4)) {
    success(z_cn_answer) => z_cn_answer;
    failure(z_cn_twice) => native.z_cn_twice(z_cn_twice) + native.z_cn_answer();
  };

  const run = (z_cn_twice: i32): i32 => native.z_cn_twice(z_cn_twice) + z_cn_answer + native.z_cn_answer();
  const z_cn_each = native.z_cn_each((value) => {
    const z_cn_answer = value;
    return z_cn_answer + native.z_cn_answer();
  });
  console.log(`closures ${caught} ${run(1)} ${z_cn_each}`);
}

async function main(): i32 {
  const z_cn_answer = native.z_cn_answer();
  const z_cn_ready = native.z_cn_ready;
  const Z_CN_LIMIT = native.Z_CN_LIMIT;
  console.log(`locals ${z_cn_answer} ${native.z_cn_answer()} ${z_cn_ready} ${Z_CN_LIMIT}`);
  console.log(`parameters ${parameter(4, 5, 6)} ${macros(1)} ${generic("a", 1)}`);

  const { first: z_cn_twice, second } = Pair({ first: 1, second: 2 });
  for (const z_cn_shared of [1, 2]) {
    console.log(`loop ${z_cn_shared} ${z_cn_shared + native.z_cn_shared}`);
  }
  console.log(`pattern ${z_cn_twice} ${second} ${native.z_cn_twice(z_cn_twice)}`);
  closures();

  const PAGE = URL.OF("z.dev");
  console.log(`capitals ${PAGE.HOST} ${PAGE.LEN()}`);

  const NAME = "later ";
  const counter = new Counter(1);
  console.log(`${await later(1, copy NAME)} ${counter.total()} ${NAME.byteLength}`);
  return 0;
}
