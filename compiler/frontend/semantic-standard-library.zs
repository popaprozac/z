import fs from "std/fs";
import { ExpressionKind, ExpressionTree, Program } from "./parser.zs";
import { directoryName, normalizedModulePath } from "./module-paths.zs";
import {
  ModuleFunctionSignature,
  ModuleResolveError,
  ModuleResolveErrorKind,
  ModuleTypeParameterConstraint,
  codedModuleResolutionError,
} from "./semantic-model.zs";

export struct NativeStandardCallShape {
  name: String;
  signature: ModuleFunctionSignature;
}

function standardSignature(
  parameterModes: Array<String>,
  parameterTypes: Array<String>,
  in returnType: String,
  in errorType: String
): ModuleFunctionSignature {
  return ModuleFunctionSignature({
    asynchronous: false,
    executorAffinity: "",
    threadContract: "",
    typeParameters: Array<String>(),
    typeParameterConstraints: Array<ModuleTypeParameterConstraint>(),
    parameterModes,
    parameterTypes,
    viewParameter: Option<usize>.none,
    invalidatesParameters: Array<usize>(),
    invalidatesLifetimes: Array<String>(),
    returnType: returnType.copyBytes(0, returnType.byteLength),
    errorType: errorType.copyBytes(0, errorType.byteLength),
  });
}

// The module a namespace import names. `import { console } from "std"`
// binds std/console through the std facade, as `import console from
// "std/console"` does.
export function namespaceHeader(
  in program: Program,
  in namespaceName: String
): String {
  for (const declaration of program.imports) {
    if (
      !declaration.selective
      && declaration.moduleName == namespaceName
    ) return declaration.header.copyBytes(
      0,
      declaration.header.byteLength
    );
    if (declaration.selective && declaration.header == "std") {
      for (const binding of declaration.bindings) {
        if (binding.importedName == "console" && binding.localName == namespaceName) return "std/console";
      }
    }
  }
  return "";
}

// `thread` is imported by name (`import { thread } from "std/thread"`).
function threadBinding(
  in program: Program,
  in localName: String
): boolean {
  for (const declaration of program.imports) {
    if (!declaration.selective || declaration.header != "std/thread") continue;
    for (const binding of declaration.bindings) {
      if (binding.importedName == "thread" && binding.localName == localName) return true;
    }
  }
  return false;
}

// Host-loop integration for the main executor: a loop that owns the main
// thread runs its ready work (drainMain) and, on Linux, watches its wake
// descriptor.
function threadCall(
  in memberName: String,
  argumentCount: usize
): Option<NativeStandardCallShape> {
  if (argumentCount != 0) return Option<NativeStandardCallShape>.none;
  if (memberName == "drainMain") {
    return Option.some(NativeStandardCallShape({
      name: "thread.drainMain",
      signature: standardSignature(Array<String>(), Array<String>(), "Option<u64>", ""),
    }));
  }
  if (memberName == "mainWakeDescriptor") {
    return Option.some(NativeStandardCallShape({
      name: "thread.mainWakeDescriptor",
      signature: standardSignature(Array<String>(), Array<String>(), "Option<i32>", ""),
    }));
  }
  return Option<NativeStandardCallShape>.none;
}

