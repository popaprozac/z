import { TextBuffer } from "std/text";
import { iterationModulePath } from "./module-paths.zs";
import { moduleSymbolIndex, reexportSymbolIndex } from "./module-symbols.zs";
import { substituteTypeParameterNames } from "./semantic-generic-instances.zs";
import {
  fixedArrayShape,
  genericTypeBaseName,
  genericTypeShape,
  isPlainValueTypeName,
  isTypeSymbolKind,
  nativeFunctionDisplayType,
  threadAttributedTypeSpelling,
  nativeFunctionSignature,
  nativeFunctionTypeName,
  nativeObjCObjectTypeName,
  nullableTargetType,
  qualifiedTypeBase,
  qualifiedTypeMember,
  stringStartsWith,
} from "./semantic-type-shapes.zs";
import {
  ModuleFunctionSignature,
  ModuleSymbol,
  ModuleTypeIdentity,
  ModuleSymbolKind,
  ModuleTypeParameterConstraint,
  ResolvedModule,
  ModuleTypeSignature,
  withDeclaredNames,
} from "./semantic-model.zs";

export struct ModuleSymbolLocation {
  moduleIndex: usize;
  symbolIndex: usize;
}

function unresolvedExternalTypeBase(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in name: String
): boolean {
  if (standardTypeName(modules, moduleIndex, name) != name) return false;
  const base = qualifiedTypeBase(name);
  const member = qualifiedTypeMember(name);
  const symbolIndex = moduleSymbolIndex(modules[moduleIndex], base);
  if (symbolIndex >= modules[moduleIndex].symbols.length) return false;
  if (member.byteLength > 0) {
    if (
      modules[moduleIndex].symbols[symbolIndex].kind
      != ModuleSymbolKind.namespaceSymbol
    ) return false;
    return match (in modules[moduleIndex].symbols[symbolIndex].targetModule) {
      some(target) => false;
      none => true;
    };
  }
  if (
    modules[moduleIndex].symbols[symbolIndex].kind
    != ModuleSymbolKind.importedSymbol
  ) return false;
  return match (in modules[moduleIndex].symbols[symbolIndex].targetModule) {
    some(target) => false;
    none => true;
  };
}

export function isUnresolvedExternalType(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in name: String
): boolean {
  const nullableTarget = nullableTargetType(name);
  if (nullableTarget.byteLength > 0) {
    return isUnresolvedExternalType(modules, moduleIndex, nullableTarget);
  }
  if (stringStartsWith(name, "view ")) {
    const target = name.copyBytes(5, name.byteLength);
    return isUnresolvedExternalType(modules, moduleIndex, target);
  }
  match (fixedArrayShape(name)) {
    some(array) => return isUnresolvedExternalType(
      modules,
      moduleIndex,
      array.elementType
    );
    none => {}
  }
  if (isPlainValueTypeName(name)) return false;
  match (genericTypeShape(name)) {
    some(generic) => {
      if (unresolvedExternalTypeBase(modules, moduleIndex, generic.base)) {
        return true;
      }
      for (const argument of generic.arguments) {
        if (isUnresolvedExternalType(modules, moduleIndex, argument)) return true;
      }
      return false;
    }
    none => {}
  }
  return unresolvedExternalTypeBase(modules, moduleIndex, name);
}

function visibleTypeLocation(
  in modules: Array<ResolvedModule>,
  ownerModuleIndex: usize,
  requesterModuleIndex: usize,
  in name: String
): Option<ModuleSymbolLocation> {
  const symbolIndex = moduleSymbolIndex(modules[ownerModuleIndex], name);
  if (
    symbolIndex < modules[ownerModuleIndex].symbols.length
    && (
      modules[ownerModuleIndex].symbols[symbolIndex].exported
      || (
        modules[ownerModuleIndex].symbols[symbolIndex].packageVisible
        && modules[ownerModuleIndex].packageIdentity.byteLength > 0
        && modules[ownerModuleIndex].packageIdentity
          == modules[requesterModuleIndex].packageIdentity
      )
    )
    && isTypeSymbolKind(modules[ownerModuleIndex].symbols[symbolIndex].kind)
  ) return Option.some(ModuleSymbolLocation({
    moduleIndex: ownerModuleIndex,
    symbolIndex,
  }));
  // A re-export resolves where its chain ends (reexportSymbol).
  const reexported = reexportSymbolIndex(modules[ownerModuleIndex], name);
  if (reexported < modules[ownerModuleIndex].reexports.length) {
    match (in modules[ownerModuleIndex].reexports[reexported].targetModule) {
      some(origin) => {
        const originName = copy modules[ownerModuleIndex].reexports[reexported].importedName;
        if (origin != ownerModuleIndex) return visibleTypeLocation(modules, origin, origin, originName);
      }
      none => {}
    }
  }
  return Option<ModuleSymbolLocation>.none;
}

export function transparentTypeLocation(
  in modules: Array<ResolvedModule>,
  in location: ModuleSymbolLocation
): ModuleSymbolLocation {
  const symbol = view modules[location.moduleIndex].symbols[
    location.symbolIndex
  ];
  if (symbol.kind != ModuleSymbolKind.typeAliasSymbol) return location;
  match (typeSymbolLocation(
    modules,
    location.moduleIndex,
    symbol.importedName
  )) {
    some(target) => {
      if (
        target.moduleIndex == location.moduleIndex
        && target.symbolIndex == location.symbolIndex
      ) return location;
      return transparentTypeLocation(modules, target);
    }
    none => return location;
  }
}

function unqualifiedTypeSymbolLocation(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeName: String
): Option<ModuleSymbolLocation> {
  const symbolIndex = moduleSymbolIndex(modules[moduleIndex], typeName);
  if (symbolIndex < modules[moduleIndex].symbols.length) {
    if (isTypeSymbolKind(modules[moduleIndex].symbols[symbolIndex].kind)) {
      return Option.some(ModuleSymbolLocation({ moduleIndex, symbolIndex }));
    }
    if (modules[moduleIndex].symbols[symbolIndex].kind == ModuleSymbolKind.importedSymbol) {
      return match (in modules[moduleIndex].symbols[symbolIndex].targetModule) {
        some(target) => visibleTypeLocation(
          modules,
          target,
          moduleIndex,
          modules[moduleIndex].symbols[symbolIndex].importedName
        );
        none => Option<ModuleSymbolLocation>.none;
      };
    }
    return Option<ModuleSymbolLocation>.none;
  }
  return Option<ModuleSymbolLocation>.none;
}

