// Real COM objects of Windows itself: monikers, which name things.
import console from "std/console";
import com from "objbase.h";
import winrt from "./winrt.h";

function nameOf(in moniker: com.IMoniker): String throws com.HRESULT {
  const context = try com.CreateBindCtx(0);
  return try moniker.GetDisplayName(context, moniker);
}

function describe(in item: com.IPersist): String throws com.HRESULT {
  if (!(item instanceof com.IMoniker)) return "not a moniker";
  const second = try com.CreateItemMoniker("!", "café 😀");
  const both = try item.ComposeWith(second, false);
  // MKSYS_ITEMMONIKER is 4, and MKSYS_GENERICCOMPOSITE is 1.
  const kinds = `${try second.IsSystemMoniker()} ${try both.IsSystemMoniker()}`;
  const same = try item.Hash() == try item.Hash();
  return `${try nameOf(second)} ${kinds} ${same}`;
}

function visit(): void throws com.HRESULT {
  const first = try com.CreateItemMoniker("!", "first");
  console.log(`${try nameOf(first)}, ${try describe(first)}`);
  console.log(`running ${first instanceof com.IROTData} stream ${first instanceof com.IStream}`);
  const other = try com.CreateItemMoniker("!", "other");
  const prefix = try first.CommonPrefixWith(other);
  console.log(`shared ${try nameOf(prefix)}`);
}

// An object of the Windows Runtime, which takes and gives text as an HSTRING.
function activate(): void throws winrt.HRESULT {
  try winrt.RoInitialize(winrt.RO_INIT_MULTITHREADED);
  const set = try winrt.RoActivateInstance("Windows.Foundation.Collections.PropertySet");
  console.log(`${try set.GetRuntimeClassName()}`);
}

function main(): i32 {
  match (attempt visit()) {
    success => console.log("they share a prefix");
    failure(status) => console.log(`no prefix ${status}`);
  }
  match (attempt activate()) {
    success => {}
    failure(status) => console.log(`not activated ${status}`);
  }
  return 0;
}
