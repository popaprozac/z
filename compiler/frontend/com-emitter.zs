// The C that calls COM objects: through the object's table of functions, with
// COM's own reference counting, its text, and its status codes.

import { LoweredForeignFunction } from "./lowering-ir.zs";
import { ModuleComHandler, comHandlerMayBeNull, isCountedText } from "./semantic-model.zs";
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
  output.append(`static __attribute__((unused)) wchar_t *z_com_wide_counted(const char *text, size_t length, size_t *counted) {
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
  *counted = count;
  return wide;
}

static __attribute__((unused)) wchar_t *z_com_wide(const char *text) {
  size_t counted = 0;
  return z_com_wide_counted(text, strlen(text), &counted);
}

static __attribute__((unused)) Z_String z_com_string_counted(const wchar_t *wide, size_t length) {
  Z_String result = { NULL, 0, 0 };
  for (size_t index = 0; index < length; index++) {
    uint32_t point = sizeof(wchar_t) == 2 ? (uint32_t)wide[index] & 0xFFFFu : (uint32_t)wide[index];
    if (sizeof(wchar_t) == 2 && point >= 0xD800u && point < 0xDC00u && index + 1 < length) {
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

static __attribute__((unused)) Z_String z_com_string(const wchar_t *wide) {
  size_t length = 0;
  while (wide[length] != 0) length++;
  return z_com_string_counted(wide, length);
}

static __attribute__((unused)) Z_String z_com_measured(const char *text) {
  return (Z_String){ (char *)(uintptr_t)text, strlen(text), 0 };
}

`);
}

// The header declares these functions, or names others so with a macro: only a
// call by the plain name reaches both.
export function appendComHString(inout output: TextBuffer): void {
  output.append(`static __attribute__((unused)) HSTRING z_com_hstring(Z_String text) {
  size_t length = 0;
  wchar_t *wide = z_com_wide_counted(text.data, text.length, &length);
  HSTRING made = NULL;
  if (length > UINT32_MAX || WindowsCreateString(wide, (uint32_t)length, &made) < 0) abort();
  free(wide);
  return made;
}

static __attribute__((unused)) void z_com_hstring_drop(HSTRING text) {
  (void)WindowsDeleteString(text);
}

static __attribute__((unused)) Z_String z_com_hstring_text(HSTRING text) {
  uint32_t length = 0;
  const wchar_t *wide = WindowsGetStringRawBuffer(text, &length);
  return z_com_string_counted(wide, length);
}

`);
}

export function appendComBstr(inout output: TextBuffer): void {
  output.append(`static __attribute__((unused)) BSTR z_com_bstr(Z_String text) {
  size_t length = 0;
  wchar_t *wide = z_com_wide_counted(text.data, text.length, &length);
  BSTR made = length > UINT32_MAX ? NULL : SysAllocStringLen(wide, (uint32_t)length);
  if (made == NULL) abort();
  free(wide);
  return made;
}

static __attribute__((unused)) void z_com_bstr_drop(BSTR text) {
  SysFreeString(text);
}

static __attribute__((unused)) Z_String z_com_bstr_text(BSTR text) {
  return z_com_string_counted(text, text == NULL ? 0 : SysStringLen(text));
}

`);
}

// Whether any call passes a text of this kind, either way.
export function comCallsPassText(in functions: Array<LoweredForeignFunction>, in kind: String): boolean {
  for (const function_ of functions) {
    if (function_.comCall.result == kind) return true;
    for (const filled of function_.comCall.outputs) {
      if (filled.kind == kind) return true;
    }
    for (const passed of function_.comCall.arguments) {
      if (passed == kind) return true;
    }
    for (const handler of function_.comCall.handlers) {
      for (const parameter of handler.parameters) {
        if (parameterKind(parameter) == kind) return true;
      }
    }
  }
  return false;
}

export function comCallsUseText(in functions: Array<LoweredForeignFunction>): boolean {
  if (comCallsPassText(functions, "text") || comCallsPassText(functions, "hstring")) return true;
  if (comCallsPassText(functions, "bstr")) return true;
  for (const function_ of functions) {
    for (const argument of function_.arguments) {
      if (argument.kind == "wideText") return true;
    }
  }
  return false;
}

export function comCallsUseHandlers(in functions: Array<LoweredForeignFunction>): boolean {
  for (const function_ of functions) {
    if (function_.comCall.handlers.length > 0) return true;
  }
  return false;
}

// The two halves of a handler's `kind:C type`.
function kindEnd(in parameter: String): usize {
  let index: usize = 0;
  while (index < parameter.byteLength && parameter.byteAt(index) != 58) {
    index = index + 1;
  }
  return index;
}

function parameterKind(in parameter: String): String {
  return parameter.copyBytes(0, kindEnd(parameter));
}

