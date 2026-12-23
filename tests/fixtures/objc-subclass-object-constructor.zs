import native from "./objc-subclass.h";
import { thread } from "std/thread";

@thread(main)
class ObjectOwner extends native.ZSubclassFixture {
  private resource: native.ZSubclassStoredResource;
  constructor(resource: native.ZSubclassStoredResource) {
    super.initWithValue(resource.storedValue);
    this.resource = resource;
  }
  override function value(): i32 as "value" { return this.resource.value(); }
}

@thread(main)
function makeOwner(): ObjectOwner {
  const resource = native.z_subclass_stored_resource(42);
  const owner = new ObjectOwner(resource);
  // Construction retains an alias, never consumes the caller's reference.
  resource.touch();
  return owner;
}

@thread(main)
function exercise(): i32 {
  const owner = makeOwner();
  if (native.z_subclass_stored_live() != 1) return 1;
  if (owner.readVirtualValue() != 42) return 2;
  return 0;
}

@thread(main)
function loopLifetimes(): i32 {
  let index = 0;
  while (index < 3) {
    index = index + 1;
    if (index == 1) continue;
    const resource = native.z_subclass_stored_resource(index);
    if (index == 2) continue;
    resource.touch();
  }
  const values = Array<i32>(1, 2, 3);
  for (const value of values) {
    if (value == 1) continue;
    const resource = native.z_subclass_stored_resource(value);
    if (value == 2) continue;
    resource.touch();
  }
  if (native.z_subclass_stored_live() != 0) return 5;
  return 0;
}

@thread(main)
function main(): i32 {
  const result = exercise();
  if (result != 0) return result;
  if (native.z_subclass_stored_live() != 0) return 3;
  if (native.z_subclass_stored_created() != native.z_subclass_stored_destroyed()) return 4;
  return loopLifetimes();
}
