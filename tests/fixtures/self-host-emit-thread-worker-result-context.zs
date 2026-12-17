import { thread } from "std/thread";

struct FileError {
  message: String;
}

function loadText(in source: String): String throws String {
  if (source.byteLength == 0) throw "empty source";
  return copy source;
}

function storeText(in source: String): void throws String {
  if (source.byteLength == 0) throw "empty source";
}

@thread(main)
readonly class Files {
  @thread(main)
  async function readText(
    in source: String
  ): String throws FileError {
    const snapshot = copy source;
    const worker = thread.spawn(move (): String throws String => {
      return try loadText(in snapshot);
    });
    const read = attempt await worker;
    return match (read) {
      success(value) => value;
      failure(message) => throw FileError({ message });
    };
  }

  @thread(main)
  async function writeText(
    in source: String
  ): void throws FileError {
    const snapshot = copy source;
    const worker = thread.spawn(move (): void throws String => {
      try storeText(in snapshot);
    });
    const written = attempt await worker;
    match (written) {
      success => return;
      failure(message) => throw FileError({ message });
    }
  }
}

@thread(main)
async function main(): i32 {
  const files = new Files({});
  const source = "worker result context";
  const read = attempt await files.readText(in source);
  return match (read) {
    success(value) => value == "worker result context" ? 0 : 1;
    failure(_) => 2;
  };
}
