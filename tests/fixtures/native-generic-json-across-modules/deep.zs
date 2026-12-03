import json from "std/json";

// Private here: no module above can name it.
struct Wire<T> {
  value: T;
}

export function inner<T>(value: T): String {
  const wire = Wire<T>({ value: value });
  const encoded = attempt json.encode(in wire);
  return match (encoded) {
    success(text) => text;
    failure(error) => copy error.message;
  };
}
