import { typeNameFailed } from "./failed-declarations.zs";
import { requireNumericLiteralRange } from "./semantic-expression-types.zs";
import { numberLiteralType } from "./semantic-intrinsics.zs";
import { requireEmbeddedFile } from "./semantic-standard-library.zs";
import {
  AggregateDeclaration,
  ConstructorDeclaration,
  DeclarationKind,
  EnumDeclaration,
  ExpressionKind,
  ExpressionSyntax,
  ExpressionTree,
  FunctionDeclaration,
  ModuleConstantDeclaration,
  Parameter,
  ParameterMode,
  ReceiverMode,
  StatementArena,
  StatementKind,
  TraitDeclaration,
  TypeParameter,
  TypeNameReference,
  TypeReference,
} from "./parser.zs";
import {
  ParsedModule,
  constantIsLiteral,
  embedBytesInitializer,
  moduleSymbolIndex,
  reexportSymbolIndex,
} from "./module-symbols.zs";
import {
  equivalentTypes,
  objcProtocolChain,
  objectiveCClassExtends,
  rebaseTypeName,
  semanticTypeIdentity,
  sourceTypeDisplayName,
  symbolIsZTrait,
  transparentTypeName,
  traitValueBoundProblem,
  traitValueMeetsBound,
  typeSatisfiesTrait,
  typeSymbolLocation,
  weakTargetTypeSupported,
} from "./semantic-type-identities.zs";
import { NativeValueBinding, addValueBinding } from "./semantic-flow-state.zs";
import { keyTypeProblem, typeCanBeKey } from "./semantic-operators.zs";
import {
  NativeFixedArrayShape,
  NativeGenericTypeShape,
  fixedArrayShape,
  genericTypeShape,
  isIntrinsicTypeName,
  isTypeSymbolKind,
  isVectorTypeName,
  nativeFunctionSignature,
  nativeObjCObjectTypeName,
  nullableTargetType,
  qualifiedTypeBase,
  qualifiedTypeMember,
  stringStartsWith,
} from "./semantic-type-shapes.zs";
import {
  DeclarationFailure,
  ErrorReport,
  ModuleResolveError,
  ModuleResolveErrorKind,
  ModuleMethodSignature,
  ModuleSymbolKind,
  ModuleTypeSignature,
  ResolvedModule,
  codedModuleResolutionError,
  moduleResolutionError,
  reportUnresolved,
} from "./semantic-model.zs";
import {
  typeContainsMoveOnlyNative,
  typeContainsStoredView,
  typeContainsSlice,
  typeIsArenaOwnerBundle,
  typeIsNativeObjCReference,
  typeIsRetainedParameterViewAggregate,
  typeIsThreadTransferable,
  typeIsThreadShareable,
  typeNameIsArena,
  substituteGenericType,
} from "./semantic-type-ownership.zs";

struct NativeTypeArity {
  minimum: usize;
  maximum: usize;
}

struct NativeTypeParameterBinding {
  name: String;
  constraints: Array<String>;
}

function validationError(
  kind: ModuleResolveErrorKind,
  in path: String,
  in message: String,
  line: usize,
  column: usize
): ModuleResolveError {
  return moduleResolutionError(kind, path, message, line, column);
}

function moduleHasVisibleType(
  in owner: ResolvedModule,
  in requester: ResolvedModule,
  in name: String
): boolean {
  const index = moduleSymbolIndex(owner, name);
  return index < owner.symbols.length
    && (
      owner.symbols[index].exported
      || (
        owner.symbols[index].packageVisible
        && owner.packageIdentity.byteLength > 0
        && owner.packageIdentity == requester.packageIdentity
      )
    )
    && isTypeSymbolKind(owner.symbols[index].kind);
}

// Whether `owner` re-exports a type as `name`.
function reexportsType(in modules: Array<ResolvedModule>, owner: usize, in name: String): boolean {
  const index = reexportSymbolIndex(modules[owner], name);
  if (index >= modules[owner].reexports.length) return false;
  const originName = copy modules[owner].reexports[index].importedName;
  return match (in modules[owner].reexports[index].targetModule) {
    some(origin) => moduleHasVisibleType(modules[origin], modules[origin], originName);
    none => false;
  };
}

// The types of a C, C++ or Objective-C header are symbols of the module that
// imports it (`native.Point`). Without a header, nothing is known of the name.
function headerHasType(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in header: String,
  in name: String
): boolean {
  if (header.byteLength == 0) return true;
  const index = moduleSymbolIndex(modules[moduleIndex], name);
  return index < modules[moduleIndex].symbols.length
    && isTypeSymbolKind(modules[moduleIndex].symbols[index].kind);
}

// Whether two or more C++ namespaces below `path` declare `name`, so the short
// name means none of them.
export function headerTypeIsAmbiguous(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in header: String,
  in path: String,
  in name: String
): boolean {
  const prefix = `${path}.`;
  const suffix = `.${name}`;
  let matches: usize = 0;
  for (const symbol of modules[moduleIndex].symbols) {
    if (
      (symbol.kind == ModuleSymbolKind.structSymbol || symbol.kind == ModuleSymbolKind.enumSymbol)
      && symbol.foreignHeader == header
      && symbol.name.byteLength > prefix.byteLength + suffix.byteLength
      && stringStartsWith(symbol.name, prefix)
      && symbol.name.copyBytes(symbol.name.byteLength - suffix.byteLength, symbol.name.byteLength) == suffix
    ) matches = matches + 1;
  }
  return matches > 1;
}

// Why `name` names no type: its header says so, or nothing declares it.
function unknownTypeMessage(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in name: String
): String {
  const base = qualifiedTypeBase(name);
  const index = moduleSymbolIndex(modules[moduleIndex], base);
  if (index >= modules[moduleIndex].symbols.length) return `unknown type ${name}`;
  const header = view modules[moduleIndex].symbols[index].foreignHeader;
  if (header.byteLength == 0) return `unknown type ${name}`;
  const member = qualifiedTypeMember(name);
  if (member.byteLength == 0) return `native contract for "${header}" has no checked type "${name}"`;
  if (headerTypeIsAmbiguous(modules, moduleIndex, header, base, member)) {
    return `native type "${member}" is ambiguous across C++ namespaces`;
  }
  return `native contract for "${header}" has no checked type "${member}"`;
}

function hasTypeName(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeBindings: Array<NativeTypeParameterBinding>,
  in name: String
): boolean {
  const base = qualifiedTypeBase(name);
  const member = qualifiedTypeMember(name);
  if (member.byteLength == 0 && isIntrinsicTypeName(base)) return true;
  if (member.byteLength == 0) {
    for (const binding of typeBindings) {
      if (binding.name == base) return true;
    }
  }
  for (const symbol of modules[moduleIndex].symbols) {
    if (symbol.name != base) continue;
    if (member.byteLength > 0) {
      if (symbol.kind != ModuleSymbolKind.namespaceSymbol) {
        if (symbol.kind == ModuleSymbolKind.importedSymbol) {
          return match (in symbol.targetModule) {
            some(target) => false;
            none => headerHasType(modules, moduleIndex, symbol.foreignHeader, name);
          };
        }
        return false;
      }
      return match (in symbol.targetModule) {
        some(target) => moduleHasVisibleType(
          modules[target],
          modules[moduleIndex],
          member
        ) || reexportsType(modules, target, member);
        none => headerHasType(modules, moduleIndex, symbol.foreignHeader, name);
      };
    }
    if (isTypeSymbolKind(symbol.kind)) return true;
    if (symbol.kind != ModuleSymbolKind.importedSymbol) return false;
    return match (in symbol.targetModule) {
      some(target) => moduleHasVisibleType(
        modules[target],
        modules[moduleIndex],
        symbol.importedName
      );
      none => headerHasType(modules, moduleIndex, symbol.foreignHeader, name);
    };
  }
  return false;
}

function copyTypeParameterBindings(
  in bindings: Array<NativeTypeParameterBinding>
): Array<NativeTypeParameterBinding> {
  let copied = Array<NativeTypeParameterBinding>();
  for (const binding of bindings) {
    let constraints = Array<String>();
    for (const constraint of binding.constraints) {
      constraints.push(constraint.copyBytes(0, constraint.byteLength));
    }
    copied.push(NativeTypeParameterBinding({
      name: binding.name.copyBytes(0, binding.name.byteLength),
      constraints,
    }));
  }
  return copied;
}

function intrinsicTypeArity(in name: String): Option<NativeTypeArity> {
  if (
    name == "Array"
    || name == "Slice"
    || name == "Option"
    || name == "Set"
    || name == "Weak"
    || name == "Once"
    || name == "OnceLifetime"
    || name == "Mutex"
    || name == "Channel"
    || name == "Sender"
    || name == "Receiver"
    || name == "SyncSender"
    || name == "SyncReceiver"
    || name == "OneshotSender"
    || name == "ChannelClosed"
    || name == "Channel.Endpoints"
    || name == "Channel.OneshotEndpoints"
  ) return Option.some(NativeTypeArity({ minimum: 1, maximum: 1 }));
  if (name == "Map") {
    return Option.some(NativeTypeArity({ minimum: 2, maximum: 2 }));
  }
  if (name == "Result") {
    return Option.some(NativeTypeArity({ minimum: 2, maximum: 2 }));
  }
  if (name == "Task") {
    return Option.some(NativeTypeArity({ minimum: 1, maximum: 2 }));
  }
  if (isIntrinsicTypeName(name)) {
    return Option.some(NativeTypeArity({ minimum: 0, maximum: 0 }));
  }
  return Option<NativeTypeArity>.none;
}

