import {
  AggregateDeclaration,
  ConstructorDeclaration,
  Declaration,
  DeclarationKind,
  EnumDeclaration,
  ExpressionKind,
  ExpressionSyntax,
  FunctionDeclaration,
  ImportBinding,
  ImportDeclaration,
  ModuleConstantDeclaration,
  Parameter,
  Program,
  TraitDeclaration,
  TypeAliasDeclaration,
  TypeParameter,
  TypeReference,
} from "./parser.zs";
import { identifierLookupName } from "./semantic-expression-ownership.zs";
import { qualifiedTypeBase, qualifiedTypeMember } from "./semantic-type-shapes.zs";
import { ResolvedModule } from "./semantic-model.zs";

// A declaration with an error is left out of its program, so the check goes on
// with the rest. Its name is kept in `failedNames`: a declaration that names
// it is left out too, and a statement that uses it reports nothing.

function hasOffset(in offsets: Array<usize>, offset: usize): boolean {
  for (const known of offsets) {
    if (known == offset) return true;
  }
  return false;
}

export function hasFailedName(in names: Array<String>, in name: String): boolean {
  for (const known of names) {
    if (known == name) return true;
  }
  return false;
}

// Whether `name`, as a type or `module.type` is written, was left out for an
// error, here or in the module it is read from.
export function typeNameFailed(in modules: Array<ResolvedModule>, moduleIndex: usize, in name: String): boolean {
  const base = qualifiedTypeBase(name);
  if (hasFailedName(modules[moduleIndex].failedNames, base)) return true;
  const member = qualifiedTypeMember(name);
  if (member.byteLength == 0) return false;
  for (const symbol of modules[moduleIndex].symbols) {
    if (symbol.name != base) continue;
    return match (in symbol.targetModule) {
      some(target) => hasFailedName(modules[target].failedNames, member);
      none => false;
    };
  }
  return false;
}

// The offset of what is written at `line` and `column`: an imported name or a
// re-export there, else the last declaration that starts by then.
export function placeOfError(in program: Program, line: usize, column: usize): Option<usize> {
  for (const declaration of program.imports) {
    for (const binding of declaration.bindings) {
      if (binding.line == line && binding.column == column) return Option.some(binding.offset);
    }
  }
  for (const declaration of program.reexports) {
    if (declaration.line == line && declaration.column == column) return Option.some(declaration.offset);
    for (const binding of declaration.bindings) {
      if (binding.line == line && binding.column == column) return Option.some(binding.offset);
    }
  }
  let found = Option<usize>.none;
  for (const declaration of program.declarations) {
    if (declaration.line < line || (declaration.line == line && declaration.column <= column)) {
      found = Option.some(declaration.offset);
    }
  }
  return found;
}

