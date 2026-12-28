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

// Operation 0 clears the path and 1 appends `byte` to it. Operation 2
// answers its stamp: "<modification time in ns> <size> <inode>", or "" when
// it cannot be read. Operation 3 removes the file, or an empty directory.
// Operation 4 creates a directory from the path as a mkdtemp template and
// answers its name, or "". Operation 5 answers "older" when the path was
// modified at least `byte` hours ago. The prelude already includes
// <sys/stat.h> for fs.isDirectory, <unistd.h> for process.run and
// <windows.h> for fs.lock, but not <time.h>.
// shortcut: raw C cannot take a String, so the path arrives one byte at a
// time, as in pkg-config.zs; pass it whole once the driver no longer builds
// with Stage 0.
// shortcut: Windows answers "" for a stamp, so every header import there
// runs the adapter; stamp with GetFileAttributesExW when Windows matters.
@raw(c)
function compilerFileStep(operation: i32, byte: u8): cstring {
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
  if (path == NULL) return "";
  path[length] = 0;
#if defined(_WIN32)
  static wchar_t *wide = NULL;
  const int units = MultiByteToWideChar(CP_UTF8, 0, path, -1, NULL, 0);
  wide = (wchar_t *)realloc(wide, (size_t)units * sizeof(wchar_t));
  if (wide == NULL) abort();
  (void)MultiByteToWideChar(CP_UTF8, 0, path, -1, wide, units);
#endif
  if (operation == 3) {
#if defined(_WIN32)
    _wremove(wide);
#else
    remove(path);
#endif
    return "";
  }
  if (operation == 5) {
#if defined(_WIN32)
    struct _stat64 dated;
    if (_wstat64(wide, &dated) != 0) return "";
    FILETIME time;
    GetSystemTimeAsFileTime(&time);
    const long long now = (long long)((((unsigned long long)time.dwHighDateTime << 32)
      | time.dwLowDateTime) / 10000000ULL) - 11644473600LL;
#else
    struct stat dated;
    if (stat(path, &dated) != 0) return "";
    extern time_t time(time_t *);
    const long long now = (long long)time(NULL);
#endif
    return now - (long long)dated.st_mtime >= byte * 3600LL ? "older" : "";
  }
#if defined(_WIN32)
  if (operation != 4 || length < 6) return "";
  static unsigned long made = 0;
  for (int tries = 0; tries < 100; tries += 1) {
    made += 1;
    snprintf(path + length - 6, 7, "%06lx",
      (GetCurrentProcessId() * 2654435761UL + GetTickCount() + made * 7919UL) & 0xFFFFFFUL);
    (void)MultiByteToWideChar(CP_UTF8, 0, path, -1, wide, units);
    if (CreateDirectoryW(wide, NULL)) return path;
    if (GetLastError() != ERROR_ALREADY_EXISTS) return "";
  }
  return "";
#else
  if (operation == 4) return mkdtemp(path) == NULL ? "" : path;
  static char stamp[96];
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

function compilerFilePath(in path: String): void {
  compilerFileStep(0, 0);
  let index: usize = 0;
  while (index < path.byteLength) {
    compilerFileStep(1, path.byteAt(index));
    index = index + 1;
  }
}

// A file's stamp, as compilerFileStep answers it.
export function compilerFileStamp(in path: String): String {
  compilerFilePath(path);
  return String.from(compilerFileStep(2, 0));
}

// Removes a file, or an empty directory, if it can.
export function compilerRemoveFile(in path: String): void {
  compilerFilePath(path);
  compilerFileStep(3, 0);
}

// Whether a file or directory was modified at least `hours` ago; false when
// that cannot be read.
export function compilerFileOlderThan(in path: String, hours: u8): boolean {
  compilerFilePath(path);
  return String.from(compilerFileStep(5, hours)) == "older";
}

// Creates a directory no other process has, named `prefix` and six more
// characters, and answers its path, or "" when it cannot.
export function compilerTemporaryDirectory(in prefix: String): String {
  compilerFilePath(`${prefix}XXXXXX`);
  return String.from(compilerFileStep(4, 0));
}

// Variable 0 is PATH, 1 DEVELOPER_DIR, 2 SDKROOT, 3 TOOLCHAINS, 4 HOME,
// 5 XDG_CACHE_HOME and 6 Z_CACHE_DIR. An unset one answers "".
@raw(c)
function compilerEnvironmentText(variable: i32): cstring {
  static const char *const names[] = {
    "PATH", "DEVELOPER_DIR", "SDKROOT", "TOOLCHAINS", "HOME", "XDG_CACHE_HOME", "Z_CACHE_DIR"
  };
  if (variable < 0 || variable > 6) return "";
#if defined(_WIN32)
  wchar_t name[32];
  size_t index = 0;
  do name[index] = (wchar_t)names[variable][index]; while (names[variable][index++] != 0);
  const wchar_t *wide = _wgetenv(name);
  if (wide == NULL) return "";
  static char *text = NULL;
  const int size = WideCharToMultiByte(CP_UTF8, 0, wide, -1, NULL, 0, NULL, NULL);
  text = (char *)realloc(text, (size_t)size);
  if (text == NULL) abort();
  (void)WideCharToMultiByte(CP_UTF8, 0, wide, -1, text, size, NULL, NULL);
  return text;
#else
  const char *value = getenv(names[variable]);
  return value == NULL ? "" : value;
#endif
}

// An environment variable that selects the toolchain or a cache, numbered as
// compilerEnvironmentText numbers them.
export function compilerEnvironment(variable: i32): String {
  return String.from(compilerEnvironmentText(variable));
}