function invalidTypeArityMessage(
  in name: String,
  in arity: NativeTypeArity,
  received: usize
): String {
  if (arity.minimum == arity.maximum) {
    return `${name} expects ${arity.minimum} type argument(s), received ${received}`;
  }
  return `${name} expects ${arity.minimum} or ${arity.maximum} type argument(s), received ${received}`;
}

function requireTypeArity(
  in module: ParsedModule,
  in name: String,
  in arity: NativeTypeArity,
  received: usize,
  line: usize,
  column: usize
): void throws ModuleResolveError {
  if (received >= arity.minimum && received <= arity.maximum) return;
  const message = invalidTypeArityMessage(name, arity, received);
  throw validationError(
    ModuleResolveErrorKind.typeMismatch,
    module.path,
    message,
    line,
    column
  );
}

// The parser takes a number as a type argument of any type called `Vector`.
// Only std/simd's has one, for the four shapes that fill 16 bytes.
function requireVectorShape(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in name: String,
  in shape: NativeGenericTypeShape,
  line: usize,
  column: usize
): void throws ModuleResolveError {
  const declared = match (typeSymbolLocation(modules, moduleIndex, shape.base)) {
    some(_) => true;
    none => false;
  };
  for (const argument of shape.arguments) {
    if (declared && argument.byteAt(0) >= 48 && argument.byteAt(0) <= 57) throw validationError(
      ModuleResolveErrorKind.typeMismatch, module.path,
      `${argument} is not a type; only the Vector of "std/simd" takes a number here`, line, column
    );
  }
  if (declared || isVectorTypeName(name)) return;
  throw validationError(
    ModuleResolveErrorKind.typeMismatch, module.path,
    `there is no ${name}: a vector holds 16 bytes, as Vector<f32, 4>, Vector<f64, 2>, Vector<i32, 4>, or Vector<u8, 16>`,
    line, column
  );
}

// Weak<T> targets an object (see weakTargetTypeSupported). A type parameter
// is checked where it is bound.
function weakTargetSupported(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeBindings: Array<NativeTypeParameterBinding>,
  in target: String
): boolean {
  return boundTypeParameter(typeBindings, target) || weakTargetTypeSupported(modules, moduleIndex, target);
}

function boundTypeParameter(in typeBindings: Array<NativeTypeParameterBinding>, in name: String): boolean {
  for (const binding of typeBindings) {
    if (binding.name == name) return true;
  }
  return false;
}

function mutexPayloadTypeSupported(in name: String): boolean {
  if (
    name == "void"
    || stringStartsWith(name, "view ")
    || stringStartsWith(name, "Slice<")
  ) return false;
  match (genericTypeShape(name)) {
    some(generic) => {
      if (
        generic.base == "Once"
        || generic.base == "OnceLifetime"
        || generic.base == "Mutex"
        || generic.base == "Channel"
        || generic.base == "Sender"
        || generic.base == "Receiver"
        || generic.base == "SyncSender"
        || generic.base == "SyncReceiver"
        || generic.base == "OneshotSender"
        || generic.base == "Channel.Endpoints"
        || generic.base == "Channel.OneshotEndpoints"
        || generic.base == "Task"
      ) return false;
      for (const argument of generic.arguments) {
        if (!mutexPayloadTypeSupported(argument)) return false;
      }
    }
    none => {}
  }
  return true;
}

function typeParameterSatisfiesTrait(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in bindings: Array<NativeTypeParameterBinding>,
  in parameter: String,
  in requiredTrait: String
): boolean {
  const requiredLocation = match (typeSymbolLocation(
    modules,
    moduleIndex,
    requiredTrait
  )) {
    some(location) => location;
    none => return false;
  };
  // A generic trait constraint satisfies only the same type arguments.
  const genericArguments = match (genericTypeShape(requiredTrait)) {
    some(_) => true;
    none => false;
  };
  let bindingIndex = bindings.length;
  while (bindingIndex > 0) {
    bindingIndex = bindingIndex - 1;
    if (bindings[bindingIndex].name != parameter) continue;
    for (const constraint of bindings[bindingIndex].constraints) {
      if (constraint == requiredTrait || objectiveCClassExtends(modules, moduleIndex, constraint, requiredTrait)) return true;
      match (typeSymbolLocation(modules, moduleIndex, constraint)) {
        some(location) => {
          if (
            location.moduleIndex == requiredLocation.moduleIndex
            && location.symbolIndex == requiredLocation.symbolIndex
            && (!genericArguments || equivalentTypes(modules, moduleIndex, constraint, requiredTrait))
          ) return true;
        }
        none => {}
      }
    }
    return false;
  }
  return false;
}

function validateGenericTypeConstraints(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeBindings: Array<NativeTypeParameterBinding>,
  in generic: NativeGenericTypeShape,
  in signature: ModuleTypeSignature,
  signatureModuleIndex: usize,
  line: usize,
  column: usize
): void throws ModuleResolveError {
  for (const constraint of signature.typeParameterConstraints) {
    let argument = "";
    let parameterIndex: usize = 0;
    while (parameterIndex < signature.typeParameters.length) {
      if (signature.typeParameters[parameterIndex] == constraint.parameter) {
        argument = generic.arguments[parameterIndex].copyBytes(
          0,
          generic.arguments[parameterIndex].byteLength
        );
        break;
      }
      parameterIndex = parameterIndex + 1;
    }
    if (argument.byteLength == 0) continue;
    const rebasedTrait = rebaseTypeName(
      modules,
      signatureModuleIndex,
      moduleIndex,
      constraint.traitName
    );
    // `Pair<U, S: Holder<U>>` requires the trait at this instance's `U`.
    let substitutions = Array<NativeValueBinding>();
    let substitutionIndex: usize = 0;
    while (substitutionIndex < signature.typeParameters.length && substitutionIndex < generic.arguments.length) {
      addValueBinding(inout substitutions, signature.typeParameters[substitutionIndex],
        generic.arguments[substitutionIndex]);
      substitutionIndex = substitutionIndex + 1;
    }
    const requiredTrait = substituteGenericType(rebasedTrait, substitutions);
    if (
      typeSatisfiesTrait(modules, moduleIndex, argument, requiredTrait)
      || typeParameterSatisfiesTrait(
        modules,
        moduleIndex,
        typeBindings,
        argument,
        requiredTrait
      )
      || traitValueMeetsBound(modules, moduleIndex, argument, requiredTrait)
      || objectiveCClassExtends(modules, moduleIndex, argument, requiredTrait)
    ) continue;
    const displayedArgument = sourceTypeDisplayName(
      modules,
      moduleIndex,
      argument
    );
    const displayedTrait = sourceTypeDisplayName(
      modules,
      moduleIndex,
      requiredTrait
    );
    const problem = traitValueBoundProblem(modules, moduleIndex, argument, requiredTrait);
    throw validationError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      `${displayedArgument} does not satisfy ${displayedTrait} for ${constraint.parameter} in "${generic.base}"${problem}`,
      line,
      column
    );
  }
}

// Mirrors Stage 0: `T | null` is an imported Objective-C reference or a
// nullable native handle; optional Z values use Option<T>. A foreign name
// with no attached contract stays unchecked here, as in hasTypeName.
function nullableTargetSupported(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in target: String
): boolean {
  if (typeIsNativeObjCReference(modules, moduleIndex, target)) return true;
  const actual = transparentTypeName(modules, moduleIndex, target);
  if (isIntrinsicTypeName(actual)) return false;
  match (genericTypeShape(actual)) {
    some(generic) => {
      if (isIntrinsicTypeName(generic.base)) return false;
    }
    none => {}
  }
  return match (typeSymbolLocation(modules, moduleIndex, actual)) {
    some(location) => match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
      some(signature) => signature.foreignKind == "handle";
      none => false;
    }
    none => true;
  };
}

