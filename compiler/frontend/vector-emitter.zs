import { LoweredExpressionKind, LoweredProgram } from "./lowering-ir.zs";
import { stringStartsWith } from "./semantic-type-shapes.zs";
import { TextBuffer } from "std/text";

// The C of one std/simd vector type. Everything is a plain clang vector of 16
// bytes: NEON on arm64, SSE2 on x86-64, with no processor to choose.
struct VectorShape {
  name: String;
  // The C type of an item, and of an item with the same bits that wraps.
  item: String;
  wraps: String;
  // An item twice as wide, for a result that does not fit one item.
  wide: String;
  mask: String;
  lanes: usize;
}

function vectorShapes(): Array<VectorShape> {
  return Array<VectorShape>(
    VectorShape({ name: "__z_Vector_f32_4", item: "float", wraps: "uint32_t", wide: "double",
      mask: "__z_Vector_boolean_4", lanes: 4 }),
    VectorShape({ name: "__z_Vector_f64_2", item: "double", wraps: "uint64_t", wide: "double",
      mask: "__z_Vector_boolean_2", lanes: 2 }),
    VectorShape({ name: "__z_Vector_i32_4", item: "int32_t", wraps: "uint32_t", wide: "int64_t",
      mask: "__z_Vector_boolean_4", lanes: 4 }),
    VectorShape({ name: "__z_Vector_u8_16", item: "uint8_t", wraps: "uint8_t", wide: "uint16_t",
      mask: "__z_Vector_boolean_16", lanes: 16 }),
    VectorShape({ name: "__z_Vector_boolean_2", item: "int64_t", wraps: "uint64_t", wide: "int64_t",
      mask: "__z_Vector_boolean_2", lanes: 2 }),
    VectorShape({ name: "__z_Vector_boolean_4", item: "int32_t", wraps: "uint32_t", wide: "int64_t",
      mask: "__z_Vector_boolean_4", lanes: 4 }),
    VectorShape({ name: "__z_Vector_boolean_16", item: "int8_t", wraps: "uint8_t", wide: "int16_t",
      mask: "__z_Vector_boolean_16", lanes: 16 })
  );
}

// Each operation the program does on vectors, once.
export function programVectorOperations(in program: LoweredProgram): Array<String> {
  let operations = Array<String>();
  if (!program.usesVectors) return operations;
  for (const declaration of program.functions) {
    for (const expression of declaration.expressions) {
      if (expression.kind != LoweredExpressionKind.vectorOperation) continue;
      let seen = false;
      for (const operation of operations) {
        if (operation == expression.value) seen = true;
      }
      if (!seen) operations.push(copy expression.value);
    }
  }
  return operations;
}

// The operation a name such as `add___z_Vector_f32_4` is for on this type, or
// "" when it is for another type.
function operationOn(in operation: String, in shape: VectorShape): String {
  if (operation.byteLength <= shape.name.byteLength) return "";
  const start = operation.byteLength - shape.name.byteLength;
  const type = operation.copyBytes(start, operation.byteLength);
  if (type != shape.name) return "";
  return operation.copyBytes(0, start - 1);
}

// The vector types, and every operation that needs nothing but them.
export function appendVectorRuntime(
  inout output: TextBuffer, in program: LoweredProgram, in operations: Array<String>
): void {
  if (!program.usesVectors) return;
  const shapes = vectorShapes();
  for (const shape of shapes) {
    output.append(`typedef ${shape.item} Z_${shape.name} __attribute__((vector_size(16)));\n`);
  }
  output.append("\n");
  for (const operation of operations) {
    for (const shape of shapes) {
      const name = operationOn(operation, shape);
      if (name.byteLength == 0 || name == "load" || name == "store") continue;
      appendVectorOperation(inout output, name, shape);
    }
  }
}

// `load` and `store` for the vectors of one Slice's items: one check for the
// whole vector, then one unaligned load or store.
export function appendVectorMemory(
  inout output: TextBuffer, in operations: Array<String>, in slice: String
): void {
  const shapes = vectorShapes();
  for (const operation of operations) {
    for (const shape of shapes) {
      const name = operationOn(operation, shape);
      if (name != "load" && name != "store") continue;
      const element = shape.name.copyBytes(11, shape.name.byteLength);
      const items = `${slice}_`;
      if (!stringStartsWith(element, items)) continue;
      const type = `Z_${shape.name}`;
      const head = "static inline __attribute__((unused))";
      const check = `  if (start > items.length || items.length - start < ${shape.lanes}) abort();\n`;
      if (name == "load") {
        output.append(`${head} ${type} z_vector_load_${shape.name}(Z___z_Slice_${slice} items, size_t start) {\n`);
        output.append(check);
        output.append(`  ${type} result;\n  memcpy(&result, (const ${shape.item} *)items.data + start, sizeof(result));\n`);
        output.append("  return result;\n}\n\n");
      } else {
        output.append(`${head} void z_vector_store_${shape.name}(${type} value, Z___z_Slice_${slice} items, size_t start) {\n`);
        output.append(check);
        output.append(`  memcpy((${shape.item} *)items.data + start, &value, sizeof(value));\n}\n\n`);
      }
    }
  }
}

