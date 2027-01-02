import { Set } from "std/collections";
import { TextBuffer } from "std/text";
import {
  ExpressionKind,
  ExpressionSyntax,
  ExpressionTree,
  Parameter,
  Program,
  StatementArena,
  StatementKind,
} from "./parser.zs";
import {
  ModuleCallResolution,
  ModuleFunctionSignature,
  ModuleGraph,
  ResolvedModule,
  ModuleMethodSignature,
  ModuleResolveError,
  ModuleStructLiteralResolution,
  ModuleSymbol,
  ModuleTypeSignature,
} from "./semantic-model.zs";
import { ParsedModule, moduleSymbolKindName } from "./module-symbols.zs";
import { overloadMethodName } from "./semantic-overloads.zs";
import { threadAttributedTypeSpelling } from "./semantic-type-shapes.zs";

function appendHexByte(inout output: TextBuffer, byte: u8): void {
  const high = byte / 16;
  const low = byte % 16;
  if (high < 10) output.appendAscii(48 + high);
  else output.appendAscii(87 + high);
  if (low < 10) output.appendAscii(48 + low);
  else output.appendAscii(87 + low);
}

function appendQuoted(inout output: TextBuffer, in value: String): void {
  output.appendAscii(34);
  let segmentStart: usize = 0;
  let offset: usize = 0;
  while (offset < value.byteLength) {
    const byte = value.byteAt(offset);
    if (byte >= 32 && byte != 34 && byte != 92) {
      offset = offset + 1;
      continue;
    }
    output.appendBytes(value, segmentStart, offset);
    if (byte == 34) output.append("\\\"");
    else if (byte == 92) output.append("\\\\");
    else if (byte == 8) output.append("\\b");
    else if (byte == 9) output.append("\\t");
    else if (byte == 10) output.append("\\n");
    else if (byte == 12) output.append("\\f");
    else if (byte == 13) output.append("\\r");
    else {
      output.append("\\u00");
      appendHexByte(inout output, byte);
    }
    offset = offset + 1;
    segmentStart = offset;
  }
  const valueLength = value.byteLength;
  output.appendBytes(value, segmentStart, valueLength);
  output.appendAscii(34);
}

function appendBoolean(inout output: TextBuffer, value: boolean): void {
  output.append(value ? "true" : "false");
}

function appendNullableString(inout output: TextBuffer, in value: String): void {
  if (value.byteLength == 0) output.append("null");
  else appendQuoted(inout output, in value);
}

function appendStringArray(
  inout output: TextBuffer,
  in values: Array<String>
): void {
  output.append("[");
  let index: usize = 0;
  while (index < values.length) {
    if (index > 0) output.append(",");
    appendQuoted(inout output, values[index]);
    index = index + 1;
  }
  output.append("]");
}

// Types as source spells them: a thread fact as `@thread(main)` in front of its
// function type, never the canonical ` on thread.main` suffix.
function appendTypeName(inout output: TextBuffer, in typeName: String): void {
  const spelled = threadAttributedTypeSpelling(typeName);
  appendQuoted(inout output, spelled);
}

function appendNullableTypeName(inout output: TextBuffer, in typeName: String): void {
  if (typeName.byteLength == 0) output.append("null");
  else appendTypeName(inout output, typeName);
}

function appendTypeNameArray(inout output: TextBuffer, in typeNames: Array<String>): void {
  output.append("[");
  let index: usize = 0;
  while (index < typeNames.length) {
    if (index > 0) output.append(",");
    appendTypeName(inout output, typeNames[index]);
    index = index + 1;
  }
  output.append("]");
}

function appendConstraints(
  inout output: TextBuffer,
  in signature: ModuleFunctionSignature
): void {
  output.append("[");
  let index: usize = 0;
  while (index < signature.typeParameterConstraints.length) {
    if (index > 0) output.append(",");
    const constraint = view signature.typeParameterConstraints[index];
    output.append("{\"parameter\":");
    appendQuoted(inout output, constraint.parameter);
    output.append(",\"traitName\":");
    appendQuoted(inout output, constraint.traitName);
    output.append("}");
    index = index + 1;
  }
  output.append("]");
}

function appendFunctionSignature(
  inout output: TextBuffer,
  in signature: ModuleFunctionSignature
): void {
  output.append("{\"asynchronous\":");
  appendBoolean(inout output, signature.asynchronous);
  output.append(",\"executorAffinity\":");
  appendNullableString(inout output, signature.executorAffinity);
  output.append(",\"threadContract\":");
  appendNullableString(inout output, signature.threadContract);
  output.append(",\"returnType\":");
  appendTypeName(inout output, signature.returnType);
  output.append(",\"errorType\":");
  appendNullableTypeName(inout output, signature.errorType);
  output.append(",\"typeParameters\":");
  appendStringArray(inout output, signature.typeParameters);
  output.append(",\"typeParameterConstraints\":");
  appendConstraints(inout output, signature);
  output.append(",\"parameterNames\":");
  appendStringArray(inout output, signature.parameterNames);
  output.append(",\"parameterModes\":");
  appendStringArray(inout output, signature.parameterModes);
  output.append(",\"parameterTypes\":");
  appendTypeNameArray(inout output, signature.parameterTypes);
  output.append("}");
}

