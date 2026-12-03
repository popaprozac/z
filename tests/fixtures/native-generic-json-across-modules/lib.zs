import json from "std/json";

export struct Wire<T> {
  value: T;
}

export function decode<T>(in text: String): String {
  const decoded = attempt json.decode<Wire<T>>(in text);
  return match (decoded) {
    success(wire) => "ok";
    failure(error) => copy error.message;
  };
}

export function encode<T>(value: T): String {
  const wire = Wire<T>({ value: value });
  const encoded = attempt json.encode(in wire);
  return match (encoded) {
    success(text) => text;
    failure(error) => copy error.message;
  };
}

export struct Codec<T> {
  count: i32;

  function encode(value: T): String {
    const wire = Wire<T>({ value: value });
    const encoded = attempt json.encode(in wire);
    return match (encoded) {
      success(text) => text;
      failure(error) => copy error.message;
    };
  }
}

export struct Tools {
  count: i32;

  static function pack<T>(value: T): String {
    const wire = Wire<T>({ value: value });
    const encoded = attempt json.encode(in wire);
    return match (encoded) {
      success(text) => text;
      failure(error) => copy error.message;
    };
  }
}