// Leaves out the declarations, imports, and imported names at `offsets`.
// Whether there was one.
export function leaveOut(inout program: Program, in offsets: Array<usize>): boolean {
  let names = Array<String>();
  let overloads = Array<String>();
  for (const declaration of program.declarations) {
    if (!hasOffset(offsets, declaration.offset)) continue;
    if (declaration.kind == DeclarationKind.importDeclaration) continue;
    names.push(copy declaration.name);
    if (declaration.overloaded) overloads.push(copy declaration.name);
  }
  const importsLeft = importsWithout(program.imports, offsets, inout names);
  const reexportsLeft = importsWithout(program.reexports, offsets, inout names);
  if (names.length == 0) return false;

  // A set without one of its members would choose another in its place.
  let gone = copy offsets;
  for (const declaration of program.declarations) {
    if (declaration.overloaded && hasFailedName(overloads, declaration.name)) gone.push(declaration.offset);
  }
  let declarations = Array<Declaration>();
  let constants = Array<ModuleConstantDeclaration>();
  let typeAliases = Array<TypeAliasDeclaration>();
  let functions = Array<FunctionDeclaration>();
  let aggregates = Array<AggregateDeclaration>();
  let traits = Array<TraitDeclaration>();
  let enums = Array<EnumDeclaration>();
  for (const item of program.declarations) { if (!hasOffset(gone, item.offset)) declarations.push(copy item); }
  for (const item of program.constants) { if (!hasOffset(gone, item.offset)) constants.push(copy item); }
  for (const item of program.typeAliases) { if (!hasOffset(gone, item.offset)) typeAliases.push(copy item); }
  for (const item of program.functions) { if (!hasOffset(gone, item.offset)) functions.push(copy item); }
  for (const item of program.aggregates) { if (!hasOffset(gone, item.offset)) aggregates.push(copy item); }
  for (const item of program.traits) { if (!hasOffset(gone, item.offset)) traits.push(copy item); }
  for (const item of program.enums) { if (!hasOffset(gone, item.offset)) enums.push(copy item); }
  program.declarations = declarations;
  program.imports = importsLeft;
  program.reexports = reexportsLeft;
  program.constants = constants;
  program.typeAliases = typeAliases;
  program.functions = functions;
  program.aggregates = aggregates;
  program.traits = traits;
  program.enums = enums;
  // One of two that clash leaves its name to the other.
  for (const name of names) {
    if (!declaresName(program, name)) program.failedNames.push(copy name);
  }
  return true;
}

// Once the program is parsed: a name that did not parse in one place and did in
// another is the other's. A set of overloads fails whole.
export function settleFailedNames(inout program: Program): void {
  if (program.failedNames.length == 0) return;
  let offsets = Array<usize>();
  for (const declaration of program.declarations) {
    if (declaration.overloaded && hasFailedName(program.failedNames, declaration.name)) offsets.push(declaration.offset);
  }
  const changed = leaveOut(inout program, offsets);
  let left = Array<String>();
  for (const name of program.failedNames) {
    if (!declaresName(program, name)) left.push(copy name);
  }
  program.failedNames = left;
}

function declaresName(in program: Program, in name: String): boolean {
  for (const declaration of program.declarations) {
    if (declaration.kind != DeclarationKind.importDeclaration && declaration.name == name) return true;
  }
  for (const declaration of program.imports) {
    if (!declaration.selective && declaration.moduleName == name) return true;
    for (const binding of declaration.bindings) {
      if (binding.localName == name) return true;
    }
  }
  return false;
}

function importsWithout(
  in imports: Array<ImportDeclaration>,
  in offsets: Array<usize>,
  inout names: Array<String>
): Array<ImportDeclaration> {
  let left = Array<ImportDeclaration>();
  for (const declaration of imports) {
    const whole = hasOffset(offsets, declaration.offset);
    if (whole && !declaration.selective) names.push(copy declaration.moduleName);
    let bindings = Array<ImportBinding>();
    for (const binding of declaration.bindings) {
      if (whole || hasOffset(offsets, binding.offset)) names.push(copy binding.localName);
      else bindings.push(copy binding);
    }
    if (whole) continue;
    let kept = copy declaration;
    kept.bindings = bindings;
    left.push(kept);
  }
  return left;
}

// The offsets of the declarations that name a type left out for an error.
export function dependentDeclarations(in program: Program, in modules: Array<ResolvedModule>, moduleIndex: usize): Array<usize> {
  let found = Array<usize>();
  for (const declaration of program.typeAliases) {
    if (referenceFailed(declaration.target, modules, moduleIndex)) found.push(declaration.offset);
  }
  for (const declaration of program.constants) {
    if (optionalFailed(declaration.typeAnnotation, modules, moduleIndex)
      || valueFailed(declaration.initializer, modules, moduleIndex)) found.push(declaration.offset);
  }
  for (const declaration of program.functions) {
    if (functionFailed(declaration, modules, moduleIndex)) found.push(declaration.offset);
  }
  for (const declaration of program.aggregates) {
    if (aggregateFailed(declaration, modules, moduleIndex)) found.push(declaration.offset);
  }
  for (const declaration of program.traits) {
    let failed = parametersFailed(declaration.typeParameters, modules, moduleIndex);
    for (const method of declaration.methods) {
      if (functionFailed(method, modules, moduleIndex)) failed = true;
    }
    if (failed) found.push(declaration.offset);
  }
  for (const declaration of program.enums) {
    let failed = optionalFailed(declaration.underlyingType, modules, moduleIndex);
    for (const variant of declaration.variants) {
      if (optionalFailed(variant.payload, modules, moduleIndex)) failed = true;
    }
    if (failed) found.push(declaration.offset);
  }
  return found;
}

