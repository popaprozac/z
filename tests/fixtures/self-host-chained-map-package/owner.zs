import { Map } from "std/collections";
import { thread } from "std/thread";
import { Item } from "./item.zs";

@thread(main)
class Registry {
  values: readonly Map<String, Item>;
}

@thread(main)
export readonly class Owner {
  readonly registry: Registry;
}

@thread(main)
export function createOwner(): Owner {
  let values = Map<String, Item>();
  values.set("answer", new Item({ value: 42 }));
  return new Owner({
    registry: new Registry({ values: values.freeze() }),
  });
}

@thread(main)
export function existingItem(in owner: Owner): Item {
  const found = owner.registry.values.get("answer");
  return match (in found) {
    some(item) => item;
    none => new Item({ value: 0 });
  };
}