function appendTypeConstraints(
  inout output: TextBuffer,
  in signature: ModuleTypeSignature
): void {
  output.append("[");
  let index: usize = 0;
  while (index < signature.typeParameterConstraints.length) {
    if (index > 0) output.append(",");
    const constraint = view signature.typeParameterConstraints[index];
    output.append("{\"parameter\":");
    appendQuoted(inout output, constraint.parameter);
    output.append(",\"traitName\":");
    appendQuoted(inout output, constraint.traitName);
    output.append("}");
    index = index + 1;
  }
  output.append("]");
}

function appendTypeSignature(
  inout output: TextBuffer,
  in signature: ModuleTypeSignature
): void {
  output.append("{\"nativeCName\":");
  appendQuoted(inout output, signature.nativeCName);
  output.append(",\"nativeCUnderlyingType\":");
  appendQuoted(inout output, signature.nativeCUnderlyingType);
  output.append(",\"typeParameters\":");
  appendStringArray(inout output, signature.typeParameters);
  output.append(",\"typeParameterConstraints\":");
  appendTypeConstraints(inout output, signature);
  output.append(",\"executorAffinity\":");
  appendNullableString(inout output, signature.executorAffinity);
  output.append(",\"implementedTraits\":");
  appendStringArray(inout output, signature.implementedTraits);
  output.append(",\"fields\":[");
  let fieldIndex: usize = 0;
  let emittedFields: usize = 0;
  while (fieldIndex < signature.fields.length) {
    const field = view signature.fields[fieldIndex];
    fieldIndex = fieldIndex + 1;
    if (field.visibility != "public") continue;
    if (emittedFields > 0) output.append(",");
    output.append("{\"name\":");
    appendQuoted(inout output, field.name);
    output.append(",\"typeName\":");
    appendTypeName(inout output, field.typeName);
    output.append(",\"executorAffinity\":");
    appendNullableString(inout output, field.executorAffinity);
    output.append(",\"visibility\":");
    appendQuoted(inout output, field.visibility);
    output.append(",\"readonlyField\":");
    appendBoolean(inout output, field.readonlyField);
    output.append(",\"hasDefault\":");
    appendBoolean(inout output, field.hasDefault);
    output.append(",\"optionalField\":");
    appendBoolean(inout output, field.optionalField);
    output.append("}");
    emittedFields = emittedFields + 1;
  }
  output.append("],\"methods\":[");
  let methodIndex: usize = 0;
  let emittedMethods: usize = 0;
  while (methodIndex < signature.methods.length) {
    const method = view signature.methods[methodIndex];
    methodIndex = methodIndex + 1;
    if (method.visibility != "public") continue;
    if (emittedMethods > 0) output.append(",");
    output.append("{\"name\":");
    appendQuoted(inout output, method.name);
    output.append(",\"staticMethod\":");
    appendBoolean(inout output, method.staticMethod);
    output.append(",\"visibility\":");
    appendQuoted(inout output, method.visibility);
    output.append(",\"receiverMode\":");
    appendQuoted(inout output, method.receiverMode);
    output.append(",\"signature\":");
    appendFunctionSignature(inout output, method.signature);
    appendMemberLocation(inout output, method);
    output.append("}");
    emittedMethods = emittedMethods + 1;
  }
  output.append("],\"variants\":[");
  let variantIndex: usize = 0;
  while (variantIndex < signature.variants.length) {
    if (variantIndex > 0) output.append(",");
    const variant = view signature.variants[variantIndex];
    output.append("{\"name\":");
    appendQuoted(inout output, variant.name);
    output.append(",\"payloadType\":");
    appendNullableTypeName(inout output, variant.payloadType);
    output.append("}");
    variantIndex = variantIndex + 1;
  }
  output.append("],\"customDeinit\":");
  appendBoolean(inout output, signature.customDeinit);
  if (signature.deinitThreadAny) output.append(",\"deinitThreadAny\":true");
  output.append(",\"customConstructor\":");
  appendBoolean(inout output, signature.customConstructor);
  output.append(",\"constructorVisibility\":");
  if (signature.constructors.length == 0) {
    output.append("\"public\",\"constructorSignature\":null");
  } else {
    appendConstructor(inout output, signature.constructors[0]);
  }
  // Every constructor, when a class declares an overload set of them.
  if (signature.constructors.length > 0 && signature.constructors[0].overloaded) {
    output.append(",\"constructors\":[");
    let first = true;
    for (const declared of signature.constructors) {
      output.append(first ? "{\"constructorVisibility\":" : ",{\"constructorVisibility\":");
      first = false;
      appendConstructor(inout output, declared);
      appendMemberLocation(inout output, declared);
      output.append("}");
    }
    output.append("]");
  }
  output.append("}");
}

function appendConstructor(inout output: TextBuffer, in declared: ModuleMethodSignature): void {
  appendQuoted(inout output, declared.visibility);
  output.append(",\"constructorSignature\":");
  if (declared.visibility == "public") appendFunctionSignature(inout output, declared.signature);
  else output.append("null");
}

// Members of an overload set share a name; the position tells them apart.
function appendMemberLocation(inout output: TextBuffer, in member: ModuleMethodSignature): void {
  if (!member.overloaded) return;
  output.append(`,"overloaded":true,"location":{"offset":${member.offset},"line":${member.line},"column":${member.column}}`);
}

// The method or constructor a checked call names, when its type declares it.
export function resolvedMember(in symbol: ModuleSymbol, in resolution: ModuleCallResolution): Option<ModuleMethodSignature> {
  match (in symbol.typeSignature) {
    some(signature) => {
      if (resolution.kind == "constructor") {
        return memberNamed(signature.constructors, symbol.name, resolution.targetName);
      }
      return memberNamed(signature.methods, symbol.name, resolution.targetName);
    }
    none => {}
  }
  return Option<ModuleMethodSignature>.none;
}