function comparisonOperator(in name: String): String {
  if (name == "equal") return "==";
  if (name == "not_equal") return "!=";
  if (name == "less") return "<";
  if (name == "less_equal") return "<=";
  if (name == "greater") return ">";
  if (name == "greater_equal") return ">=";
  return "";
}

function arithmeticOperator(in name: String): String {
  if (name == "add" || name == "wrappingAdd") return "+";
  if (name == "subtract" || name == "wrappingSubtract") return "-";
  if (name == "multiply" || name == "wrappingMultiply") return "*";
  return "/";
}

function appendVectorOperation(inout output: TextBuffer, in name: String, in shape: VectorShape): void {
  const type = `Z_${shape.name}`;
  const mask = `Z_${shape.mask}`;
  const head = "static inline __attribute__((unused))";
  const helper = `z_vector_${name}_${shape.name}`;
  const wraps = `  typedef ${shape.wraps} Wraps __attribute__((vector_size(16)));\n`;
  const wide = `  typedef ${shape.wide} Wide __attribute__((vector_size(32)));\n`;
  const two = `${head} ${type} ${helper}(${type} left, ${type} right) {\n`;
  if (name == "zero") {
    output.append(`${head} ${type} ${helper}(void) {\n  return (${type}){0};\n}\n\n`);
    return;
  }
  if (name == "fill") {
    output.append(`${head} ${type} ${helper}(${shape.item} value) {\n  return (${type}){value`);
    let lane: usize = 1;
    while (lane < shape.lanes) {
      output.append(", value");
      lane = lane + 1;
    }
    output.append("};\n}\n\n");
    return;
  }
  // Every bit of a mask's item is set where the comparison holds.
  if (name == "any" || name == "all") {
    const reduce = name == "any" ? "max" : "min";
    output.append(`${head} bool ${helper}(${type} mask) {\n${wraps}  return __builtin_reduce_${reduce}((Wraps)mask) != 0;\n}\n\n`);
    return;
  }
  if (name == "select") {
    output.append(`${head} ${type} ${helper}(${mask} mask, ${type} chosen, ${type} other) {\n`);
    output.append(`  return (${type})(((${mask})chosen & mask) | ((${mask})other & ~mask));\n}\n\n`);
    return;
  }
  const compares = comparisonOperator(name);
  if (compares.byteLength > 0) {
    output.append(`${head} ${mask} ${helper}(${type} left, ${type} right) {\n`);
    output.append(`  return (${mask})(left ${compares} right);\n}\n\n`);
    return;
  }
  const floating = shape.item == "float" || shape.item == "double";
  if (name == "sum") {
    output.append(`${head} ${shape.item} ${helper}(${type} value) {\n`);
    if (shape.item == "float") output.append("  return (value[0] + value[1]) + (value[2] + value[3]);\n");
    else if (shape.item == "double") output.append("  return value[0] + value[1];\n");
    else {
      // The exact total, which then has to fit.
      const limit = shape.item == "uint8_t" ? "total > UINT8_MAX" : "total < INT32_MIN || total > INT32_MAX";
      output.append(`${wide}  ${shape.wide} total = __builtin_reduce_add(__builtin_convertvector(value, Wide));\n`);
      output.append(`  if (${limit}) abort();\n  return (${shape.item})total;\n`);
    }
    output.append("}\n\n");
    return;
  }
  const operator = arithmeticOperator(name);
  output.append(two);
  if (floating) {
    output.append(`  return left ${operator} right;\n}\n\n`);
    return;
  }
  if (stringStartsWith(name, "wrapping")) {
    output.append(`${wraps}  return (${type})((Wraps)left ${operator} (Wraps)right);\n}\n\n`);
    return;
  }
  // Integer arithmetic stops the program when any item's result does not fit.
  if (name == "divide") {
    if (shape.item == "int32_t") {
      output.append(`  const ${type} least = {INT32_MIN, INT32_MIN, INT32_MIN, INT32_MIN};\n`);
      output.append(`${wraps}  if (__builtin_reduce_max((Wraps)((right == (${type}){0}) | ((left == least) & (right == ~(${type}){0})))) != 0) abort();\n`);
    } else output.append("  if (__builtin_reduce_min(right) == 0) abort();\n");
    output.append("  return left / right;\n}\n\n");
    return;
  }
  if (name == "multiply") {
    output.append(`${wide}  Wide product = __builtin_convertvector(left, Wide) * __builtin_convertvector(right, Wide);\n`);
    if (shape.item == "int32_t") {
      output.append("  if (__builtin_reduce_min(product) < INT32_MIN || __builtin_reduce_max(product) > INT32_MAX) abort();\n");
    } else output.append("  if (__builtin_reduce_max(product) > UINT8_MAX) abort();\n");
    output.append(`  return __builtin_convertvector(product, ${type});\n}\n\n`);
    return;
  }
  output.append(`${wraps}  ${type} result = (${type})((Wraps)left ${operator} (Wraps)right);\n`);
  if (shape.item == "int32_t") {
    const other = name == "add" ? "(left ^ result) & (right ^ result)" : "(left ^ right) & (left ^ result)";
    output.append(`  if (__builtin_reduce_min(${other}) < 0) abort();\n`);
  } else {
    const passed = name == "add" ? "result < left" : "right > left";
    output.append(`  if (__builtin_reduce_max((Wraps)(${passed})) != 0) abort();\n`);
  }
  output.append("  return result;\n}\n\n");
}
