import console from "std/console";
import fs from "std/fs";
import process from "std/process";
import names from "./names.h";

// Names files, a directory, and arguments outside ASCII, some of them outside
// any one of Windows' older encodings, and prints the same on every system.
const DIRECTORY: String = "z-unicode-paths/café 日本 😀";

function lengthOf(in path: String): usize throws String {
  const bytes = try fs.readBytes(path);
  return bytes.length;
}

function files(): void throws String {
  try fs.createDirectories(`${DIRECTORY}/größe`);
  try fs.createDirectories(`${DIRECTORY}/größe`);
  const nested = fs.isDirectory(`${DIRECTORY}/größe`);
  const slashed = fs.isDirectory(`${DIRECTORY}/größe/`);
  console.log(`directory ${nested} ${slashed}`);
  const file = `${DIRECTORY}/naïve.txt`;
  const missing = fs.exists(file);
  try fs.writeText(file, "déjà vu");
  const written = fs.exists(file);
  const directory = fs.isDirectory(file);
  console.log(`file ${missing} ${written} ${directory}`);
  const other = `${DIRECTORY}/другой.bin`;
  let bytes = Array<u8>();
  bytes.push(1);
  bytes.push(2);
  try fs.writeBytes(other, bytes);
  const size = try lengthOf(other);
  try fs.replace(file, other);
  const text = try fs.readText(other);
  console.log(`replaced ${size} bytes with ${text}, ${fs.exists(file)}`);
  {
    const lock = try fs.lock(`${DIRECTORY}/ключ.lock`);
    console.log("locked");
  }
  const real = try fs.realPath(other);
  const found = try lengthOf(real);
  console.log(`absolute ${found}`);
  const listed = try fs.list(DIRECTORY);
  for (const name of listed) { console.log(name); }
  match (attempt fs.readText(`${DIRECTORY}/größe/nothing`)) {
    success(_) => console.log("read");
    failure(message) => console.log(message);
  }
}

function startAgain(): i32 throws String {
  let sent = Array<String>();
  sent.push("café");
  sent.push("日本 語");
  sent.push("😀 \"quoted\"");
  sent.push("*.zs");
  const program = try process.executablePath();
  return try process.run(program, sent);
}

function run(): i32 throws String {
  console.log(`names ${names.name_count()}`);
  try files();
  const removed = try fs.deleteTree("z-unicode-paths");
  console.log(`removed ${removed}`);
  return try startAgain();
}

function main(): i32 {
  const received = process.args();
  if (received.length > 0) {
    for (const argument of received) { console.log(`[${argument}]`); }
    return 0;
  }
  return match (attempt run()) {
    success(code) => code;
    failure(message) => {
      console.error(message);
      select 1;
    }
  };
}
