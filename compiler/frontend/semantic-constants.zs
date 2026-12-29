import {
  ExpressionKind,
  ExpressionTree,
  ModuleConstantDeclaration,
} from "./parser.zs";
import { literalNode } from "./module-signatures.zs";
import { ParsedModule, moduleSymbolIndex } from "./module-symbols.zs";
import {
  ModuleResolveError,
  ModuleResolveErrorKind,
  ModuleSymbol,
  ModuleSymbolKind,
  ResolvedModule,
  codedModuleResolutionError,
} from "./semantic-model.zs";
import { foreignValueSymbolLocation } from "./semantic-evidence.zs";
import { identifierLookupName } from "./semantic-expression-ownership.zs";
import { NativeValueBinding } from "./semantic-flow-state.zs";
import {
  aggregateConstructionShape,
  aggregateFieldShape,
  matchShape,
  matchVariantIndex,
  typeExpressionName,
} from "./semantic-member-lookups.zs";
import {
  inferredTypeSymbolLocation,
  sourceTypeDisplayName,
  transparentTypeName,
  typeIsZTrait,
} from "./semantic-type-identities.zs";
import { typeHasCustomConstructor } from "./semantic-type-ownership.zs";
import {
  fixedArrayShape,
  genericTypeShape,
  nullableTargetType,
} from "./semantic-type-shapes.zs";

function constantError(
  in module: ParsedModule,
  in tree: ExpressionTree,
  index: usize,
  in message: String
): ModuleResolveError {
  return codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0604", module.path, message,
    tree.nodes[index].line, tree.nodes[index].column, 1);
}

// A `Once` and an embedded file are storage of their own, which no other
// constant can hold.
function symbolHoldsData(in symbol: ModuleSymbol): boolean {
  if (symbol.kind != ModuleSymbolKind.constantSymbol || symbol.valueType == "embed.StaticBytes") return false;
  return match (genericTypeShape(symbol.valueType)) {
    some(shape) => shape.base != "Once";
    none => true;
  };
}

function namesConstant(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize
): boolean {
  if (tree.nodes[index].kind == ExpressionKind.identifierExpression) {
    // One of this module may not have its type yet.
    const lookup = identifierLookupName(tree.nodes[index].value);
    const own = moduleSymbolIndex(modules[moduleIndex], lookup);
    if (own < modules[moduleIndex].symbols.length
      && modules[moduleIndex].symbols[own].kind == ModuleSymbolKind.constantSymbol) {
      return symbolHoldsData(modules[moduleIndex].symbols[own]);
    }
  }
  const noBindings = Array<NativeValueBinding>();
  return match (foreignValueSymbolLocation(modules, moduleIndex, tree, index, noBindings)) {
    some(location) => symbolHoldsData(modules[location.moduleIndex].symbols[location.symbolIndex]);
    none => false;
  };
}

// Whether `index` is a constant, or a field or item of one.
export function placeInConstant(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize
): boolean {
  if (namesConstant(modules, moduleIndex, tree, index)) return true;
  const kind = tree.nodes[index].kind;
  if (kind != ExpressionKind.memberExpression && kind != ExpressionKind.indexExpression) return false;
  if (tree.nodes[index].children.length == 0) return false;
  return placeInConstant(modules, moduleIndex, tree, tree.nodes[index].children[0]);
}

// The enum whose case `Color.red`, `lib.Color.red` or `Option.none` names, or "".
function caseOwner(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize
): String {
  if (tree.nodes[index].kind != ExpressionKind.memberExpression || tree.nodes[index].children.length != 1) return "";
  const written = typeExpressionName(tree, tree.nodes[index].children[0]);
  const name = view tree.nodes[index].value;
  if (written == "Option") return name == "none" || name == "some" ? "Option" : "";
  if (written == "Result") return name == "success" || name == "failure" ? "Result" : "";
  if (written.byteLength == 0) return "";
  const owner = transparentTypeName(modules, moduleIndex, written);
  return match (matchShape(modules, moduleIndex, owner)) {
    some(shape) => matchVariantIndex(shape, name) < shape.variants.length ? copy owner : "";
    none => "";
  };
}

