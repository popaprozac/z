// `instanceof` asks a COM object for another interface. The object may answer
// with another pointer, which comes with a reference of its own.
import console from "std/console";
import com from "./native-com-objects.h";

enum Mode { first, second }

struct Kept {
  settings: com.IPageSettings2;
}

function agent(in settings: com.IPageSettings2): String throws com.HRESULT {
  return try settings.get_UserAgent();
}

function hasAgent(in settings: com.IPageSettings2): boolean {
  match (attempt settings.get_UserAgent()) {
    success(text) => return text.byteLength > 0;
    failure(status) => return false;
  }
}

function print(in printer: com.IPagePrinter, copies: u32): u32 throws com.HRESULT {
  try printer.Print(copies);
  return printer.CountPrinted();
}

// Lent, then as an object that needs no conversion.
function borrowed(in settings: com.IPageSettings): String throws com.HRESULT {
  if (settings instanceof com.IPageSettings2) {
    try settings.put_UserAgent("Quill");
    return `${try agent(settings)} ${try settings.get_AreDevToolsEnabled()}`;
  }
  return "old";
}

// After a return for the other case.
function early(in settings: com.IPageSettings): String throws com.HRESULT {
  if (!(settings instanceof com.IPageSettings2)) return "too old";
  const first = try settings.get_UserAgent();
  const louder = `${first}!`;
  try settings.put_UserAgent(louder);
  return try settings.get_UserAgent();
}

function given(page: com.IPage): com.IPagePrinter | null {
  if (page instanceof com.IPagePrinter) return page;
  return null;
}

function copied(in page: com.IPage): com.IPagePrinter | null {
  if (page instanceof com.IPagePrinter) return copy page;
  return null;
}

function keep(settings: com.IPageSettings): String throws com.HRESULT {
  if (settings instanceof com.IPageSettings2) {
    const kept = Kept({ settings });
    return try kept.settings.get_UserAgent();
  }
  return "nothing";
}

function condition(in settings: com.IPageSettings): boolean {
  return settings instanceof com.IPageSettings2 && hasAgent(settings);
}

function pair(in first: com.IPageSettings, in second: com.IPageSettings): String throws com.HRESULT {
  if (first instanceof com.IPageSettings2 && second instanceof com.IPageSettings2) {
    return `${try agent(first)}/${try agent(second)}`;
  }
  return "not both";
}

function maybe(in settings: com.IPageSettings | null): String throws com.HRESULT {
  if (settings != null && settings instanceof com.IPageSettings2) return try agent(settings);
  return "none";
}

function closures(in settings: com.IPageSettings): boolean {
  const block = (in value: com.IPageSettings): boolean => {
    if (value instanceof com.IPageSettings2) return hasAgent(value);
    return false;
  };
  const expression = (in value: com.IPageSettings): boolean => value instanceof com.IPageSettings2 && hasAgent(value);
  return block(settings) && expression(settings);
}

// `continue`, `break` and `return` out of the block that holds the answer.
function counted(in page: com.IPage): i32 throws com.HRESULT {
  let found: i32 = 0;
  for (const turn of [0, 1, 2, 3]) {
    if (turn == 1) continue;
    const settings = try page.get_Settings();
    if (!(settings instanceof com.IPageSettings2)) continue;
    const text = try agent(settings);
    if (text.byteLength == 0) continue;
    if (turn == 3) break;
    found = found + 1;
  }
  return found;
}

function searched(in page: com.IPage): i32 throws com.HRESULT {
  let turn: i32 = 0;
  const place: i32 = while (turn < 3) {
    turn = turn + 1;
    if (turn == 1) continue;
    const settings = try page.get_Settings();
    if (settings instanceof com.IPageSettings2) {
      const text = try agent(settings);
      if (text.byteLength > 0) select turn;
    }
  } else {
    select 0;
  };
  return place;
}

function chosen(in settings: com.IPageSettings, mode: Mode): i32 throws com.HRESULT {
  const size: i32 = match (mode) {
    first => {
      if (settings instanceof com.IPageSettings2) {
        const text = try agent(settings);
        if (text.byteLength > 0) select 5;
      }
      select 2;
    }
    second => 1;
  };
  return size;
}

// The variable then holds another object.
function replaced(in page: com.IPage): String throws com.HRESULT {
  let settings = try page.get_Settings();
  let text = "";
  if (settings instanceof com.IPageSettings2) text = try agent(settings);
  settings = try page.get_Settings();
  if (settings instanceof com.IPageSettings2) return `${text} ${try agent(settings)}`;
  return "kept";
}

// A name is one interface at a time, so the page keeps its own.
function printing(in page: com.IPage): void throws com.HRESULT {
  const printer = copy page;
  if (printer instanceof com.IPagePrinter) {
    const lent = try print(printer, 2);
    const shared = copied(page);
    const moved = given(copy page);
    if (shared != null) try shared.Print(1);
    if (moved != null) console.log(`printed ${lent} ${try print(moved, 4)}`);
  }
}

function visit(old: boolean): void throws com.HRESULT {
  const page = try com.CreatePage("page://app/", old);
  const settings = try page.get_Settings();
  const other = try page.get_Settings();
  const newer = settings instanceof com.IPageSettings2;
  console.log(`newer ${newer} ${settings instanceof com.IPagePrinter}`);
  try printing(page);
  console.log(`borrowed ${try borrowed(settings)}, early ${try early(settings)}, kept ${try keep(settings)}`);
  console.log(`condition ${condition(settings)} pair ${try pair(settings, other)} closures ${closures(settings)}`);
  const nothing: com.IPageSettings | null = null;
  console.log(`maybe ${try maybe(settings)} ${try maybe(nothing)}`);
  console.log(`counted ${try counted(page)} searched ${try searched(page)}`);
  console.log(`chosen ${try chosen(settings, Mode.first)} ${try chosen(settings, Mode.second)} replaced ${try replaced(page)}`);
}

function main(): i32 {
  for (const old of [false, true]) {
    match (attempt visit(old)) {
      success => {}
      failure(status) => console.log(`failed ${status}`);
    }
    console.log(`left ${com.page_live_objects()} ${com.page_live_texts()}`);
  }
  return 0;
}
