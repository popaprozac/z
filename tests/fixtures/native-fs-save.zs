// Saves over files and shows what each one keeps. Works in the current
// directory, cleans up, and prints the same on every system. Native only.
import console from "std/console";
import fs from "std/fs";
import { thread } from "std/thread";
import { sleep } from "std/time";

// Gives old.txt what a new file doesn't have: on Windows the hidden attribute
// and a second stream, elsewhere no access for others and a tag.
@raw(c)
function mark(): boolean {
#if defined(_WIN32)
  HANDLE tag = CreateFileW(L"z-fs-save/old.txt:tag", GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
  DWORD wrote = 0;
  const bool tagged = tag != INVALID_HANDLE_VALUE && WriteFile(tag, "kept", 4, &wrote, NULL);
  return CloseHandle(tag) && tagged && SetFileAttributesW(L"z-fs-save/old.txt", FILE_ATTRIBUTE_HIDDEN);
#elif defined(__APPLE__)
  return setxattr("z-fs-save/old.txt", "user.tag", "kept", 4, 0, 0) == 0 && chmod("z-fs-save/old.txt", 0600) == 0;
#else
  return setxattr("z-fs-save/old.txt", "user.tag", "kept", 4, 0) == 0 && chmod("z-fs-save/old.txt", 0600) == 0;
#endif
}

@raw(c)
function isMarked(): boolean {
  char tag[8] = { 0 };
#if defined(_WIN32)
  HANDLE file = CreateFileW(L"z-fs-save/old.txt:tag", GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
  DWORD length = 0;
  const bool tagged = file != INVALID_HANDLE_VALUE && ReadFile(file, tag, 7, &length, NULL);
  return CloseHandle(file) && tagged && strcmp(tag, "kept") == 0
    && (GetFileAttributesW(L"z-fs-save/old.txt") & FILE_ATTRIBUTE_HIDDEN) != 0;
#else
#if defined(__APPLE__)
  const ssize_t length = getxattr("z-fs-save/old.txt", "user.tag", tag, 7, 0, 0);
#else
  const ssize_t length = getxattr("z-fs-save/old.txt", "user.tag", tag, 7);
#endif
  struct stat found;
  return length == 4 && strcmp(tag, "kept") == 0
    && stat("z-fs-save/old.txt", &found) == 0 && (found.st_mode & 07777) == 0600;
#endif
}

// Whether a saved new file has the permissions of a written one.
@raw(c)
function newFilesAreAlike(): boolean {
#if defined(_WIN32)
  return GetFileAttributesW(L"z-fs-save/new.txt") == GetFileAttributesW(L"z-fs-save/written.txt");
#else
  struct stat saved;
  struct stat written;
  return stat("z-fs-save/new.txt", &saved) == 0 && stat("z-fs-save/written.txt", &written) == 0
    && saved.st_mode == written.st_mode;
#endif
}

@raw(c)
function setReadOnly(on: boolean): boolean {
#if defined(_WIN32)
  return SetFileAttributesW(L"z-fs-save/locked.txt", on ? FILE_ATTRIBUTE_READONLY : FILE_ATTRIBUTE_NORMAL) != 0;
#else
  return chmod("z-fs-save/locked.txt", on ? 0400 : 0600) == 0;
#endif
}

@raw(c)
function makeLinks(): boolean {
#if defined(_WIN32)
  const DWORD unprivileged = 2;
  return CreateSymbolicLinkW(L"z-fs-save/link.txt", L"old.txt", unprivileged) != 0
    && CreateSymbolicLinkW(L"z-fs-save/dangling.txt", L"nowhere.txt", unprivileged) != 0;
#else
  return symlink("old.txt", "z-fs-save/link.txt") == 0 && symlink("nowhere.txt", "z-fs-save/dangling.txt") == 0;
#endif
}

@raw(c)
function areLinks(): boolean {
#if defined(_WIN32)
  return (GetFileAttributesW(L"z-fs-save/link.txt") & FILE_ATTRIBUTE_REPARSE_POINT) != 0
    && (GetFileAttributesW(L"z-fs-save/dangling.txt") & FILE_ATTRIBUTE_REPARSE_POINT) != 0;
#else
  struct stat link;
  struct stat dangling;
  return lstat("z-fs-save/link.txt", &link) == 0 && S_ISLNK(link.st_mode)
    && lstat("z-fs-save/dangling.txt", &dangling) == 0 && S_ISLNK(dangling.st_mode);
#endif
}

// Opens a file as a program that shares only reading does. 0 when it fails.
@raw(c)
function holdOpen(): usize {
#if defined(_WIN32)
  HANDLE file = CreateFileW(L"z-fs-save/old.txt", GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
  return file == INVALID_HANDLE_VALUE ? 0 : (size_t)file;
#else
  return (size_t)fopen("z-fs-save/old.txt", "rb");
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

function saved(in path: String, in text: String): String {
  return match (attempt fs.saveText(path, text)) {
    success => "saved";
    failure(_) => "failed";
  };
}

function found(in path: String): String {
  return match (attempt fs.readText(path)) {
    success(text) => text;
    failure(_) => "nothing";
  };
}

async function saveWhileHeld(): void throws String {
  const file = holdOpen();
  if (file == 0) throw "could not hold the file open";
  const holder = thread.spawn(move (): void => {
    sleep(100);
    release(file);
  });
  const outcome = saved("z-fs-save/old.txt", "fourth");
  await holder;
  console.log(`held open: ${outcome}, now ${found("z-fs-save/old.txt")}, details kept ${isMarked()}`);
}

async function run(): void throws String {
  if (fs.exists("z-fs-save")) throw "z-fs-save already exists";
  try fs.createDirectories("z-fs-save/folder");

  console.log(`new file: ${saved("z-fs-save/new.txt", "first")}, now ${found("z-fs-save/new.txt")}`);
  try fs.writeText("z-fs-save/written.txt", "written");
  console.log(`like a written one: ${newFilesAreAlike()}`);

  try fs.writeText("z-fs-save/old.txt", "a longer first text");
  if (!mark()) throw "could not mark the old file";
  console.log(`old file: ${saved("z-fs-save/old.txt", "second")}, now ${found("z-fs-save/old.txt")}, details kept ${isMarked()}`);

  if (!makeLinks()) throw "could not make links";
  console.log(`through a link: ${saved("z-fs-save/link.txt", "third")}, now ${found("z-fs-save/old.txt")}, details kept ${isMarked()}`);
  console.log(`link to nowhere: ${saved("z-fs-save/dangling.txt", "lost")}, still links ${areLinks()}`);

  try await saveWhileHeld();

  try fs.writeText("z-fs-save/locked.txt", "locked");
  if (!setReadOnly(true)) throw "could not make a file read-only";
  console.log(`read-only file: ${saved("z-fs-save/locked.txt", "changed")}, now ${found("z-fs-save/locked.txt")}`);
  if (!setReadOnly(false)) throw "could not make a file writable";

  console.log(`folder: ${saved("z-fs-save/folder", "text")}`);
  console.log(`in no folder: ${saved("z-fs-save/missing/new.txt", "text")}`);
  console.log(`empty path: ${saved("", "text")}`);

  const bytes = Array<u8>(0, 255, 10);
  try fs.saveBytes("z-fs-save/new.txt", bytes);
  const read = try fs.readBytes("z-fs-save/new.txt");
  console.log(`bytes: ${read.length}, ${read[0]} ${read[1]} ${read[2]}`);
  console.log(`empty text: ${saved("z-fs-save/new.txt", "")}, now "${found("z-fs-save/new.txt")}"`);

  let names = "";
  const left = try fs.list("z-fs-save");
  for (const name of left) { names = `${names} ${name}`; }
  console.log(`files:${names}`);
  const removed = try fs.deleteTree("z-fs-save");
  console.log(`cleanup: ${removed}`);
}

async function main(): i32 {
  match (attempt await run()) {
    success => return 0;
    failure(message) => { console.error(message); return 1; }
  }
}
