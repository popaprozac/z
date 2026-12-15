// Runs pkg-config, or the program named by PKG_CONFIG, for one package from a
// z.json `pkgConfig` list and splits its output into flags.

// One pkg-config run: its exit code, 127 when it could not be started, and
// its output split into flags.
export struct PkgConfigOutput {
  status: i32;
  flags: Array<String>;
}

// Operation 0 clears the package name, 1 appends `byte` to it, 2 runs
// `--cflags` and 3 runs `--libs` for it. A run returns "<exit code>\n<stdout>".
// shortcut: raw C cannot take a String, so the name arrives one byte at a time;
// use a std/process output call once the driver no longer builds with Stage 0.
function pkgConfigStep(operation: i32, byte: u8): cstring = raw c {
  static char name[256];
  static size_t name_length = 0;
  static char *result = NULL;
  if (operation == 0) {
    name_length = 0;
    return "";
  }
  if (operation == 1) {
    if (name_length + 1 < sizeof(name)) name[name_length++] = (char)byte;
    return "";
  }
  name[name_length] = 0;
  const char *program = getenv("PKG_CONFIG");
  if (program == NULL || program[0] == 0) program = "pkg-config";
  const size_t program_length = strlen(program);
  char *command = (char *)malloc(program_length * 4 + name_length + 32);
  if (command == NULL) abort();
  size_t at = 0;
#if defined(_WIN32)
  command[at++] = '"';
  memcpy(command + at, program, program_length);
  at += program_length;
  command[at++] = '"';
#else
  command[at++] = '\'';
  for (size_t index = 0; index < program_length; index += 1) {
    if (program[index] == '\'') {
      memcpy(command + at, "'\\''", 4);
      at += 4;
    } else {
      command[at++] = program[index];
    }
  }
  command[at++] = '\'';
#endif
  const char *flag = operation == 2 ? " --cflags " : " --libs ";
  memcpy(command + at, flag, strlen(flag));
  at += strlen(flag);
  memcpy(command + at, name, name_length);
  at += name_length;
  command[at] = 0;
#if defined(_WIN32)
  FILE *stream = _popen(command, "r");
#else
  FILE *stream = popen(command, "r");
#endif
  free(command);
  size_t capacity = 4096;
  size_t length = 0;
  char *output = (char *)malloc(capacity);
  if (output == NULL) abort();
  int status = 127;
  if (stream != NULL) {
    size_t count;
    while ((count = fread(output + length, 1, capacity - length - 1, stream)) > 0) {
      length += count;
      if (capacity - length < 2) {
        capacity *= 2;
        output = (char *)realloc(output, capacity);
        if (output == NULL) abort();
      }
    }
#if defined(_WIN32)
    status = _pclose(stream);
    // cmd.exe reports a program it cannot find as 9009.
    if (status == 9009) status = 127;
#else
    const int wait_status = pclose(stream);
    status = wait_status != -1 && WIFEXITED(wait_status) ? WEXITSTATUS(wait_status) : 127;
#endif
  }
  free(result);
  result = (char *)malloc(length + 16);
  if (result == NULL) abort();
  const int prefix = snprintf(result, 16, "%d\n", status);
  memcpy(result + prefix, output, length);
  result[prefix + length] = 0;
  free(output);
  return result;
}

function isFlagSpace(byte: u8): boolean {
  return byte == 32 || byte == 9 || byte == 10 || byte == 13;
}

// pkg-config separates flags with whitespace and escapes a space inside one
// with a backslash.
function splitPkgConfigFlags(in text: String, start: usize): Array<String> {
  let flags = Array<String>();
  let flag = "";
  let inFlag = false;
  let segment = start;
  let index = start;
  while (index < text.byteLength) {
    const byte = text.byteAt(index);
    if (byte == 92 && index + 1 < text.byteLength) {
      flag = `${flag}${text.copyBytes(segment, index)}`;
      segment = index + 1;
      index = index + 2;
      inFlag = true;
    } else if (isFlagSpace(byte)) {
      if (inFlag) {
        flags.push(`${flag}${text.copyBytes(segment, index)}`);
        flag = "";
        inFlag = false;
      }
      index = index + 1;
      segment = index;
    } else {
      inFlag = true;
      index = index + 1;
    }
  }
  if (inFlag) flags.push(`${flag}${text.copyBytes(segment, index)}`);
  return flags;
}

// Runs `pkg-config --cflags <package>`, or `--libs` when `compileFlags` is
// false. The package name must already be valid, so it cannot be read as an
// option or reach a shell as anything but a word.
export function runPkgConfig(in packageName: String, compileFlags: boolean): PkgConfigOutput {
  pkgConfigStep(0, 0);
  let index: usize = 0;
  while (index < packageName.byteLength) {
    pkgConfigStep(1, packageName.byteAt(index));
    index = index + 1;
  }
  let operation: i32 = 3;
  if (compileFlags) operation = 2;
  const text = String.from(pkgConfigStep(operation, 0));
  let status: i32 = 0;
  let offset: usize = 0;
  while (offset < text.byteLength && text.byteAt(offset) != 10) {
    status = status * 10 + i32(text.byteAt(offset) - 48);
    offset = offset + 1;
  }
  return PkgConfigOutput({
    status: status,
    flags: splitPkgConfigFlags(text, offset + 1),
  });
}
