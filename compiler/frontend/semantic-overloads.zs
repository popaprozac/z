// Overload sets of functions, methods, static methods, and constructors: the
// rules that keep a set's members apart, the emitted name each member takes,
// and the ranking a call's selector uses. The selector's trial checks run in
// module-resolver.zs; everything here compares types only.

import { TextBuffer } from "std/text";
import { ParsedModule, functionSymbolIndexAt, moduleSymbolIndex } from "./module-symbols.zs";
import { FunctionDeclaration } from "./parser.zs";
import {
  ModuleFunctionSignature,
  ModuleGraph,
  ModuleMethodSignature,
  ModuleResolveError,
  ModuleResolveErrorKind,
  ModuleResolveNote,
  ModuleSymbol,
  ModuleSymbolKind,
  ResolvedModule,
  codedModuleResolutionError,
} from "./semantic-model.zs";
import { substituteTypeParameterNames } from "./semantic-generic-instances.zs";
import { equivalentTypes, semanticTypeIdentity, transparentTypeName } from "./semantic-type-identities.zs";
import {
  fixedArrayShape,
  genericTypeShape,
  isFloatTypeName,
  isIntegerTypeName,
  nativeFunctionSignature,
  nullableTargetType,
} from "./semantic-type-shapes.zs";

function isTypeNameByte(byte: u8): boolean {
  return (byte >= 97 && byte <= 122)
    || (byte >= 65 && byte <= 90)
    || (byte >= 48 && byte <= 57)
    || byte == 95;
}

function containsName(in names: Array<String>, in name: String): boolean {
  for (const existing of names) {
    if (existing == name) return true;
  }
  return false;
}

// The signature's type parameters in the order its parameter types first
// name them, then any it never names: renaming a type parameter changes
// nothing, and neither does the order the declaration lists them in.
function typeParameterAppearanceOrder(in signature: ModuleFunctionSignature): Array<String> {
  let order = Array<String>();
  for (const parameterType of signature.parameterTypes) {
    let index: usize = 0;
    while (index < parameterType.byteLength) {
      if (!isTypeNameByte(parameterType.byteAt(index))) {
        index = index + 1;
        continue;
      }
      const start = index;
      while (index < parameterType.byteLength && isTypeNameByte(parameterType.byteAt(index))) {
        index = index + 1;
      }
      const word = parameterType.copyBytes(start, index);
      if (containsName(signature.typeParameters, word) && !containsName(order, word)) order.push(word);
    }
  }
  for (const parameter of signature.typeParameters) {
    if (!containsName(order, parameter)) order.push(copy parameter);
  }
  return order;
}

function placeholderNames(in prefix: String, count: usize): Array<String> {
  let names = Array<String>();
  let index: usize = 0;
  while (index < count) {
    names.push(`${prefix}${index}`);
    index = index + 1;
  }
  return names;
}

// Each parameter type's identity, its type parameters renamed by position.
function parameterIdentities(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in signature: ModuleFunctionSignature
): Array<String> {
  const order = typeParameterAppearanceOrder(signature);
  const placeholders = placeholderNames("__z_overload_type_", order.length);
  let identities = Array<String>();
  for (const parameterType of signature.parameterTypes) {
    const renamed = substituteTypeParameterNames(parameterType, order, placeholders);
    identities.push(semanticTypeIdentity(modules, moduleIndex, renamed));
  }
  return identities;
}

// Each (positional type parameter, trait identity) bound, as `index:trait`.
function boundIdentities(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in signature: ModuleFunctionSignature
): Array<String> {
  const order = typeParameterAppearanceOrder(signature);
  let bounds = Array<String>();
  for (const constraint of signature.typeParameterConstraints) {
    let position: usize = 0;
    while (position < order.length && order[position] != constraint.parameter) {
      position = position + 1;
    }
    const traitIdentity = semanticTypeIdentity(modules, moduleIndex, constraint.traitName);
    const bound = `${position}:${traitIdentity}`;
    if (!containsName(bounds, bound)) bounds.push(bound);
  }
  return bounds;
}

function sameNames(in left: Array<String>, in right: Array<String>): boolean {
  if (left.length != right.length) return false;
  for (const name of left) {
    if (!containsName(right, name)) return false;
  }
  return true;
}

export function samePrefix(in left: Array<String>, in right: Array<String>, count: usize): boolean {
  let index: usize = 0;
  while (index < count) {
    if (left[index] != right[index]) return false;
    index = index + 1;
  }
  return true;
}