function memberNamed(
  in members: Array<ModuleMethodSignature>,
  in owner: String,
  in targetName: String
): Option<ModuleMethodSignature> {
  for (const member of members) {
    const name = overloadMethodName(member);
    if (targetName == name || targetName == `${owner}.${name}`) return Option.some(copy member);
  }
  return Option<ModuleMethodSignature>.none;
}

function appendSymbol(inout output: TextBuffer, in symbol: ModuleSymbol): void {
  output.append("{\"name\":");
  appendQuoted(inout output, symbol.name);
  output.append(",\"kind\":");
  const kind = moduleSymbolKindName(symbol.kind);
  appendQuoted(inout output, kind);
  output.append(",\"exported\":true,\"nativeCExport\":");
  appendBoolean(inout output, symbol.nativeCExport);
  output.append(",\"targetModule\":null,\"importedName\":");
  appendQuoted(inout output, symbol.importedName);
  output.append(",\"functionSignature\":");
  match (in symbol.functionSignature) {
    some(shared) => appendFunctionSignature(inout output, shared.signature);
    none => output.append("null");
  }
  output.append(",\"typeSignature\":");
  match (in symbol.typeSignature) {
    some(signature) => appendTypeSignature(inout output, signature);
    none => output.append("null");
  }
  output.append(`,"location":{"offset":${symbol.offset},"line":${symbol.line},"column":${symbol.column}}`);
  // Members of an overload set share a name; each is its own entry.
  if (symbol.overloaded) output.append(",\"overloaded\":true");
  output.append("}");
}

function resolutionTargetsPublicMember(
  in symbol: ModuleSymbol,
  in resolution: ModuleCallResolution
): boolean {
  if (resolution.kind != "constructor" && resolution.kind != "method" && resolution.kind != "staticMethod") {
    return true;
  }
  return match (resolvedMember(symbol, resolution)) {
    some(member) => member.visibility == "public";
    none => resolution.kind != "constructor";
  };
}

// A call argument, or a struct literal field when `name` is set: literal
// values are kept; anything else keeps only its checked type.
function appendArgument(
  inout output: TextBuffer,
  in tree: ExpressionTree,
  nodeIndex: usize,
  in name: String,
  in typeName: String
): void {
  const node = view tree.nodes[nodeIndex];
  output.append("{");
  if (name.byteLength > 0) {
    output.append("\"name\":");
    appendQuoted(inout output, name);
    output.append(",");
  }
  output.append("\"kind\":");
  if (node.kind == ExpressionKind.stringExpression) {
    appendQuoted(inout output, "string");
    output.append(",\"type\":");
    appendTypeName(inout output, typeName);
    output.append(",\"value\":");
    appendQuoted(inout output, node.value);
  } else if (node.kind == ExpressionKind.numberExpression) {
    appendQuoted(inout output, "number");
    output.append(",\"type\":");
    appendTypeName(inout output, typeName);
    output.append(",\"value\":");
    appendQuoted(inout output, node.value);
  } else if (node.kind == ExpressionKind.booleanExpression) {
    appendQuoted(inout output, "boolean");
    output.append(",\"type\":");
    appendTypeName(inout output, typeName);
    output.append(",\"value\":");
    appendBoolean(inout output, node.value == "true");
  } else if (node.kind == ExpressionKind.nullExpression) {
    appendQuoted(inout output, "null");
    output.append(",\"type\":");
    appendTypeName(inout output, typeName);
    output.append(",\"value\":null");
  } else {
    appendQuoted(inout output, "other");
    output.append(",\"type\":");
    appendTypeName(inout output, typeName);
  }
  output.append("}");
}

// A resolved call's argument evidence, or a struct literal's field evidence,
// and where the call or literal ends.
struct CallSyntax {
  arguments: String;
  end: usize;
}

// The site metadata reads: a call, whose arguments take their parameter
// types, or a struct literal, whose written entries take their checked
// types and list only fields seen outside the struct's module.
struct MetadataSite {
  offset: usize;
  types: Array<String>;
  structLiteral: boolean = false;
  publicFields: Array<String> = Array<String>();
  // A literal's leading spread of a local: its `source` and `literal` keys.
  spreadSource: String = "";
}

function structLiteralFields(
  in tree: ExpressionTree,
  objectIndex: usize,
  in site: MetadataSite
): String {
  const object = view tree.nodes[objectIndex];
  let output = TextBuffer();
  output.append("[");
  let emitted: usize = 0;
  let entry: usize = 0;
  while (entry < object.children.length && entry < object.labels.length) {
    let typeName = "";
    if (entry < site.types.length) typeName = copy site.types[entry];
    let listed = false;
    for (const field of site.publicFields) {
      if (field == object.labels[entry]) listed = true;
    }
    if (object.labels[entry] == "...") {
      if (emitted > 0) output.append(",");
      output.append("{\"kind\":\"spread\",\"type\":");
      appendTypeName(inout output, typeName);
      // The parser wraps a `copy ...` or `move ...` source in that operator.
      const spread = view tree.nodes[object.children[entry]];
      output.append(",\"mode\":");
      if (spread.kind == ExpressionKind.unaryExpression) appendQuoted(inout output, spread.value);
      else appendQuoted(inout output, "plain");
      output.append(site.spreadSource);
      output.append("}");
      emitted = emitted + 1;
    } else if (listed) {
      if (emitted > 0) output.append(",");
      appendArgument(
        inout output,
        tree,
        object.children[entry],
        object.labels[entry],
        typeName
      );
      emitted = emitted + 1;
    }
    entry = entry + 1;
  }
  output.append("]");
  return output.finish();
}