function inferredHiddenTypeSymbolLocation(
  in modules: Array<ResolvedModule>,
  in typeName: String
): Option<ModuleSymbolLocation> {
  const prefix = "__z_module_";
  if (!stringStartsWith(typeName, prefix)) {
    return Option<ModuleSymbolLocation>.none;
  }
  let index = prefix.byteLength;
  const digitStart = index;
  let candidateModuleIndex: usize = 0;
  let invalidModuleIndex = false;
  while (index < typeName.byteLength) {
    const byte = typeName.byteAt(index);
    if (byte < 48 || byte > 57) break;
    // A generated identity can only name a module already present in this
    // graph. Stop accumulating once the value cannot be valid; this also keeps
    // malformed external text from overflowing usize while parsing.
    if (candidateModuleIndex >= modules.length) {
      invalidModuleIndex = true;
    } else {
      candidateModuleIndex = candidateModuleIndex * 10 + usize(byte - 48);
    }
    index = index + 1;
  }
  if (
    index == digitStart
    || invalidModuleIndex
    || candidateModuleIndex >= modules.length
    || index >= typeName.byteLength
    || typeName.byteAt(index) != 95
    || index + 1 >= typeName.byteLength
  ) return Option<ModuleSymbolLocation>.none;
  const symbolName = typeName.copyBytes(index + 1, typeName.byteLength);
  const candidateSymbolIndex = moduleSymbolIndex(
    modules[candidateModuleIndex],
    symbolName
  );
  if (
    candidateSymbolIndex >= modules[candidateModuleIndex].symbols.length
    || !isTypeSymbolKind(
      modules[candidateModuleIndex].symbols[candidateSymbolIndex].kind
    )
  ) return Option<ModuleSymbolLocation>.none;
  return Option.some(ModuleSymbolLocation({
    moduleIndex: candidateModuleIndex,
    symbolIndex: candidateSymbolIndex,
  }));
}

function typeSymbolLocationForName(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeName: String
): Option<ModuleSymbolLocation> {
  match (inferredHiddenTypeSymbolLocation(modules, typeName)) {
    some(location) => return Option.some(location);
    none => {}
  }
  const member = qualifiedTypeMember(typeName);
  if (member.byteLength == 0) {
    return unqualifiedTypeSymbolLocation(modules, moduleIndex, typeName);
  }
  const base = qualifiedTypeBase(typeName);
  const symbolIndex = moduleSymbolIndex(modules[moduleIndex], base);
  if (symbolIndex >= modules[moduleIndex].symbols.length) {
    return Option<ModuleSymbolLocation>.none;
  }
  if (
    modules[moduleIndex].symbols[symbolIndex].kind
    != ModuleSymbolKind.namespaceSymbol
  ) return Option<ModuleSymbolLocation>.none;
  return match (in modules[moduleIndex].symbols[symbolIndex].targetModule) {
    some(target) => visibleTypeLocation(
      modules,
      target,
      moduleIndex,
      member
    );
    none => {
      const exact = moduleSymbolIndex(modules[moduleIndex], typeName);
      if (
        exact < modules[moduleIndex].symbols.length
        && isTypeSymbolKind(modules[moduleIndex].symbols[exact].kind)
      ) return Option.some(ModuleSymbolLocation({
        moduleIndex,
        symbolIndex: exact,
      }));
      return Option<ModuleSymbolLocation>.none;
    }
  };
}

export function typeSymbolLocation(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in sourceType: String
): Option<ModuleSymbolLocation> {
  return match (genericTypeBaseName(sourceType)) {
    some(base) => typeSymbolLocationForName(modules, moduleIndex, base);
    none => typeSymbolLocationForName(modules, moduleIndex, sourceType);
  };
}

export function sourceTypeDisplayName(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in name: String
): String {
  if (name == nativeObjCObjectTypeName) return "objc.Object";
  const spelled = threadAttributedTypeSpelling(name);
  if (spelled != name) return sourceTypeDisplayName(modules, moduleIndex, spelled);
  // A closure's checked type carries an internal marker; show its signature.
  const functionDisplay = nativeFunctionDisplayType(name);
  if (functionDisplay.byteLength > 0) {
    const declared = withDeclaredNames(functionDisplay);
    return sourceTypeDisplayName(modules, moduleIndex, declared);
  }
  const nullable = nullableTargetType(name);
  if (nullable.byteLength > 0) {
    const displayed = sourceTypeDisplayName(modules, moduleIndex, nullable);
    return `${displayed} | null`;
  }
  if (stringStartsWith(name, "view ")) {
    const target = name.copyBytes(5, name.byteLength);
    const displayed = sourceTypeDisplayName(modules, moduleIndex, target);
    return `view ${displayed}`;
  }
  if (stringStartsWith(name, "readonly ")) {
    const target = name.copyBytes(9, name.byteLength);
    const displayed = sourceTypeDisplayName(modules, moduleIndex, target);
    return `readonly ${displayed}`;
  }
  match (fixedArrayShape(name)) {
    some(array) => {
      const element = sourceTypeDisplayName(
        modules,
        moduleIndex,
        array.elementType
      );
      return `${element}[${array.length}]`;
    }
    none => {}
  }
  match (genericTypeShape(name)) {
    some(generic) => {
      let output = TextBuffer();
      const base = sourceTypeDisplayName(
        modules,
        moduleIndex,
        generic.base
      );
      output.append(base);
      output.append("<");
      let index: usize = 0;
      while (index < generic.arguments.length) {
        if (index > 0) output.append(", ");
        const argument = sourceTypeDisplayName(
          modules,
          moduleIndex,
          generic.arguments[index]
        );
        output.append(argument);
        index = index + 1;
      }
      output.append(">");
      return output.finish();
    }
    none => {}
  }
  return match (inferredHiddenTypeSymbolLocation(modules, name)) {
    some(location) => modules[location.moduleIndex].symbols[
      location.symbolIndex
    ].name.copyBytes(
      0,
      modules[location.moduleIndex].symbols[location.symbolIndex]
        .name.byteLength
    );
    none => {
      // `import { WKWebView } from "WebKit/WebKit.h"` names no module: its
      // other types show without the one the parser made up.
      let start: usize = 0;
      if (stringStartsWith(name, "__z_selective_import_")) {
        while (start < name.byteLength && name.byteAt(start) != 46) { start = start + 1; }
        start = start < name.byteLength ? start + 1 : 0;
      }
      select name.copyBytes(start, name.byteLength);
    }
  };
}

function inferredTypeSymbolLocationForName(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeName: String
): Option<ModuleSymbolLocation> {
  const qualifiedMember = qualifiedTypeMember(typeName);
  if (qualifiedMember.byteLength > 0) {
    return Option<ModuleSymbolLocation>.none;
  }
  let found = Option<ModuleSymbolLocation>.none;
  let candidateModuleIndex: usize = 0;
  while (candidateModuleIndex < modules.length) {
    const candidateSymbolIndex = moduleSymbolIndex(
      modules[candidateModuleIndex],
      typeName
    );
    if (
      candidateSymbolIndex < modules[candidateModuleIndex].symbols.length
      && (
        modules[candidateModuleIndex].symbols[candidateSymbolIndex].exported
        || (
          modules[candidateModuleIndex].symbols[candidateSymbolIndex].packageVisible
          && modules[candidateModuleIndex].packageIdentity.byteLength > 0
          && modules[candidateModuleIndex].packageIdentity
            == modules[moduleIndex].packageIdentity
        )
      )
      && isTypeSymbolKind(
        modules[candidateModuleIndex].symbols[candidateSymbolIndex].kind
      )
    ) {
      const candidate = transparentTypeLocation(
        modules,
        ModuleSymbolLocation({
          moduleIndex: candidateModuleIndex,
          symbolIndex: candidateSymbolIndex,
        })
      );
      match (found) {
        some(existing) => {
          if (
            existing.moduleIndex != candidate.moduleIndex
            || existing.symbolIndex != candidate.symbolIndex
          ) return Option<ModuleSymbolLocation>.none;
        }
        none => found = Option.some(candidate);
      }
    }
    candidateModuleIndex = candidateModuleIndex + 1;
  }
  return found;
}

