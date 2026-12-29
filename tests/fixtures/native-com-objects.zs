// Every method of a COM interface, from its C header alone: text, outputs as
// results, failures thrown, and reference counts kept by Z.
import console from "std/console";
import fs from "std/fs";
import com from "./native-com-objects.h";

struct Tab {
  page: com.IPage;
  title: String;
}

function describe(in page: com.IPage): String throws com.HRESULT {
  const address = try page.get_Address();
  const zoom = try page.get_Zoom();
  return `${address} at ${zoom}`;
}

function devTools(in settings: com.IPageSettings): boolean throws com.HRESULT {
  return try settings.get_AreDevToolsEnabled();
}

function visit(): void throws com.HRESULT {
  const page = try com.CreatePage("page://app/café/😀", false);
  const description = try describe(page);
  console.log(description);
  const settings = try page.get_Settings();
  try settings.put_AreDevToolsEnabled(true);
  const again = try page.get_Settings();
  console.log(`dev tools ${try devTools(again)} ${try again.get_AreDevToolsEnabled()}`);
  try page.put_Zoom(1.5);
  try page.put_Color(com.PageColor_Dark);
  try page.put_Bounds(com.PageBounds({ width: 640, height: 480 }));
  const bounds = try page.get_Bounds();
  const color = try page.get_Color();
  const dark = color == com.PageColor_Dark;
  console.log(`zoom ${try page.get_Zoom()} dark ${dark} ${bounds.width}x${bounds.height}`);
  try page.Navigate("page://app/next");
  try page.Reload();
  console.log(`visits ${page.CountVisits()} ${page.HasVisited("page://app/next")} ${page.HasVisited("page://app/")}`);
  const window = try page.get_Window();
  console.log(`window ${com.page_is_window(window)}`);
  const tab = Tab({ page: copy page, title: "first" });
  let tabs = Array<Tab>();
  tabs.push(tab);
  tabs.push(Tab({ page, title: "second" }));
  for (const open of tabs) {
    console.log(`${open.title} ${try open.page.get_Address()}`);
  }
  console.log(`objects ${com.page_live_objects()}`);
}

// An object passed to a method is lent; the callee takes its own reference.
function shared(): void throws com.HRESULT {
  const first = try com.CreatePage("page://app/first", false);
  const second = try com.CreatePage("page://app/second", false);
  const settings = try first.get_Settings();
  try second.put_Settings(settings);
  const again = try first.get_Settings();
  try second.put_Settings(again);
  try settings.put_AreDevToolsEnabled(true);
  const seen = try second.get_Settings();
  console.log(`shared ${try devTools(seen)} objects ${com.page_live_objects()}`);
}

function refused(): void throws com.HRESULT {
  const page = try com.CreatePage("page://app/", true);
  match (attempt page.put_Zoom(0.0)) {
    success => console.log("zoomed");
    failure(status) => console.log(`refused ${status}`);
  }
  match (attempt page.get_Opener()) {
    success(opener) => console.log(`opener ${try opener.get_Address()}`);
    failure(status) => console.log(`nothing ${status}`);
  }
  try page.put_Zoom(-1.0);
}

function main(): i32 {
  match (attempt visit()) {
    success => {}
    failure(status) => console.log(`failed ${status}`);
  }
  match (attempt shared()) {
    success => {}
    failure(status) => console.log(`failed ${status}`);
  }
  match (attempt refused()) {
    success => console.log("not refused");
    failure(status) => console.log(`thrown ${status}`);
  }
  match (attempt com.CreatePage("", false)) {
    success(page) => console.log(`page ${page.CountVisits()}`);
    failure(status) => console.log(`no page ${status}`);
  }
  console.log(`left ${com.page_live_objects()} ${com.page_live_texts()}`);
  // On Windows a file's name is converted as a COM call's text is.
  console.log(`folder ${fs.exists(".")}`);
  return 0;
}