// A struct literal is anchored at the `(` of a named `Type({ ... })`, or at
// the `{` of a literal whose type comes from its context.
function structLiteralInTree(
  in tree: ExpressionTree,
  in site: MetadataSite
): Option<CallSyntax> {
  let index: usize = 0;
  while (index < tree.nodes.length) {
    const node = view tree.nodes[index];
    if (node.offset == site.offset) {
      if (node.kind == ExpressionKind.objectExpression) {
        return Option.some(CallSyntax({
          arguments: structLiteralFields(tree, index, site),
          end: node.endOffset,
        }));
      }
      if (node.kind == ExpressionKind.callExpression && node.children.length == 2) {
        return Option.some(CallSyntax({
          arguments: structLiteralFields(tree, node.children[1], site),
          end: node.endOffset,
        }));
      }
    }
    index = index + 1;
  }
  return Option<CallSyntax>.none;
}

function callArgumentsInTree(
  in tree: ExpressionTree,
  in site: MetadataSite
): Option<CallSyntax> {
  if (site.structLiteral) return structLiteralInTree(tree, site);
  for (const node of tree.nodes) {
    if (
      (
        node.kind != ExpressionKind.callExpression
        && node.kind != ExpressionKind.newExpression
      )
      || node.offset != site.offset
    ) continue;
    let output = TextBuffer();
    output.append("[");
    const firstArgument: usize = node.kind == ExpressionKind.callExpression
      ? usize(1)
      : usize(0);
    let childIndex: usize = firstArgument;
    while (childIndex < node.children.length) {
      if (childIndex > firstArgument) output.append(",");
      let typeName = "";
      const parameterIndex = childIndex - firstArgument;
      if (parameterIndex < site.types.length) {
        typeName = copy site.types[parameterIndex];
      }
      appendArgument(
        inout output,
        tree,
        node.children[childIndex],
        "",
        typeName
      );
      childIndex = childIndex + 1;
    }
    output.append("]");
    return Option.some(CallSyntax({ arguments: output.finish(), end: node.endOffset }));
  }
  return Option<CallSyntax>.none;
}

function callArgumentsInSyntax(
  in syntax: ExpressionSyntax,
  in site: MetadataSite
): Option<CallSyntax> {
  return match (in syntax.tree) {
    some(tree) => callArgumentsInTree(tree, site);
    none => Option<CallSyntax>.none;
  };
}

function callArgumentsInStatements(
  in arena: StatementArena,
  in site: MetadataSite
): Option<CallSyntax> {
  for (const statement of arena.nodes) {
    match (in statement.expression) {
      some(expression) => match (
        callArgumentsInSyntax(expression, site)
      ) {
        some(arguments) => return Option.some(arguments);
        none => {}
      }
      none => {}
    }
    match (in statement.secondExpression) {
      some(expression) => match (
        callArgumentsInSyntax(expression, site)
      ) {
        some(arguments) => return Option.some(arguments);
        none => {}
      }
      none => {}
    }
  }
  return Option<CallSyntax>.none;
}

// A default argument is checked where it is declared, so a literal in one
// is a site of its own.
function callArgumentsInParameters(
  in parameters: Array<Parameter>,
  in site: MetadataSite
): Option<CallSyntax> {
  for (const parameter of parameters) {
    match (in parameter.defaultValue) {
      some(value) => match (callArgumentsInSyntax(value, site)) {
        some(arguments) => return Option.some(arguments);
        none => {}
      }
      none => {}
    }
    match (callArgumentsInStatements(parameter.defaultStatements, site)) {
      some(arguments) => return Option.some(arguments);
      none => {}
    }
  }
  return Option<CallSyntax>.none;
}

function callArgumentsInProgram(
  in program: Program,
  in site: MetadataSite
): Option<CallSyntax> {
  for (const constant of program.constants) {
    match (callArgumentsInSyntax(constant.initializer, site)) {
      some(arguments) => return Option.some(arguments);
      none => {}
    }
  }
  for (const declaration of program.functions) {
    match (callArgumentsInParameters(declaration.parameters, site)) {
      some(arguments) => return Option.some(arguments);
      none => {}
    }
    match (callArgumentsInStatements(declaration.body, site)) {
      some(arguments) => return Option.some(arguments);
      none => {}
    }
  }
  for (const aggregate of program.aggregates) {
    for (const field of aggregate.fields) {
      match (in field.defaultValue) {
        some(value) => match (callArgumentsInSyntax(value, site)) {
          some(arguments) => return Option.some(arguments);
          none => {}
        }
        none => {}
      }
      match (callArgumentsInStatements(field.defaultStatements, site)) {
        some(arguments) => return Option.some(arguments);
        none => {}
      }
    }
    for (const initializer of aggregate.constructors) {
      match (callArgumentsInStatements(initializer.body, site)) {
        some(arguments) => return Option.some(arguments);
        none => {}
      }
    }
    for (const method of aggregate.methods) {
      match (callArgumentsInParameters(method.parameters, site)) {
        some(arguments) => return Option.some(arguments);
        none => {}
      }
      match (callArgumentsInStatements(method.body, site)) {
        some(arguments) => return Option.some(arguments);
        none => {}
      }
    }
    match (in aggregate.deinitializer) {
      some(deinitializer) => match (
        callArgumentsInStatements(deinitializer.body, site)
      ) {
        some(arguments) => return Option.some(arguments);
        none => {}
      }
      none => {}
    }
  }
  return Option<CallSyntax>.none;
}