function fsCall(in memberName: String): Option<NativeStandardCallShape> {
  let parameterModes = Array<String>();
  let parameterTypes = Array<String>();
  if (memberName == "lock") {
    parameterModes.push("in");
    parameterTypes.push("String");
    return Option.some(NativeStandardCallShape({
      name: "fs.lock",
      signature: standardSignature(
        move parameterModes,
        move parameterTypes,
        "fs.Lock",
        "String"
      ),
    }));
  }
  if (memberName == "readBytes") {
    parameterModes.push("in");
    parameterTypes.push("String");
    return Option.some(NativeStandardCallShape({
      name: "fs.readBytes",
      signature: standardSignature(
        move parameterModes,
        move parameterTypes,
        "Array<u8>",
        "String"
      ),
    }));
  }
  if (memberName == "readText") {
    parameterModes.push("in");
    parameterTypes.push("String");
    return Option.some(NativeStandardCallShape({
      name: "fs.readText",
      signature: standardSignature(
        move parameterModes,
        move parameterTypes,
        "String",
        "String"
      ),
    }));
  }
  if (memberName == "writeText") {
    parameterModes.push("in");
    parameterTypes.push("String");
    parameterModes.push("in");
    parameterTypes.push("String");
    return Option.some(NativeStandardCallShape({
      name: "fs.writeText",
      signature: standardSignature(
        move parameterModes,
        move parameterTypes,
        "void",
        "String"
      ),
    }));
  }
  if (memberName == "writeBytes") {
    parameterModes.push("in");
    parameterTypes.push("String");
    parameterModes.push("in");
    parameterTypes.push("Array<u8>");
    return Option.some(NativeStandardCallShape({
      name: "fs.writeBytes",
      signature: standardSignature(
        move parameterModes,
        move parameterTypes,
        "void",
        "String"
      ),
    }));
  }
  if (memberName == "saveText" || memberName == "saveBytes") {
    parameterModes.push("in");
    parameterTypes.push("String");
    parameterModes.push("in");
    parameterTypes.push(memberName == "saveText" ? "String" : "Array<u8>");
    return Option.some(NativeStandardCallShape({
      name: `fs.${memberName}`,
      signature: standardSignature(
        move parameterModes,
        move parameterTypes,
        "void",
        "String"
      ),
    }));
  }
  if (memberName == "replace") {
    parameterModes.push("in");
    parameterTypes.push("String");
    parameterModes.push("in");
    parameterTypes.push("String");
    return Option.some(NativeStandardCallShape({
      name: "fs.replace",
      signature: standardSignature(
        move parameterModes,
        move parameterTypes,
        "void",
        "String"
      ),
    }));
  }
  if (memberName == "exists") {
    parameterModes.push("in");
    parameterTypes.push("String");
    return Option.some(NativeStandardCallShape({
      name: "fs.exists",
      signature: standardSignature(
        move parameterModes,
        move parameterTypes,
        "boolean",
        ""
      ),
    }));
  }
  if (memberName == "isDirectory") {
    parameterModes.push("in");
    parameterTypes.push("String");
    return Option.some(NativeStandardCallShape({
      name: "fs.isDirectory",
      signature: standardSignature(
        move parameterModes,
        move parameterTypes,
        "boolean",
        ""
      ),
    }));
  }
  if (memberName == "createDirectories") {
    parameterModes.push("in");
    parameterTypes.push("String");
    return Option.some(NativeStandardCallShape({
      name: "fs.createDirectories",
      signature: standardSignature(
        move parameterModes,
        move parameterTypes,
        "void",
        "String"
      ),
    }));
  }
  if (memberName == "list") {
    parameterModes.push("in");
    parameterTypes.push("String");
    return Option.some(NativeStandardCallShape({
      name: "fs.list",
      signature: standardSignature(
        move parameterModes,
        move parameterTypes,
        "Array<String>",
        "String"
      ),
    }));
  }
  if (memberName == "delete") {
    parameterModes.push("in");
    parameterTypes.push("String");
    return Option.some(NativeStandardCallShape({
      name: "fs.delete",
      signature: standardSignature(
        move parameterModes,
        move parameterTypes,
        "boolean",
        "String"
      ),
    }));
  }
  if (memberName == "deleteTree") {
    parameterModes.push("in");
    parameterTypes.push("String");
    return Option.some(NativeStandardCallShape({
      name: "fs.deleteTree",
      signature: standardSignature(
        move parameterModes,
        move parameterTypes,
        "boolean",
        "String"
      ),
    }));
  }
  if (memberName == "realPath") {
    parameterModes.push("in");
    parameterTypes.push("String");
    return Option.some(NativeStandardCallShape({
      name: "fs.realPath",
      signature: standardSignature(
        move parameterModes,
        move parameterTypes,
        "String",
        "String"
      ),
    }));
  }
  return Option<NativeStandardCallShape>.none;
}