function validateTypeNameShape(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeBindings: Array<NativeTypeParameterBinding>,
  in name: String,
  line: usize,
  column: usize,
  allowInferredGeneric: boolean
): void throws ModuleResolveError {
  // `(A) => B | null` is a function type whose return is nullable.
  const functionType = match (nativeFunctionSignature(name)) {
    some(_) => true;
    none => false;
  };
  const nullableTarget = nullableTargetType(name);
  if (nullableTarget.byteLength > 0 && !functionType) {
    if (!nullableTargetSupported(modules, moduleIndex, nullableTarget)) {
      const resolvedTarget = transparentTypeName(modules, moduleIndex, nullableTarget);
      const displayed = sourceTypeDisplayName(modules, moduleIndex, resolvedTarget);
      throw validationError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        `"${displayed} | null" currently requires an imported Objective-C reference type`,
        line,
        column
      );
    }
    try validateTypeNameShape(
      module,
      modules,
      moduleIndex,
      typeBindings,
      nullableTarget,
      line,
      column,
      false
    );
    return;
  }
  if (stringStartsWith(name, "view ")) {
    const target = name.copyBytes(5, name.byteLength);
    try validateTypeNameShape(
      module,
      modules,
      moduleIndex,
      typeBindings,
      target,
      line,
      column,
      false
    );
    return;
  }
  match (fixedArrayShape(name)) {
    some(array) => {
      const { elementType } = copy array;
      try validateTypeNameShape(
        module,
        modules,
        moduleIndex,
        typeBindings,
        elementType,
        line,
        column,
        false
      );
      return;
    }
    none => {}
  }
  match (nativeFunctionSignature(name)) {
    some(signature) => {
      for (const parameterType of signature.parameterTypes) {
        try validateTypeNameShape(
          module,
          modules,
          moduleIndex,
          typeBindings,
          parameterType,
          line,
          column,
          false
        );
      }
      try validateTypeNameShape(
        module,
        modules,
        moduleIndex,
        typeBindings,
        signature.returnType,
        line,
        column,
        false
      );
      if (signature.errorType.byteLength > 0) try validateTypeNameShape(
        module,
        modules,
        moduleIndex,
        typeBindings,
        signature.errorType,
        line,
        column,
        false
      );
      return;
    }
    none => {}
  }
  match (genericTypeShape(name)) {
    some(generic) => {
      const genericBase = generic.base.copyBytes(0, generic.base.byteLength);
      const genericArgumentCount = generic.arguments.length;
      if (genericBase == "Vector") try requireVectorShape(module, modules, moduleIndex, name, generic, line, column);
      if (transparentTypeName(modules, moduleIndex, genericBase) == nativeObjCObjectTypeName) {
        try requireTypeArity(module, genericBase, NativeTypeArity({ minimum: 0, maximum: 0 }), genericArgumentCount, line, column);
      }
      for (const argument of generic.arguments) {
        try validateTypeNameShape(
          module,
          modules,
          moduleIndex,
          typeBindings,
          argument,
          line,
          column,
          false
        );
      }
      match (intrinsicTypeArity(genericBase)) {
        some(arity) => try requireTypeArity(
          module,
          genericBase,
          arity,
          genericArgumentCount,
          line,
          column
        );
        none => {}
      }
      if (
        genericBase == "Once"
        || genericBase == "OnceLifetime"
      ) {
        try requireSafeOncePayload(
          module,
          modules,
          moduleIndex,
          name,
          line,
          column
        );
      }
      if (
        genericBase == "Mutex"
        && genericArgumentCount == 1
        && !mutexPayloadTypeSupported(generic.arguments[0])
      ) {
        throw validationError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          `Mutex cannot own ${generic.arguments[0]} in the first synchronization tier`,
          line,
          column
        );
      }
      if ((genericBase == "Map" || genericBase == "Set") && genericArgumentCount > 0
        && !boundTypeParameter(typeBindings, generic.arguments[0])
        && !typeCanBeKey(modules, moduleIndex, generic.arguments[0])) {
        const problem = keyTypeProblem(genericBase, generic.arguments[0]);
        throw validationError(ModuleResolveErrorKind.typeMismatch, module.path, problem, line, column);
      }
      if (
        genericBase == "Weak"
        && genericArgumentCount == 1
        && !weakTargetSupported(modules, moduleIndex, typeBindings, generic.arguments[0])
      ) {
        throw validationError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          `Weak requires a class type, found "${generic.arguments[0]}"`,
          line,
          column
        );
      }
      match (typeSymbolLocation(modules, moduleIndex, genericBase)) {
        some(location) => {
          match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
            some(signature) => {
              try requireTypeArity(
                module,
                genericBase,
                NativeTypeArity({
                  minimum: signature.typeParameters.length,
                  maximum: signature.typeParameters.length,
                }),
                genericArgumentCount,
                line,
                column
              );
              try validateGenericTypeConstraints(
                module,
                modules,
                moduleIndex,
                typeBindings,
                generic,
                signature,
                location.moduleIndex,
                line,
                column
              );
              // A field of a type parameter holds its argument, and `void`
              // has no value to hold.
              let voidIndex: usize = 0;
              while (voidIndex < signature.typeParameters.length && voidIndex < generic.arguments.length) {
                if (generic.arguments[voidIndex] == "void") {
                  for (const field of signature.fields) {
                    if (!field.classProperty && field.typeName == signature.typeParameters[voidIndex]) {
                      throw validationError(ModuleResolveErrorKind.typeMismatch, module.path,
                        "void is not a value type", line, column);
                    }
                  }
                }
                voidIndex = voidIndex + 1;
              }
            }
            none => {}
          }
        }
        none => {}
      }
      return;
    }
    none => {}
  }
  if (allowInferredGeneric) return;
  match (typeSymbolLocation(modules, moduleIndex, name)) {
    some(location) => {
      match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
        some(signature) => {
          try requireTypeArity(module, name, NativeTypeArity({ minimum: signature.typeParameters.length, maximum: signature.typeParameters.length }), 0, line, column);
          return;
        }
        none => {}
      }
    }
    none => {}
  }
  if (name == "Vector") {
    let parameter = false;
    for (const binding of typeBindings) {
      if (binding.name == name) parameter = true;
    }
    const bare = NativeGenericTypeShape({ base: copy name, arguments: Array<String>() });
    if (!parameter) try requireVectorShape(module, modules, moduleIndex, name, bare, line, column);
  }
  // A resolved source declaration (for example a user's Receiver class) owns
  // its arity. Only unresolved intrinsic names use the standard fallback.
  match (intrinsicTypeArity(name)) {
    some(arity) => try requireTypeArity(module, name, arity, 0, line, column);
    none => {}
  }
}

function validateTypeReferenceMode(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeBindings: Array<NativeTypeParameterBinding>,
  in type: TypeReference,
  allowInferredGeneric: boolean
): void throws ModuleResolveError {
  for (const reference of type.references) {
    if (hasTypeName(modules, moduleIndex, typeBindings, reference.name)) continue;
    const message = unknownTypeMessage(modules, moduleIndex, reference.name);
    let error = validationError(
      ModuleResolveErrorKind.unknownType,
      module.path,
      message,
      reference.line,
      reference.column
    );
    error.dependent = typeNameFailed(modules, moduleIndex, reference.name);
    throw error;
  }
  const typeName = type.name.copyBytes(0, type.name.byteLength);
  const typeLine = type.line;
  const typeColumn = type.column;
  try validateTypeNameShape(
    module,
    modules,
    moduleIndex,
    typeBindings,
    typeName,
    typeLine,
    typeColumn,
    allowInferredGeneric
  );
}

// `void` has no value to hold, so a parameter or field cannot have it (Stage
// 0's rule). A return type, and a generic result, may.
function requireValueTypeReference(
  in module: ParsedModule,
  in type: TypeReference
): void throws ModuleResolveError {
  if (type.name == "void") throw validationError(
    ModuleResolveErrorKind.typeMismatch,
    module.path,
    "void is not a value type",
    type.line,
    type.column
  );
}

function validateTypeReference(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeBindings: Array<NativeTypeParameterBinding>,
  in type: TypeReference
): void throws ModuleResolveError {
  try validateTypeReferenceMode(
    module,
    modules,
    moduleIndex,
    typeBindings,
    type,
    false
  );
}

function typeParameterBindings(
  in inherited: Array<NativeTypeParameterBinding>,
  in parameters: Array<TypeParameter>
): Array<NativeTypeParameterBinding> {
  let bindings = copyTypeParameterBindings(inherited);
  for (const parameter of parameters) {
    let constraints = Array<String>();
    for (const constraint of parameter.constraints) {
      constraints.push(constraint.name.copyBytes(0, constraint.name.byteLength));
    }
    bindings.push(NativeTypeParameterBinding({
      name: parameter.name.copyBytes(0, parameter.name.byteLength),
      constraints,
    }));
  }
  return bindings;
}

function validateTypeParameters(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in inherited: Array<NativeTypeParameterBinding>,
  in parameters: Array<TypeParameter>
): Array<NativeTypeParameterBinding> throws ModuleResolveError {
  const bindings = typeParameterBindings(inherited, parameters);
  let position: usize = 0;
  for (const parameter of parameters) {
    // A type parameter is a new name, so it can't repeat a type in view.
    let taken = boundTypeParameter(inherited, parameter.name);
    let earlier: usize = 0;
    while (earlier < position) {
      if (parameters[earlier].name == parameter.name) taken = true;
      earlier = earlier + 1;
    }
    match (intrinsicTypeArity(parameter.name)) {
      some(_) => taken = true;
      none => {}
    }
    match (typeSymbolLocation(modules, moduleIndex, parameter.name)) {
      some(_) => taken = true;
      none => {}
    }
    if (taken) {
      throw validationError(ModuleResolveErrorKind.typeMismatch, module.path,
        `"${parameter.name}" is already a type here; give the type parameter another name`,
        parameter.line, parameter.column);
    }
    position = position + 1;
    for (const constraint of parameter.constraints) {
      try validateTypeReference(module, modules, moduleIndex, bindings, constraint);
    }
  }
  return bindings;
}

function validateExpressionTypes(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeBindings: Array<NativeTypeParameterBinding>,
  in expression: ExpressionSyntax
): void throws ModuleResolveError {
  match (in expression.tree) {
    some(tree) => {
      let nodeIndex: usize = 0;
      while (nodeIndex < tree.nodes.length) {
        const allowInferredGeneric = tree.nodes[nodeIndex].kind == ExpressionKind.newExpression;
        for (const type of tree.nodes[nodeIndex].typeReferences) {
          try validateTypeReferenceMode(
            module,
            modules,
            moduleIndex,
            typeBindings,
            type,
            allowInferredGeneric
          );
        }
        // The parser keeps only the arguments of `instanceof Box<i32>` as
        // types; the whole type has bounds to meet too.
        if (tree.nodes[nodeIndex].value == "instanceof" && tree.nodes[nodeIndex].children.length == 2) {
          const target = view tree.nodes[tree.nodes[nodeIndex].children[1]];
          if (target.typeReferences.length > 0) {
            try validateTypeReference(module, modules, moduleIndex, typeBindings, TypeReference({
              name: copy target.value, references: Array<TypeNameReference>(), offset: target.offset,
              line: target.line, column: target.column,
            }));
          }
        }
        nodeIndex = nodeIndex + 1;
      }
    }
    none => {}
  }
}

