import {
  assert, cli, mkdtempSync, resolve, rmSync, spawnSync, test, writeFileSync,
} from "./support/bootstrap.ts";

// std/io is native only: each program is emitted through the native frontend,
// checked as C and C++, and run with bounded children.
function emitIoProgram(directory: string, source: string) {
  const input = resolve(directory, "main.zs");
  writeFileSync(input, source);
  return spawnSync(process.execPath, [cli, "self-host-emit", input], {
    encoding: "utf8", timeout: 120_000, maxBuffer: 16 * 1024 * 1024,
  });
}

function buildIoProgram(directory: string, source: string): string {
  const emitted = emitIoProgram(directory, source);
  assert.equal(emitted.status, 0, emitted.stderr || emitted.error?.message);
  const cxx = spawnSync("clang", [
    "-x", "c++", "-std=c++20", "-Wc99-designator", "-Wall", "-Wextra", "-Werror", "-fsyntax-only", "-",
  ], { encoding: "utf8", input: emitted.stdout, timeout: 60_000 });
  assert.equal(cxx.status, 0, cxx.stderr);
  const executable = resolve(directory, "program");
  const compiled = spawnSync("clang", [
    "-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror",
    "-fsanitize=undefined", "-fno-sanitize-recover=all", "-", "-o", executable,
  ], { encoding: "utf8", input: emitted.stdout, timeout: 60_000 });
  assert.equal(compiled.status, 0, compiled.stderr);
  return executable;
}

const echo = `
  import console from "std/console";
  import io from "std/io";

  function main(): i32 {
    // Smaller than the input, so the loop reads more than once.
    let chunk = Array<u8>();
    chunk.appendRepeated(0, 5);
    let echoed = Array<u8>();
    let reads: usize = 0;
    while (true) {
      const count = match (attempt io.stdin.read(inout chunk)) {
        success(count) => count;
        failure(message) => {
          console.error(\`read failed: \${message}\`);
          return 1;
        }
      };
      if (count == 0) break;
      echoed.append(chunk.slice(0, count));
      reads = reads + 1;
    }
    let empty = Array<u8>();
    const emptyCount = match (attempt io.stdin.read(inout empty)) {
      success(count) => count;
      failure(_) => usize(99);
    };
    console.log(\`reads \${reads > 1} empty \${emptyCount}\`);
    match (attempt io.stdout.write(echoed)) {
      success => {}
      failure(message) => {
        console.error(message);
        return 2;
      }
    }
    match (attempt io.stdout.flush()) {
      success => {}
      failure(message) => {
        console.error(message);
        return 3;
      }
    }
    return 0;
  }
`;

test("std/io reads standard input in chunks and writes bytes to standard output unchanged", () => {
  const directory = mkdtempSync("/tmp/z-native-std-io-");
  try {
    const executable = buildIoProgram(directory, echo);
    // Bytes that are not UTF-8 pass through both streams as they are.
    const input = Buffer.from([104, 101, 108, 108, 111, 0, 255, 254, 10, 119, 111, 114, 108, 100, 13, 10]);
    const ran = spawnSync(executable, [], { input, timeout: 10_000 });
    assert.equal(ran.status, 0, ran.stderr.toString());
    // console and std/io share standard output, in program order.
    assert.deepEqual(ran.stdout, Buffer.concat([Buffer.from("reads true empty 0\n"), input]));

    const empty = spawnSync(executable, [], { input: "", timeout: 10_000 });
    assert.equal(empty.status, 0, empty.stderr.toString());
    assert.equal(empty.stdout.toString(), "reads false empty 0\n");

    // A closed descriptor is the OS failure the read reports.
    const closed = spawnSync("/bin/sh", ["-c", `"${executable}" <&-`], { encoding: "utf8", timeout: 10_000 });
    assert.equal(closed.status, 1, closed.stderr);
    assert.match(closed.stderr, /^read failed: Bad file descriptor\n$/);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 300_000);

test("std/io names its streams and their methods", () => {
  const directory = mkdtempSync("/tmp/z-native-std-io-");
  try {
    const program = (body: string) => `
      import io from "std/io";
      function main(): i32 {
        let bytes = Array<u8>();
        ${body}
        return 0;
      }
    `;
    const stream = emitIoProgram(directory, program("const written = attempt io.stderr.write(bytes);"));
    assert.notEqual(stream.status, 0);
    assert.match(stream.stderr, /io has no stream "stderr"/);
    const method = emitIoProgram(directory, program("const closed = attempt io.stdout.close();"));
    assert.notEqual(method.status, 0);
    assert.match(method.stderr, /io\.stdout has no method "close"/);
    const read = emitIoProgram(directory, program("const count = attempt io.stdin.read(bytes);"));
    assert.notEqual(read.status, 0);
    assert.match(read.stderr, /inout/);
    // The streams are not values.
    for (const [stream, call] of [["stdout", "write(bytes)"], ["stdin", "read(inout buffer)"]]) {
      const value = emitIoProgram(directory, program(`const s = io.${stream};`));
      assert.notEqual(value.status, 0);
      assert.ok(value.stderr.includes(
        `error[Z0501]: io.${stream} can only be used to call its methods, as in io.${stream}.${call}`), value.stderr);
    }
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}, 600_000);