function hexDigit(value: u8): u8 {
  if (value < 10) return 48 + value;
  return 87 + value;
}

// The member's spelled type parameters, bounds, and parameter types. Members
// of a valid set never spell these the same, and the spelling does not move
// when other declarations are added or the members are reordered.
function overloadSpelling(in signature: ModuleFunctionSignature): String {
  let output = TextBuffer();
  if (signature.typeParameters.length > 0) {
    output.append("<");
    let first = true;
    for (const parameter of signature.typeParameters) {
      if (!first) output.append(",");
      first = false;
      output.append(parameter);
      for (const constraint of signature.typeParameterConstraints) {
        if (constraint.parameter != parameter) continue;
        output.append(":");
        output.append(constraint.traitName);
      }
    }
    output.append(">");
  }
  output.append("(");
  let index: usize = 0;
  while (index < signature.parameterTypes.length) {
    if (index > 0) output.append(",");
    output.append(signature.parameterTypes[index]);
    index = index + 1;
  }
  output.append(")");
  return output.finish();
}

function memberName(in name: String, in spelling: String): String {
  let output = TextBuffer();
  output.append(name);
  output.append("__O_");
  let index: usize = 0;
  while (index < spelling.byteLength) {
    const byte = spelling.byteAt(index);
    output.appendAscii(hexDigit(byte >> 4));
    output.appendAscii(hexDigit(byte & 15));
    index = index + 1;
  }
  return output.finish();
}

// The source name of a function from the one lowering uses, for a message.
export function overloadSourceName(in name: String): String {
  let index: usize = 0;
  while (index + 4 < name.byteLength) {
    if (name.copyBytes(index, index + 4) == "__O_") return name.copyBytes(0, index);
    index = index + 1;
  }
  return copy name;
}

// The name lowering and C emission use for a function: a member of an
// overload set adds `__O_` and the hex of its parameter spelling; any other
// function keeps its name.
export function overloadMemberName(in symbol: ModuleSymbol): String {
  if (!symbol.overloaded) return copy symbol.name;
  return match (in symbol.functionSignature) {
    some(signature) => {
      const spelling = overloadSpelling(signature);
      select memberName(symbol.name, spelling);
    }
    none => copy symbol.name;
  };
}

// The same for a method or constructor. A static method may share both its
// name and its parameter types with an instance method, and both emit as
// functions named after the type, so a static one's spelling says so.
export function overloadMethodName(in method: ModuleMethodSignature): String {
  if (!method.overloaded) return copy method.name;
  let spelling = overloadSpelling(method.signature);
  if (method.staticMethod && method.name != "constructor") spelling = `static${spelling}`;
  return memberName(method.name, spelling);
}

// The emitted name of the overload of `next` an iterator loop calls: the one
// that takes no arguments.
export function iteratorStepMemberName(): String {
  return memberName("next", "()");
}

// `name(a: A, inout b: B)`, as a member reads in a diagnostic.
export function overloadDisplay(in name: String, in signature: ModuleFunctionSignature): String {
  let output = TextBuffer();
  output.append(name);
  if (signature.typeParameters.length > 0) {
    output.append("<");
    let first = true;
    for (const parameter of signature.typeParameters) {
      if (!first) output.append(", ");
      first = false;
      output.append(parameter);
      let bounded = false;
      for (const constraint of signature.typeParameterConstraints) {
        if (constraint.parameter != parameter) continue;
        output.append(bounded ? " & " : ": ");
        output.append(constraint.traitName);
        bounded = true;
      }
    }
    output.append(">");
  }
  output.append("(");
  let index: usize = 0;
  while (index < signature.parameterTypes.length) {
    if (index > 0) output.append(", ");
    if (index < signature.parameterModes.length && signature.parameterModes[index] != "value") {
      output.append(signature.parameterModes[index]);
      output.append(" ");
    }
    if (index < signature.parameterNames.length) {
      output.append(signature.parameterNames[index]);
      output.append(": ");
    }
    output.append(signature.parameterTypes[index]);
    index = index + 1;
  }
  output.append(")");
  return output.finish();
}

function joinedPrefix(in types: Array<String>, count: usize): String {
  let output = TextBuffer();
  let index: usize = 0;
  while (index < count && index < types.length) {
    if (index > 0) output.append(", ");
    output.append(types[index]);
    index = index + 1;
  }
  return output.finish();
}

