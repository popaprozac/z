// Replaces files that something else holds open for a moment, which Windows
// refuses while they are open. Works in the current directory and cleans up.
import console from "std/console";
import fs from "std/fs";
import { thread } from "std/thread";
import { sleep } from "std/time";

// Opens a file as a program that shares only reading does. 0 when it fails.
@raw(c)
function holdOpen(source: boolean): usize {
#if defined(_WIN32)
  HANDLE file = CreateFileA(source ? "z-fs-replace-busy/new.txt" : "z-fs-replace-busy/old.txt",
    GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
  return file == INVALID_HANDLE_VALUE ? 0 : (size_t)file;
#else
  return (size_t)fopen(source ? "z-fs-replace-busy/new.txt" : "z-fs-replace-busy/old.txt", "rb");
#endif
}

@raw(c)
function release(file: usize): void {
#if defined(_WIN32)
  (void)CloseHandle((HANDLE)file);
#else
  (void)fclose((FILE *)file);
#endif
}

async function replaceWhileHeld(source: boolean): void throws String {
  const text = source ? "first" : "second";
  try fs.writeText("z-fs-replace-busy/new.txt", text);
  const file = holdOpen(source);
  if (file == 0) throw "could not hold the file open";
  const holder = thread.spawn(move (): void => {
    sleep(100);
    release(file);
  });
  const outcome = attempt fs.replace("z-fs-replace-busy/new.txt", "z-fs-replace-busy/old.txt");
  await holder;
  const name = source ? "new file held" : "old file held";
  match (outcome) {
    success => console.log(`${name}: now ${try fs.readText("z-fs-replace-busy/old.txt")}`);
    failure(message) => console.log(`${name}: ${message}`);
  }
}

async function run(): void throws String {
  try fs.createDirectories("z-fs-replace-busy/directory/inside");
  try fs.writeText("z-fs-replace-busy/old.txt", "old");
  try await replaceWhileHeld(true);
  try await replaceWhileHeld(false);
  // A directory in the way is not a moment's refusal.
  const outcome = attempt fs.replace("z-fs-replace-busy/old.txt", "z-fs-replace-busy/directory");
  match (outcome) {
    success => console.log("directory in the way: replaced");
    failure(_) => console.log("directory in the way: failed");
  }
  const kept = try fs.readText("z-fs-replace-busy/old.txt");
  const removed = try fs.deleteTree("z-fs-replace-busy");
  console.log(`source kept: ${kept}, cleanup: ${removed}`);
}

async function main(): i32 {
  match (attempt await run()) {
    success => return 0;
    failure(message) => { console.error(message); return 1; }
  }
}
