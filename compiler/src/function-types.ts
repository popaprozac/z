export type FunctionTypeParameter = {
  readonly name: string;
  readonly mode: "value" | "in" | "inout" | "out";
  readonly type: string;
};

export type FunctionType = {
  readonly parameters: readonly FunctionTypeParameter[];
  readonly returnType: string;
  readonly errorType: string | null;
  /**
   * Where an owned callable environment may be invoked. `any` is a stronger
   * contract than the ordinary executor-local default and therefore affects
   * source compatibility without changing the native call ABI.
   */
  readonly thread: "local" | "main" | "any";
  /** Calling this value starts structured async work and therefore requires `await` or `task`. */
  readonly async: boolean;
};

const prefix = "__z_function:";

export function functionTypeName(
  parameters: readonly FunctionTypeParameter[],
  returnType: string,
  errorType: string | null = null,
  thread: FunctionType["thread"] = "local",
  asynchronous = false,
): string {
  return `${prefix}${encodeURIComponent(JSON.stringify({
    parameters,
    returnType,
    errorType,
    thread,
    async: asynchronous,
  }))}`;
}

export function parseFunctionType(name: string): FunctionType | null {
  if (!name.startsWith(prefix)) return null;
  try {
    const parsed = JSON.parse(decodeURIComponent(name.slice(prefix.length))) as FunctionType;
    if (
      !Array.isArray(parsed.parameters)
      || typeof parsed.returnType !== "string"
      || (parsed.errorType !== undefined && parsed.errorType !== null && typeof parsed.errorType !== "string")
    ) return null;
    if (parsed.parameters.some((parameter) => (
      typeof parameter.name !== "string"
      || !["value", "in", "inout", "out"].includes(parameter.mode)
      || typeof parameter.type !== "string"
    ))) return null;
    if (
      parsed.thread !== undefined
      && parsed.thread !== "local"
      && parsed.thread !== "main"
      && parsed.thread !== "any"
    ) return null;
    if (parsed.async !== undefined && typeof parsed.async !== "boolean") return null;
    return {
      ...parsed,
      errorType: parsed.errorType ?? null,
      thread: parsed.thread ?? "local",
      async: parsed.async ?? false,
    };
  } catch {
    return null;
  }
}

export function functionTypesCompatible(left: FunctionType, right: FunctionType): boolean {
  return left.returnType === right.returnType
    && left.errorType === right.errorType
    && left.async === right.async
    // The left side is the required type. An arbitrary-thread callable may
    // satisfy either a local or main-only destination. A main-only callable
    // remains distinct from an executor-local value so its placement proof
    // cannot be erased by storage or parameter passing.
    && (
      left.thread === right.thread
      || right.thread === "any"
    )
    && left.parameters.length === right.parameters.length
    && left.parameters.every((parameter, index) => (
      parameter.mode === right.parameters[index].mode
      && parameter.type === right.parameters[index].type
    ));
}

export function transformFunctionType(
  name: string,
  transform: (type: string) => string,
): string {
  const functionType = parseFunctionType(name);
  if (!functionType) return name;
  return functionTypeName(
    functionType.parameters.map((parameter) => ({ ...parameter, type: transform(parameter.type) })),
    transform(functionType.returnType),
    functionType.errorType ? transform(functionType.errorType) : null,
    functionType.thread,
    functionType.async,
  );
}

// `threadInFront` writes the editor's `@thread(main) () => void` spelling;
// diagnostics keep the `on thread.main` suffix.
export function displayFunctionType(
  name: string,
  display: (type: string) => string = (type) => type,
  threadInFront = false,
): string | null {
  const functionType = parseFunctionType(name);
  if (!functionType) return null;
  const parameters = functionType.parameters.map((parameter) => {
    const capability = parameter.mode === "value" ? "" : `${parameter.mode} `;
    return `${capability}${parameter.name}: ${display(parameter.type)}`;
  });
  const throws = functionType.errorType ? ` throws ${display(functionType.errorType)}` : "";
  const thread = functionType.thread === "local" ? "" : ` on thread.${functionType.thread}`;
  const asynchronous = functionType.async ? "async " : "";
  if (threadInFront) {
    const attribute = thread ? `@thread(${functionType.thread}) ` : "";
    return `${attribute}${asynchronous}(${parameters.join(", ")}) => ${display(functionType.returnType)}${throws}`;
  }
  return `${asynchronous}(${parameters.join(", ")}) => ${display(functionType.returnType)}${throws}${thread}`;
}

// A type as source spells it. A canonical function type keeps its thread as a
// ` on thread.main` suffix; source writes `@thread(main)` in front of the
// function type it ends, whether the whole type or a nested one.
export function threadAttributedTypeSpelling(typeName: string): string {
  let text = typeName;
  for (let at = text.indexOf(" on thread."); at >= 0; at = text.indexOf(" on thread.")) {
    const threadStart = at + " on thread.".length;
    let threadEnd = threadStart;
    while (threadEnd < text.length && /[A-Za-z]/.test(text[threadEnd])) threadEnd += 1;
    // Back to the start of its function type: an unmatched `(`, `<`, or `[`,
    // or a `,`, `:`, or `|` outside brackets. The `>` of `=>` closes nothing.
    let start = at;
    let depth = 0;
    while (start > 0) {
      const character = text[start - 1];
      if (character === ")" || character === "]" || (character === ">" && text[start - 2] !== "=")) {
        depth += 1;
      } else if (character === "(" || character === "[" || character === "<") {
        if (depth === 0) break;
        depth -= 1;
      } else if (depth === 0 && (character === "," || character === ":" || character === "|")) {
        break;
      }
      start -= 1;
    }
    while (start < at && text[start] === " ") start += 1;
    text = `${text.slice(0, start)}@thread(${text.slice(threadStart, threadEnd)}) ${text.slice(start, at)}${text.slice(threadEnd)}`;
  }
  return text;
}

export function functionTypeAbiKey(functionType: FunctionType): string {
  return JSON.stringify({
    parameters: functionType.parameters.map((parameter) => ({ mode: parameter.mode, type: parameter.type })),
    returnType: functionType.returnType,
    errorType: functionType.errorType,
    // Keep the established synchronous ABI key stable while making async
    // callable start functions a distinct native shape.
    async: functionType.async || undefined,
  });
}