// `closure` is the C type of the closure's value.
export function comHandlerName(in handler: ModuleComHandler, in closure: String): String {
  return `${closure}_as_${handler.interfaceName}`;
}

// The object that C holds in place of a closure. The last owner's Release drops
// the closure. A call takes a reference of its own, for a closure may remove
// itself. Only the thread that gave the closure may call or drop it.
// Every COM object answers to IUnknown, whose id is written out: a header may
// leave IID_IUnknown out.
export function appendComHandler(
  inout output: TextBuffer,
  in handler: ModuleComHandler,
  in closure: String,
  in returned: String,
  in entry: String
): void {
  const name = comHandlerName(handler, closure);
  const object = view handler.interfaceName;
  output.append(`typedef struct ${name} {
  ${object} object;
  uint32_t owners;
  uint64_t thread;
  const char *method;
  ${closure} closure;
} ${name};

static __attribute__((unused)) void ${name}_here(const ${name} *self, const char *use) {
  if (self->thread == z_this_thread()) return;
  fprintf(stderr, "Z runtime error: the closure given to %s was %s on another thread than the one that gave it\\n", self->method, use);
  abort();
}

static __attribute__((unused)) HRESULT ${name}_query(${object} *object, const IID *asked, void **answer) {
  if (answer == NULL) return (HRESULT)0x80004003u;
  static const IID unknown = { 0, 0, 0, { 0xC0, 0, 0, 0, 0, 0, 0, 0x46 } };
  const bool known = memcmp(asked, &unknown, sizeof(*asked)) == 0`);
  if (handler.identity.byteLength > 0) output.append(` || memcmp(asked, &${handler.identity}, sizeof(*asked)) == 0`);
  output.append(`;
  *answer = known ? object : NULL;
  if (!known) return (HRESULT)0x80004002u;
  (void)z_com_share(object);
  return 0;
}

static __attribute__((unused)) ULONG ${name}_share(${object} *object) {
  return (ULONG)__atomic_add_fetch(&((${name} *)(void *)object)->owners, 1, __ATOMIC_RELAXED);
}

static __attribute__((unused)) ULONG ${name}_release(${object} *object) {
  ${name} *self = (${name} *)(void *)object;
  const uint32_t owners = __atomic_sub_fetch(&self->owners, 1, __ATOMIC_ACQ_REL);
  if (owners > 0) return (ULONG)owners;
  ${name}_here(self, "released");
  ${closure}_deinit(&self->closure);
  free(self);
  return 0;
}

static __attribute__((unused)) HRESULT ${name}_invoke(${object} *object`);
  let index: usize = 0;
  while (index < handler.parameters.length) {
    const parameter = view handler.parameters[index];
    output.append(`, ${parameter.copyBytes(kindEnd(parameter) + 1, parameter.byteLength)} argument_${index}`);
    index = index + 1;
  }
  output.append(`) {
  ${name} *self = (${name} *)(void *)object;
  ${entry}${name}_here(self, "called");
`);
  index = 0;
  while (index < handler.parameters.length) {
    if (parameterKind(handler.parameters[index]) == "object") {
      output.append(`  if (argument_${index} == NULL) {
    fprintf(stderr, "Z runtime error: the closure given to %s was called without its argument ${index + 1}\\n", self->method);
    abort();
  }
`);
    }
    index = index + 1;
  }
  output.append(`  (void)z_com_share(object);
  const ${returned} result = ${closure}_call(self->closure`);
  index = 0;
  while (index < handler.parameters.length) {
    const kind = parameterKind(handler.parameters[index]);
    if (kind == "text") output.append(`, z_com_string(argument_${index} == NULL ? L"" : argument_${index})`);
    else if (isCountedText(kind)) output.append(`, z_com_${kind}_text(argument_${index})`);
    else if (kind == "boolean") output.append(`, argument_${index} != 0`);
    else output.append(`, argument_${index}`);
    index = index + 1;
  }
  output.append(`);
  (void)z_com_release(object);
  return result.tag == ${returned}Tag_failure ? result.payload.failure : 0;
}

static __typeof__(*((${object} *)NULL)->lpVtbl) ${name}_table = {
  .QueryInterface = ${name}_query,
  .AddRef = ${name}_share,
  .Release = ${name}_release,
  .Invoke = ${name}_invoke,
};

static __attribute__((unused)) ${object} *${name}_new(${closure} closure, const char *method) {
  ${name} *self = (${name} *)malloc(sizeof(*self));
  if (self == NULL) abort();
  *self = (${name}){ { &${name}_table }, 1, z_this_thread(), method, closure };
  return &self->object;
}

`);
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
    const filled = foreign.parameterModes[index] == "out";
    const place = index + call.arguments.length;
    const whole = place >= parameterTypes.length
      && isCountedText(call.arguments[place - parameterTypes.length]);
    const lent = place >= parameterTypes.length
      && call.arguments[place - parameterTypes.length] == "address";
    if (whole) output.append(`Z_String parameter_${index}`);
    else if (lent) output.append(`const ${parameterTypes[index]} *parameter_${index}`);
    else output.append(filled ? `${parameterTypes[index]} *parameter_${index}` : `${parameterTypes[index]} parameter_${index}`);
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
    if (isCountedText(call.arguments[index])) {
      hasText = true;
      const place = index + first;
      const type = call.arguments[index] == "hstring" ? "HSTRING" : "BSTR";
      output.append(`  ${type} text_${place} = z_com_${call.arguments[index]}(parameter_${place});\n`);
    }
    if (call.arguments[index] == "null") output.append(`  (void)parameter_${index + first};\n`);
    index = index + 1;
  }
  for (const filled of call.outputs) {
    const place = filled.argument + first;
    output.append(`  ${filled.nativeType} output_${place};\n  memset(&output_${place}, 0, sizeof(output_${place}));\n`);
  }
  for (const handler of call.handlers) {
    const place = handler.argument + first;
    const made = comHandlerName(handler, parameterTypes[place]);
    output.append(`  ${handler.interfaceName} *handler_${place} = `);
    if (handler.nullable) output.append(`parameter_${place}.call == NULL ? NULL : `);
    output.append(`${made}_new(parameter_${place}, "${foreign.nativeName}");\n`);
  }
  const outputs = call.status && call.result.byteLength > 0;
  if (outputs) output.append(`  ${call.resultType} result;\n  memset(&result, 0, sizeof(result));\n`);
  output.append("  ");
  const finishes = hasText || call.handlers.length > 0 || call.outputs.length > 0;
  const holdsReturn = call.status || (finishes && call.result.byteLength > 0);
  if (call.status) output.append("const HRESULT status = ");
  else if (holdsReturn) output.append(`const ${returned} returned = `);
  else if (call.result.byteLength > 0) output.append("return ");
  if (method) output.append(`parameter_0->lpVtbl->${call.slot}(parameter_0`);
  else output.append(`${foreign.nativeName}(`);
  index = 0;
  while (index < call.arguments.length) {
    if (index + first > 0) output.append(", ");
    const kind = view call.arguments[index];
    if (kind == "null") output.append("NULL");
    else if (kind == "text" || isCountedText(kind)) output.append(`text_${index + first}`);
    else if (kind == "handler") output.append(`handler_${index + first}`);
    else output.append(kind == "output" ? `&output_${index + first}` : `parameter_${index + first}`);
    index = index + 1;
  }
  if (outputs) {
    if (index + first > 0) output.append(", ");
    if (call.asks) output.append(`&${call.identity}, `);
    output.append("&result");
  }
  output.append(")");
  if (!call.status && call.result == "boolean") output.append(" != 0");
  output.append(";\n");
  index = 0;
  while (index < call.arguments.length) {
    if (call.arguments[index] == "text") output.append(`  free(text_${index + first});\n`);
    if (isCountedText(call.arguments[index])) {
      output.append(`  z_com_${call.arguments[index]}_drop(text_${index + first});\n`);
    }
    if (call.arguments[index] == "handler") {
      output.append(comHandlerMayBeNull(call, index) ? `  if (handler_${index + first} != NULL) ` : "  ");
      output.append(`(void)z_com_release(handler_${index + first});\n`);
    }
    index = index + 1;
  }
  // Z's variable is filled even when the call failed: a missing text is empty.
  for (const filled of call.outputs) {
    const place = filled.argument + first;
    output.append(`  *parameter_${place} = `);
    if (filled.kind == "text") {
      output.append(`z_com_string(output_${place} == NULL ? L"" : output_${place});\n  CoTaskMemFree(output_${place});\n`);
    } else if (isCountedText(filled.kind)) {
      output.append(`z_com_${filled.kind}_text(output_${place});\n  z_com_${filled.kind}_drop(output_${place});\n`);
    } else output.append(filled.kind == "boolean" ? `output_${place} != 0;\n` : `output_${place};\n`);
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
  const counted = isCountedText(call.result);
  if (call.result == "text") output.append("  Z_String text = z_com_string(result);\n  CoTaskMemFree(result);\n");
  if (counted) output.append(`  Z_String text = z_com_${call.result}_text(result);\n  z_com_${call.result}_drop(result);\n`);
  output.append(`  return (${returned}){ .tag = ${returned}Tag_success, .payload = { .success = `);
  if (counted || call.result == "text") output.append("text");
  else output.append(call.result == "boolean" ? "result != 0" : "result");
  output.append(" } };\n}\n\n");
}
