// Runs a program and hands over what it prints while it runs. `process.run`
// covers the programs whose output goes straight to the terminal.

// Operation 0 clears the command line, 1 appends `byte` to it, 2 starts it, 3
// returns the next part of its output, empty at the end, and 4 waits for it and
// returns its exit code, 127 when it could not be started.
// shortcut: raw C cannot take a String, so the command arrives one byte at a
// time; use a std/process output call once the driver no longer builds with
// Stage 0.
@raw(c)
function programStep(operation: i32, byte: u8): cstring {
  static char *command = NULL;
  static size_t length = 0;
  static size_t capacity = 0;
  static FILE *stream = NULL;
  static char output[65537];
  static char held[4];
  static size_t held_count = 0;
  if (operation == 0) {
    length = 0;
    return "";
  }
  if (operation == 1) {
    if (length + 1 >= capacity) {
      capacity = capacity == 0 ? 1024 : capacity * 2;
      command = (char *)realloc(command, capacity);
      if (command == NULL) abort();
    }
    command[length++] = (char)byte;
    command[length] = 0;
    return "";
  }
  if (operation == 2) {
#if defined(_WIN32)
    const int units = MultiByteToWideChar(CP_UTF8, 0, command, -1, NULL, 0);
    wchar_t *wide = (wchar_t *)malloc((size_t)units * sizeof(wchar_t));
    if (wide == NULL) abort();
    (void)MultiByteToWideChar(CP_UTF8, 0, command, -1, wide, units);
    stream = _wpopen(wide, L"rb");
    free(wide);
#else
    stream = popen(command, "r");
#endif
    return "";
  }
  if (operation == 3) {
    memcpy(output, held, held_count);
    const size_t count = stream == NULL
      ? 0
      : fread(output + held_count, 1, sizeof(output) - 1 - held_count, stream);
    size_t whole = held_count + count;
    held_count = 0;
    // A character the read cut short waits for the next part.
    size_t tail = 0;
    while (tail < 3 && tail < whole && ((unsigned char)output[whole - 1 - tail] & 0xC0) == 0x80) tail += 1;
    if (count > 0 && tail < whole) {
      const unsigned char lead = (unsigned char)output[whole - 1 - tail];
      const size_t width = lead >= 0xF0 ? 4 : lead >= 0xE0 ? 3 : lead >= 0xC0 ? 2 : 1;
      if (width > tail + 1) {
        held_count = tail + 1;
        whole -= held_count;
        memcpy(held, output + whole, held_count);
      }
    }
    // A String holds only UTF-8, and older headers can hold anything: a byte
    // that isn't part of a character becomes a question mark.
    size_t index = 0;
    while (index < whole) {
      const unsigned char *at = (const unsigned char *)output + index;
      const size_t left = whole - index;
      size_t width = 0;
      if (at[0] >= 0x01 && at[0] < 0x80) width = 1;
      else if (at[0] >= 0xC2 && at[0] < 0xE0) width = 2;
      else if (at[0] >= 0xE0 && at[0] < 0xF0) width = 3;
      else if (at[0] >= 0xF0 && at[0] < 0xF5) width = 4;
      bool valid = width > 0 && width <= left;
      for (size_t next = 1; valid && next < width; next += 1) valid = (at[next] & 0xC0) == 0x80;
      if (valid && width == 3) {
        valid = !(at[0] == 0xE0 && at[1] < 0xA0) && !(at[0] == 0xED && at[1] >= 0xA0);
      } else if (valid && width == 4) {
        valid = !(at[0] == 0xF0 && at[1] < 0x90) && !(at[0] == 0xF4 && at[1] >= 0x90);
      }
      if (!valid) {
        output[index] = '?';
        width = 1;
      }
      index += width;
    }
    output[whole] = 0;
    return output;
  }
  int status = 127;
  if (stream != NULL) {
#if defined(_WIN32)
    status = _pclose(stream);
    // cmd.exe reports a program it cannot find as 9009.
    if (status == 9009) status = 127;
#else
    const int wait_status = pclose(stream);
    status = wait_status != -1 && WIFEXITED(wait_status) ? WEXITSTATUS(wait_status) : 127;
#endif
    stream = NULL;
  }
  snprintf(output, sizeof(output), "%d", status);
  return output;
}

function appendCommand(in text: String): void {
  let index: usize = 0;
  while (index < text.byteLength) {
    programStep(1, text.byteAt(index));
    index = index + 1;
  }
}

// One word of the command line, quoted for the shell that popen uses.
function appendWord(in word: String, windows: boolean): void {
  if (windows) {
    appendCommand("\"");
    let index: usize = 0;
    while (index < word.byteLength) {
      if (word.byteAt(index) == 34) appendCommand("\\");
      programStep(1, word.byteAt(index));
      index = index + 1;
    }
    appendCommand("\"");
    return;
  }
  appendCommand("'");
  let index: usize = 0;
  while (index < word.byteLength) {
    if (word.byteAt(index) == 39) appendCommand("'\\''");
    else programStep(1, word.byteAt(index));
    index = index + 1;
  }
  appendCommand("'");
}

// Starts `program` with nothing on its standard input and its messages in the
// file at `errorPath`. One program runs at a time: read its output to the end,
// then call `finishProgram`.
export function startProgram(
  in program: String,
  in arguments: Array<String>,
  in errorPath: String,
  windows: boolean
): void {
  programStep(0, 0);
  // cmd.exe drops the first and last quote of a line that starts with one.
  if (windows) appendCommand("\"");
  appendWord(program, windows);
  for (const argument of arguments) {
    appendCommand(" ");
    appendWord(argument, windows);
  }
  if (windows) appendCommand(" <NUL 2>");
  else appendCommand(" </dev/null 2>");
  appendWord(errorPath, windows);
  if (windows) appendCommand("\"");
  programStep(2, 0);
}

// The next part of the program's output, or an empty string at its end.
export function programOutput(): String {
  return String.from(programStep(3, 0));
}

export function finishProgram(): i32 {
  const text = String.from(programStep(4, 0));
  let status: i32 = 0;
  let index: usize = 0;
  while (index < text.byteLength) {
    status = status * 10 + i32(text.byteAt(index) - 48);
    index = index + 1;
  }
  return status;
}