// Two members collide when some call could pass the same argument types to
// both: at an argument count both accept (counting defaults), their
// parameter types match position by position, renamed type parameters and
// passing modes included, and their bounds agree.
function membersCollision(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in earlier: ModuleFunctionSignature,
  in later: ModuleFunctionSignature
): Option<usize> {
  const earlierTypes = parameterIdentities(modules, moduleIndex, earlier);
  const laterTypes = parameterIdentities(modules, moduleIndex, later);
  const earlierBounds = boundIdentities(modules, moduleIndex, earlier);
  const laterBounds = boundIdentities(modules, moduleIndex, later);
  if (!sameNames(earlierBounds, laterBounds)) {
    return Option<usize>.none;
  }
  const earlierRequired = earlier.parameterTypes.length - earlier.defaultedParameters;
  const laterRequired = later.parameterTypes.length - later.defaultedParameters;
  let count = earlierRequired > laterRequired ? earlierRequired : laterRequired;
  const most = earlier.parameterTypes.length < later.parameterTypes.length
    ? earlier.parameterTypes.length
    : later.parameterTypes.length;
  while (count <= most) {
    if (samePrefix(earlierTypes, laterTypes, count)) return Option.some(count);
    count = count + 1;
  }
  return Option<usize>.none;
}

// Reports the later of two members of `name` that some call could not tell apart.
function requireDistinctMembers(
  in path: String,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in name: String,
  in earlier: ModuleFunctionSignature,
  earlierLine: usize,
  earlierColumn: usize,
  in later: ModuleFunctionSignature,
  laterLine: usize,
  laterColumn: usize
): void throws ModuleResolveError {
  const count = match (membersCollision(modules, moduleIndex, earlier, later)) {
    some(shared) => shared;
    none => return;
  };
  const shared = joinedPrefix(later.parameterTypes, count);
  let error = codedModuleResolutionError(
    ModuleResolveErrorKind.duplicateBinding,
    "Z0603",
    path,
    `overloads of ${name} can't be told apart: both take (${shared})`,
    laterLine,
    laterColumn,
    1
  );
  error.notes.push(ModuleResolveNote({
    path: copy path,
    line: earlierLine,
    column: earlierColumn,
    length: 1,
    message: `the other overload, ${overloadDisplay(name, earlier)}`,
  }));
  error.help = "overloads must differ in parameter count or in a parameter type; passing modes, return types, and effects do not count";
  throw error;
}

// A type's methods, or its constructors: static and instance methods of one
// name are separate sets, as a call names one or the other.
function requireDistinctTypeMembers(
  in path: String,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in owner: String,
  in members: Array<ModuleMethodSignature>
): void throws ModuleResolveError {
  let later: usize = 0;
  while (later < members.length) {
    const laterMember = view members[later];
    let earlier: usize = 0;
    while (earlier < later) {
      const earlierMember = view members[earlier];
      if (laterMember.overloaded && earlierMember.overloaded && laterMember.name == earlierMember.name
        && laterMember.staticMethod == earlierMember.staticMethod) {
        const name = `${owner}.${laterMember.name}`;
        try requireDistinctMembers(path, modules, moduleIndex, name, earlierMember.signature, earlierMember.line,
          earlierMember.column, laterMember.signature, laterMember.line, laterMember.column);
      }
      earlier = earlier + 1;
    }
    later = later + 1;
  }
}