function processCall(in memberName: String): Option<NativeStandardCallShape> {
  let parameterModes = Array<String>();
  let parameterTypes = Array<String>();
  if (memberName == "args") {
    return Option.some(NativeStandardCallShape({
      name: "process.args",
      signature: standardSignature(
        move parameterModes,
        move parameterTypes,
        "Array<String>",
        ""
      ),
    }));
  }
  if (memberName == "executablePath") {
    return Option.some(NativeStandardCallShape({
      name: "process.executablePath",
      signature: standardSignature(
        move parameterModes,
        move parameterTypes,
        "String",
        "String"
      ),
    }));
  }
  if (memberName == "environment") {
    parameterModes.push("in");
    parameterTypes.push("String");
    return Option.some(NativeStandardCallShape({
      name: "process.environment",
      signature: standardSignature(
        move parameterModes,
        move parameterTypes,
        "Option<String>",
        "String"
      ),
    }));
  }
  if (memberName == "run") {
    parameterModes.push("in");
    parameterTypes.push("String");
    parameterModes.push("value");
    parameterTypes.push("Slice<String>");
    return Option.some(NativeStandardCallShape({
      name: "process.run",
      signature: standardSignature(
        move parameterModes,
        move parameterTypes,
        "i32",
        "String"
      ),
    }));
  }
  return Option<NativeStandardCallShape>.none;
}

// A std/io stream's method, named `stream.method` (`stdin.read`): the streams
// are not values, so each call names its stream.
function ioCall(in memberName: String): Option<NativeStandardCallShape> {
  if (memberName == "stdin.read") {
    return Option.some(NativeStandardCallShape({
      name: "io.stdin.read",
      signature: standardSignature(Array<String>("inout"), Array<String>("Array<u8>"), "usize", "String"),
    }));
  }
  if (memberName == "stdout.write") {
    return Option.some(NativeStandardCallShape({
      name: "io.stdout.write",
      signature: standardSignature(Array<String>("in"), Array<String>("Array<u8>"), "void", "String"),
    }));
  }
  if (memberName == "stdout.flush") {
    return Option.some(NativeStandardCallShape({
      name: "io.stdout.flush",
      signature: standardSignature(Array<String>(), Array<String>(), "void", "String"),
    }));
  }
  return Option<NativeStandardCallShape>.none;
}

// Each argument is borrowed for the call and keeps its own type, which the
// resolver then checks is a number, a boolean, or a String.
function consoleCall(
  in memberName: String,
  argumentCount: usize
): Option<NativeStandardCallShape> {
  if (
    memberName != "log"
    && memberName != "write"
    && memberName != "error"
    && memberName != "debug"
  ) return Option<NativeStandardCallShape>.none;
  let parameterModes = Array<String>();
  let parameterTypes = Array<String>();
  let typeParameters = Array<String>();
  let argument: usize = 0;
  while (argument < argumentCount) {
    parameterModes.push("in");
    parameterTypes.push(`__z_console_${argument}`);
    typeParameters.push(`__z_console_${argument}`);
    argument = argument + 1;
  }
  let signature = standardSignature(
    move parameterModes,
    move parameterTypes,
    "void",
    ""
  );
  signature.typeParameters = move typeParameters;
  return Option.some(NativeStandardCallShape({
    name: `console.${memberName}`,
    signature: move signature,
  }));
}

function embedCall(
  in memberName: String,
  argumentCount: usize
): Option<NativeStandardCallShape> {
  if (memberName != "bytes" || argumentCount != 1) {
    return Option<NativeStandardCallShape>.none;
  }
  let parameterModes = Array<String>();
  let parameterTypes = Array<String>();
  parameterModes.push("value");
  parameterTypes.push("String");
  return Option.some(NativeStandardCallShape({
    name: "embed.bytes",
    signature: standardSignature(
      move parameterModes,
      move parameterTypes,
      "embed.StaticBytes",
      ""
    ),
  }));
}

