import console from "std/console";
import process from "std/process";

// Without arguments, starts itself with ones that are easy to split or join by
// mistake. With arguments, prints each one it received.
function startAgain(): i32 throws String {
  let sent = Array<String>();
  sent.push("plain");
  sent.push("");
  sent.push("two words");
  sent.push("tab\there");
  sent.push("say \"hi\"");
  sent.push("quote\"");
  sent.push("back\\slash");
  sent.push("ends in \\");
  sent.push("\\\\share\\a b\\\\");
  sent.push("\\\"");
  sent.push("last");
  const program = try process.executablePath();
  return try process.run(program, sent);
}

function main(): i32 {
  const received = process.args();
  if (received.length > 0) {
    for (const argument of received) {
      console.log(`[${argument}]`);
    }
    return 0;
  }
  return match (attempt startAgain()) {
    success(exitCode) => exitCode;
    failure(message) => {
      console.error(message);
      select 1;
    }
  };
}
