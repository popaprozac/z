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
export class MetadataHandlers {
  render: @thread(main) () => String;
  fallback: Option<@thread(main) () => i32>;

  constructor(render: @thread(main) () => String) {
    this.render = render;
    this.fallback = Option<@thread(main) () => i32>.none;
  }
}

export function attach(in run: @thread(main) (value: i32) => void): void {}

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