export function inferredTypeSymbolLocation(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in sourceType: String
): Option<ModuleSymbolLocation> {
  const transparent = transparentTypeName(modules, moduleIndex, sourceType);
  if (transparent != sourceType) {
    return inferredTypeSymbolLocation(modules, moduleIndex, transparent);
  }
  match (typeSymbolLocation(modules, moduleIndex, sourceType)) {
    some(location) => return Option.some(transparentTypeLocation(
      modules,
      location
    ));
    none => {}
  }
  return match (genericTypeBaseName(sourceType)) {
    some(base) => inferredTypeSymbolLocationForName(
      modules,
      moduleIndex,
      base
    );
    none => inferredTypeSymbolLocationForName(
      modules,
      moduleIndex,
      sourceType
    );
  };
}

function childTypeIdentityPath(in path: String, in segment: String): String {
  if (path.byteLength == 0) return segment.copyBytes(0, segment.byteLength);
  return `${path}/${segment}`;
}

export function collectTypeIdentities(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeName: String,
  in path: String,
  inout identities: Array<ModuleTypeIdentity>
): void {
  const transparent = transparentTypeName(modules, moduleIndex, typeName);
  if (transparent != typeName) {
    collectTypeIdentities(
      modules,
      moduleIndex,
      transparent,
      path,
      inout identities
    );
    return;
  }
  match (genericTypeShape(typeName)) {
    some(generic) => {
      match (typeSymbolLocation(modules, moduleIndex, generic.base)) {
        some(location) => {
          const target = transparentTypeLocation(modules, location);
          identities.push(ModuleTypeIdentity({
            path: path.copyBytes(0, path.byteLength),
            targetModuleIndex: target.moduleIndex,
            targetSymbolIndex: target.symbolIndex,
          }));
        }
        none => {}
      }
      let index: usize = 0;
      while (index < generic.arguments.length) {
        const segment = `${index}`;
        const childPath = childTypeIdentityPath(path, segment);
        collectTypeIdentities(
          modules,
          moduleIndex,
          generic.arguments[index],
          childPath,
          inout identities
        );
        index = index + 1;
      }
      return;
    }
    none => {}
  }
  const nullable = nullableTargetType(typeName);
  if (nullable.byteLength > 0) {
    const childPath = childTypeIdentityPath(path, "0");
    collectTypeIdentities(modules, moduleIndex, nullable, childPath, inout identities);
    return;
  }
  if (stringStartsWith(typeName, "view ")) {
    const target = typeName.copyBytes(5, typeName.byteLength);
    const childPath = childTypeIdentityPath(path, "0");
    collectTypeIdentities(modules, moduleIndex, target, childPath, inout identities);
    return;
  }
  if (stringStartsWith(typeName, "readonly ")) {
    const target = typeName.copyBytes(9, typeName.byteLength);
    const childPath = childTypeIdentityPath(path, "0");
    collectTypeIdentities(modules, moduleIndex, target, childPath, inout identities);
    return;
  }
  match (fixedArrayShape(typeName)) {
    some(array) => {
      const childPath = childTypeIdentityPath(path, "0");
      collectTypeIdentities(modules, moduleIndex, array.elementType, childPath, inout identities);
      return;
    }
    none => {}
  }
  match (nativeFunctionSignature(typeName)) {
    some(signature) => {
      let index: usize = 0;
      while (index < signature.parameterTypes.length) {
        const segment = `p${index}`;
        const childPath = childTypeIdentityPath(path, segment);
        collectTypeIdentities(
          modules,
          moduleIndex,
          signature.parameterTypes[index],
          childPath,
          inout identities
        );
        index = index + 1;
      }
      const returnPath = childTypeIdentityPath(path, "r");
      collectTypeIdentities(modules, moduleIndex, signature.returnType, returnPath, inout identities);
      if (signature.errorType.byteLength > 0) {
        const errorPath = childTypeIdentityPath(path, "e");
        collectTypeIdentities(
          modules,
          moduleIndex,
          signature.errorType,
          errorPath,
          inout identities
        );
      }
      return;
    }
    none => {}
  }
  match (typeSymbolLocation(modules, moduleIndex, typeName)) {
    some(location) => {
      const target = transparentTypeLocation(modules, location);
      identities.push(ModuleTypeIdentity({
        path: path.copyBytes(0, path.byteLength),
        targetModuleIndex: target.moduleIndex,
        targetSymbolIndex: target.symbolIndex,
      }));
    }
    none => {}
  }
}

function localTypeSpelling(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in location: ModuleSymbolLocation
): String {
  const targetName = modules[location.moduleIndex].symbols[location.symbolIndex].name.copyBytes(
    0,
    modules[location.moduleIndex].symbols[location.symbolIndex].name.byteLength
  );
  const targetNameLength = targetName.byteLength;
  let symbolIndex: usize = 0;
  while (symbolIndex < modules[moduleIndex].symbols.length) {
    if (
      moduleIndex == location.moduleIndex
      && symbolIndex == location.symbolIndex
    ) return targetName.copyBytes(0, targetNameLength);
    if (modules[moduleIndex].symbols[symbolIndex].kind == ModuleSymbolKind.importedSymbol) {
      match (in modules[moduleIndex].symbols[symbolIndex].targetModule) {
        some(target) => {
          if (
            target == location.moduleIndex
            && modules[moduleIndex].symbols[symbolIndex].importedName == targetName
          ) return modules[moduleIndex].symbols[symbolIndex].name.copyBytes(
            0,
            modules[moduleIndex].symbols[symbolIndex].name.byteLength
          );
        }
        none => {}
      }
    }
    symbolIndex = symbolIndex + 1;
  }
  symbolIndex = 0;
  while (symbolIndex < modules[moduleIndex].symbols.length) {
    if (modules[moduleIndex].symbols[symbolIndex].kind == ModuleSymbolKind.namespaceSymbol) {
      match (in modules[moduleIndex].symbols[symbolIndex].targetModule) {
        some(target) => {
          if (target == location.moduleIndex) {
            // A name the namespace does not show (a private trait in a
            // public signature) keeps its hidden identity below.
            match (visibleTypeLocation(modules, location.moduleIndex, moduleIndex, targetName)) {
              some(_) => return `${modules[moduleIndex].symbols[symbolIndex].name}.${targetName}`;
              none => {}
            }
          }
        }
        none => {}
      }
    }
    symbolIndex = symbolIndex + 1;
  }
  return `__z_module_${location.moduleIndex}_${targetName}`;
}

