import console from "std/console";

export function ping(): void {
  console.log("ping");
}

export function triple(value: i32): i32 {
  return value * 3;
}
