// Compiler-private host evidence, not a public std/target API or a guessed
// deployment version. An explicit project target takes precedence.
@raw(c)
function compilerHostPlatformCode(): i32 {
#if defined(__APPLE__)
  return 1;
#elif defined(_WIN32)
  return 2;
#elif defined(__linux__)
  return 3;
#else
  return 0;
#endif
}

export function compilerHostPlatform(): String {
  const code = compilerHostPlatformCode();
  if (code == 1) return "macos";
  if (code == 2) return "windows";
  if (code == 3) return "linux";
  return "";
}

// The Windows toolchain that built this compiler, and so the `clang` it runs:
// MinGW's linker and the MSVC linker spell a stack reservation differently.
@raw(c)
function compilerHostMinGWCode(): i32 {
#if defined(__MINGW32__)
  return 1;
#else
  return 0;
#endif
}

export function compilerHostUsesMinGW(): boolean {
  return compilerHostMinGWCode() == 1;
}

@raw(c)
function compilerHostArchitectureCode(): i32 {
#if defined(__aarch64__) || defined(_M_ARM64)
  return 1;
#elif defined(__x86_64__) || defined(_M_X64)
  return 2;
#else
  return 0;
#endif
}

// The architecture this compiler runs on, which is the one it builds for.
export function compilerHostArchitecture(): String {
  const code = compilerHostArchitectureCode();
  if (code == 1) return "arm64";
  if (code == 2) return "x64";
  return "";
}

// Operation 0 clears the path, 1 appends `byte` to it, and 2 answers its
// stamp: "<modification time in ns> <size> <inode>", or "" when it cannot be
// read. The prelude already includes <sys/stat.h> for fs.isDirectory.
// shortcut: raw C cannot take a String, so the path arrives one byte at a
// time, as in pkg-config.zs; pass it whole once the driver no longer builds
// with Stage 0.
// shortcut: Windows answers "", so every header import there runs the
// adapter; stamp with GetFileAttributesExW when Windows matters.
@raw(c)
function compilerFileStampStep(operation: i32, byte: u8): cstring {
  static char *path = NULL;
  static size_t length = 0;
  static size_t capacity = 0;
  if (operation == 0) {
    length = 0;
    return "";
  }
  if (operation == 1) {
    if (length + 1 >= capacity) {
      capacity = capacity == 0 ? 256 : capacity * 2;
      path = (char *)realloc(path, capacity);
      if (path == NULL) abort();
    }
    path[length++] = (char)byte;
    return "";
  }
#if defined(_WIN32)
  return "";
#else
  static char stamp[96];
  if (path == NULL) return "";
  path[length] = 0;
  struct stat info;
  if (stat(path, &info) != 0) return "";
#if defined(__APPLE__)
  const long long modified = (long long)info.st_mtimespec.tv_sec * 1000000000LL
    + (long long)info.st_mtimespec.tv_nsec;
#else
  const long long modified = (long long)info.st_mtim.tv_sec * 1000000000LL
    + (long long)info.st_mtim.tv_nsec;
#endif
  snprintf(stamp, sizeof(stamp), "%lld %lld %llu", modified,
    (long long)info.st_size, (unsigned long long)info.st_ino);
  return stamp;
#endif
}

// A file's stamp, as compilerFileStampStep answers it.
export function compilerFileStamp(in path: String): String {
  compilerFileStampStep(0, 0);
  let index: usize = 0;
  while (index < path.byteLength) {
    compilerFileStampStep(1, path.byteAt(index));
    index = index + 1;
  }
  return String.from(compilerFileStampStep(2, 0));
}

@raw(c)
function compilerSearchPathText(): cstring {
  const char *value = getenv("PATH");
  return value == NULL ? "" : value;
}

// The PATH this compiler finds programs on.
export function compilerSearchPath(): String {
  return String.from(compilerSearchPathText());
}
