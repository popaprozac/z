// An exported overload set. The private member stays private: importers see
// the exported ones.
export overload function show(value: i32): String { return `int ${value}`; }
export overload function show(value: String): String { return `text ${value}`; }
export overload function show(value: f64, digits: i32 = 2): String { return `float/${digits}`; }
export overload function show<T>(values: Array<T>): String { return `array of ${values.length}`; }
overload function show(value: boolean): String { return "private"; }

export function showFlag(value: boolean): String { return show(value); }
