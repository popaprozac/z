import console from "std/console";
import process from "std/process";

function show(in name: String): void {
  match (attempt process.environment(name)) {
    success(found) => {
      match (found) {
        some(value) => { console.log(`${name}: ${value.byteLength} bytes [${value}]`); }
        none => { console.log(`${name}: not set`); }
      }
    }
    failure(reason) => { console.log(`${name}: ${reason}`); }
  }
}

function address(in name: String): String throws String {
  return (try process.environment(name)) ?? "app://index.html";
}

function main(): i32 {
  show("Z_TEST_TEXT");
  show("Z_TEST_EMPTY");
  show("Z_TEST_UNSET");
  // No variable has these names, whatever C makes of them.
  show("");
  show("Z_TEST_TEXT=");
  match (attempt address("Z_TEST_TEXT")) {
    success(url) => { console.log(url); }
    failure(reason) => { console.log(reason); }
  }
  match (attempt address("Z_TEST_UNSET")) {
    success(url) => { console.log(url); }
    failure(reason) => { console.log(reason); }
  }
  show("Z_TEST_INVALID");
  return 0;
}