function casePayloadType(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in owner: String,
  in name: String,
  in expected: String
): String {
  // A bare `Option.some(…)` takes its type from where it stands.
  const subject = owner == "Option" || owner == "Result"
    ? transparentTypeName(modules, moduleIndex, expected)
    : copy owner;
  return match (matchShape(modules, moduleIndex, subject)) {
    some(shape) => {
      const variant = matchVariantIndex(shape, name);
      select variant < shape.variants.length ? copy shape.variants[variant].payloadType : "";
    }
    none => "";
  };
}

// A trait value owns a box, and text becomes an Objective-C string by a call,
// so a value stored as either isn't plain data.
function requireStoredAsWritten(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in name: String,
  in tree: ExpressionTree,
  index: usize,
  in expected: String
): void throws ModuleResolveError {
  if (expected.byteLength == 0) return;
  const nullable = nullableTargetType(expected);
  const stored = nullable.byteLength > 0 ? copy nullable : copy expected;
  let built = typeIsZTrait(modules, moduleIndex, stored);
  match (inferredTypeSymbolLocation(modules, moduleIndex, stored)) {
    some(location) => {
      if (modules[location.moduleIndex].symbols[location.symbolIndex].kind == ModuleSymbolKind.classSymbol) built = true;
    }
    none => {}
  }
  if (!built) return;
  const displayed = sourceTypeDisplayName(modules, moduleIndex, stored);
  throw constantError(module, tree, index,
    `constant "${name}" cannot hold a ${displayed}: it is built while the program runs, and a constant is plain data`);
}

// A C++ class runs its constructor, even the default one.
function builtByCxx(in modules: Array<ResolvedModule>, moduleIndex: usize, in built: String): boolean {
  return match (inferredTypeSymbolLocation(modules, moduleIndex, built)) {
    some(location) => match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
      some(signature) => signature.foreignKind.byteLength > 0 && signature.foreignKind != "record"
        && signature.foreignKind != "viewRecord";
      none => false;
    }
    none => false;
  };
}

function requireStructData(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in name: String,
  in tree: ExpressionTree,
  index: usize,
  in built: String
): void throws ModuleResolveError {
  const displayed = sourceTypeDisplayName(modules, moduleIndex, built);
  const children = view tree.nodes[index].children;
  let written = Array<String>();
  if (children.length == 2) {
    const fields = children[1];
    let position: usize = 0;
    while (position < tree.nodes[fields].children.length) {
      const label = copy tree.nodes[fields].labels[position];
      const value = tree.nodes[fields].children[position];
      if (label == "...") {
        throw constantError(module, tree, value,
          `constant "${name}" must write every field: \`...\` copies them while the program runs`);
      }
      const expected = match (aggregateFieldShape(modules, moduleIndex, built, label)) {
        some(field) => copy field.typeName;
        none => "";
      };
      try requireConstantValue(module, modules, moduleIndex, name, tree, value, expected);
      written.push(label);
      position = position + 1;
    }
  }
  match (inferredTypeSymbolLocation(modules, moduleIndex, built)) {
    some(location) => match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
      some(signature) => for (const field of signature.fields) {
        if (!field.hasDefault || field.plainDefault) continue;
        let given = false;
        for (const label of written) {
          if (label == field.name) given = true;
        }
        if (!given) throw constantError(module, tree, index,
          `constant "${name}" must write field "${field.name}" of ${displayed}: its default is not one literal`);
      }
      none => {}
    }
    none => {}
  }
}