function appendCall(
  inout output: TextBuffer,
  in module: ParsedModule,
  in targetPath: String,
  in targetSymbol: ModuleSymbol,
  in resolution: ModuleCallResolution
): void throws String {
  const call = match (
    callArgumentsInProgram(
      module.program,
      MetadataSite({
        offset: resolution.offset,
        types: copy resolution.parameterTypes,
      })
    )
  ) {
    some(found) => found;
    none => throw `program metadata could not find resolved call "${resolution.targetName}" at ${module.path}:${resolution.line}:${resolution.column}`;
  };
  output.append(`{"offset":${resolution.offset},"end":${call.end},"line":${resolution.line},"column":${resolution.column},"target":{"module":`);
  appendQuoted(inout output, targetPath);
  output.append(",\"symbol\":");
  appendQuoted(inout output, targetSymbol.name);
  output.append(",\"kind\":");
  appendQuoted(inout output, resolution.kind);
  output.append(",\"name\":");
  // A call to a member of an overload set is checked under the member's
  // emitted name; metadata names it as declared, and gives the declaration's
  // offset to tell the members apart.
  let calledName = targetSymbol.overloaded ? copy targetSymbol.name : copy resolution.targetName;
  let calledOffset = targetSymbol.offset;
  let overloaded = targetSymbol.overloaded;
  if (resolution.kind == "constructor" || resolution.kind == "method" || resolution.kind == "staticMethod") {
    match (resolvedMember(targetSymbol, resolution)) {
      some(member) => if (member.overloaded) {
        overloaded = true;
        calledName = `${targetSymbol.name}.${member.name}`;
        calledOffset = member.offset;
      }
      none => {}
    }
  }
  appendQuoted(inout output, calledName);
  if (overloaded) output.append(`,"offset":${calledOffset}`);
  output.append("},\"asynchronous\":");
  appendBoolean(inout output, resolution.asynchronous);
  output.append(",\"receiverMode\":");
  appendQuoted(inout output, resolution.receiverMode);
  output.append(`,"callableTypeParameterCount":${resolution.callableTypeParameterCount},"typeParameters":`);
  appendStringArray(inout output, resolution.typeParameters);
  output.append(",\"typeArguments\":");
  appendTypeNameArray(inout output, resolution.typeArguments);
  output.append(",\"parameterModes\":");
  appendStringArray(inout output, resolution.parameterModes);
  output.append(",\"parameterTypes\":");
  appendTypeNameArray(inout output, resolution.parameterTypes);
  output.append(",\"returnType\":");
  appendTypeName(inout output, resolution.returnType);
  output.append(",\"errorType\":");
  appendNullableTypeName(inout output, resolution.errorType);
  output.append(",\"arguments\":");
  output.append(call.arguments);
  output.append("}");
}

// A name a spread can read, bound where name checking binds it
// (semantic-names.zs): a parameter, a `const` or `let`, or a name a loop,
// match arm, closure, destructuring, or scope binds. A `const` keeps where
// its initializer is anchored; that is a struct literal when the evidence
// lists one there.
struct LocalBinder {
  name: String;
  offset: usize;
  line: usize;
  column: usize;
  initializer: Option<usize> = Option<usize>.none;
}

// The `source` and `literal` keys of a spread entry, by the offset of the
// literal that spreads.
struct SpreadSource {
  offset: usize;
  keys: String;
}

function structLiteralIndexAt(
  in literals: Array<ModuleStructLiteralResolution>,
  offset: usize
): usize {
  let index: usize = 0;
  while (index < literals.length && literals[index].offset != offset) {
    index = index + 1;
  }
  return index;
}

// A struct literal anchored at `anchor` whose leading spread reads a local
// name: that name's declaration, and the literal a `const` was initialized
// by when it is a literal of the same struct.
function recordSpreadSource(
  in tree: ExpressionTree,
  objectIndex: usize,
  anchor: usize,
  in bound: Array<LocalBinder>,
  in literals: Array<ModuleStructLiteralResolution>,
  inout found: Array<SpreadSource>
): void {
  const object = view tree.nodes[objectIndex];
  if (
    object.kind != ExpressionKind.objectExpression
    || object.children.length == 0
    || object.labels.length == 0
    || object.labels[0] != "..."
  ) return;
  let source = object.children[0];
  if (tree.nodes[source].kind == ExpressionKind.unaryExpression && tree.nodes[source].children.length == 1) {
    source = tree.nodes[source].children[0];
  }
  if (tree.nodes[source].kind != ExpressionKind.identifierExpression) return;
  const site = structLiteralIndexAt(literals, anchor);
  if (site >= literals.length) return;
  let position = bound.length;
  while (position > 0 && bound[position - 1].name != tree.nodes[source].value) {
    position = position - 1;
  }
  if (position == 0) return;
  const binder = view bound[position - 1];
  let keys = TextBuffer();
  keys.append(",\"source\":{\"name\":");
  appendQuoted(inout keys, binder.name);
  keys.append(`,"line":${binder.line},"column":${binder.column},"offset":${binder.offset}}`);
  match (in binder.initializer) {
    some(offset) => {
      const initializer = structLiteralIndexAt(literals, offset);
      if (
        initializer < literals.length
        && literals[initializer].targetModuleIndex == literals[site].targetModuleIndex
        && literals[initializer].targetSymbolIndex == literals[site].targetSymbolIndex
      ) {
        keys.append(`,"literal":{"offset":${offset}}`);
      }
    }
    none => {}
  }
  found.push(SpreadSource({ offset: anchor, keys: keys.finish() }));
}

