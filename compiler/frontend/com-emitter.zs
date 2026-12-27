// The C that calls COM objects: through the object's table of functions, with
// COM's own reference counting, its text, and its status codes.

import { LoweredForeignFunction } from "./lowering-ir.zs";
import { TextBuffer } from "std/text";

// What an interface's release, share and calls need. The macros work on every
// interface, whose table each has these two functions.
export function appendComLifecycle(inout output: TextBuffer): void {
  output.append(`#define z_com_release(object) (object)->lpVtbl->Release(object)
#define z_com_share(object) (object)->lpVtbl->AddRef(object)

`);
}

// Asking an object for another interface. The answer may be another pointer
// and comes with a reference, so `slot` keeps both until its block ends.
export function appendComQuery(inout output: TextBuffer, in storage: String, in identity: String): void {
  output.append(`static inline __attribute__((unused)) void Z_${storage}_drop(${storage} *slot) {
  if (*slot != NULL) (void)z_com_release(*slot);
  *slot = NULL;
}

static inline __attribute__((unused)) bool Z_${storage}_query(${storage} *slot, ${storage} object) {
  void *found = NULL;
  if (object != NULL && object->lpVtbl->QueryInterface(object, &${identity}, &found) < 0) found = NULL;
  Z_${storage}_drop(slot);
  *slot = (${storage})found;
  return found != NULL;
}

static inline __attribute__((unused)) bool Z_${storage}_is(${storage} object) {
  ${storage} slot = NULL;
  const bool found = Z_${storage}_query(&slot, object);
  Z_${storage}_drop(&slot);
  return found;
}

// The object moves as the interface it answered with.
static inline __attribute__((unused)) ${storage} Z_${storage}_take(${storage} *slot, ${storage} object) {
  ${storage} taken = *slot;
  *slot = NULL;
  (void)z_com_release(object);
  return taken;
}

`);
}

// Text to and from UTF-16, or UTF-32 where that is what wchar_t holds. Half a
// surrogate pair becomes U+FFFD, for a String holds only whole characters.
export function appendComText(inout output: TextBuffer): void {
  output.append(`static __attribute__((unused)) wchar_t *z_com_wide(const char *text) {
  const size_t length = strlen(text);
  wchar_t *wide = (wchar_t *)malloc((length + 1) * sizeof(wchar_t));
  if (wide == NULL) abort();
  size_t count = 0;
  size_t index = 0;
  while (index < length) {
    const unsigned char first = (unsigned char)text[index];
    const size_t size = first < 0x80u ? 1 : first < 0xE0u ? 2 : first < 0xF0u ? 3 : 4;
    uint32_t point = size == 1 ? first : first & (0x7Fu >> size);
    for (size_t next = 1; next < size && index + next < length; next++) {
      point = (point << 6) | ((unsigned char)text[index + next] & 0x3Fu);
    }
    index += size;
    if (sizeof(wchar_t) == 2 && point > 0xFFFFu) {
      wide[count++] = (wchar_t)(0xD800u + ((point - 0x10000u) >> 10));
      wide[count++] = (wchar_t)(0xDC00u + ((point - 0x10000u) & 0x3FFu));
    } else {
      wide[count++] = (wchar_t)point;
    }
  }
  wide[count] = 0;
  return wide;
}

static __attribute__((unused)) Z_String z_com_string(const wchar_t *wide) {
  Z_String result = { NULL, 0, 0 };
  for (size_t index = 0; wide[index] != 0; index++) {
    uint32_t point = sizeof(wchar_t) == 2 ? (uint32_t)wide[index] & 0xFFFFu : (uint32_t)wide[index];
    if (sizeof(wchar_t) == 2 && point >= 0xD800u && point < 0xDC00u) {
      const uint32_t low = (uint32_t)wide[index + 1] & 0xFFFFu;
      if (low >= 0xDC00u && low < 0xE000u) {
        point = 0x10000u + ((point - 0xD800u) << 10) + (low - 0xDC00u);
        index++;
      }
    }
    if ((point >= 0xD800u && point < 0xE000u) || point > 0x10FFFFu) point = 0xFFFDu;
    char bytes[4];
    size_t size = 0;
    if (point < 0x80u) {
      bytes[size++] = (char)point;
    } else if (point < 0x800u) {
      bytes[size++] = (char)(0xC0u | (point >> 6));
      bytes[size++] = (char)(0x80u | (point & 0x3Fu));
    } else if (point < 0x10000u) {
      bytes[size++] = (char)(0xE0u | (point >> 12));
      bytes[size++] = (char)(0x80u | ((point >> 6) & 0x3Fu));
      bytes[size++] = (char)(0x80u | (point & 0x3Fu));
    } else {
      bytes[size++] = (char)(0xF0u | (point >> 18));
      bytes[size++] = (char)(0x80u | ((point >> 12) & 0x3Fu));
      bytes[size++] = (char)(0x80u | ((point >> 6) & 0x3Fu));
      bytes[size++] = (char)(0x80u | (point & 0x3Fu));
    }
    z_string_append_bytes(&result, bytes, size);
  }
  return result;
}

`);
}