// Every overload set in every module: its members can be told apart, and
// members published to C, which has no overloading, carry their own names.
export function validateOverloadSets(
  in parsed: Array<ParsedModule>,
  in modules: Array<ResolvedModule>
): void throws ModuleResolveError {
  let moduleIndex: usize = 0;
  while (moduleIndex < modules.length && moduleIndex < parsed.length) {
    const symbols = view modules[moduleIndex].symbols;
    // Only overload members can collide, so compare them with each other
    // rather than every pair of symbols: a module importing a large C header
    // holds tens of thousands of symbols and usually no overloads.
    let members = Array<usize>();
    let index: usize = 0;
    while (index < symbols.length) {
      if (symbols[index].kind == ModuleSymbolKind.functionSymbol && symbols[index].overloaded) members.push(index);
      if (symbols[index].kind == ModuleSymbolKind.structSymbol || symbols[index].kind == ModuleSymbolKind.classSymbol) {
        match (in symbols[index].typeSignature) {
          some(signature) => {
            try requireDistinctTypeMembers(parsed[moduleIndex].path, modules, moduleIndex, symbols[index].name,
              signature.methods);
            try requireDistinctTypeMembers(parsed[moduleIndex].path, modules, moduleIndex, symbols[index].name,
              signature.constructors);
          }
          none => {}
        }
      }
      index = index + 1;
    }
    let laterPosition: usize = 0;
    while (laterPosition < members.length) {
      const later = members[laterPosition];
      const laterSignature = copy symbols[later].functionSignature;
      let earlierPosition: usize = 0;
      while (earlierPosition < laterPosition) {
        const earlier = members[earlierPosition];
        if (symbols[earlier].name == symbols[later].name) {
          match (in symbols[earlier].functionSignature) {
            some(earlierSignature) => match (in laterSignature) {
              some(laterMember) => try requireDistinctMembers(parsed[moduleIndex].path, modules, moduleIndex,
                symbols[later].name, earlierSignature, symbols[earlier].line, symbols[earlier].column, laterMember,
                symbols[later].line, symbols[later].column);
              none => {}
            }
            none => {}
          }
        }
        earlierPosition = earlierPosition + 1;
      }
      laterPosition = laterPosition + 1;
    }
    try requireDistinctCExportNames(parsed[moduleIndex]);
    moduleIndex = moduleIndex + 1;
  }
}

function requireDistinctCExportNames(in module: ParsedModule): void throws ModuleResolveError {
  for (const declaration of module.program.functions) {
    if (!declaration.overloaded || !declaration.nativeCExport || declaration.nativeCName.byteLength > 0) continue;
    for (const other of module.program.functions) {
      if (
        other.offset == declaration.offset
        || other.name != declaration.name
        || !other.overloaded
        || !other.nativeCExport
      ) continue;
      let error = codedModuleResolutionError(
        ModuleResolveErrorKind.duplicateBinding,
        "Z0603",
        module.path,
        `overloads of ${declaration.name} published with @abi(c) each need their own C name`,
        declaration.line,
        declaration.column,
        1
      );
      error.notes.push(ModuleResolveNote({
        path: copy module.path,
        line: other.line,
        column: other.column,
        length: 1,
        message: `another overload of ${declaration.name} is published with @abi(c) here`,
      }));
      error.help = `give each one a distinct name, as in @abi(c, name: "${declaration.name}_${declaration.parameters.length}")`;
      throw error;
    }
  }
}

// Whether any module declares an overload set.
export function programsDeclareOverloads(in parsed: Array<ParsedModule>): boolean {
  for (const module of parsed) {
    for (const declaration of module.program.functions) {
      if (declaration.overloaded) return true;
    }
    for (const aggregate of module.program.aggregates) {
      for (const method of aggregate.methods) {
        if (method.overloaded) return true;
      }
      for (const declared of aggregate.constructors) {
        if (declared.overloaded) return true;
      }
    }
  }
  return false;
}

// The emitted name of the member declared at `offset`, or "" when it is not
// one of an overload set.
function memberNameAt(in members: Array<ModuleMethodSignature>, offset: usize): String {
  for (const member of members) {
    if (member.overloaded && member.offset == offset) return overloadMethodName(member);
  }
  return "";
}

// The emitted name of a method declared on `owner`: its own unless it is a
// member of an overload set.
export function declaredMethodName(
  in module: ResolvedModule,
  in owner: String,
  in method: FunctionDeclaration
): String {
  const typeIndex = moduleSymbolIndex(module, owner);
  if (method.overloaded && typeIndex < module.symbols.length) {
    match (in module.symbols[typeIndex].typeSignature) {
      some(signature) => {
        const name = memberNameAt(signature.methods, method.offset);
        if (name.byteLength > 0) return name;
      }
      none => {}
    }
  }
  return copy method.name;
}