// The types a statement writes, its own and those in its expressions.
function validateStatementTypes(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeBindings: Array<NativeTypeParameterBinding>,
  in arena: StatementArena,
  index: usize,
  inout report: ErrorReport
): void throws ModuleResolveError {
  match (in arena.nodes[index].typeAnnotation) {
    some(type) => match (attempt validateTypeReference(module, modules, moduleIndex, typeBindings, type)) {
      success => {}
      failure(error) => {
        report.unresolved.push(type.offset);
        throw error;
      }
    }
    none => {}
  }
  match (in arena.nodes[index].expression) {
    some(expression) => try validateExpressionTypes(module, modules, moduleIndex, typeBindings, expression);
    none => {}
  }
  match (in arena.nodes[index].secondExpression) {
    some(expression) => try validateExpressionTypes(module, modules, moduleIndex, typeBindings, expression);
    none => {}
  }
}

function validateArenaTypes(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeBindings: Array<NativeTypeParameterBinding>,
  in arena: StatementArena,
  inout report: ErrorReport
): void throws ModuleResolveError {
  let index: usize = 0;
  while (index < arena.nodes.length) {
    report.place = arena.nodes[index].offset;
    match (attempt validateStatementTypes(module, modules, moduleIndex, typeBindings, arena, index, inout report)) {
      success => {}
      failure(error) => try reportUnresolved(error, inout report);
    }
    index = index + 1;
  }
}

// Declaration rules for a `view T` result, as in Stage 0. A method's view is
// tied to an immutable value-struct receiver; a function's view to its `in`
// inputs. Neither may cross a suspension or an error path.
function validateViewReturn(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in declaration: FunctionDeclaration,
  method: boolean,
  valueStructMethod: boolean
): void throws ModuleResolveError {
  // `Option<view T>` is a view result as well, under the same rules.
  let returned = copy declaration.returnType.name;
  match (genericTypeShape(returned)) {
    some(generic) => {
      if (generic.base == "Option" && generic.arguments.length == 1) {
        returned = copy generic.arguments[0];
      }
    }
    none => {}
  }
  if (!stringStartsWith(returned, "view ")) return;
  const target = returned.copyBytes(5, returned.byteLength);
  // A returned text carries its address and length. In an Option it is still a
  // pointer to the text's own storage, which a part of a text doesn't have.
  const textTarget = declaration.returnType.name == "view String";
  let structTarget = false;
  let borrowedHandle = false;
  match (typeSymbolLocation(modules, moduleIndex, target)) {
    some(location) => {
      const symbol = view modules[location.moduleIndex].symbols[location.symbolIndex];
      match (in symbol.typeSignature) {
        some(signature) => {
          structTarget = symbol.kind == ModuleSymbolKind.structSymbol
            && signature.foreignNativeName.byteLength == 0;
          borrowedHandle = signature.foreignKind == "handle"
            && signature.foreignResourceRelease.byteLength == 0;
        }
        none => structTarget = symbol.kind == ModuleSymbolKind.structSymbol;
      }
    }
    none => {}
  }
  const throwing = match (in declaration.errorType) {
    some(_) => true;
    none => false;
  };
  let message = "";
  if (method) {
    if (!valueStructMethod) {
      message = "the zero-overhead view tier requires a value-struct owner";
    } else if (
      declaration.staticMethod
      || declaration.asynchronous
      || declaration.receiverMode != ReceiverMode.none
      || throwing
    ) {
      message = "a view return requires a synchronous, non-throwing borrowed instance method";
    } else if (!structTarget && !textTarget) {
      message = "the first view tier requires a concrete Z struct target";
    }
  } else if (
    declaration.asynchronous
    || throwing
    || declaration.rawLanguage.byteLength > 0
  ) {
    message = "a parameter-provenanced view result requires a synchronous, non-throwing Z function";
  } else if (!structTarget && !borrowedHandle && !textTarget) {
    message = "the first parameter-view tier requires a concrete Z struct or borrowed native handle target";
  }
  if (message.byteLength > 0) throw codedModuleResolutionError(
    ModuleResolveErrorKind.typeMismatch,
    "Z0206",
    module.path,
    message,
    declaration.returnType.line,
    declaration.returnType.column,
    1
  );
}

// One function's parameters have distinct names.
function requireDistinctParameters(
  in module: ParsedModule, in parameters: Array<Parameter>
): void throws ModuleResolveError {
  let index: usize = 0;
  while (index < parameters.length) {
    let earlier: usize = 0;
    while (earlier < index) {
      if (parameters[earlier].name == parameters[index].name) throw validationError(
        ModuleResolveErrorKind.duplicateBinding, module.path,
        `duplicate parameter "${parameters[index].name}"`, parameters[index].line, parameters[index].column
      );
      earlier = earlier + 1;
    }
    index = index + 1;
  }
}

function validateFunctionTypes(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in inherited: Array<NativeTypeParameterBinding>,
  in declaration: FunctionDeclaration,
  method: boolean,
  valueStructMethod: boolean,
  in ownerAffinity: String,
  inout report: ErrorReport
): void throws ModuleResolveError {
  if (declaration.threadContract.byteLength > 0) {
    if (declaration.threadContract != "thread.any") throw validationError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      "callable thread contracts currently support only `@thread(any)`",
      declaration.line,
      declaration.column
    );
    // A method's `@thread(any)` opts it out of its type's `@thread(main)`.
    if (method && ownerAffinity != "thread.main") throw validationError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      `\`@thread(any)\` on method "${declaration.name}" opts out of its type's \`@thread(main)\`, but its type is not marked \`@thread(main)\``,
      declaration.line,
      declaration.column
    );
    let suspending = declaration.asynchronous;
    match (genericTypeShape(declaration.returnType.name)) {
      some(generic) => {
        if (
          generic.base == "Generator"
          || generic.base == "AsyncGenerator"
        ) suspending = true;
      }
      none => {}
    }
    if (suspending) throw validationError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      "`@thread(any)` currently requires a synchronous function",
      declaration.line,
      declaration.column
    );
  }
  const bindings = try validateTypeParameters(
    module,
    modules,
    moduleIndex,
    inherited,
    declaration.typeParameters
  );
  // A generator's frame outlives the call that made it, so it cannot hold a
  // parameter the caller only lent (Stage 0, Z0206).
  let yields = false;
  if (!declaration.asynchronous && stringStartsWith(declaration.returnType.name, "Generator<")) {
    for (const node of declaration.body.nodes) {
      if (node.kind == StatementKind.yieldStatement) yields = true;
    }
  }
  try requireDistinctParameters(module, declaration.parameters);
  for (const parameter of declaration.parameters) {
    try validateTypeReference(module, modules, moduleIndex, bindings, parameter.type);
    try requireValueTypeReference(module, parameter.type);
    if (yields && parameter.mode != ParameterMode.value) throw codedModuleResolutionError(
      ModuleResolveErrorKind.typeMismatch, "Z0206", module.path,
      "a cold generator cannot retain borrowed parameter storage",
      parameter.line, parameter.column, 1
    );
    if (parameter.mode != ParameterMode.value) {
      const passedType = transparentTypeName(modules, moduleIndex, parameter.type.name);
      if (passedType == "cstring") throw validationError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        "cstring already represents a borrowed C string; it cannot use in, inout, or out",
        parameter.line,
        parameter.column
      );
    }
    if (
      parameter.mode == ParameterMode.output
      && typeContainsMoveOnlyNative(modules, moduleIndex, parameter.type.name, 0)
    ) throw codedModuleResolutionError(
      ModuleResolveErrorKind.typeMismatch, "Z0240", module.path,
      `out parameter "${parameter.name}" cannot use move-only native storage in the first C++ ownership tier`,
      parameter.line, parameter.column, 1
    );
    let parameterViewVisiting = Array<String>();
    if (typeContainsStoredView(
      modules,
      moduleIndex,
      parameter.type.name,
      parameterViewVisiting
    )) {
      const arenaBundle = typeIsArenaOwnerBundle(
        modules,
        moduleIndex,
        parameter.type.name
      );
      const directView = stringStartsWith(parameter.type.name, "view ");
      if (
        directView
        || declaration.asynchronous
        || (!arenaBundle && parameter.mode != ParameterMode.input)
        || (
          arenaBundle
          && parameter.mode != ParameterMode.input
          && parameter.mode != ParameterMode.value
        )
      ) {
        const message = directView
          ? "view is a receiver-tied return capability, not a parameter type"
          : arenaBundle && declaration.asynchronous
            ? "an Arena-owned graph bundle cannot cross async suspension in the first region tier"
            : arenaBundle
              ? "an Arena-owned graph bundle accepts only synchronous owned or immutable in parameters"
              : "a view-bearing value can only enter a synchronous immutable in parameter";
        throw validationError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          message,
          parameter.type.line,
          parameter.type.column
        );
      }
    }
  }
  try validateTypeReference(module, modules, moduleIndex, bindings, declaration.returnType);
  if (typeContainsSlice(modules, moduleIndex, declaration.returnType.name)) {
    throw validationError(ModuleResolveErrorKind.typeMismatch, module.path,
      "returning Slice values requires an explicit lifetime contract and is not implemented yet",
      declaration.returnType.line, declaration.returnType.column);
  }
  let returnViewVisiting = Array<String>();
  if (typeContainsStoredView(
    modules,
    moduleIndex,
    declaration.returnType.name,
    returnViewVisiting
  )) {
    const retainedParameterViewAggregate =
      typeIsRetainedParameterViewAggregate(
        modules,
        moduleIndex,
        declaration.returnType.name
      );
    let directReceiverView = stringStartsWith(
      declaration.returnType.name,
      "view "
    );
    match (genericTypeShape(declaration.returnType.name)) {
      some(generic) => {
        if (
          generic.base == "Option"
          && generic.arguments.length == 1
          && stringStartsWith(generic.arguments[0], "view ")
        ) directReceiverView = true;
      }
      none => {}
    }
    if (
      !directReceiverView
      && !typeIsArenaOwnerBundle(
        modules,
        moduleIndex,
        declaration.returnType.name
      )
      && !retainedParameterViewAggregate
    ) throw validationError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      "view values cannot be nested inside returned storage",
      declaration.returnType.line,
      declaration.returnType.column
    );
    if (retainedParameterViewAggregate) {
      let throwing = false;
      match (in declaration.errorType) {
        some(_) => throwing = true;
        none => {}
      }
      if (
        declaration.asynchronous
        || throwing
        || (
          method
          && (
            !valueStructMethod
            || declaration.staticMethod
            || declaration.receiverMode == ReceiverMode.inputOutput
            || declaration.receiverMode == ReceiverMode.move
          )
        )
      ) {
        let message = "a retained parameter-provenanced view aggregate must be returned by a synchronous non-throwing function";
        if (method) {
          message = "a retained view-bearing aggregate return requires a synchronous, non-throwing borrowed value-struct method";
        }
        throw validationError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          message,
          declaration.returnType.line,
          declaration.returnType.column
        );
      }
    }
    if (
      declaration.asynchronous
      && typeIsArenaOwnerBundle(
        modules,
        moduleIndex,
        declaration.returnType.name
      )
    ) throw validationError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      "an Arena-owned graph bundle cannot cross async suspension in the first region tier",
      declaration.returnType.line,
      declaration.returnType.column
    );
  }
  match (in declaration.errorType) {
    some(error) => try validateTypeReference(module, modules, moduleIndex, bindings, error);
    none => {}
  }
  try validateArenaTypes(module, modules, moduleIndex, bindings, declaration.body, inout report);
}