function standardTypeName(
  in modules: Array<ResolvedModule>, moduleIndex: usize, in name: String
): String {
  if (moduleIndex >= modules.length) return copy name;
  if (name.byteLength > 7 && name.byteAt(name.byteLength - 7) == 46
    && name.copyBytes(name.byteLength - 7, name.byteLength) == ".Object") {
    const namespace = name.copyBytes(0, name.byteLength - 7);
    const namespaceIndex = moduleSymbolIndex(modules[moduleIndex], namespace);
    if (namespaceIndex < modules[moduleIndex].symbols.length
      && modules[moduleIndex].symbols[namespaceIndex].kind == ModuleSymbolKind.namespaceSymbol
      && modules[moduleIndex].symbols[namespaceIndex].importedName == "std/objc") return copy nativeObjCObjectTypeName;
  }
  const index = moduleSymbolIndex(modules[moduleIndex], name);
  if (index < modules[moduleIndex].symbols.length
    && modules[moduleIndex].symbols[index].standardTypeName.byteLength > 0) {
    return copy modules[moduleIndex].symbols[index].standardTypeName;
  }
  return copy name;
}

// A type alias a Z module declares. A header's second name for a class is an
// alias symbol too, and stays the name that the header gave.
export function isZTypeAlias(in modules: Array<ResolvedModule>, in location: ModuleSymbolLocation): boolean {
  const symbol = view modules[location.moduleIndex].symbols[location.symbolIndex];
  return symbol.kind == ModuleSymbolKind.typeAliasSymbol && symbol.foreignHeader.byteLength == 0
    && symbol.importedName != symbol.name;
}

function containsString(in values: Array<String>, in value: String): boolean {
  for (const candidate of values) {
    if (candidate == value) return true;
  }
  return false;
}

function namesFunctionType(in name: String): boolean {
  return match (nativeFunctionSignature(name)) {
    some(_) => true;
    none => false;
  };
}

function openedAliasTarget(
  in modules: Array<ResolvedModule>,
  in location: ModuleSymbolLocation,
  toModuleIndex: usize
): String {
  const target = copy modules[location.moduleIndex].symbols[location.symbolIndex].importedName;
  const everyAlias = Option.some(Array<String>());
  const closed = Option<Array<String>>.none;
  const opened = translateTypeName(modules, location.moduleIndex, toModuleIndex, target, everyAlias);
  // Without another alias in it, the target stays as its module wrote it.
  if (location.moduleIndex == toModuleIndex
    && opened == translateTypeName(modules, location.moduleIndex, toModuleIndex, target, closed)) return target;
  return opened;
}

export function rebaseTypeName(
  in modules: Array<ResolvedModule>,
  fromModuleIndex: usize,
  toModuleIndex: usize,
  in name: String
): String {
  const closed = Option<Array<String>>.none;
  return translateTypeName(modules, fromModuleIndex, toModuleIndex, name, closed);
}

// `name` with each alias in it replaced by the type it names, apart from the
// names in `kept`. No alias may name itself through others (circularAliases).
// An array of functions, and a function or null, have no spelling of their own
// and keep the alias.
export function openedTypeName(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in name: String,
  in kept: Array<String>
): String {
  const opening = Option.some(copy kept);
  return translateTypeName(modules, moduleIndex, moduleIndex, name, opening);
}

function translateTypeName(
  in modules: Array<ResolvedModule>,
  fromModuleIndex: usize,
  toModuleIndex: usize,
  in name: String,
  in opening: Option<Array<String>>
): String {
  const closed = Option<Array<String>>.none;
  const opens = match (in opening) {
    some(_) => true;
    none => false;
  };
  const nullableTarget = nullableTargetType(name);
  if (nullableTarget.byteLength > 0) {
    const rebased = translateTypeName(modules, fromModuleIndex, toModuleIndex, nullableTarget, opening);
    if (opens && namesFunctionType(rebased)) {
      return translateTypeName(modules, fromModuleIndex, toModuleIndex, name, closed);
    }
    const twice = nullableTargetType(rebased);
    if (twice.byteLength > 0) return rebased;
    return `${rebased} | null`;
  }
  if (stringStartsWith(name, "view ")) {
    const target = name.copyBytes(5, name.byteLength);
    const rebased = translateTypeName(modules, fromModuleIndex, toModuleIndex, target, opening);
    return `view ${rebased}`;
  }
  if (stringStartsWith(name, "readonly ")) {
    const target = name.copyBytes(9, name.byteLength);
    const rebased = translateTypeName(modules, fromModuleIndex, toModuleIndex, target, opening);
    return `readonly ${rebased}`;
  }
  match (fixedArrayShape(name)) {
    some(array) => {
      const element = translateTypeName(modules, fromModuleIndex, toModuleIndex, array.elementType, opening);
      if (opens && namesFunctionType(element)) {
        return translateTypeName(modules, fromModuleIndex, toModuleIndex, name, closed);
      }
      return `${element}[${array.length}]`;
    }
    none => {}
  }
  match (nativeFunctionSignature(name)) {
    some(signature) => {
      let parameterModes = Array<String>();
      for (const mode of signature.parameterModes) {
        parameterModes.push(mode.copyBytes(0, mode.byteLength));
      }
      let parameterTypes = Array<String>();
      for (const parameter of signature.parameterTypes) {
        parameterTypes.push(translateTypeName(
          modules,
          fromModuleIndex,
          toModuleIndex,
          parameter,
          opening
        ));
      }
      let errorType = "";
      if (signature.errorType.byteLength > 0) {
        errorType = translateTypeName(
          modules,
          fromModuleIndex,
          toModuleIndex,
          signature.errorType,
          opening
        );
      }
      const rebased = ModuleFunctionSignature({
        borrowedEnvironment: signature.borrowedEnvironment,
        asynchronous: signature.asynchronous,
        executorAffinity: signature.executorAffinity.copyBytes(
          0,
          signature.executorAffinity.byteLength
        ),
        threadContract: signature.threadContract.copyBytes(
          0,
          signature.threadContract.byteLength
        ),
        typeParameters: Array<String>(),
        typeParameterConstraints: Array<ModuleTypeParameterConstraint>(),
        parameterModes,
        parameterTypes,
        viewParameter: Option<usize>.none,
        invalidatesParameters: Array<usize>(),
        invalidatesLifetimes: Array<String>(),
        returnType: translateTypeName(
          modules,
          fromModuleIndex,
          toModuleIndex,
          signature.returnType,
          opening
        ),
        errorType,
      });
      return nativeFunctionTypeName(in rebased);
    }
    none => {}
  }
  match (genericTypeShape(name)) {
    some(generic) => {
      let base = standardTypeName(modules, fromModuleIndex, generic.base);
      match (typeSymbolLocation(modules, fromModuleIndex, generic.base)) {
        some(location) => base = localTypeSpelling(modules, toModuleIndex, location);
        none => {}
      }
      let output = TextBuffer();
      output.append(base);
      output.append("<");
      let index: usize = 0;
      while (index < generic.arguments.length) {
        if (index > 0) output.append(", ");
        const argument = translateTypeName(
          modules,
          fromModuleIndex,
          toModuleIndex,
          generic.arguments[index],
          opening
        );
        output.append(argument);
        index = index + 1;
      }
      output.append(">");
      return output.finish();
    }
    none => {}
  }
  return match (typeSymbolLocation(modules, fromModuleIndex, name)) {
    some(location) => {
      match (in opening) {
        some(kept) => {
          if (!containsString(kept, name) && isZTypeAlias(modules, location)) {
            return openedAliasTarget(modules, location, toModuleIndex);
          }
        }
        none => {}
      }
      select localTypeSpelling(modules, toModuleIndex, location);
    }
    none => rebaseExternalTypeName(modules, fromModuleIndex, toModuleIndex, name);
  };
}