// Lowering and C emission find a function by its name, and a checked call to
// a member of an overload set already names the member by its emitted name
// (overloadMemberName, overloadMethodName). Before lowering, each member's
// declaration takes that name too. A C export without its own
// `@abi(c, name:)` keeps the Z name as its C symbol.
export function nameOverloadDeclarations(inout parsed: Array<ParsedModule>, in graph: ModuleGraph): void {
  let moduleIndex: usize = 0;
  while (moduleIndex < graph.modules.length && moduleIndex < parsed.length) {
    let program = copy parsed[moduleIndex].program;
    let renamed = false;
    let functionIndex: usize = 0;
    while (functionIndex < program.functions.length) {
      if (program.functions[functionIndex].overloaded) {
        const offset = program.functions[functionIndex].offset;
        const symbolIndex = functionSymbolIndexAt(graph.modules[moduleIndex], program.functions[functionIndex].name, offset);
        if (symbolIndex < graph.modules[moduleIndex].symbols.length) {
          const memberName = overloadMemberName(graph.modules[moduleIndex].symbols[symbolIndex]);
          if (program.functions[functionIndex].nativeCExport && program.functions[functionIndex].nativeCName.byteLength == 0) {
            program.functions[functionIndex].nativeCName = copy program.functions[functionIndex].name;
          }
          program.functions[functionIndex].name = copy memberName;
          let declarationIndex: usize = 0;
          while (declarationIndex < program.declarations.length) {
            if (program.declarations[declarationIndex].offset == offset && program.declarations[declarationIndex].overloaded) {
              program.declarations[declarationIndex].name = copy memberName;
            }
            declarationIndex = declarationIndex + 1;
          }
          renamed = true;
        }
      }
      functionIndex = functionIndex + 1;
    }
    let aggregateIndex: usize = 0;
    while (aggregateIndex < program.aggregates.length) {
      const typeIndex = moduleSymbolIndex(graph.modules[moduleIndex], program.aggregates[aggregateIndex].name);
      if (typeIndex < graph.modules[moduleIndex].symbols.length) {
        match (in graph.modules[moduleIndex].symbols[typeIndex].typeSignature) {
          some(signature) => {
            let methodIndex: usize = 0;
            while (methodIndex < program.aggregates[aggregateIndex].methods.length) {
              const name = memberNameAt(signature.methods, program.aggregates[aggregateIndex].methods[methodIndex].offset);
              if (name.byteLength > 0) {
                program.aggregates[aggregateIndex].methods[methodIndex].name = copy name;
                renamed = true;
              }
              methodIndex = methodIndex + 1;
            }
            let constructorIndex: usize = 0;
            while (constructorIndex < program.aggregates[aggregateIndex].constructors.length) {
              const name = memberNameAt(signature.constructors,
                program.aggregates[aggregateIndex].constructors[constructorIndex].offset);
              if (name.byteLength > 0) {
                program.aggregates[aggregateIndex].constructors[constructorIndex].name = copy name;
                renamed = true;
              }
              constructorIndex = constructorIndex + 1;
            }
          }
          none => {}
        }
      }
      aggregateIndex = aggregateIndex + 1;
    }
    if (renamed) parsed[moduleIndex].program = program;
    moduleIndex = moduleIndex + 1;
  }
}

// How well one argument matches one parameter, 1 best: the same type after
// aliases, or a literal at its default type; an integer literal as another
// integer type, or a float literal as `f32`; an integer literal as a float
// type; then any other conversion the trial check accepted. `literal` is
// "integer", "float", "closure", or "" for any other argument, whose
// `argumentType` is its own type ("" when it has none without context).
export function overloadArgumentRank(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in literal: String,
  in argumentType: String,
  in parameterType: String
): usize {
  // A closure is ranked by its shape, which the trial check matched.
  if (literal == "closure") return 1;
  const parameter = transparentTypeName(modules, moduleIndex, parameterType);
  if (literal == "integer") {
    if (parameter == "i32") return 1;
    if (isIntegerTypeName(parameter)) return 2;
    if (isFloatTypeName(parameter)) return 3;
    return 4;
  }
  if (literal == "float") {
    if (parameter == "f64") return 1;
    if (parameter == "f32") return 2;
    return 4;
  }
  if (argumentType.byteLength == 0) return 1;
  return equivalentTypes(modules, moduleIndex, argumentType, parameterType) ? 1 : 4;
}

