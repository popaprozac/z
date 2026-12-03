import { inner } from "./deep.zs";

export function outer<T>(value: T): String {
  return inner<T>(value);
}