function validateConstructorTypes(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeBindings: Array<NativeTypeParameterBinding>,
  in declaration: ConstructorDeclaration,
  inout report: ErrorReport
): void throws ModuleResolveError {
  try requireDistinctParameters(module, declaration.parameters);
  for (const parameter of declaration.parameters) {
    try validateTypeReference(module, modules, moduleIndex, typeBindings, parameter.type);
    try requireValueTypeReference(module, parameter.type);
    let parameterViewVisiting = Array<String>();
    if (typeContainsStoredView(
      modules,
      moduleIndex,
      parameter.type.name,
      parameterViewVisiting
    )) {
      const directView = stringStartsWith(parameter.type.name, "view ");
      if (directView || parameter.mode != ParameterMode.input) {
        const message = directView
          ? "view is a receiver-tied return capability, not a parameter type"
          : "a view-bearing value can only enter a synchronous immutable in parameter";
        throw validationError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          message,
          parameter.type.line,
          parameter.type.column
        );
      }
    }
  }
  match (in declaration.errorType) {
    some(error) => try validateTypeReference(module, modules, moduleIndex, typeBindings, error);
    none => {}
  }
  try validateArenaTypes(module, modules, moduleIndex, typeBindings, declaration.body, inout report);
}

// A trait requirement, after the trait's type parameters take the
// `implements` arguments, read in the implementing module.
function requirementTypeMatches(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  traitModuleIndex: usize,
  in actual: String,
  in required: String,
  in substitutions: Array<NativeValueBinding>
): boolean {
  const rebased = rebaseTypeName(modules, traitModuleIndex, moduleIndex, required);
  const substituted = substituteGenericType(rebased, substitutions);
  return equivalentTypes(modules, moduleIndex, actual, substituted);
}

function methodMatchesRequirement(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  traitModuleIndex: usize,
  in actual: ModuleMethodSignature,
  in requirement: ModuleMethodSignature,
  in substitutions: Array<NativeValueBinding>
): boolean {
  if (actual.receiverMode != requirement.receiverMode) return false;
  if (actual.signature.asynchronous != requirement.signature.asynchronous) return false;
  if (actual.signature.typeParameters.length != requirement.signature.typeParameters.length) return false;
  if (actual.signature.parameterTypes.length != requirement.signature.parameterTypes.length) return false;
  if (!requirementTypeMatches(modules, moduleIndex, traitModuleIndex,
    actual.signature.returnType, requirement.signature.returnType, substitutions)) return false;
  if (!requirementTypeMatches(modules, moduleIndex, traitModuleIndex,
    actual.signature.errorType, requirement.signature.errorType, substitutions)) return false;
  let index: usize = 0;
  while (index < actual.signature.parameterTypes.length) {
    if (actual.signature.parameterModes[index] != requirement.signature.parameterModes[index]) return false;
    if (!requirementTypeMatches(modules, moduleIndex, traitModuleIndex,
      actual.signature.parameterTypes[index], requirement.signature.parameterTypes[index],
      substitutions)) return false;
    index = index + 1;
  }
  return true;
}

// What an `implements` entry binds its trait's type parameters to.
function traitSubstitutions(in traitSignature: ModuleTypeSignature, in implemented: String): Array<NativeValueBinding> {
  let substitutions = Array<NativeValueBinding>();
  match (genericTypeShape(implemented)) {
    some(shape) => {
      let index: usize = 0;
      while (index < traitSignature.typeParameters.length && index < shape.arguments.length) {
        addValueBinding(inout substitutions, traitSignature.typeParameters[index], shape.arguments[index]);
        index = index + 1;
      }
    }
    none => {}
  }
  return substitutions;
}

// The methods of a type that satisfy the requirement `name` of a trait it
// implements, as places among its methods. `implemented` is the entry in its
// `implements` list. Conformance has checked a single method's signature; of
// an overload set, the member with the identical signature satisfies it.
export function traitRequirementMethods(
  in modules: Array<ResolvedModule>,
  ownerModuleIndex: usize,
  ownerSymbolIndex: usize,
  in implemented: String,
  in name: String
): Array<usize> {
  let satisfying = Array<usize>();
  const location = match (typeSymbolLocation(modules, ownerModuleIndex, implemented)) {
    some(found) => found;
    none => return satisfying;
  };
  match (in modules[ownerModuleIndex].symbols[ownerSymbolIndex].typeSignature) {
    some(owner) => match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
      some(traitSignature) => {
        const substitutions = traitSubstitutions(traitSignature, implemented);
        for (const requirement of traitSignature.methods) {
          if (requirement.staticMethod || requirement.name != name) continue;
          let index: usize = 0;
          while (index < owner.methods.length) {
            const method = view owner.methods[index];
            if (!method.staticMethod && method.name == name && (!method.overloaded
              || methodMatchesRequirement(modules, ownerModuleIndex, location.moduleIndex, method,
                requirement, substitutions))) satisfying.push(index);
            index = index + 1;
          }
        }
      }
      none => {}
    }
    none => {}
  }
  return satisfying;
}

// Each requirement of an implemented Z trait must be an instance method with
// the same signature: a trait value calls through these methods, so a gap
// would be a missing method at run time. An implementation may be less
// isolated than its requirement (callers that know only the trait still
// prove the executor), never more.
function validateTraitConformance(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in declaration: AggregateDeclaration,
  in implemented: TypeReference
): void throws ModuleResolveError {
  const location = match (typeSymbolLocation(
    modules,
    moduleIndex,
    implemented.name
  )) {
    some(value) => value;
    none => return;
  };
  const kind = modules[location.moduleIndex].symbols[location.symbolIndex].kind;
  if (kind != ModuleSymbolKind.traitSymbol) return;
  const zTrait = symbolIsZTrait(modules[location.moduleIndex].symbols[location.symbolIndex]);
  const traitName = copy modules[location.moduleIndex].symbols[location.symbolIndex].name;
  const ownerIndex = moduleSymbolIndex(modules[moduleIndex], declaration.name);
  match (in modules[location.moduleIndex].symbols[
    location.symbolIndex
  ].typeSignature) {
    some(signature) => {
      const substitutions = traitSubstitutions(signature, implemented.name);
      // An Objective-C protocol's requirements include those of the
      // protocols it extends; a Z trait is its own chain.
      const chain = objcProtocolChain(modules, location);
      for (const declaring of chain) {
        match (in modules[declaring.moduleIndex].symbols[declaring.symbolIndex].typeSignature) {
          some(declaringSignature) => {
            for (const requirement of declaringSignature.methods) {
              if (requirement.staticMethod) continue;
              let found = false;
              // Of an overload set, one member has to match.
              let matched = false;
              let setLine: usize = 0;
              let setColumn: usize = 0;
              for (const method of declaration.methods) {
                if (method.staticMethod || method.name != requirement.name) continue;
                // Objective-C dispatches by selector, so a member of a set
                // answers only the one it names.
                if (method.overloaded && !zTrait && method.objectiveCSelector.byteLength > 0
                  && method.objectiveCSelector != requirement.objectiveCSelector) continue;
                found = true;
                let matches = method.executorAffinity.byteLength == 0
                  || requirement.signature.executorAffinity.byteLength > 0;
                if (matches && zTrait && ownerIndex < modules[moduleIndex].symbols.length) {
                  match (in modules[moduleIndex].symbols[ownerIndex].typeSignature) {
                    some(owner) => {
                      for (const actual of owner.methods) {
                        if (actual.offset != method.offset) continue;
                        if (!methodMatchesRequirement(modules, moduleIndex, location.moduleIndex,
                          actual, requirement, substitutions)) matches = false;
                      }
                    }
                    none => {}
                  }
                }
                if (method.overloaded) {
                  if (matches && (zTrait || method.objectiveCSelector.byteLength > 0)) matched = true;
                  if (setLine == 0) {
                    setLine = method.line;
                    setColumn = method.column;
                  }
                  continue;
                }
                if (!matches) throw validationError(
                  ModuleResolveErrorKind.typeMismatch,
                  module.path,
                  `method ${declaration.name}.${method.name} does not match trait requirement ${traitName}.${requirement.name}`,
                  method.line,
                  method.column
                );
              }
              if (setLine > 0 && !matched) {
                const problem = zTrait
                  ? `no overload of ${declaration.name}.${requirement.name} matches trait requirement ${traitName}.${requirement.name}`
                  : `Objective-C cannot tell which overload of ${declaration.name}.${requirement.name} answers "${requirement.objectiveCSelector}"; add \`as "${requirement.objectiveCSelector}"\` to the one that does`;
                throw validationError(ModuleResolveErrorKind.typeMismatch, module.path, problem, setLine, setColumn);
              }
              if (!found && zTrait) {
                const kindName = declaration.kind == DeclarationKind.classDeclaration ? "class" : "struct";
                throw validationError(
                  ModuleResolveErrorKind.typeMismatch,
                  module.path,
                  `${kindName} "${declaration.name}" does not implement ${implemented.name}.${requirement.name}`,
                  implemented.line,
                  implemented.column
                );
              }
            }
          }
          none => {}
        }
      }
    }
    none => {}
  }
}