function referenceFailed(in type: TypeReference, in modules: Array<ResolvedModule>, moduleIndex: usize): boolean {
  for (const reference of type.references) {
    if (typeNameFailed(modules, moduleIndex, reference.name)) return true;
  }
  return false;
}

function optionalFailed(in type: Option<TypeReference>, in modules: Array<ResolvedModule>, moduleIndex: usize): boolean {
  return match (in type) {
    some(written) => referenceFailed(written, modules, moduleIndex);
    none => false;
  };
}

function valueFailed(in value: ExpressionSyntax, in modules: Array<ResolvedModule>, moduleIndex: usize): boolean {
  match (in value.tree) {
    some(tree) => {
      for (const node of tree.nodes) {
        if (node.kind == ExpressionKind.identifierExpression) {
          const name = identifierLookupName(node.value);
          if (typeNameFailed(modules, moduleIndex, name)) return true;
        }
        for (const type of node.typeReferences) {
          if (referenceFailed(type, modules, moduleIndex)) return true;
        }
      }
    }
    none => {}
  }
  return false;
}

function parametersFailed(in parameters: Array<TypeParameter>, in modules: Array<ResolvedModule>, moduleIndex: usize): boolean {
  for (const parameter of parameters) {
    for (const constraint of parameter.constraints) {
      if (referenceFailed(constraint, modules, moduleIndex)) return true;
    }
  }
  return false;
}

function argumentsFailed(in parameters: Array<Parameter>, in modules: Array<ResolvedModule>, moduleIndex: usize): boolean {
  for (const parameter of parameters) {
    if (referenceFailed(parameter.type, modules, moduleIndex)) return true;
  }
  return false;
}

function functionFailed(in declaration: FunctionDeclaration, in modules: Array<ResolvedModule>, moduleIndex: usize): boolean {
  return parametersFailed(declaration.typeParameters, modules, moduleIndex)
    || argumentsFailed(declaration.parameters, modules, moduleIndex)
    || referenceFailed(declaration.returnType, modules, moduleIndex)
    || optionalFailed(declaration.errorType, modules, moduleIndex);
}

function constructorFailed(in declaration: ConstructorDeclaration, in modules: Array<ResolvedModule>, moduleIndex: usize): boolean {
  return argumentsFailed(declaration.parameters, modules, moduleIndex)
    || optionalFailed(declaration.errorType, modules, moduleIndex);
}

function aggregateFailed(in declaration: AggregateDeclaration, in modules: Array<ResolvedModule>, moduleIndex: usize): boolean {
  if (optionalFailed(declaration.nativeBase, modules, moduleIndex)) return true;
  if (parametersFailed(declaration.typeParameters, modules, moduleIndex)) return true;
  for (const implemented of declaration.implementedTraits) {
    if (referenceFailed(implemented, modules, moduleIndex)) return true;
  }
  for (const field of declaration.fields) {
    if (referenceFailed(field.type, modules, moduleIndex)) return true;
  }
  for (const initializer of declaration.constructors) {
    if (constructorFailed(initializer, modules, moduleIndex)) return true;
  }
  for (const method of declaration.methods) {
    if (functionFailed(method, modules, moduleIndex)) return true;
  }
  return false;
}