function pushPatternBinders(
  in tree: ExpressionTree,
  index: usize,
  inout bound: Array<LocalBinder>
): void {
  const node = view tree.nodes[index];
  if (node.kind == ExpressionKind.matchBindingExpression) {
    bound.push(LocalBinder({ name: copy node.value, offset: node.offset, line: node.line, column: node.column }));
    return;
  }
  for (const child of node.children) {
    pushPatternBinders(tree, child, inout bound);
  }
}

function spreadSourcesInNode(
  in arena: StatementArena,
  in tree: ExpressionTree,
  index: usize,
  in bound: Array<LocalBinder>,
  in literals: Array<ModuleStructLiteralResolution>,
  inout found: Array<SpreadSource>
): void {
  const node = view tree.nodes[index];
  if (node.kind == ExpressionKind.objectExpression) {
    recordSpreadSource(tree, index, node.offset, bound, literals, inout found);
  } else if (node.kind == ExpressionKind.callExpression && node.children.length == 2) {
    recordSpreadSource(tree, node.children[1], node.offset, bound, literals, inout found);
  }
  if (node.kind == ExpressionKind.closureExpression) {
    let inner = copy bound;
    for (const child of node.children) {
      const parameter = view tree.nodes[child];
      if (parameter.kind == ExpressionKind.closureParameterExpression) {
        inner.push(LocalBinder({
          name: copy parameter.value, offset: parameter.offset, line: parameter.line, column: parameter.column,
        }));
      }
    }
    for (const child of node.children) {
      if (tree.nodes[child].kind != ExpressionKind.closureParameterExpression) {
        spreadSourcesInNode(arena, tree, child, inner, literals, inout found);
      }
    }
    spreadSourcesInSequence(arena, node.statements, inner, literals, inout found);
    return;
  }
  if (node.kind == ExpressionKind.asyncScopeExpression) {
    let inner = copy bound;
    if (node.value.byteLength > 0) {
      inner.push(LocalBinder({ name: copy node.value, offset: node.offset, line: node.line, column: node.column }));
    }
    spreadSourcesInSequence(arena, node.statements, inner, literals, inout found);
    return;
  }
  if (node.kind == ExpressionKind.matchExpression) {
    if (node.children.length > 0) {
      spreadSourcesInNode(arena, tree, node.children[0], bound, literals, inout found);
    }
    let arm: usize = 1;
    while (arm < node.children.length) {
      let inner = copy bound;
      for (const pattern of tree.nodes[node.children[arm]].children) {
        pushPatternBinders(tree, pattern, inout inner);
      }
      spreadSourcesInSequence(arena, tree.nodes[node.children[arm]].statements, inner, literals, inout found);
      arm = arm + 1;
    }
    return;
  }
  if (node.kind == ExpressionKind.forExpression && node.children.length == 4) {
    spreadSourcesInNode(arena, tree, node.children[1], bound, literals, inout found);
    let inner = copy bound;
    pushPatternBinders(tree, node.children[0], inout inner);
    spreadSourcesInSequence(arena, tree.nodes[node.children[2]].statements, inner, literals, inout found);
    spreadSourcesInSequence(arena, tree.nodes[node.children[3]].statements, bound, literals, inout found);
    return;
  }
  for (const child of node.children) {
    spreadSourcesInNode(arena, tree, child, bound, literals, inout found);
  }
  spreadSourcesInSequence(arena, node.statements, bound, literals, inout found);
}

function spreadSourcesInSyntax(
  in arena: StatementArena,
  in expression: Option<ExpressionSyntax>,
  in bound: Array<LocalBinder>,
  in literals: Array<ModuleStructLiteralResolution>,
  inout found: Array<SpreadSource>
): void {
  match (in expression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => spreadSourcesInNode(arena, tree, tree.root, bound, literals, inout found);
      none => {}
    }
    none => {}
  }
}