// On a type implementing Objective-C protocols, an `as` selector must name an
// instance requirement of one of them or of a protocol they extend: no
// generated adapter forwards any other selector, so the method would never run.
function requireObjCProtocolSelectors(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in declaration: AggregateDeclaration
): void throws ModuleResolveError {
  let implementsObjCProtocol = false;
  let selectors = Array<String>();
  for (const implemented of declaration.implementedTraits) {
    match (typeSymbolLocation(modules, moduleIndex, implemented.name)) {
      some(location) => {
        const objcProtocol = match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
          some(signature) => signature.foreignKind == "objcProtocol";
          none => false;
        };
        if (objcProtocol) {
          implementsObjCProtocol = true;
          const chain = objcProtocolChain(modules, location);
          for (const declaring of chain) {
            match (in modules[declaring.moduleIndex].symbols[declaring.symbolIndex].typeSignature) {
              some(signature) => {
                for (const requirement of signature.methods) {
                  if (!requirement.staticMethod) selectors.push(copy requirement.objectiveCSelector);
                }
              }
              none => {}
            }
          }
        }
      }
      none => {}
    }
  }
  if (!implementsObjCProtocol) return;
  for (const method of declaration.methods) {
    if (method.objectiveCSelector.byteLength == 0) continue;
    let declared = false;
    for (const selector of selectors) {
      if (selector == method.objectiveCSelector) declared = true;
    }
    if (!declared) throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0810", module.path,
      `selector "${method.objectiveCSelector}" is not declared by an implemented Objective-C protocol`,
      method.line, method.column, 1);
  }
}

function validateAggregateTypes(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in declaration: AggregateDeclaration,
  inout report: ErrorReport
): void throws ModuleResolveError {
  let empty = Array<NativeTypeParameterBinding>();
  const bindings = try validateTypeParameters(
    module,
    modules,
    moduleIndex,
    empty,
    declaration.typeParameters
  );
  for (const implemented of declaration.implementedTraits) {
    try validateTypeReference(module, modules, moduleIndex, bindings, implemented);
    try validateTraitConformance(
      module,
      modules,
      moduleIndex,
      declaration,
      implemented
    );
  }
  try requireObjCProtocolSelectors(module, modules, moduleIndex, declaration);
  let directArenaFields: usize = 0;
  let carriesStoredViews = false;
  let allFieldsReadonly = true;
  for (const candidate of declaration.fields) {
    if (typeNameIsArena(
      modules,
      moduleIndex,
      candidate.type.name
    )) directArenaFields = directArenaFields + 1;
    else {
      let candidateVisiting = Array<String>();
      if (typeContainsStoredView(
        modules,
        moduleIndex,
        candidate.type.name,
        candidateVisiting
      )) carriesStoredViews = true;
    }
    if (!candidate.readonlyField) allFieldsReadonly = false;
  }
  if (
    declaration.kind == DeclarationKind.structDeclaration
    && directArenaFields > 0
    && carriesStoredViews
  ) {
    if (directArenaFields != 1) throw validationError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      `Arena-owned graph bundle "${declaration.name}" must declare exactly one direct Arena field`,
      declaration.line,
      declaration.column
    );
    if (!allFieldsReadonly) throw validationError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      `Arena-owned graph bundle "${declaration.name}" must be a readonly struct`,
      declaration.line,
      declaration.column
    );
  }
  for (const field of declaration.fields) {
    try validateTypeReference(module, modules, moduleIndex, bindings, field.type);
    try requireValueTypeReference(module, field.type);
    if (
      declaration.kind == DeclarationKind.classDeclaration
      && typeContainsMoveOnlyNative(modules, moduleIndex, field.type.name, 0)
    ) throw codedModuleResolutionError(
      ModuleResolveErrorKind.typeMismatch, "Z0240", module.path,
      "ARC class fields cannot store move-only native values in the first C++ ownership tier",
      field.type.line, field.type.column, 1
    );
    if (typeContainsSlice(modules, moduleIndex, field.type.name)) {
      throw validationError(ModuleResolveErrorKind.typeMismatch, module.path,
        "Slice values cannot be stored in struct or class fields",
        field.type.line, field.type.column);
    }
    let fieldViewVisiting = Array<String>();
    if (typeContainsStoredView(
      modules,
      moduleIndex,
      field.type.name,
      fieldViewVisiting
    )) {
      if (declaration.kind == DeclarationKind.classDeclaration) {
        throw validationError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          "ARC class fields cannot store owner-tied views",
          field.type.line,
          field.type.column
        );
      }
      if (!stringStartsWith(field.type.name, "view ")) {
        let nestedValueAggregate = false;
        let optionalAggregate = false;
        match (genericTypeShape(declaration.name)) {
          some(owner) => {
            if (owner.base == "Map" && owner.arguments.length == 2) {
              nestedValueAggregate = true;
            }
          }
          none => {}
        }
        match (genericTypeShape(field.type.name)) {
          some(container) => {
            if (
              declaration.kind == DeclarationKind.structDeclaration
              && directArenaFields == 1
              && (
                container.base == "Array"
                || container.base == "Map"
                || container.base == "Set"
              )
            ) nestedValueAggregate = true;
          }
          none => {}
        }
        match (genericTypeShape(field.type.name)) {
          some(shape) => {
            optionalAggregate = shape.base == "Option";
            if (
              optionalAggregate
              && shape.arguments.length == 1
              && stringStartsWith(shape.arguments[0], "view ")
            ) nestedValueAggregate = true;
          }
          none => {}
        }
        match (genericTypeShape(declaration.name)) {
          some(container) => {
            if (container.base == "Set") nestedValueAggregate = true;
          }
          none => {}
        }
        match (typeSymbolLocation(modules, moduleIndex, field.type.name)) {
          some(location) => {
            const nestedKind = modules[location.moduleIndex].symbols[
              location.symbolIndex
            ].kind;
            nestedValueAggregate = nestedValueAggregate
              || nestedKind == ModuleSymbolKind.structSymbol
              || (
                nestedKind == ModuleSymbolKind.enumSymbol
                && !optionalAggregate
              );
          }
          none => {}
        }
        if (!nestedValueAggregate) throw validationError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          "this view-bearing field shape cannot be stored in fields in the first provenance tier",
          field.type.line,
          field.type.column
        );
      }
      match (in field.defaultValue) {
        some(_) => throw validationError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          "a view-bearing field cannot have a default value",
          field.line,
          field.column
        );
        none => {}
      }
    }
  }
  for (const initializer of declaration.constructors) {
    try validateConstructorTypes(module, modules, moduleIndex, bindings, initializer, inout report);
  }
  for (const method of declaration.methods) {
    // A borrowed struct receiver cannot stay live in a suspended task frame
    // (Stage 0, Z0704).
    if (method.asynchronous && !method.staticMethod
      && declaration.kind == DeclarationKind.structDeclaration
      && method.receiverMode != ReceiverMode.move) {
      throw codedModuleResolutionError(
        ModuleResolveErrorKind.typeMismatch, "Z0704", module.path,
        "an async struct method must take ownership with `move this` in the first async tier",
        method.line, method.column, 1
      );
    }
    try validateFunctionTypes(
      module,
      modules,
      moduleIndex,
      bindings,
      method,
      true,
      declaration.kind == DeclarationKind.structDeclaration,
      declaration.executorAffinity,
      inout report
    );
    try validateViewReturn(
      module,
      modules,
      moduleIndex,
      method,
      true,
      declaration.kind == DeclarationKind.structDeclaration
    );
  }
  match (in declaration.deinitializer) {
    some(deinitializer) => {
      if (deinitializer.threadContract.byteLength > 0) {
        let nativeBase = false;
        match (in declaration.nativeBase) { some(_) => nativeBase = true; none => {} }
        if (nativeBase || typeHasMainExecutorLifecycle(modules, moduleIndex, declaration.name)) {
          throw validationError(
            ModuleResolveErrorKind.typeMismatch, module.path,
            "`@thread(any) deinit` cannot override executor-bound or native superclass destruction",
            deinitializer.line, deinitializer.column
          );
        }
        // Dependent fields are checked when the aggregate is specialized.
        if (declaration.typeParameters.length == 0) {
          for (const field of declaration.fields) {
            if (!typeIsThreadTransferable(modules, moduleIndex, field.type.name)) {
              throw validationError(
                ModuleResolveErrorKind.typeMismatch, module.path,
                `field "${field.name}" of "${declaration.name}" cannot be destroyed on an arbitrary thread`,
                field.line, field.column
              );
            }
          }
        }
      }
      try validateArenaTypes(module, modules, moduleIndex, bindings, deinitializer.body, inout report);
    }
    none => {}
  }
}