// Nothing runs before `main`, so a constant is data the program file holds:
// literals, struct literals, enum cases, fixed arrays and other constants.
// `index` is one value in it, stored as `expected` ("" when not known yet).
export function requireConstantValue(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in name: String,
  in tree: ExpressionTree,
  index: usize,
  in expected: String
): void throws ModuleResolveError {
  const kind = tree.nodes[index].kind;
  const children = view tree.nodes[index].children;
  if (kind == ExpressionKind.nullExpression) return;
  if (kind == ExpressionKind.unaryExpression && tree.nodes[index].value == "copy" && children.length == 1) {
    try requireConstantValue(module, modules, moduleIndex, name, tree, children[0], expected);
    return;
  }
  const payloadFree = caseOwner(modules, moduleIndex, tree, index);
  if (payloadFree.byteLength > 0) return;
  try requireStoredAsWritten(module, modules, moduleIndex, name, tree, index, expected);
  if (literalNode(tree, index) || namesConstant(modules, moduleIndex, tree, index)) return;
  if (kind == ExpressionKind.arrayExpression) {
    const array = transparentTypeName(modules, moduleIndex, expected);
    const element = match (fixedArrayShape(array)) {
      some(shape) => copy shape.elementType;
      none => "";
    };
    for (const child of children) {
      try requireConstantValue(module, modules, moduleIndex, name, tree, child, element);
    }
    return;
  }
  if (kind == ExpressionKind.callExpression && children.length > 0) {
    const callee = children[0];
    const owner = caseOwner(modules, moduleIndex, tree, callee);
    if (owner.byteLength > 0) {
      const payload = casePayloadType(modules, moduleIndex, owner, tree.nodes[callee].value, expected);
      if (children.length == 2) {
        try requireConstantValue(module, modules, moduleIndex, name, tree, children[1], payload);
      }
      return;
    }
    const written = typeExpressionName(tree, callee);
    const built = transparentTypeName(modules, moduleIndex, written);
    const literal = children.length == 1
      || (children.length == 2 && tree.nodes[children[1]].kind == ExpressionKind.objectExpression);
    if (written.byteLength > 0 && literal && !typeHasCustomConstructor(modules, moduleIndex, built)) {
      match (aggregateConstructionShape(modules, moduleIndex, built)) {
        some(shape) => if (shape.valueStruct && !builtByCxx(modules, moduleIndex, built)) {
          if (shape.customDeinit) {
            const displayed = sourceTypeDisplayName(modules, moduleIndex, built);
            throw constantError(module, tree, index,
              `constant "${name}" cannot hold a ${displayed}: it declares deinit, and a constant is never cleaned up`);
          }
          try requireStructData(module, modules, moduleIndex, name, tree, index, built);
          return;
        }
        none => {}
      }
    }
  }
  let error = constantError(module, tree, index,
    `constant "${name}" must be plain data; nothing runs before main, so its value cannot be computed`);
  error.help = "use literals, struct literals, enum cases, fixed arrays and other constants, or a function that returns the value";
  throw error;
}

// Whether the value of this module's constant `name` needs that of `target`.
function constantNeeds(
  in module: ParsedModule,
  in name: String,
  in target: String,
  inout seen: Array<String>
): boolean {
  for (const constant of module.program.constants) {
    if (constant.name != name) continue;
    match (in constant.initializer.tree) {
      some(tree) => for (const node of tree.nodes) {
        if (node.kind != ExpressionKind.identifierExpression) continue;
        const used = identifierLookupName(node.value);
        if (used == target) return true;
        let known = false;
        for (const visited of seen) {
          if (visited == used) known = true;
        }
        if (known) continue;
        seen.push(copy used);
        if (constantNeeds(module, used, target, inout seen)) return true;
      }
      none => {}
    }
  }
  return false;
}

export function requireConstantData(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in declaration: ModuleConstantDeclaration
): void throws ModuleResolveError {
  let seen = Array<String>();
  if (constantNeeds(module, declaration.name, declaration.name, inout seen)) {
    throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0604", module.path,
      `constant "${declaration.name}" needs its own value`, declaration.line, declaration.column, 1);
  }
  const expected = match (in declaration.typeAnnotation) {
    some(type) => copy type.name;
    none => "";
  };
  match (in declaration.initializer.tree) {
    some(tree) => try requireConstantValue(module, modules, moduleIndex, declaration.name, tree, tree.root, expected);
    none => {}
  }
}

// Whether the value names a constant of this module that has no type yet.
export function waitsForConstant(in resolved: ResolvedModule, in declaration: ModuleConstantDeclaration): boolean {
  match (in declaration.initializer.tree) {
    some(tree) => for (const node of tree.nodes) {
      if (node.kind != ExpressionKind.identifierExpression) continue;
      const lookup = identifierLookupName(node.value);
      const used = moduleSymbolIndex(resolved, lookup);
      if (used < resolved.symbols.length
        && resolved.symbols[used].kind == ModuleSymbolKind.constantSymbol
        && resolved.symbols[used].valueType.byteLength == 0) return true;
    }
    none => {}
  }
  return false;
}