// Whether `pattern`, naming the type parameters `parameters`, becomes
// `target` once they are bound; `bound` holds what each is bound to so far.
function patternBinds(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in pattern: String,
  in target: String,
  in parameters: Array<String>,
  inout bound: Array<String>
): boolean {
  let parameterIndex: usize = 0;
  while (parameterIndex < parameters.length) {
    if (parameters[parameterIndex] == pattern) {
      if (bound[parameterIndex].byteLength == 0) {
        bound[parameterIndex] = copy target;
        return true;
      }
      return equivalentTypes(modules, moduleIndex, bound[parameterIndex], target);
    }
    parameterIndex = parameterIndex + 1;
  }
  const patternNullable = nullableTargetType(pattern);
  const targetNullable = nullableTargetType(target);
  if (patternNullable.byteLength > 0 || targetNullable.byteLength > 0) {
    if (patternNullable.byteLength == 0 || targetNullable.byteLength == 0) return false;
    return patternBinds(modules, moduleIndex, patternNullable, targetNullable, parameters, inout bound);
  }
  match (fixedArrayShape(pattern)) {
    some(patternArray) => {
      return match (fixedArrayShape(target)) {
        some(targetArray) => patternArray.length == targetArray.length
          && patternBinds(modules, moduleIndex, patternArray.elementType, targetArray.elementType, parameters, inout bound);
        none => false;
      };
    }
    none => {}
  }
  match (genericTypeShape(pattern)) {
    some(patternShape) => {
      const targetShape = match (genericTypeShape(target)) {
        some(shape) => shape;
        none => return false;
      };
      if (
        patternShape.arguments.length != targetShape.arguments.length
        || !equivalentTypes(modules, moduleIndex, patternShape.base, targetShape.base)
      ) return false;
      let argument: usize = 0;
      while (argument < patternShape.arguments.length) {
        if (!patternBinds(modules, moduleIndex, patternShape.arguments[argument], targetShape.arguments[argument],
          parameters, inout bound)) return false;
        argument = argument + 1;
      }
      return true;
    }
    none => {}
  }
  match (nativeFunctionSignature(pattern)) {
    some(patternFunction) => {
      const targetFunction = match (nativeFunctionSignature(target)) {
        some(signature) => signature;
        none => return false;
      };
      if (patternFunction.parameterTypes.length != targetFunction.parameterTypes.length) return false;
      let functionParameter: usize = 0;
      while (functionParameter < patternFunction.parameterTypes.length) {
        if (patternFunction.parameterModes[functionParameter] != targetFunction.parameterModes[functionParameter]) return false;
        if (!patternBinds(modules, moduleIndex, patternFunction.parameterTypes[functionParameter],
          targetFunction.parameterTypes[functionParameter], parameters, inout bound)) return false;
        functionParameter = functionParameter + 1;
      }
      return patternBinds(modules, moduleIndex, patternFunction.returnType, targetFunction.returnType,
        parameters, inout bound);
    }
    none => {}
  }
  return equivalentTypes(modules, moduleIndex, pattern, target);
}

// Whether `general`'s type parameters can be bound so its first `count`
// parameter types equal `specific`'s, with `specific`'s own type parameters
// held opaque.
function bindsToward(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in general: ModuleFunctionSignature,
  in specific: ModuleFunctionSignature,
  count: usize
): boolean {
  const generalOrder = typeParameterAppearanceOrder(general);
  const generalNames = placeholderNames("__z_overload_general_", generalOrder.length);
  const specificOrder = typeParameterAppearanceOrder(specific);
  const specificNames = placeholderNames("__z_overload_specific_", specificOrder.length);
  let bound = Array<String>();
  while (bound.length < generalNames.length) {
    bound.push("");
  }
  let index: usize = 0;
  while (index < count && index < general.parameterTypes.length && index < specific.parameterTypes.length) {
    const pattern = substituteTypeParameterNames(general.parameterTypes[index], generalOrder, generalNames);
    const target = substituteTypeParameterNames(specific.parameterTypes[index], specificOrder, specificNames);
    if (!patternBinds(modules, moduleIndex, pattern, target, generalNames, inout bound)) return false;
    index = index + 1;
  }
  return true;
}

// Whether generic `first` is more specialized than generic `second` at the
// first `count` parameters: `second` can be bound to `first`'s parameter
// types but not the reverse, so `Signal<T>` beats `T`.
export function overloadMoreSpecialized(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in first: ModuleFunctionSignature,
  in second: ModuleFunctionSignature,
  count: usize
): boolean {
  return bindsToward(modules, moduleIndex, second, first, count)
    && !bindsToward(modules, moduleIndex, first, second, count);
}

// Whether `first`'s type-parameter bounds strictly contain `second`'s, by
// type-parameter position, so `T: Hashable` beats `T`.
export function overloadBoundsSuperset(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in first: ModuleFunctionSignature,
  in second: ModuleFunctionSignature
): boolean {
  const firstBounds = boundIdentities(modules, moduleIndex, first);
  const secondBounds = boundIdentities(modules, moduleIndex, second);
  if (firstBounds.length <= secondBounds.length) return false;
  for (const bound of secondBounds) {
    if (!containsName(firstBounds, bound)) return false;
  }
  return true;
}