export function embeddedFilePath(in modulePath: String, in literal: String): String {
  return normalizedModulePath(`${directoryName(modulePath)}/${literal}`);
}

// `embed.bytes("./file")` takes one string literal naming, relative to the
// module containing the call, a file that exists when the program compiles.
// `children` are the call's children: the callee, then the arguments.
export function requireEmbeddedFile(
  in modulePath: String,
  in tree: ExpressionTree,
  calleeIndex: usize,
  in children: Array<usize>
): void throws ModuleResolveError {
  if (children.length != 2 || tree.nodes[children[1]].kind != ExpressionKind.stringExpression) {
    throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0501", modulePath,
      "embed.bytes expects one compile-time string literal path",
      tree.nodes[calleeIndex].line, tree.nodes[calleeIndex].column, 1);
  }
  const literal = view tree.nodes[children[1]];
  const requested = embeddedFilePath(modulePath, literal.value);
  if (fs.exists(requested) && !fs.isDirectory(requested)) return;
  throw codedModuleResolutionError(ModuleResolveErrorKind.missingModule, "Z0602", modulePath,
    `could not embed file "${literal.value}"`, literal.line, literal.column, literal.value.byteLength + 2);
}

function mathCall(
  in memberName: String,
  in argumentType: String,
  argumentCount: usize
): Option<NativeStandardCallShape> {
  // math.toF32 rounds an f64 to the nearest f32; f32(x) keeps only an exact one.
  if (memberName == "toF32" && argumentCount == 1 && argumentType == "f64") {
    return Option.some(NativeStandardCallShape({
      name: "math.toF32",
      signature: standardSignature(Array<String>("value"), Array<String>("f64"), "f32", ""),
    }));
  }
  if (
    (memberName != "trunc" && memberName != "floor")
    || argumentCount != 1
    || (argumentType != "f32" && argumentType != "f64")
  ) return Option<NativeStandardCallShape>.none;
  let parameterModes = Array<String>();
  let parameterTypes = Array<String>();
  parameterModes.push("value");
  parameterTypes.push(argumentType.copyBytes(0, argumentType.byteLength));
  return Option.some(NativeStandardCallShape({
    name: `math.${memberName}.${argumentType}`,
    signature: standardSignature(
      move parameterModes,
      move parameterTypes,
      argumentType,
      ""
    ),
  }));
}

// `sleep(milliseconds)` and `await delay(milliseconds)`, called by the names
// std/time exports them under.
export function timeCall(in exportedName: String): NativeStandardCallShape {
  let signature = standardSignature(Array<String>("value"), Array<String>("u64"), "void", "");
  signature.asynchronous = exportedName == "delay";
  return NativeStandardCallShape({ name: copy exportedName, signature });
}

export function nativeStandardCall(
  in program: Program,
  in namespaceName: String,
  in memberName: String,
  argumentCount: usize,
  in argumentType: String
): Option<NativeStandardCallShape> {
  if (namespaceName == "String" && memberName == "fromBytes") {
    return Option.some(NativeStandardCallShape({
      name: "String.fromBytes",
      signature: standardSignature(Array<String>("value"), Array<String>("Slice<u8>"),
        "String", "__z_std_text_Utf8Error"),
    }));
  }
  const header = namespaceHeader(program, namespaceName);
  if (header == "std/fs") return fsCall(memberName);
  if (header == "std/process") return processCall(memberName);
  if (header == "std/embed") return embedCall(memberName, argumentCount);
  if (header == "std/math") {
    return mathCall(memberName, argumentType, argumentCount);
  }
  if (header == "std/console") return consoleCall(memberName, argumentCount);
  if (header == "std/io") return ioCall(memberName);
  if (threadBinding(program, namespaceName)) return threadCall(memberName, argumentCount);
  return Option<NativeStandardCallShape>.none;
}
