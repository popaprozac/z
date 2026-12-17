import native from "AppKit/AppKit.h";
import { thread } from "std/thread";

@thread(main)
export function readVisibility(in window: native.NSWindow): native.NSWindowTitleVisibility {
  return window.titleVisibility;
}
