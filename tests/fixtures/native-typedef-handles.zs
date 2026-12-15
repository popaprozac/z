import console from "std/console";
import native from "native-typedef-handles.h";

function textLength(): i32 {
  const text = native.z_typedef_text_create(null, "four");
  if (text == null) return -1;
  return native.z_typedef_text_length(in text);
}

function registered(): i32 {
  const text = native.z_typedef_text_create(null, "ab");
  if (text == null) return -1;
  return native.z_typedef_register(in text, 3, 4);
}

function spelledLength(): i32 {
  const text = native.z_typedef_text_create(null, "abcde");
  if (text == null) return -1;
  return native.z_typedef_text_spelled_length(in text);
}

function bufferCapacity(): i32 {
  const buffer = native.z_typedef_buffer_create(7);
  if (buffer == null) return -1;
  return native.z_typedef_buffer_capacity(in buffer);
}

function nodeValue(): i32 {
  const node = native.z_typedef_node_create(6);
  if (node == null) return -1;
  return native.z_typedef_node_value(in node);
}

function objectValue(): i32 {
  const object = native.z_typedef_object_new(8);
  if (object == null) return -1;
  return native.z_typedef_object_value(in object);
}

function openedCapacity(): i32 throws i32 {
  let buffer;
  try native.z_typedef_buffer_open(9, out buffer);
  if (buffer == null) throw -3;
  return native.z_typedef_buffer_capacity(in buffer);
}

function main(): i32 {
  const opened = attempt openedCapacity();
  const capacity = match (opened) {
    success(value) => value;
    failure(status) => status;
  };
  console.log(
    textLength(),
    registered(),
    spelledLength(),
    bufferCapacity(),
    capacity,
    nodeValue(),
    objectValue(),
    native.z_typedef_released_count()
  );
  return 0;
}