function spreadSourcesInStatement(
  in arena: StatementArena,
  index: usize,
  inout bound: Array<LocalBinder>,
  in literals: Array<ModuleStructLiteralResolution>,
  inout found: Array<SpreadSource>
): void {
  const statement = view arena.nodes[index];
  spreadSourcesInSyntax(arena, statement.expression, bound, literals, inout found);
  spreadSourcesInSyntax(arena, statement.secondExpression, bound, literals, inout found);
  if (statement.kind == StatementKind.variableStatement) {
    let initializer = Option<usize>.none;
    if (!statement.mutableBinding) {
      match (in statement.expression) {
        some(syntax) => match (in syntax.tree) {
          some(tree) => initializer = Option.some(tree.nodes[tree.root].offset);
          none => {}
        }
        none => {}
      }
    }
    bound.push(LocalBinder({
      name: copy statement.name,
      offset: statement.nameOffset,
      line: statement.nameLine,
      column: statement.nameColumn,
      initializer,
    }));
    return;
  }
  if (statement.kind == StatementKind.destructureStatement) {
    for (const binding of statement.objectBindings) {
      bound.push(LocalBinder({
        name: copy binding.bindingName, offset: binding.bindingOffset, line: binding.bindingLine, column: binding.bindingColumn,
      }));
    }
    for (const binding of statement.arrayBindings) {
      if (binding.bindingName.byteLength == 0) continue;
      bound.push(LocalBinder({
        name: copy binding.bindingName, offset: binding.bindingOffset, line: binding.bindingLine, column: binding.bindingColumn,
      }));
    }
    return;
  }
  if (statement.children.length == 0) return;
  let inner = copy bound;
  if (
    statement.kind == StatementKind.forStatement
    || statement.kind == StatementKind.forAwaitStatement
    || statement.kind == StatementKind.forTryAwaitStatement
    || statement.kind == StatementKind.asyncScopeStatement
  ) {
    if (statement.name.byteLength > 0) {
      inner.push(LocalBinder({
        name: copy statement.name, offset: statement.nameOffset, line: statement.nameLine, column: statement.nameColumn,
      }));
    }
    for (const binding of statement.objectBindings) {
      inner.push(LocalBinder({
        name: copy binding.bindingName, offset: binding.bindingOffset, line: binding.bindingLine, column: binding.bindingColumn,
      }));
    }
  }
  spreadSourcesInSequence(arena, statement.children, inner, literals, inout found);
}

function spreadSourcesInSequence(
  in arena: StatementArena,
  in indices: Array<usize>,
  in inherited: Array<LocalBinder>,
  in literals: Array<ModuleStructLiteralResolution>,
  inout found: Array<SpreadSource>
): void {
  let bound = copy inherited;
  for (const index of indices) {
    spreadSourcesInStatement(arena, index, inout bound, literals, inout found);
  }
}

function spreadSourcesInBody(
  in parameters: Array<Parameter>,
  in body: StatementArena,
  in literals: Array<ModuleStructLiteralResolution>,
  inout found: Array<SpreadSource>
): void {
  let bound = Array<LocalBinder>();
  for (const parameter of parameters) {
    bound.push(LocalBinder({
      name: copy parameter.name, offset: parameter.offset, line: parameter.line, column: parameter.column,
    }));
  }
  spreadSourcesInSequence(body, body.roots, bound, literals, inout found);
}

// Each spread of a local name in a function, method, constructor, or
// deinit body. A spread elsewhere (a module constant or a default) has no
// local to name outside a closure, and is not looked at.
function localSpreadSources(
  in program: Program,
  in literals: Array<ModuleStructLiteralResolution>
): Array<SpreadSource> {
  let found = Array<SpreadSource>();
  if (literals.length == 0) return found;
  for (const declaration of program.functions) {
    spreadSourcesInBody(declaration.parameters, declaration.body, literals, inout found);
  }
  for (const aggregate of program.aggregates) {
    for (const initializer of aggregate.constructors) {
      spreadSourcesInBody(initializer.parameters, initializer.body, literals, inout found);
    }
    for (const method of aggregate.methods) {
      spreadSourcesInBody(method.parameters, method.body, literals, inout found);
    }
    match (in aggregate.deinitializer) {
      some(deinitializer) => spreadSourcesInBody(Array<Parameter>(), deinitializer.body, literals, inout found);
      none => {}
    }
  }
  return found;
}

function appendStructLiteral(
  inout output: TextBuffer,
  in module: ParsedModule,
  in targetPath: String,
  in targetSymbol: ModuleSymbol,
  in literal: ModuleStructLiteralResolution,
  in spreadSources: Array<SpreadSource>
): void throws String {
  let publicFields = Array<String>();
  match (in targetSymbol.typeSignature) {
    some(signature) => {
      for (const field of signature.fields) {
        if (field.visibility == "public") publicFields.push(copy field.name);
      }
    }
    none => {}
  }
  let spreadSource = "";
  for (const source of spreadSources) {
    if (source.offset == literal.offset) spreadSource = copy source.keys;
  }
  const found = match (
    callArgumentsInProgram(
      module.program,
      MetadataSite({
        offset: literal.offset,
        types: copy literal.entryTypes,
        structLiteral: true,
        publicFields,
        spreadSource,
      })
    )
  ) {
    some(syntax) => syntax;
    none => throw `program metadata could not find struct literal "${targetSymbol.name}" at ${module.path}:${literal.line}:${literal.column}`;
  };
  output.append(`{"offset":${literal.offset},"end":${found.end},"line":${literal.line},"column":${literal.column},"target":{"module":`);
  appendQuoted(inout output, targetPath);
  output.append(",\"symbol\":");
  appendQuoted(inout output, targetSymbol.name);
  output.append(",\"kind\":\"struct\"},\"typeArguments\":");
  appendTypeNameArray(inout output, literal.typeArguments);
  output.append(",\"fields\":");
  output.append(found.arguments);
  output.append("}");
}

// A name a package offers, and the place of its module in `modules`.
export struct ProgramExport {
  specifier: String;
  module: usize;
}

function appendExportedSymbols(inout output: TextBuffer, in module: ResolvedModule): void {
  let emittedSymbols: usize = 0;
  for (const symbol of module.symbols) {
    if (!symbol.exported) continue;
    if (emittedSymbols > 0) output.append(",");
    appendSymbol(inout output, symbol);
    emittedSymbols = emittedSymbols + 1;
  }
}