function validateTraitTypes(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in declaration: TraitDeclaration,
  inout report: ErrorReport
): void throws ModuleResolveError {
  let empty = Array<NativeTypeParameterBinding>();
  const bindings = try validateTypeParameters(
    module,
    modules,
    moduleIndex,
    empty,
    declaration.typeParameters
  );
  for (const method of declaration.methods) {
    try validateFunctionTypes(module, modules, moduleIndex, bindings, method, true, false, "", inout report);
    let returnViewVisiting = Array<String>();
    if (typeContainsStoredView(
      modules,
      moduleIndex,
      method.returnType.name,
      returnViewVisiting
    )) throw validationError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      "trait requirements cannot expose receiver-tied views in the first view tier",
      method.returnType.line,
      method.returnType.column
    );
  }
}

function validateEnumTypes(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in declaration: EnumDeclaration
): void throws ModuleResolveError {
  let empty = Array<NativeTypeParameterBinding>();
  for (const variant of declaration.variants) {
    match (in variant.payload) {
      some(payload) => {
        try validateTypeReference(module, modules, moduleIndex, empty, payload);
        if (typeContainsSlice(modules, moduleIndex, payload.name)) {
          throw validationError(ModuleResolveErrorKind.typeMismatch, module.path,
            "Slice values cannot be stored in enum payloads", payload.line, payload.column);
        }
        let payloadViewVisiting = Array<String>();
        if (typeContainsStoredView(
          modules,
          moduleIndex,
          payload.name,
          payloadViewVisiting
        )) {
          let valueStructPayload = false;
          match (typeSymbolLocation(modules, moduleIndex, payload.name)) {
            some(location) => {
              valueStructPayload = modules[location.moduleIndex].symbols[
                location.symbolIndex
              ].kind == ModuleSymbolKind.structSymbol;
            }
            none => {}
          }
          if (!valueStructPayload) throw validationError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            "a view-bearing enum payload must be a named value struct in the first stored-provenance tier",
            payload.line,
            payload.column
          );
        }
      }
      none => {}
    }
  }
}

function moduleConstantNumericType(in name: String): boolean {
  return name == "i8"
    || name == "i16"
    || name == "i32"
    || name == "i64"
    || name == "u8"
    || name == "u16"
    || name == "u32"
    || name == "u64"
    || name == "isize"
    || name == "usize"
    || name == "f32"
    || name == "f64";
}

// Whether the constant's value is checked as an expression and stored as data,
// unlike one literal, an empty `Once` or an embedded file.
export function constantHoldsData(
  in module: ParsedModule,
  in declaration: ModuleConstantDeclaration
): boolean {
  if (constantIsLiteral(declaration)) return false;
  match (in declaration.initializer.tree) {
    some(tree) => {
      const once = onceInitializerType(tree);
      return once.byteLength == 0 && !embedBytesInitializer(module, tree);
    }
    none => return false;
  }
}

function onceInitializerType(
  in tree: ExpressionTree
): String {
  const root = view tree.nodes[tree.root];
  if (
    root.kind != ExpressionKind.callExpression
    || root.children.length != 1
  ) return "";
  const callee = root.children[0];
  if (tree.nodes[callee].kind != ExpressionKind.identifierExpression) {
    return "";
  }
  match (genericTypeShape(tree.nodes[callee].value)) {
    some(generic) => {
      if (
        generic.base == "Once"
        && generic.arguments.length == 1
      ) return tree.nodes[callee].value.copyBytes(
        0,
        tree.nodes[callee].value.byteLength
      );
    }
    none => {}
  }
  return "";
}

function nativeTypeHasMainLifecycle(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  symbolIndex: usize,
  inout visiting: Array<String>
): boolean {
  const symbol = view modules[moduleIndex].symbols[symbolIndex];
  const key = `${moduleIndex}:${symbolIndex}`;
  for (const active of visiting) {
    if (active == key) return false;
  }
  visiting.push(key);
  return match (in symbol.typeSignature) {
    some(signature) => {
      if (signature.executorAffinity == "thread.main") return true;
      for (const field of signature.fields) {
        if (field.executorAffinity == "thread.main") return true;
        match (typeSymbolLocation(
          modules,
          moduleIndex,
          field.typeName
        )) {
          some(location) => {
            // ARC class fields store executor-routed handles rather than
            // inline executor-affine values. The class keeps its own lifecycle
            // and member contracts, but a containing value aggregate may
            // transport the reference without inheriting whole-value affinity.
            if (
              modules[location.moduleIndex].symbols[location.symbolIndex].kind
              == ModuleSymbolKind.classSymbol
            ) continue;
            if (nativeTypeHasMainLifecycle(
              modules,
              location.moduleIndex,
              location.symbolIndex,
              inout visiting
            )) return true;
          }
          none => {}
        }
      }
      return false;
    }
    none => return false;
  };
}

export function typeHasMainExecutorLifecycle(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeName: String
): boolean {
  const location = match (typeSymbolLocation(
    modules,
    moduleIndex,
    typeName
  )) {
    some(location) => location;
    none => return false;
  };
  let visiting = Array<String>();
  return nativeTypeHasMainLifecycle(
    modules,
    location.moduleIndex,
    location.symbolIndex,
    inout visiting
  );
}

function requireSafeOncePayload(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in onceType: String,
  line: usize,
  column: usize
): void throws ModuleResolveError {
  const generic = match (genericTypeShape(onceType)) {
    some(generic) => generic;
    none => throw validationError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      "Once<T> requires one class payload",
      line,
      column
    );
  };
  const payload = transparentTypeName(modules, moduleIndex, generic.arguments[0]);
  const location = match (typeSymbolLocation(
    modules,
    moduleIndex,
    payload
  )) {
    some(location) => location;
    none => throw validationError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      `Once<T> requires a thread.main-lifecycle or safely shareable Z class, found ${payload}`,
      line,
      column
    );
  };
  const symbol = view modules[location.moduleIndex].symbols[
    location.symbolIndex
  ];
  if (symbol.kind != ModuleSymbolKind.classSymbol) {
    throw validationError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      `Once<T> requires a thread.main-lifecycle or safely shareable Z class, found ${payload}`,
      line,
      column
    );
  }
  let visiting = Array<String>();
  if (nativeTypeHasMainLifecycle(
    modules,
    location.moduleIndex,
    location.symbolIndex,
    inout visiting
  )) return;
  if (typeIsThreadShareable(modules, moduleIndex, payload)) return;
  throw validationError(
    ModuleResolveErrorKind.typeMismatch,
    module.path,
    `Once<T> requires a thread.main-lifecycle or safely shareable Z class, found ${payload}`,
    line,
    column
  );
}

function validateModuleConstantType(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeParameters: Array<NativeTypeParameterBinding>,
  in declaration: ModuleConstantDeclaration
): void throws ModuleResolveError {
  let expected = "";
  match (in declaration.typeAnnotation) {
    some(type) => {
      try validateTypeReference(
        module,
        modules,
        moduleIndex,
        typeParameters,
        type
      );
      expected = type.name.copyBytes(0, type.name.byteLength);
    }
    none => {}
  }
  match (in declaration.initializer.tree) {
    some(tree) => {
      const root = view tree.nodes[tree.root];
      const onceType = onceInitializerType(tree);
      const embeddedBytes = embedBytesInitializer(module, tree);
      const numberLiteral = root.kind == ExpressionKind.numberExpression
        || (
          root.kind == ExpressionKind.unaryExpression
          && root.children.length == 1
          && (root.value == "+" || root.value == "-")
          && tree.nodes[root.children[0]].kind
            == ExpressionKind.numberExpression
        );
      // A boolean built from compile-time values (`!build.release`, `A && B`)
      // becomes its literal once the build mode is known (comptime.zs).
      const constantSymbol = moduleSymbolIndex(modules[moduleIndex], declaration.name);
      if (constantSymbol < modules[moduleIndex].symbols.length
        && modules[moduleIndex].symbols[constantSymbol].compileTimeBoolean) return;
      // settleModuleConstants checks it once every type is known.
      if (constantHoldsData(module, declaration)) return;
      if (onceType.byteLength > 0) {
        try validateTypeNameShape(
          module,
          modules,
          moduleIndex,
          typeParameters,
          onceType,
          declaration.line,
          declaration.column,
          false
        );
        try requireSafeOncePayload(
          module,
          modules,
          moduleIndex,
          onceType,
          declaration.line,
          declaration.column
        );
        if (
          expected.byteLength > 0
          && expected != onceType
        ) throw validationError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          `module constant ${declaration.name} cannot initialize ${expected} from ${onceType}`,
          declaration.line,
          declaration.column
        );
        return;
      }
      if (embeddedBytes) {
        try requireEmbeddedFile(module.path, tree, root.children[0], root.children);
        if (
          expected.byteLength > 0
          && expected != "embed.StaticBytes"
        ) throw validationError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          `module constant ${declaration.name} cannot initialize ${expected} from embed.StaticBytes`,
          declaration.line,
          declaration.column
        );
        return;
      }
      if (numberLiteral) {
        let target = expected.copyBytes(0, expected.byteLength);
        if (target.byteLength == 0) {
          const operand = root.kind == ExpressionKind.numberExpression ? tree.root : root.children[0];
          target = numberLiteralType(tree.nodes[operand].value);
        }
        const rootIndex = tree.root;
        try requireNumericLiteralRange(module, tree, rootIndex, target);
      }
      if (expected.byteLength == 0) return;
      const compatible = (
        root.kind == ExpressionKind.stringExpression
        && (expected == "String" || expected == "cstring")
      ) || (
        root.kind == ExpressionKind.booleanExpression
        && expected == "boolean"
      ) || (
        numberLiteral
        && moduleConstantNumericType(expected)
      );
      if (!compatible) throw validationError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        `module constant ${declaration.name} cannot initialize ${expected} from this literal`,
        declaration.line,
        declaration.column
      );
    }
    none => throw validationError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      `module constant ${declaration.name} has no initializer`,
      declaration.line,
      declaration.column
    );
  }
}