function rebaseExternalTypeName(
  in modules: Array<ResolvedModule>,
  fromModuleIndex: usize,
  toModuleIndex: usize,
  in name: String
): String {
  // Closure signatures are also checked before foreign metadata is attached.
  // Preserve the imported header's identity when an alias crosses a module;
  // the source namespace spelling need not exist in the receiving module.
  const member = qualifiedTypeMember(name);
  if (member.byteLength > 0) {
    const base = qualifiedTypeBase(name);
    const source = moduleSymbolIndex(modules[fromModuleIndex], base);
    if (source < modules[fromModuleIndex].symbols.length
      && modules[fromModuleIndex].symbols[source].kind == ModuleSymbolKind.namespaceSymbol) {
      match (in modules[fromModuleIndex].symbols[source].targetModule) {
        some(_) => return standardTypeName(modules, fromModuleIndex, name);
        none => {}
      }
      for (const candidate of modules[toModuleIndex].symbols) {
        if (candidate.kind == ModuleSymbolKind.namespaceSymbol
          && candidate.importedName == modules[fromModuleIndex].symbols[source].importedName) {
          match (in candidate.targetModule) {
            some(_) => {}
            none => return `${candidate.name}.${member}`;
          }
        }
      }
    }
  }
  return standardTypeName(modules, fromModuleIndex, name);
}

function transparentTypeNameAtDepth(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in name: String,
  depth: usize
): String {
  if (depth >= 64) return name.copyBytes(0, name.byteLength);
  const nullable = nullableTargetType(name);
  if (nullable.byteLength > 0) {
    const target = transparentTypeNameAtDepth(modules, moduleIndex, nullable, depth + 1);
    return `${target} | null`;
  }
  const standard = standardTypeName(modules, moduleIndex, name);
  if (standard != name) return standard;
  match (genericTypeShape(name)) {
    some(generic) => {
      const base = standardTypeName(modules, moduleIndex, generic.base);
      if (base != generic.base) {
        let output = TextBuffer();
        output.append(base);
        output.append("<");
        let index: usize = 0;
        for (const argument of generic.arguments) {
          if (index > 0) output.append(", ");
          output.append(argument);
          index = index + 1;
        }
        output.append(">");
        return output.finish();
      }
    }
    none => {}
  }
  return match (typeSymbolLocation(modules, moduleIndex, name)) {
    some(location) => {
      if (
        modules[location.moduleIndex].symbols[location.symbolIndex].kind
        != ModuleSymbolKind.typeAliasSymbol
      ) {
        return name.copyBytes(0, name.byteLength);
      }
      const declaredTargetLength = modules[location.moduleIndex].symbols[
        location.symbolIndex
      ].importedName.byteLength;
      const declaredTarget = modules[location.moduleIndex].symbols[
        location.symbolIndex
      ].importedName.copyBytes(0, declaredTargetLength);
      if (
        location.moduleIndex == moduleIndex
        && declaredTarget == name
      ) return name.copyBytes(0, name.byteLength);
      const expandedTarget = transparentTypeNameAtDepth(
        modules,
        location.moduleIndex,
        declaredTarget,
        depth + 1
      );
      const target = rebaseTypeName(
        modules,
        location.moduleIndex,
        moduleIndex,
        expandedTarget
      );
      return target;
    }
    none => name.copyBytes(0, name.byteLength);
  };
}

// A trait declared in Z, as opposed to an imported Objective-C protocol (also
// a trait symbol). Used as a type, it is an owned value whose concrete type is
// chosen at run time: it behaves like a generic `T: Trait` value.
export function symbolIsZTrait(in symbol: ModuleSymbol): boolean {
  if (symbol.kind != ModuleSymbolKind.traitSymbol) return false;
  return match (in symbol.typeSignature) {
    some(signature) => signature.foreignKind != "objcProtocol";
    none => true;
  };
}

export function typeIsZTrait(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in name: String
): boolean {
  const expanded = transparentTypeName(modules, moduleIndex, name);
  return match (typeSymbolLocation(modules, moduleIndex, expanded)) {
    some(location) => symbolIsZTrait(modules[location.moduleIndex].symbols[location.symbolIndex]);
    none => false;
  };
}

// Weak<T> targets an object: a Z class, a native subclass, an imported
// Objective-C class, an Objective-C protocol, objc.Object, or the
// objc.Adapter<P> object that adapts a Z class to a protocol.
export function weakTargetTypeSupported(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in target: String
): boolean {
  const name = transparentTypeName(modules, moduleIndex, target);
  if (name == nativeObjCObjectTypeName) return true;
  match (typeSymbolLocation(modules, moduleIndex, name)) {
    some(location) => {
      const symbol = view modules[location.moduleIndex].symbols[location.symbolIndex];
      if (symbol.kind == ModuleSymbolKind.classSymbol) return true;
      if (symbol.kind != ModuleSymbolKind.traitSymbol) return false;
      return match (in symbol.typeSignature) {
        some(signature) => signature.foreignKind == "objcProtocol";
        none => false;
      };
    }
    none => {}
  }
  return match (genericTypeShape(name)) {
    some(adapter) => qualifiedTypeMember(adapter.base) == "Adapter"
      && adapter.arguments.length == 1;
    none => false;
  };
}

export function transparentTypeName(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in name: String
): String {
  return transparentTypeNameAtDepth(modules, moduleIndex, name, 0);
}

// The type of a view of `viewed`. A view of a number is read wherever a number
// goes, so it names the number itself and not an alias of it.
export function viewTypeName(in modules: Array<ResolvedModule>, moduleIndex: usize, in viewed: String): String {
  const target = transparentTypeName(modules, moduleIndex, viewed);
  return isPlainValueTypeName(target) ? `view ${target}` : `view ${viewed}`;
}

