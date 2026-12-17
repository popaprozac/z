import { thread } from "std/thread";

export trait MetadataSource<T> {
  function read(inout this): T;
}

struct MetadataCounter implements MetadataSource<i32> {
  value: i32;

  function read(inout this): i32 {
    return this.value;
  }
}

export struct MetadataService {
  @thread(main)
  function count(): u64 {
    return 1;
  }
}

@thread(main)
export function register(
  name: String,
  service: MetadataService
): void {
  if (name == "") return;
  service.count();
}

@thread(main)
function main(): i32 {
  let counter = MetadataCounter({ value: 1 });
  if (counter.read() != 1) return 1;
  register("notes", MetadataService());
  return 0;
}
