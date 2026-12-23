import { thread } from "std/thread";
import {
  Application,
  currentApplication,
  previewApplication,
} from "./state.zs";

@thread(main)
function updateAndInspect(
  inout updated: Application,
  in observed: Application
): i32 {
  updated.increment();
  return observed.read();
}

@thread(main)
function main(): i32 {
  let primary = currentApplication();
  const preview = previewApplication();
  return updateAndInspect(inout primary, preview);
}