export function symbolTypeIdentity(
  in modules: Array<ResolvedModule>,
  in location: ModuleSymbolLocation
): String {
  match (
    in modules[location.moduleIndex].symbols[
      location.symbolIndex
    ].typeSignature
  ) {
    some(signature) => {
      // Source-defined native subclasses can share a base-pointer ABI, but
      // never the base's (or one another's) nominal source identity.
      if (signature.foreignKind == "objcSubclass") {
        return `@${location.moduleIndex}:${location.symbolIndex}`;
      }
      if (
        signature.foreignNativeName.byteLength > 0
        && modules[location.moduleIndex].symbols[
          location.symbolIndex
        ].foreignHeader.byteLength > 0
      ) {
        if (
          signature.foreignKind == "objcInterface"
          || signature.foreignKind == "objcProtocol"
        ) {
          let objectiveCName = signature.foreignNativeName.copyBytes(
            0,
            signature.foreignNativeName.byteLength
          );
          if (signature.foreignCanonicalNativeName.byteLength > 0) {
            objectiveCName = signature.foreignCanonicalNativeName.copyBytes(
              0,
              signature.foreignCanonicalNativeName.byteLength
            );
          }
          return `@objc:${signature.foreignKind}:${objectiveCName}`;
        }
        // Every header of a program is compiled into one C file, where a name
        // has one definition: two imports reaching one C type name one type,
        // as in Stage 0. A type with a release keeps it in its identity, and a
        // shared handle its other reference functions too, so two declarations
        // that own it differently stay apart.
        const nativeName = signature.foreignCanonicalNativeName.byteLength > 0
          ? copy signature.foreignCanonicalNativeName : copy signature.foreignNativeName;
        if (signature.foreignResourceRelease.byteLength > 0) {
          return `@foreign:${signature.foreignKind}:${nativeName}:${signature.foreignResourceRelease}:${signature.foreignResourceShare}:${signature.foreignResourceClaim}`;
        }
        return `@foreign:${signature.foreignKind}:${nativeName}`;
      }
    }
    none => {}
  }
  return `@${location.moduleIndex}:${location.symbolIndex}`;
}

export function semanticTypeIdentity(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in name: String
): String {
  const standard = standardTypeName(modules, moduleIndex, name);
  if (standard != name) return standard;
  const nullableTarget = nullableTargetType(name);
  if (nullableTarget.byteLength > 0) {
    const identity = semanticTypeIdentity(modules, moduleIndex, nullableTarget);
    return `${identity} | null`;
  }
  if (stringStartsWith(name, "view ")) {
    const target = name.copyBytes(5, name.byteLength);
    const identity = semanticTypeIdentity(modules, moduleIndex, target);
    return `view ${identity}`;
  }
  if (stringStartsWith(name, "readonly ")) {
    const target = name.copyBytes(9, name.byteLength);
    const identity = semanticTypeIdentity(modules, moduleIndex, target);
    return `readonly ${identity}`;
  }
  match (fixedArrayShape(name)) {
    some(array) => {
      const identity = semanticTypeIdentity(modules, moduleIndex, array.elementType);
      return `${identity}[${array.length}]`;
    }
    none => {}
  }
  match (nativeFunctionSignature(name)) {
    some(signature) => {
      let output = TextBuffer();
      output.append("@function:");
      if (signature.borrowedEnvironment) output.append("borrowed:");
      if (signature.asynchronous) output.append("async:");
      output.append("(");
      let index: usize = 0;
      while (index < signature.parameterTypes.length) {
        if (index > 0) output.append(",");
        output.append(signature.parameterModes[index]);
        output.append(":");
        const parameter = semanticTypeIdentity(
          modules,
          moduleIndex,
          signature.parameterTypes[index]
        );
        output.append(parameter);
        index = index + 1;
      }
      output.append(")=>");
      const returned = semanticTypeIdentity(
        modules,
        moduleIndex,
        signature.returnType
      );
      output.append(returned);
      if (signature.errorType.byteLength > 0) {
        output.append(":throws:");
        const error = semanticTypeIdentity(
          modules,
          moduleIndex,
          signature.errorType
        );
        output.append(error);
      }
      if (signature.threadContract.byteLength > 0) {
        output.append(":on:");
        output.append(signature.threadContract);
      }
      return output.finish();
    }
    none => {}
  }
  match (genericTypeShape(name)) {
    some(generic) => {
      let base = standardTypeName(modules, moduleIndex, generic.base);
      match (typeSymbolLocation(modules, moduleIndex, generic.base)) {
        some(location) => base = symbolTypeIdentity(modules, location);
        none => {}
      }
      let output = TextBuffer();
      output.append(base);
      output.append("<");
      let index: usize = 0;
      while (index < generic.arguments.length) {
        if (index > 0) output.append(",");
        const argument = semanticTypeIdentity(modules, moduleIndex, generic.arguments[index]);
        output.append(argument);
        index = index + 1;
      }
      output.append(">");
      return output.finish();
    }
    none => {}
  }
  return match (typeSymbolLocation(modules, moduleIndex, name)) {
    some(location) => {
      if (
        modules[location.moduleIndex].symbols[location.symbolIndex].kind
        == ModuleSymbolKind.typeAliasSymbol
      ) {
        const transparent = transparentTypeName(modules, moduleIndex, name);
        if (transparent != name) {
          return semanticTypeIdentity(modules, moduleIndex, transparent);
        }
      }
      return symbolTypeIdentity(modules, location);
    }
    none => name.copyBytes(0, name.byteLength);
  };
}

export function equivalentTypes(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in left: String,
  in right: String
): boolean {
  if (left == right) return true;
  return semanticTypeIdentity(modules, moduleIndex, left)
    == semanticTypeIdentity(modules, moduleIndex, right);
}

// How C may spell the pointer a handle is; empty for any other type. Its release
// is left out: this says which C type it points to, not who frees it. With
// `pointee`, also the pointer C takes for a struct whose fields the header
// shows, unless the contract releases that struct.
function foreignHandlePointers(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in name: String,
  pointee: boolean
): Array<String> {
  let spellings = Array<String>();
  const transparent = transparentTypeName(modules, moduleIndex, name);
  const location = match (typeSymbolLocation(modules, moduleIndex, transparent)) {
    some(found) => found;
    none => return spellings;
  };
  match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
    some(signature) => {
      const shown = pointee && signature.foreignResourceRelease.byteLength == 0
        && (signature.foreignKind == "record" || signature.foreignKind == "viewRecord");
      if (shown) {
        spellings.push(`${signature.foreignNativeName} *`);
        spellings.push(`struct ${signature.foreignCanonicalNativeName} *`);
      } else if (signature.foreignKind == "handle") {
        spellings.push(copy signature.foreignNativeName);
        if (signature.foreignCanonicalNativeName.byteLength > 0) {
          spellings.push(copy signature.foreignCanonicalNativeName);
        }
      }
    }
    none => {}
  }
  return spellings;
}

// The handle type `name` extends, as this module names it, or "".
export function foreignHandleParent(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in name: String
): String {
  const transparent = transparentTypeName(modules, moduleIndex, name);
  const location = match (typeSymbolLocation(modules, moduleIndex, transparent)) {
    some(found) => found;
    none => return "";
  };
  return match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
    some(signature) => signature.foreignKind == "handle" && signature.foreignHandleParent.byteLength > 0
      ? rebaseTypeName(modules, location.moduleIndex, moduleIndex, signature.foreignHandleParent) : "";
    none => "";
  };
}

