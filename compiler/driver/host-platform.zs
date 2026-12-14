// Compiler-private host evidence, not a public std/target API or a guessed
// deployment version. An explicit project target takes precedence.
function compilerHostPlatformCode(): i32 = raw c {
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
function compilerHostMinGWCode(): i32 = raw c {
#if defined(__MINGW32__)
  return 1;
#else
  return 0;
#endif
}

export function compilerHostUsesMinGW(): boolean {
  return compilerHostMinGWCode() == 1;
}

function compilerHostArchitectureCode(): i32 = raw c {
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
