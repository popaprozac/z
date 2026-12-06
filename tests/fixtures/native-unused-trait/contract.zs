import { Set } from "std/collections";

export struct Failure {
  code: i32;
}

// Requirements whose types nothing else in an importing program names.
export trait Service on thread.main {
  function many(): Option<Array<String>>;
  function index(): Option<usize>;
  function names(in prefix: String): Option<Set<String>>;
  function parse(in text: String): Option<Array<i64>> throws Failure;
  async function later(count: i32): Option<Array<u8>>;
}

export struct Plain {
  name: String;
}
