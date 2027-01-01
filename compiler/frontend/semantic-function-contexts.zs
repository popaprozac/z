import {
  NativeValueBinding,
  addBorrowedValueBinding,
  addMutableValueBinding,
  addUninitializedMutableValueBinding,
  addValueBinding,
  setValueBindingDeclaration,
} from "./semantic-flow-state.zs";
import { addTypeParameterBindings } from "./semantic-member-lookups.zs";
import { genericTypeShape } from "./semantic-type-shapes.zs";
import {
  ExpressionTree,
  FunctionDeclaration,
  Parameter,
  ParameterMode,
  ReceiverMode,
  StatementArena,
  StatementKind,
  TypeParameter,
} from "./parser.zs";

export function functionValueBindings(
  in parameters: Array<Parameter>
): Array<NativeValueBinding> {
  let bindings = Array<NativeValueBinding>();
  for (const parameter of parameters) {
    if (parameter.mode == ParameterMode.inputOutput) {
      addBorrowedValueBinding(
        inout bindings,
        parameter.name,
        parameter.type.name,
        true
      );
    } else if (parameter.mode == ParameterMode.output) {
      addUninitializedMutableValueBinding(
        inout bindings,
        parameter.name,
        parameter.type.name,
        true
      );
    } else if (parameter.mode == ParameterMode.input) {
      addBorrowedValueBinding(
        inout bindings,
        parameter.name,
        parameter.type.name,
        false
      );
    } else {
      addValueBinding(inout bindings, parameter.name, parameter.type.name);
    }
    setValueBindingDeclaration(inout bindings, parameter.name, parameter.offset);
  }
  return bindings;
}

function statementContainsYield(
  in arena: StatementArena,
  index: usize
): boolean {
  if (arena.nodes[index].kind == StatementKind.yieldStatement) return true;
  for (const child of arena.nodes[index].children) {
    if (statementContainsYield(arena, child)) return true;
  }
  match (in arena.nodes[index].expression) {
    some(expression) => {
      match (in expression.tree) {
        some(tree) => {
          const root = tree.root;
          if (expressionNodeContainsYield(arena, tree, root)) return true;
        }
        none => {}
      }
    }
    none => {}
  }
  match (in arena.nodes[index].secondExpression) {
    some(expression) => {
      match (in expression.tree) {
        some(tree) => {
          const root = tree.root;
          if (expressionNodeContainsYield(arena, tree, root)) return true;
        }
        none => {}
      }
    }
    none => {}
  }
  return false;
}

function expressionNodeContainsYield(
  in arena: StatementArena,
  in tree: ExpressionTree,
  index: usize
): boolean {
  for (const statement of tree.nodes[index].statements) {
    if (statementContainsYield(arena, statement)) return true;
  }
  for (const child of tree.nodes[index].children) {
    if (expressionNodeContainsYield(arena, tree, child)) return true;
  }
  return false;
}

function statementArenaContainsYield(in arena: StatementArena): boolean {
  for (const root of arena.roots) {
    if (statementContainsYield(arena, root)) return true;
  }
  return false;
}

export function prepareFunctionBindings(
  in declaration: FunctionDeclaration,
  in ownerType: String,
  in ownerExecutorAffinity: String,
  in inheritedTypeParameters: Array<TypeParameter>,
  inout bindings: Array<NativeValueBinding>
): String {
  let bodyReturnType = declaration.returnType.name.copyBytes(
    0,
    declaration.returnType.name.byteLength
  );
  if (statementArenaContainsYield(declaration.body)) {
    match (genericTypeShape(declaration.returnType.name)) {
      some(generator) => {
        if (
          generator.base == "Generator"
          || generator.base == "AsyncGenerator"
        ) {
          if (generator.arguments.length > 0) {
            addValueBinding(
              inout bindings,
              "__z_native_yield_type",
              generator.arguments[0]
            );
          }
          if (
            generator.arguments.length >= 2
            && generator.arguments[1] != "void"
          ) {
            bodyReturnType = generator.arguments[1].copyBytes(
              0,
              generator.arguments[1].byteLength
            );
          } else {
            bodyReturnType = "void";
          }
        }
      }
      none => {}
    }
  }
  addTypeParameterBindings(inout bindings, inheritedTypeParameters);
  addTypeParameterBindings(inout bindings, declaration.typeParameters);
  addValueBinding(
    inout bindings,
    "__z_native_function_name",
    declaration.name
  );
  // A test's own body, where std/test expectations are valid. A closure
  // renames the function, so inside one the two names differ.
  if (declaration.testDeclaration) {
    addValueBinding(inout bindings, "__z_native_test_body", declaration.name);
  }
  addValueBinding(
    inout bindings,
    "__z_native_return_type",
    declaration.returnType.name
  );
  // A generator body returns its completion value, not the handle its
  // declaration names (returnBindingType).
  if (bodyReturnType != declaration.returnType.name) {
    addValueBinding(inout bindings, "__z_native_body_return_type", bodyReturnType);
  }
  addValueBinding(
    inout bindings,
    "__z_native_region_control_flow",
    "false"
  );
  if (declaration.asynchronous) {
    addValueBinding(inout bindings, "__z_native_async_context", "true");
  }
  if (
    declaration.name == "main"
    || declaration.executorAffinity == "thread.main"
    // An `@thread(any)` method opts out of its type's thread.
    || (ownerExecutorAffinity == "thread.main" && declaration.threadContract != "thread.any")
  ) {
    addValueBinding(
      inout bindings,
      "__z_native_executor_context",
      "thread.main"
    );
  }
  match (in declaration.errorType) {
    some(error) => addValueBinding(
      inout bindings,
      "__z_native_error_type",
      error.name
    );
    none => {}
  }
  if (!declaration.staticMethod && ownerType.byteLength > 0) {
    let receiverType = ownerType.copyBytes(0, ownerType.byteLength);
    if (inheritedTypeParameters.length > 0) {
      receiverType = `${receiverType}<`;
      let parameterIndex: usize = 0;
      for (const parameter of inheritedTypeParameters) {
        if (parameterIndex > 0) receiverType = `${receiverType}, `;
        receiverType = `${receiverType}${parameter.name}`;
        parameterIndex = parameterIndex + 1;
      }
      receiverType = `${receiverType}>`;
    }
    if (declaration.receiverMode == ReceiverMode.inputOutput) {
      addBorrowedValueBinding(inout bindings, "this", receiverType, true);
    } else if (declaration.receiverMode == ReceiverMode.move) {
      addMutableValueBinding(inout bindings, "this", receiverType);
    } else {
      addBorrowedValueBinding(inout bindings, "this", receiverType, false);
    }
  }
  if (ownerType.byteLength > 0) {
    addValueBinding(inout bindings, "__z_native_owner_type", ownerType);
  }
  return bodyReturnType;
}
