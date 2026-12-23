import console from "std/console";
import fs from "std/fs";

// Lists and deletes inside one directory it creates in the current directory,
// and prints the same on every system. Native only.

// Creates a name the older fs functions can't create everywhere: an accented
// one, which they pass to Windows in the wrong encoding, or one that isn't
// valid Unicode, which macOS refuses.
@raw(c)
function createNamed(accented: boolean): boolean {
#if defined(_WIN32)
  HANDLE file = CreateFileW(
    accented ? L"z-fs-list-and-delete/caf\u00e9.txt" : L"z-fs-list-and-delete/odd/\xd800",
    GENERIC_WRITE, 0, NULL, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, NULL);
  return file != INVALID_HANDLE_VALUE && CloseHandle(file) != 0;
#else
  FILE *file = fopen(accented ? "z-fs-list-and-delete/caf\xc3\xa9.txt" : "z-fs-list-and-delete/odd/\xff", "wb");
  return file != NULL && fclose(file) == 0;
#endif
}

function listed(in path: String): String {
  return match (attempt fs.list(path)) {
    success(names) => {
      let text = `${names.length}:`;
      for (const name of names) { text = `${text} ${name}`; }
      select text;
    }
    failure(_) => "failed";
  };
}

function deleted(in path: String): String {
  return match (attempt fs.delete(path)) {
    success(existed) => existed ? "deleted" : "nothing there";
    failure(_) => "failed";
  };
}

function deletedTree(in path: String): String {
  return match (attempt fs.deleteTree(path)) {
    success(existed) => existed ? "deleted" : "nothing there";
    failure(_) => "failed";
  };
}

function refusal(in path: String): String {
  return match (attempt fs.deleteTree(path)) {
    success(_) => "not refused";
    failure(message) => message;
  };
}

function run(): void throws String {
  const root = "z-fs-list-and-delete";
  if (fs.exists(root)) throw `${root} already exists`;
  const missing = `${root}/missing`;
  const file = `${root}/b.txt`;
  const tree = `${root}/tree`;
  const deep = `${tree}/one/two/three`;
  const odd = `${root}/odd`;

  try fs.createDirectories(root);
  console.log(`empty directory: list ${listed(root)}`);
  console.log(`missing path: list ${listed(missing)}, delete ${deleted(missing)}, deleteTree ${deletedTree(missing)}`);

  try fs.writeText(file, "b");
  console.log(`path under a file: delete ${deleted(`${file}/x`)}, deleteTree ${deletedTree(`${file}/x`)}`);
  try fs.writeText(`${root}/Z.txt`, "Z");
  try fs.writeText(`${root}/.hidden`, "");
  try fs.writeText(`${root}/caff.txt`, "");
  if (!createNamed(true)) throw "could not create the accented file";
  try fs.createDirectories(deep);
  console.log(`names in byte order: list ${listed(root)}`);

  console.log(`file: list ${listed(file)}, delete ${deleted(file)}, delete again ${deleted(file)}`);
  console.log(`file: deleteTree ${deletedTree(`${root}/Z.txt`)}`);
  console.log(`accented file: delete ${deleted(`${root}/café.txt`)}`);

  try fs.writeText(`${tree}/top.txt`, "top");
  try fs.writeText(`${tree}/one/middle.txt`, "middle");
  try fs.writeText(`${deep}/bottom.txt`, "bottom");
  console.log(`full directory: delete ${deleted(tree)}, list ${listed(tree)}`);
  console.log(`empty directory: delete ${deleted(`${deep}/bottom.txt`)}, delete ${deleted(deep)}`);
  try fs.createDirectories(`${deep}/again`);
  console.log(`tree: deleteTree ${deletedTree(`${tree}/`)}, exists ${fs.exists(tree)}, deleteTree again ${deletedTree(tree)}`);

  // Neither directory these name is deleted, so both are still listed after.
  try fs.createDirectories(`${odd}/inner`);
  console.log(`empty path: ${refusal("")}`);
  console.log(`dot path: ${refusal(`${odd}/inner/.`)}`);
  console.log(`dot-dot path: ${refusal(`${odd}/inner/..`)}`);
  console.log(`after refusals: list ${listed(odd)}`);

  // list can't return the name as a String; deleteTree doesn't need to.
  const unnameable = createNamed(false);
  if (unnameable && listed(odd) != "failed") throw "list returned a name that is not valid Unicode";
  console.log(`odd name: deleteTree ${deletedTree(odd)}`);

  console.log(`remaining: list ${listed(root)}`);
  console.log(`cleanup: deleteTree ${deletedTree(root)}, exists ${fs.exists(root)}`);
}

function main(): i32 {
  return match (attempt run()) {
    success => 0;
    failure(message) => {
      console.error(message);
      select 1;
    }
  };
}
