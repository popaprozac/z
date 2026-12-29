// Real COM objects of Windows itself: monikers, which name things.
import console from "std/console";
import com from "objbase.h";
import shell from "./shell.h";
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

// A shortcut and a list of objects, each made by the id of its class and asked
// for the interface that the call names.
function collect(): void throws shell.HRESULT {
  const inThisProcess: u32 = 1; // CLSCTX_INPROC_SERVER
  const link = try shell.CoCreateInstance<shell.IShellLinkW>(shell.CLSID_ShellLink, null, inThisProcess);
  try link.SetShowCmd(3);
  const list: shell.IObjectCollection = try shell.CoCreateInstance(
    shell.CLSID_EnumerableObjectCollection, null, inThisProcess);
  try list.AddObject(link);
  const held = try list.GetAt<shell.IShellLinkW>(0);
  console.log(`shown ${try held.GetShowCmd()} of ${try list.GetCount()} file ${held instanceof shell.IPersistFile}`);
  const other = try list.GetAt<shell.IObjectArray>(0);
  console.log(`a list ${try other.GetCount()}`);
}

// An object of the Windows Runtime, which takes and gives text as an HSTRING.
function activate(): void throws winrt.HRESULT {
  try winrt.RoInitialize(winrt.RO_INIT_SINGLETHREADED);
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
  match (attempt collect()) {
    success => {}
    failure(status) => console.log(`no list in it ${status}`);
  }
  return 0;
}
