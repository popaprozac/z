// C types that Apple's headers mark as objects. Z keeps them like any other
// Objective-C object, so nothing here retains or releases one.
import console from "std/console";
import objc from "std/objc";
import AppKit from "AppKit/AppKit.h";
import CF from "CoreFoundation/CoreFoundation.h";
import { CFStringRef } from "CoreFoundation/CoreFoundation.h";
import CG from "CoreGraphics/CoreGraphics.h";
import CFNetwork from "CFNetwork/CFNetwork.h";
import CoreText from "CoreText/CoreText.h";
import CoreVideo from "CoreVideo/CoreVideo.h";
import QuartzCore from "QuartzCore/QuartzCore.h";
import Security from "Security/Security.h";

// A type without a class of its own, in a field and in a list.
class Swatch {
  color: CG.CGColorRef;

  function alpha(): f64 { return CG.CGColorGetAlpha(this.color); }
}

function swatches(): Array<Swatch> {
  let made = Array<Swatch>();
  let index: i32 = 0;
  while (index < 4) {
    made.push(new Swatch({ color: CG.CGColorCreateGenericRGB(1.0, 0.0, 0.0, f64(index) / 4.0) }));
    index = index + 1;
  }
  return made;
}

// A bridged type is its class, in both directions.
function shout(in text: AppKit.NSString): String {
  const changed = CF.CFStringCreateMutableCopy(CF.kCFAllocatorDefault, 0, text);
  if (changed == null) return "no copy";
  CF.CFStringAppend(changed, "!");
  changed.appendString("!");
  return `${changed.description} ${CF.CFStringGetLength(changed)} ${changed.length}`;
}

// The C name of a bridged type is another name for its class, and `CFTypeRef`
// is any object.
struct Entry {
  key: CFStringRef;
  value: CF.CFTypeRef;
}

// Fills a small picture through a context, and gives its size.
function picture(in color: CG.CGColorRef): usize {
  const space = CG.CGColorSpaceCreateDeviceRGB();
  const context = CG.CGBitmapContextCreate(null, 8, 4, 8, 0, space, 1);
  if (context == null) return 0;
  CG.CGContextSetFillColorWithColor(context, color);
  const image = CG.CGBitmapContextCreateImage(context);
  if (image == null) return 0;
  return CG.CGImageGetWidth(image);
}

function use(): void {
  const kept = swatches();
  console.log(`alpha ${kept[1].alpha()} ${kept[3].alpha()}`);
  const text = AppKit.NSString.stringWithString("a text that is too long for a pointer");
  const loud = shout(text);
  console.log(loud);

  // A property of a class gives one, and another takes it.
  const layer = QuartzCore.CALayer.layer();
  layer.backgroundColor = AppKit.NSColor.redColor.CGColor;
  const background = layer.backgroundColor;
  if (background != null) console.log(`background ${CG.CGColorGetAlpha(background)}`);
  layer.backgroundColor = null;
  console.log(`cleared ${layer.backgroundColor == null}`);
  layer.backgroundColor = kept[2].color;
  if (background != null) console.log(`picture ${picture(background)}`);

  // A result that stays the color's, and one that the caller owns.
  const space = CG.CGColorGetColorSpace(kept[0].color);
  if (space != null) {
    const name = CG.CGColorSpaceCopyName(space);
    if (name != null) console.log(`space ${name}`);
  }
  // A changeable path goes where a path does.
  const path = CG.CGPathCreateMutable();
  console.log(`empty ${CG.CGPathIsEmpty(path)}`);

  const font = CoreText.CTFontCreateWithName("Helvetica", 12.0, null);
  console.log(`font ${CoreText.CTFontCopyFullName(font)} ${CoreText.CTFontGetSize(font)}`);

  // Constants are objects too.
  const query = AppKit.NSMutableDictionary.dictionary();
  const entry = Entry({ key: Security.kSecReturnData, value: CF.kCFBooleanTrue });
  query.setObject(entry.value, forKey: entry.key);
  query.setObject(Security.kSecClassGenericPassword, forKey: Security.kSecClass);
  console.log(`query ${query.count} ${CF.CFDictionaryGetCount(query)}`);

  // The header doesn't say who releases these; the declaration file does.
  const proxies = CFNetwork.CFNetworkCopySystemProxySettings();
  if (proxies != null) console.log(`proxies ${proxies.count > 0}`);
  const primaries = CoreVideo.CVColorPrimariesGetStringForIntegerCodePoint(1);
  if (primaries != null) console.log(`primaries ${primaries}`);
}

function main(): i32 {
  let turn: i32 = 0;
  while (turn < 2) {
    objc.pool((): void => { use(); });
    turn = turn + 1;
  }
  return 0;
}
