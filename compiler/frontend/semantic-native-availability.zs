import { ParsedModule, moduleSymbolIndex } from "./module-symbols.zs";
import {
  ModuleAvailabilityCheck, ModuleObjCAvailabilitySignature, ModuleResolveError, ModuleResolveErrorKind, ModuleSymbol,
  ModuleTypeSignature, ResolvedModule, codedModuleResolutionError,
} from "./semantic-model.zs";
import { objectiveCSuperclass, typeSymbolLocation } from "./semantic-type-identities.zs";

function platformName(in name: String): String {
  if (name == "darwin" || name == "macosx") return "macos";
  if (name == "win32") return "windows";
  return copy name;
}

function componentEnd(in version: String, start: usize): usize {
  let end = start;
  while (end < version.byteLength && version.byteAt(end) != 46) { end = end + 1; }
  return end;
}

// Compare numeric dotted versions without integer overflow or floating-point
// conversion. Missing trailing components and leading zeroes compare equally.
export function compareNativeVersions(in left: String, in right: String): i32 {
  let leftStart: usize = 0;
  let rightStart: usize = 0;
  while (leftStart < left.byteLength || rightStart < right.byteLength) {
    const leftEnd = componentEnd(left, leftStart);
    const rightEnd = componentEnd(right, rightStart);
    while (leftStart < leftEnd && left.byteAt(leftStart) == 48) { leftStart = leftStart + 1; }
    while (rightStart < rightEnd && right.byteAt(rightStart) == 48) { rightStart = rightStart + 1; }
    const leftLength = leftEnd - leftStart;
    const rightLength = rightEnd - rightStart;
    if (leftLength < rightLength) return -1;
    if (leftLength > rightLength) return 1;
    let index: usize = 0;
    while (index < leftLength) {
      if (left.byteAt(leftStart + index) < right.byteAt(rightStart + index)) return -1;
      if (left.byteAt(leftStart + index) > right.byteAt(rightStart + index)) return 1;
      index = index + 1;
    }
    leftStart = leftEnd;
    rightStart = rightEnd;
    if (leftStart < left.byteLength) leftStart = leftStart + 1;
    if (rightStart < right.byteLength) rightStart = rightStart + 1;
  }
  return 0;
}

export function requireNativeAvailability(
  in module: ParsedModule, in facts: Array<ModuleObjCAvailabilitySignature>,
  in name: String, in available: String, line: usize, column: usize
): void throws ModuleResolveError {
  if (facts.length == 0) return;
  const target = platformName(module.targetPlatform);
  for (const fact of facts) {
    const platform = platformName(fact.platform);
    if (platform.byteLength > 0 && target.byteLength == 0) {
      throw codedModuleResolutionError(ModuleResolveErrorKind.unsupportedLowering, "Z0814", module.path,
        "native availability checking requires target platform evidence", line, column, 1);
    }
    if (platform.byteLength > 0 && platform != target) continue;
    let reason = "";
    if (fact.unavailable) {
      reason = `foreign declaration "${name}" is unavailable`;
      if (platform.byteLength > 0) reason = `${reason} on ${platform}`;
    } else if (module.targetMinimumVersion.byteLength > 0) {
      if (fact.introduced.byteLength > 0
        && compareNativeVersions(module.targetMinimumVersion, fact.introduced) < 0
        && (available.byteLength == 0 || compareNativeVersions(available, fact.introduced) < 0)) {
        reason = `foreign declaration "${name}" requires ${target} ${fact.introduced}, but the deployment target is ${target} ${module.targetMinimumVersion}`;
        reason = available.byteLength > 0
          ? `${reason} and this block asks only for ${target} ${available}`
          : `${reason}; use it inside \`if available (...) { ... }\`, or raise target.minimumVersion`;
      } else if (fact.obsoleted.byteLength > 0
        && compareNativeVersions(module.targetMinimumVersion, fact.obsoleted) >= 0) {
        reason = `foreign declaration "${name}" was obsoleted in ${target} ${fact.obsoleted}; the deployment target is ${module.targetMinimumVersion}`;
      }
    }
    if (reason.byteLength > 0) {
      if (fact.message.byteLength > 0) reason = `${reason}; ${fact.message}`;
      throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0802", module.path,
        reason, line, column, 1);
    }
  }
  // Deprecations are retained metadata, not hard errors. Warning reporting is
  // a separate native diagnostic-parity slice.
}

export function requireFunctionAvailability(
  in module: ParsedModule, in symbol: ModuleSymbol, in available: String, line: usize, column: usize
): void throws ModuleResolveError {
  match (in symbol.functionSignature) {
    some(shared) => {
      try requireNativeAvailability(module, shared.signature.foreignAvailability, symbol.importedName, available, line, column);
    }
    none => {}
  }
}

export function requireNativeReferenceAvailability(
  in module: ParsedModule, in modules: Array<ResolvedModule>, moduleIndex: usize,
  in typeName: String, in available: String, line: usize, column: usize
): void throws ModuleResolveError {
  let current = copy typeName;
  let seen = Array<String>();
  while (current.byteLength > 0) {
    const location = match (typeSymbolLocation(modules, moduleIndex, current)) {
      some(value) => value;
      none => return;
    };
    const identity = `${location.moduleIndex}:${location.symbolIndex}`;
    for (const prior of seen) { if (prior == identity) return; }
    seen.push(identity);
    match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
      some(signature) => {
        try requireNativeAvailability(module, signature.foreignObjCAvailability, current, available, line, column);
        current = objectiveCSuperclass(modules, moduleIndex, current, location);
      }
      none => return;
    }
  }
}