// Whether the handle type `actual` is `expected` or extends it. The header's
// declaration file has no cycle.
export function foreignHandleExtends(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in actual: String,
  in expected: String
): boolean {
  let current = copy actual;
  while (current.byteLength > 0) {
    if (equivalentTypes(modules, moduleIndex, current, expected)) return true;
    current = foreignHandleParent(modules, moduleIndex, current);
  }
  return false;
}

// Whether a handle of type `actual` goes where `expected` is wanted because
// its type extends that one: the same pointer, which stays borrowed, and
// possibly null, if it was.
export function foreignHandleWidens(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in expected: String,
  in actual: String
): boolean {
  let wanted = transparentTypeName(modules, moduleIndex, expected);
  let given = transparentTypeName(modules, moduleIndex, actual);
  const wantedTarget = nullableTargetType(wanted);
  const givenTarget = nullableTargetType(given);
  if (givenTarget.byteLength > 0) {
    if (wantedTarget.byteLength == 0) return false;
    given = copy givenTarget;
  }
  if (wantedTarget.byteLength > 0) wanted = copy wantedTarget;
  const wantedView = stringStartsWith(wanted, "view ");
  if (wantedView != stringStartsWith(given, "view ")) return false;
  if (wantedView) {
    const wantedHandle = wanted.copyBytes(5, wanted.byteLength);
    const givenHandle = given.copyBytes(5, given.byteLength);
    wanted = copy wantedHandle;
    given = copy givenHandle;
  }
  const parent = foreignHandleParent(modules, moduleIndex, given);
  return parent.byteLength > 0 && foreignHandleExtends(modules, moduleIndex, parent, wanted);
}

// Whether a header function's `in` parameter takes `actual`, a handle another
// import may free differently: the call neither keeps nor frees it, so only
// the C type has to match, its own or one it extends. A nullable argument
// still needs a nullable parameter.
export function lendsForeignHandle(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in expected: String,
  in actual: String
): boolean {
  const nullable = nullableTargetType(expected);
  const parameter = nullable.byteLength > 0 ? copy nullable : copy expected;
  const argument = stringStartsWith(actual, "view ")
    ? actual.copyBytes(5, actual.byteLength) : copy actual;
  const accepted = foreignHandlePointers(modules, moduleIndex, parameter, true);
  let current = copy argument;
  while (current.byteLength > 0) {
    const lent = foreignHandlePointers(modules, moduleIndex, current, false);
    for (const wanted of accepted) {
      for (const spelling of lent) {
        if (spelling == wanted) return true;
      }
    }
    current = foreignHandleParent(modules, moduleIndex, current);
  }
  return false;
}

// The T of `Iterator<T>` from std/iteration, as `traitName` spells it, or ""
// for any other trait.
export function iteratorTraitElement(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in traitName: String
): String {
  match (typeSymbolLocation(modules, moduleIndex, traitName)) {
    some(location) => {
      if (modules[location.moduleIndex].path != iterationModulePath) return "";
    }
    none => return "";
  }
  return match (genericTypeShape(traitName)) {
    some(generic) => generic.arguments.length == 1 ? copy generic.arguments[0] : "";
    none => "";
  };
}

// The T of a `Generator<T>`, or "" for any other type. A generator that
// completes with a value or throws gives more than an `Option<T>`, so it is
// not an iterator.
export function generatorIteratorElement(in typeName: String): String {
  return match (genericTypeShape(typeName)) {
    some(generic) => generic.base == "Generator" && generic.arguments.length == 1
      ? copy generic.arguments[0] : "";
    none => "";
  };
}

// What a `for` loop reads from a type that implements `Iterator<T>`, or from a
// value of that trait: the element type T, or "" for any other type.
export function iteratorElementType(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeName: String
): String {
  const location = match (inferredTypeSymbolLocation(modules, moduleIndex, typeName)) {
    some(found) => found;
    none => return "";
  };
  const transparent = transparentTypeName(modules, moduleIndex, typeName);
  const stepped = iteratorTraitElement(modules, moduleIndex, transparent);
  if (stepped.byteLength > 0) return stepped;
  const arguments = match (genericTypeShape(transparent)) {
    some(shape) => copy shape.arguments;
    none => Array<String>();
  };
  return match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
    some(signature) => {
      let element = "";
      for (const implemented of signature.implementedTraits) {
        const declared = iteratorTraitElement(modules, location.moduleIndex, implemented);
        if (declared.byteLength == 0) continue;
        const rebased = rebaseTypeName(modules, location.moduleIndex, moduleIndex, declared);
        element = substituteTypeParameterNames(rebased, signature.typeParameters, arguments);
      }
      select element;
    }
    none => "";
  };
}

export function typeSatisfiesTrait(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in concreteType: String,
  in requiredTrait: String
): boolean {
  // A generator has no declaration to say so: `Generator<T>` is an `Iterator<T>`.
  const yielded = generatorIteratorElement(concreteType);
  if (yielded.byteLength > 0) {
    const required = iteratorTraitElement(modules, moduleIndex, requiredTrait);
    return required.byteLength > 0 && equivalentTypes(modules, moduleIndex, yielded, required);
  }
  const concreteLocation = match (
    inferredTypeSymbolLocation(modules, moduleIndex, concreteType)
  ) {
    some(location) => location;
    none => return false;
  };
  const traitLocation = match (
    inferredTypeSymbolLocation(modules, moduleIndex, requiredTrait)
  ) {
    some(location) => location;
    none => return false;
  };
  if (
    modules[traitLocation.moduleIndex].symbols[traitLocation.symbolIndex].kind
    != ModuleSymbolKind.traitSymbol
  ) return false;
  // A generic trait is satisfied only with its type arguments: `Box<String>`
  // implements `Holder<String>`, not `Holder<i32>`.
  const requiredArguments = match (genericTypeShape(requiredTrait)) {
    some(_) => true;
    none => false;
  };
  const transparentConcrete = transparentTypeName(modules, moduleIndex, concreteType);
  const concreteArguments = match (genericTypeShape(transparentConcrete)) {
    some(shape) => copy shape.arguments;
    none => Array<String>();
  };
  return match (
    in modules[concreteLocation.moduleIndex].symbols[concreteLocation.symbolIndex].typeSignature
  ) {
    some(signature) => {
      let satisfied = false;
      for (const implemented of signature.implementedTraits) {
        match (typeSymbolLocation(modules, concreteLocation.moduleIndex, implemented)) {
          some(location) => {
            if (
              symbolTypeIdentity(modules, location)
              == symbolTypeIdentity(modules, traitLocation)
            ) {
              if (!requiredArguments) satisfied = true;
              else {
                const rebased = rebaseTypeName(modules, concreteLocation.moduleIndex, moduleIndex, implemented);
                const substituted = substituteTypeParameterNames(rebased, signature.typeParameters, concreteArguments);
                if (equivalentTypes(modules, moduleIndex, substituted, requiredTrait)) satisfied = true;
              }
            }
          }
          none => {}
        }
      }
      select satisfied;
    }
    none => false;
  };
}