// A value struct and an enum store their fields and payloads inline, so one
// that contains itself has no finite layout. A class, an Array, and the other
// heap-backed containers hold a reference and end the walk. `typeName` is
// spelled in `spelledIn`; the position stays on the declaration in `module`
// that led here.
function requireFiniteValueLayout(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  spelledIn: usize,
  in typeName: String,
  line: usize,
  column: usize,
  inout visiting: Array<String>,
  inout finite: Array<String>
): void throws ModuleResolveError {
  const transparent = transparentTypeName(modules, spelledIn, typeName);
  if (stringStartsWith(transparent, "readonly ")) {
    const target = transparent.copyBytes(9, transparent.byteLength);
    try requireFiniteValueLayout(module, modules, moduleIndex, spelledIn, target, line, column,
      inout visiting, inout finite);
    return;
  }
  match (fixedArrayShape(transparent)) {
    some(array) => {
      try requireFiniteValueLayout(module, modules, moduleIndex, spelledIn, array.elementType, line, column,
        inout visiting, inout finite);
      return;
    }
    none => {}
  }
  let arguments = Array<String>();
  match (genericTypeShape(transparent)) {
    some(generic) => {
      if (generic.base == "Option" || generic.base == "Result") {
        for (const argument of generic.arguments) {
          try requireFiniteValueLayout(module, modules, moduleIndex, spelledIn, argument, line, column,
            inout visiting, inout finite);
        }
        return;
      }
      for (const argument of generic.arguments) { arguments.push(copy argument); }
    }
    none => {}
  }
  const location = match (typeSymbolLocation(modules, spelledIn, transparent)) {
    some(found) => found;
    none => return;
  };
  const symbol = view modules[location.moduleIndex].symbols[location.symbolIndex];
  if (symbol.kind != ModuleSymbolKind.structSymbol && symbol.kind != ModuleSymbolKind.enumSymbol) return;
  const key = semanticTypeIdentity(modules, spelledIn, transparent);
  for (const known of finite) {
    if (known == key) return;
  }
  for (const active of visiting) {
    if (active != key) continue;
    throw validationError(ModuleResolveErrorKind.typeMismatch, module.path,
      `type "${symbol.name}" has a recursive value layout`, line, column);
  }
  match (in symbol.typeSignature) {
    some(signature) => {
      if (signature.foreignKind.byteLength > 0) return;
      visiting.push(copy key);
      let substitutions = Array<NativeValueBinding>();
      let index: usize = 0;
      while (index < signature.typeParameters.length && index < arguments.length) {
        const argument = rebaseTypeName(modules, spelledIn, location.moduleIndex, arguments[index]);
        addValueBinding(inout substitutions, signature.typeParameters[index], argument);
        index = index + 1;
      }
      // Own declarations report the field or variant that closes the cycle.
      // A field typed by a type parameter is not the cause: the position
      // stays on the field that supplied the argument.
      for (const field of signature.fields) {
        const fieldType = substituteGenericType(field.typeName, substitutions);
        let fieldLine = line;
        let fieldColumn = column;
        if (location.moduleIndex == moduleIndex && fieldType == field.typeName) {
          for (const aggregate of module.program.aggregates) {
            if (aggregate.name != symbol.name) continue;
            for (const candidate of aggregate.fields) {
              if (candidate.name != field.name) continue;
              fieldLine = candidate.line;
              fieldColumn = candidate.column;
            }
          }
        }
        try requireFiniteValueLayout(module, modules, moduleIndex, location.moduleIndex, fieldType,
          fieldLine, fieldColumn, inout visiting, inout finite);
      }
      for (const variant of signature.variants) {
        if (variant.payloadType.byteLength == 0) continue;
        let variantLine = line;
        let variantColumn = column;
        if (location.moduleIndex == moduleIndex) {
          for (const declaration of module.program.enums) {
            if (declaration.name != symbol.name) continue;
            for (const candidate of declaration.variants) {
              if (candidate.name != variant.name) continue;
              variantLine = candidate.line;
              variantColumn = candidate.column;
            }
          }
        }
        try requireFiniteValueLayout(module, modules, moduleIndex, location.moduleIndex, variant.payloadType,
          variantLine, variantColumn, inout visiting, inout finite);
      }
      // A finished type stays in `visiting`; `finite` is consulted first.
      finite.push(copy key);
    }
    none => {}
  }
}

function reportDeclaration(
  outcome: Result<void, ModuleResolveError>,
  offset: usize,
  inout failures: Array<DeclarationFailure>
): void {
  match (outcome) {
    success => {}
    failure(error) => {
      // One error is enough for a declaration.
      for (const known of failures) {
        if (known.offset == offset) return;
      }
      failures.push(DeclarationFailure({ offset, error }));
    }
  }
}

function validateDeclaredFunction(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in declaration: FunctionDeclaration,
  inout report: ErrorReport
): void throws ModuleResolveError {
  const empty = Array<NativeTypeParameterBinding>();
  try validateFunctionTypes(module, modules, moduleIndex, empty, declaration, false, false, "", inout report);
  try validateViewReturn(module, modules, moduleIndex, declaration, false, false);
}

export function typeAliasFailures(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize
): Array<DeclarationFailure> {
  const empty = Array<NativeTypeParameterBinding>();
  let failures = Array<DeclarationFailure>();
  for (const declaration of module.program.typeAliases) {
    const outcome = attempt validateTypeReference(module, modules, moduleIndex, empty, declaration.target);
    reportDeclaration(outcome, declaration.offset, inout failures);
  }
  return failures;
}

// Checks the types a module writes, and returns the first error in each
// declaration that has one. An error in a statement goes to the report.
export function moduleTypeFailures(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  inout report: ErrorReport
): Array<DeclarationFailure> {
  const empty = Array<NativeTypeParameterBinding>();
  let failures = typeAliasFailures(module, modules, moduleIndex);
  for (const declaration of module.program.constants) {
    const outcome = attempt validateModuleConstantType(module, modules, moduleIndex, empty, declaration);
    reportDeclaration(outcome, declaration.offset, inout failures);
  }
  for (const declaration of module.program.functions) {
    const outcome = attempt validateDeclaredFunction(module, modules, moduleIndex, declaration, inout report);
    reportDeclaration(outcome, declaration.offset, inout failures);
  }
  for (const declaration of module.program.aggregates) {
    const outcome = attempt validateAggregateTypes(module, modules, moduleIndex, declaration, inout report);
    reportDeclaration(outcome, declaration.offset, inout failures);
  }
  for (const declaration of module.program.traits) {
    const outcome = attempt validateTraitTypes(module, modules, moduleIndex, declaration, inout report);
    reportDeclaration(outcome, declaration.offset, inout failures);
  }
  for (const declaration of module.program.enums) {
    const outcome = attempt validateEnumTypes(module, modules, moduleIndex, declaration);
    reportDeclaration(outcome, declaration.offset, inout failures);
  }
  // A layout is known once the types in it are, and a cycle has one error.
  if (failures.length > 0) return failures;
  let layoutVisiting = Array<String>();
  let finiteLayouts = Array<String>();
  for (const declaration of module.program.aggregates) {
    if (declaration.kind != DeclarationKind.structDeclaration || declaration.typeParameters.length > 0) continue;
    const outcome = attempt requireFiniteValueLayout(module, modules, moduleIndex, moduleIndex, declaration.name,
      declaration.line, declaration.column, inout layoutVisiting, inout finiteLayouts);
    reportDeclaration(outcome, declaration.offset, inout failures);
    if (failures.length > 0) return failures;
  }
  for (const declaration of module.program.enums) {
    const outcome = attempt requireFiniteValueLayout(module, modules, moduleIndex, moduleIndex, declaration.name,
      declaration.line, declaration.column, inout layoutVisiting, inout finiteLayouts);
    reportDeclaration(outcome, declaration.offset, inout failures);
    if (failures.length > 0) return failures;
  }
  return failures;
}

// As moduleTypeFailures, stopping with the first.
export function validateModuleTypes(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  inout report: ErrorReport
): void throws ModuleResolveError {
  const failures = moduleTypeFailures(module, modules, moduleIndex, inout report);
  if (failures.length > 0) throw copy failures[0].error;
}