// The version of `target` that brought what `facts` describe, or "".
function introducedVersion(in facts: Array<ModuleObjCAvailabilitySignature>, in target: String): String {
  let version = "";
  for (const fact of facts) {
    const platform = platformName(fact.platform);
    if (platform != target || fact.unavailable || fact.introduced.byteLength == 0) continue;
    if (version.byteLength == 0 || compareNativeVersions(version, fact.introduced) < 0) version = copy fact.introduced;
  }
  return version;
}

function laterVersion(left: String, right: String): String {
  if (left.byteLength == 0) return right;
  if (right.byteLength == 0 || compareNativeVersions(left, right) >= 0) return left;
  return right;
}

function availabilityError(in module: ParsedModule, message: String, line: usize, column: usize): ModuleResolveError {
  return codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0802", module.path, message, line, column, 1);
}

// Whether a header declares a name, and the version that brought it.
struct Introduction {
  found: boolean = false;
  version: String = "";
}

// What a class says about `member`: its methods of that name together, or a
// property.
function memberIntroduction(in signature: ModuleTypeSignature, in member: String, in target: String): Introduction {
  let known = Introduction({});
  for (const method of signature.methods) {
    if (method.name != member || method.objectiveCSelector.byteLength == 0) continue;
    known.found = true;
    known.version = laterVersion(copy known.version, introducedVersion(method.objectiveCAvailability, target));
  }
  for (const field of signature.fields) {
    if (field.name != member || field.objectiveCGetter.byteLength == 0) continue;
    known.found = true;
    known.version = laterVersion(copy known.version, introducedVersion(field.objectiveCAvailability, target));
  }
  if (known.found) {
    known.version = laterVersion(copy known.version, introducedVersion(signature.foreignObjCAvailability, target));
  }
  return known;
}

// The type or function `path` names.
function nameIntroduction(
  in modules: Array<ResolvedModule>, moduleIndex: usize, in path: String, in target: String
): Introduction {
  match (typeSymbolLocation(modules, moduleIndex, path)) {
    some(location) => {
      match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
        some(signature) => {
          return Introduction({ found: true, version: introducedVersion(signature.foreignObjCAvailability, target) });
        }
        none => {}
      }
    }
    none => {}
  }
  const index = moduleSymbolIndex(modules[moduleIndex], path);
  if (index < modules[moduleIndex].symbols.length) {
    match (in modules[moduleIndex].symbols[index].functionSignature) {
      some(shared) => {
        return Introduction({ found: true, version: introducedVersion(shared.signature.foreignAvailability, target) });
      }
      none => {}
    }
  }
  return Introduction({});
}

// The member `path` names, which its class or one above it declares.
function pathIntroduction(
  in modules: Array<ResolvedModule>, moduleIndex: usize, in path: String, in target: String
): Introduction {
  let dot = path.byteLength;
  let index: usize = 0;
  while (index < path.byteLength) {
    if (path.byteAt(index) == 46) dot = index;
    index = index + 1;
  }
  if (dot == path.byteLength) return Introduction({});
  const member = path.copyBytes(dot + 1, path.byteLength);
  let owner = path.copyBytes(0, dot);
  while (owner.byteLength > 0) {
    let next = "";
    match (typeSymbolLocation(modules, moduleIndex, owner)) {
      some(location) => {
        match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
          some(signature) => {
            const known = memberIntroduction(signature, member, target);
            if (known.found) return known;
          }
          none => {}
        }
        next = objectiveCSuperclass(modules, moduleIndex, owner, location);
      }
      none => {}
    }
    owner = next;
  }
  return Introduction({});
}

// What `if available (path)` asks. Everything up to the version that brought
// `path` exists where the answer is yes, so its block may use all of that. A
// project whose minimum is as new gets a yes each time: a library is written
// for more than one minimum.
export function availabilityCheck(
  in module: ParsedModule, in modules: Array<ResolvedModule>, moduleIndex: usize,
  in path: String, offset: usize, line: usize, column: usize
): ModuleAvailabilityCheck throws ModuleResolveError {
  const target = platformName(module.targetPlatform);
  let known = nameIntroduction(modules, moduleIndex, path, target);
  if (!known.found) known = pathIntroduction(modules, moduleIndex, path, target);
  if (!known.found) {
    throw availabilityError(module,
      `"${path}" is not a class, method, property or function that an imported Apple header declares`, line, column);
  }
  if (known.version.byteLength == 0) {
    throw availabilityError(module,
      `the header doesn't say which ${target} brought "${path}", so there is nothing to ask`, line, column);
  }
  const version = copy known.version;
  const system = target == "macos" ? "macOS" : target == "ios" ? "iOS" : copy target;
  const condition = `__builtin_available(${system} ${version}, *)`;
  return ModuleAvailabilityCheck({ offset, version, condition });
}