// The symbols are `declared`'s, whose types name aliases as the source does;
// checked bodies have none. Its modules are the graph's first ones: generated
// call adapters add theirs at the end. `diagnostics` are the declaration errors
// `z metadata --declarations` found; a fully checked program has none.
export function emitProgramMetadata(
  in modules: Array<ParsedModule>,
  in graph: ModuleGraph,
  in declared: ModuleGraph,
  in diagnostics: Array<ModuleResolveError>,
  in exports: Array<ProgramExport>
): String throws String {
  let output = TextBuffer();
  output.append(`{"schemaVersion":1,"entry":${graph.entry},"modules":[`);
  let moduleIndex: usize = 0;
  while (moduleIndex < graph.modules.length) {
    if (moduleIndex > 0) output.append(",");
    const resolved = view graph.modules[moduleIndex];
    const parsed = view modules[moduleIndex];
    if (resolved.path != parsed.path) {
      throw `program metadata module order mismatch for "${resolved.path}"`;
    }
    output.append("{\"path\":");
    appendQuoted(inout output, resolved.path);
    output.append(",\"dependencies\":[");
    let dependencyIndex: usize = 0;
    while (dependencyIndex < resolved.dependencies.length) {
      if (dependencyIndex > 0) output.append(",");
      output.append(`${resolved.dependencies[dependencyIndex]}`);
      dependencyIndex = dependencyIndex + 1;
    }
    output.append("],\"symbols\":[");
    if (moduleIndex < declared.modules.length) {
      appendExportedSymbols(inout output, declared.modules[moduleIndex]);
    } else {
      appendExportedSymbols(inout output, resolved);
    }
    output.append("],\"calls\":[");
    // What `if comptime` left out was checked, but isn't part of this build.
    let unbuilt = Set<usize>();
    for (const offset of parsed.unbuiltOffsets) {
      unbuilt.add(offset);
    }
    let emittedCalls: usize = 0;
    for (const resolution of resolved.semanticEvidence.callResolutions) {
      if (resolution.kind == "intrinsic" || unbuilt.has(resolution.offset)) continue;
      if (resolution.targetModuleIndex >= graph.modules.length) continue;
      const targetModule = view graph.modules[resolution.targetModuleIndex];
      if (resolution.targetSymbolIndex >= targetModule.symbols.length) continue;
      const targetSymbol = view targetModule.symbols[resolution.targetSymbolIndex];
      if (!targetSymbol.exported) continue;
      if (!resolutionTargetsPublicMember(targetSymbol, resolution)) continue;
      if (emittedCalls > 0) output.append(",");
      try appendCall(
        inout output,
        parsed,
        targetModule.path,
        targetSymbol,
        resolution
      );
      emittedCalls = emittedCalls + 1;
    }
    output.append("],\"structLiterals\":[");
    // In source order, once per site: an outer literal is checked after
    // the literals inside it.
    const literals = view resolved.semanticEvidence.structLiterals;
    let order = Array<usize>();
    let literalIndex: usize = 0;
    while (literalIndex < literals.length) {
      const offset = literals[literalIndex].offset;
      let position = order.length;
      while (position > 0 && literals[order[position - 1]].offset > offset) {
        position = position - 1;
      }
      if (position == 0 || literals[order[position - 1]].offset != offset) {
        order.push(literalIndex);
        let shift = order.length - 1;
        while (shift > position) {
          order[shift] = order[shift - 1];
          shift = shift - 1;
        }
        order[position] = literalIndex;
      }
      literalIndex = literalIndex + 1;
    }
    const spreadSources = localSpreadSources(parsed.program, literals);
    let emittedLiterals: usize = 0;
    for (const index of order) {
      const literal = view literals[index];
      if (unbuilt.has(literal.offset)) continue;
      if (literal.targetModuleIndex >= graph.modules.length) continue;
      const targetModule = view graph.modules[literal.targetModuleIndex];
      if (literal.targetSymbolIndex >= targetModule.symbols.length) continue;
      const targetSymbol = view targetModule.symbols[literal.targetSymbolIndex];
      if (!targetSymbol.exported) continue;
      if (emittedLiterals > 0) output.append(",");
      try appendStructLiteral(
        inout output,
        parsed,
        targetModule.path,
        targetSymbol,
        literal,
        spreadSources
      );
      emittedLiterals = emittedLiterals + 1;
    }
    output.append("]}");
    moduleIndex = moduleIndex + 1;
  }
  output.append("],\"diagnostics\":[");
  let diagnosticIndex: usize = 0;
  while (diagnosticIndex < diagnostics.length) {
    if (diagnosticIndex > 0) output.append(",");
    const diagnostic = view diagnostics[diagnosticIndex];
    output.append("{\"path\":");
    appendQuoted(inout output, diagnostic.path);
    output.append(`,"line":${diagnostic.line},"column":${diagnostic.column},"code":`);
    appendNullableString(inout output, diagnostic.code);
    output.append(",\"message\":");
    appendQuoted(inout output, diagnostic.message);
    output.append("}");
    diagnosticIndex = diagnosticIndex + 1;
  }
  output.append("],\"exports\":[");
  let exportIndex: usize = 0;
  while (exportIndex < exports.length) {
    if (exportIndex > 0) output.append(",");
    output.append("{\"specifier\":");
    appendQuoted(inout output, exports[exportIndex].specifier);
    output.append(`,"module":${exports[exportIndex].module}}`);
    exportIndex = exportIndex + 1;
  }
  output.append("]}\n");
  return output.finish();
}