export function comCallsUseText(in functions: Array<LoweredForeignFunction>): boolean {
  for (const function_ of functions) {
    if (function_.comCall.result == "text") return true;
    for (const kind of function_.comCall.arguments) {
      if (kind == "text") return true;
    }
  }
  return false;
}

// One call, as a function of the values Z passes. `returned` is its C return
// type; one that can fail returns the Result struct named by `resultType`.
export function appendComFunction(
  inout output: TextBuffer,
  in foreign: LoweredForeignFunction,
  in returned: String,
  in parameterTypes: Array<String>
): void {
  const call = view foreign.comCall;
  const method = call.slot.byteLength > 0;
  output.append(`static __attribute__((unused)) ${returned} ${foreign.wrapperName}(`);
  let index: usize = 0;
  while (index < parameterTypes.length) {
    if (index > 0) output.append(", ");
    output.append(`${parameterTypes[index]} parameter_${index}`);
    index = index + 1;
  }
  if (parameterTypes.length == 0) output.append("void");
  output.append(") {\n");
  const first: usize = method ? 1 : 0;
  let hasText = false;
  index = 0;
  while (index < call.arguments.length) {
    if (call.arguments[index] == "text") {
      hasText = true;
      output.append(`  wchar_t *text_${index + first} = z_com_wide(parameter_${index + first});\n`);
    }
    index = index + 1;
  }
  const outputs = call.status && call.result.byteLength > 0;
  if (outputs) output.append(`  ${call.resultType} result;\n  memset(&result, 0, sizeof(result));\n`);
  output.append("  ");
  const holdsReturn = call.status || (hasText && call.result.byteLength > 0);
  if (call.status) output.append("const HRESULT status = ");
  else if (holdsReturn) output.append(`const ${returned} returned = `);
  else if (call.result.byteLength > 0) output.append("return ");
  if (method) output.append(`parameter_0->lpVtbl->${call.slot}(parameter_0`);
  else output.append(`${foreign.nativeName}(`);
  index = 0;
  while (index < call.arguments.length) {
    if (index + first > 0) output.append(", ");
    output.append(call.arguments[index] == "text" ? "text_" : "parameter_");
    output.append(`${index + first}`);
    index = index + 1;
  }
  if (outputs) output.append(index + first > 0 ? ", &result" : "&result");
  output.append(")");
  if (!call.status && call.result == "boolean") output.append(" != 0");
  output.append(";\n");
  index = 0;
  while (index < call.arguments.length) {
    if (call.arguments[index] == "text") output.append(`  free(text_${index + first});\n`);
    index = index + 1;
  }
  if (!call.status) {
    if (holdsReturn) output.append("  return returned;\n");
    output.append("}\n\n");
    return;
  }
  const failure = `return (${returned}){ .tag = ${returned}Tag_failure, .payload = { .failure = `;
  output.append(`  if (status < 0) ${failure}status } };\n`);
  if (!outputs) {
    output.append(`  return (${returned}){ .tag = ${returned}Tag_success };\n}\n\n`);
    return;
  }
  // The call succeeded and gave nothing: E_POINTER, so no caller holds null.
  if (call.result == "text" || call.result == "object") {
    output.append(`  if (result == NULL) ${failure}(HRESULT)0x80004003u } };\n`);
  }
  if (call.result == "text") output.append("  Z_String text = z_com_string(result);\n  CoTaskMemFree(result);\n");
  output.append(`  return (${returned}){ .tag = ${returned}Tag_success, .payload = { .success = `);
  if (call.result == "text") output.append("text");
  else output.append(call.result == "boolean" ? "result != 0" : "result");
  output.append(" } };\n}\n\n");
}
