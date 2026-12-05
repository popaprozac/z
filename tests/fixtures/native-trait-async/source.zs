// Declared here, implemented in impls.zs, awaited through values in main.zs.
export trait Source {
  async function fetch(in prefix: String, key: i32): String;
  async function check(key: i32): i32 throws String;
  async function bump(inout this, by: i32): i32;
  function label(): String;
}