// The type argument a generic Z class extends, as `Base` in the type
// `Tracked<Base>` of a class that `extends Base`; "" for any other type.
function superclassArgument(
  in modules: Array<ResolvedModule>, moduleIndex: usize, in signature: ModuleTypeSignature, in typeName: String
): String {
  let parameter: usize = 0;
  while (parameter < signature.typeParameters.length) {
    if (signature.typeParameters[parameter] == signature.foreignObjCSuperName) {
      const target = transparentTypeName(modules, moduleIndex, typeName);
      return match (genericTypeShape(target)) {
        some(generic) => parameter < generic.arguments.length ? copy generic.arguments[parameter] : "";
        none => "";
      };
    }
    parameter = parameter + 1;
  }
  return "";
}

// Whether `typeName` is a generic Z class that extends the type parameter
// `parameter`: in a generic body, `Tracked<Base>` is a `Base`.
export function extendsTypeParameter(
  in modules: Array<ResolvedModule>, moduleIndex: usize, in typeName: String, in parameter: String
): boolean {
  return match (typeSymbolLocation(modules, moduleIndex, typeName)) {
    some(location) => match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
      some(signature) => {
        if (signature.foreignKind != "objcSubclass") return false;
        const argument = superclassArgument(modules, moduleIndex, signature, typeName);
        select argument == parameter;
      }
      none => false;
    }
    none => false;
  };
}

// The superclass of the Objective-C class `typeName`, declared at `location`,
// as `moduleIndex` spells it; "" for a root class. A generic Z class extends
// the class its type argument names. Where that is a type parameter too, or
// the declaration is checked without arguments, its bound stands in.
export function objectiveCSuperclass(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeName: String,
  in location: ModuleSymbolLocation
): String {
  return match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
    some(signature) => {
      let superclass = rebaseTypeName(modules, location.moduleIndex, moduleIndex, signature.foreignObjCSuperName);
      for (const constraint of signature.typeParameterConstraints) {
        if (constraint.parameter != signature.foreignObjCSuperName) continue;
        const bound = rebaseTypeName(modules, location.moduleIndex, moduleIndex, constraint.traitName);
        if (!objectiveCClassExtends(modules, moduleIndex, bound, bound)) continue;
        superclass = copy bound;
        break;
      }
      const named = superclassArgument(modules, moduleIndex, signature, typeName);
      if (named.byteLength > 0) {
        const argument = transparentTypeName(modules, moduleIndex, named);
        match (typeSymbolLocation(modules, moduleIndex, argument)) {
          some(_) => superclass = copy argument;
          none => {}
        }
      }
      select superclass;
    }
    none => "";
  };
}

// Whether `actual` is the imported Objective-C class `expected`, or a class,
// imported or written in Z, that descends from it.
export function objectiveCClassExtends(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in actual: String,
  in expected: String
): boolean {
  let current = transparentTypeName(modules, moduleIndex, actual);
  let visited = Array<String>();
  while (current.byteLength > 0) {
    const location = match (typeSymbolLocation(modules, moduleIndex, current)) {
      some(found) => found;
      none => return false;
    };
    const identity = `${location.moduleIndex}:${location.symbolIndex}`;
    for (const seen of visited) {
      if (seen == identity) return false;
    }
    visited.push(identity);
    match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
      some(signature) => {
        if (signature.foreignKind != "objcInterface" && signature.foreignKind != "objcSubclass") return false;
        if (equivalentTypes(modules, moduleIndex, expected, current)) return true;
        current = objectiveCSuperclass(modules, moduleIndex, current, location);
      }
      none => return false;
    }
  }
  return false;
}

// Whether `argument` is the trait `requiredTrait` itself. A value of it meets
// a bound on it: a generic body calls the requirements through the value.
export function traitValueMeetsBound(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in argument: String,
  in requiredTrait: String
): boolean {
  if (
    !typeIsZTrait(modules, moduleIndex, argument)
    || !equivalentTypes(modules, moduleIndex, argument, requiredTrait)
  ) return false;
  const problem = traitValueBoundProblem(modules, moduleIndex, argument, requiredTrait);
  return problem.byteLength == 0;
}

// Why a value of the trait `requiredTrait` does not meet a bound on it, as the
// end of the error that says so: its first requirement that a trait value has
// no entry for, such as one with type parameters. "" when `argument` is any
// other type.
export function traitValueBoundProblem(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in argument: String,
  in requiredTrait: String
): String {
  if (
    !typeIsZTrait(modules, moduleIndex, argument)
    || !equivalentTypes(modules, moduleIndex, argument, requiredTrait)
  ) return "";
  const traitName = transparentTypeName(modules, moduleIndex, argument);
  const location = match (typeSymbolLocation(modules, moduleIndex, traitName)) {
    some(found) => found;
    none => return "";
  };
  match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
    some(signature) => {
      for (const method of signature.methods) {
        if (!method.staticMethod && method.signature.typeParameters.length == 0) continue;
        return `; its requirement "${method.name}" cannot be called through a trait value`;
      }
    }
    none => {}
  }
  return "";
}

// An imported Objective-C protocol, then every protocol it extends,
// transitively, each once: an adapter answers the whole chain. The root
// NSObject protocol is left out, since a generated adapter is an NSObject.
export function objcProtocolChain(
  in modules: Array<ResolvedModule>,
  in protocol: ModuleSymbolLocation
): Array<ModuleSymbolLocation> {
  let chain = Array<ModuleSymbolLocation>();
  chain.push(ModuleSymbolLocation({ moduleIndex: protocol.moduleIndex, symbolIndex: protocol.symbolIndex }));
  let index: usize = 0;
  while (index < chain.length) {
    const moduleIndex = chain[index].moduleIndex;
    const symbolIndex = chain[index].symbolIndex;
    index = index + 1;
    match (in modules[moduleIndex].symbols[symbolIndex].typeSignature) {
      some(signature) => {
        for (const inherited of signature.implementedTraits) {
          match (typeSymbolLocation(modules, moduleIndex, inherited)) {
            some(parent) => {
              let kept = match (in modules[parent.moduleIndex].symbols[parent.symbolIndex].typeSignature) {
                some(parentSignature) => parentSignature.foreignKind == "objcProtocol"
                  && parentSignature.foreignNativeName != "NSObject";
                none => false;
              };
              for (const known of chain) {
                if (known.moduleIndex == parent.moduleIndex && known.symbolIndex == parent.symbolIndex) kept = false;
              }
              if (kept) chain.push(ModuleSymbolLocation({ moduleIndex: parent.moduleIndex, symbolIndex: parent.symbolIndex }));
            }
            none => {}
          }
        }
      }
      none => {}
    }
  }
  return chain;
}
