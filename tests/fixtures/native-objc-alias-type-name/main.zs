import console from "std/console";
import { webKitLoaded } from "./web.zs";
import { View, WebView, Color } from "./api.zs";
// `WebView` here is the Z alias, though WebKit (imported by another module)
// declares an Objective-C class of the same name.
export function main(): i32 {
  let views = Array<View>(WebView({ entry: "a" }));
  views.push(WebView({ entry: "b", tint: Color({ red: 0.5 }), title: "home" }));
  for (const view of views) {
    const shown = view.describe();
    console.log(shown);
  }
  return webKitLoaded() && views[0].size() == 1 ? 0 : 1;
}
