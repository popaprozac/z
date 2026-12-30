import CF from "CoreFoundation/CoreFoundation.h";
import CG from "CoreGraphics/CoreGraphics.h";
import Foundation from "Foundation/Foundation.h";
import Security from "Security/Security.h";
import native from "./swatches.h";
import console from "std/console";
import objc from "std/objc";

class Palette {
  color: CG.CGColorRef | null;

  function fill(inout this, level: f64): i32 {
    let color;
    const status = native.z_swatch_make(level, out color);
    this.color = color;
    return status;
  }
}

function kind(in value: objc.Object): String {
  if (value instanceof CG.CGColorRef) return "color";
  if (value instanceof CG.CGPathRef) return "path";
  if (value instanceof Foundation.NSString) return "text";
  return "other";
}

function identifier(in path: String): i32 {
  const url = Foundation.NSURL.fileURLWithPath(path);
  let code;
  const status = Security.SecStaticCodeCreateWithPath(url, Security.kSecCSDefaultFlags, out code);
  if (code == null) return status;
  let information;
  const read = Security.SecCodeCopySigningInformation(code, Security.kSecCSDefaultFlags, out information);
  if (information == null) return read;
  const name = information.objectForKey(Security.kSecCodeInfoIdentifier);
  if (name instanceof Foundation.NSString) console.log(`signed ${name}`);
  return 0;
}

function round(): void {
  let made;
  const status = native.z_swatch_make(0.75, out made);
  if (made != null) console.log(`made ${status} ${CG.CGColorGetNumberOfComponents(made)} ${kind(made)}`);
  let missing;
  const failed = native.z_swatch_make(-1.0, out missing);
  console.log(`missing ${failed} ${missing == null}`);
  let shared;
  native.z_swatch_shared(out shared);
  let peeked;
  native.z_swatch_peek(out peeked);
  if (shared != null && peeked != null) console.log(`shared ${CG.CGColorGetAlpha(shared)} ${CG.CGColorGetAlpha(peeked)}`);

  let palette = new Palette({ color: null });
  palette.fill(0.25);
  palette.fill(0.5);
  const color = palette.color;
  if (color != null) console.log(`palette ${kind(color)}`);

  let found;
  match (attempt native.z_swatch_copy("blue", out found)) {
    success => console.log("found");
    failure(error) => console.log(`failed ${error}`);
  }
  if (found instanceof Foundation.NSString) console.log(`${found}`);
  let nothing;
  match (attempt native.z_swatch_copy("", out nothing)) {
    success => console.log("found");
    failure(error) => console.log(`failed ${error}`);
  }

  let input;
  let output;
  CF.CFStreamCreateBoundPair(null, out input, out output, 64);
  if (input != null && output != null) console.log(`streams ${CF.CFReadStreamOpen(input)} ${CF.CFWriteStreamOpen(output)}`);
  const path = CG.CGPathCreateMutable();
  const last = kind(path);
  console.log(last);
}

function main(): i32 {
  round();
  round();
  console.log(`${identifier("/System/Applications/Calculator.app")}`);
  console.log(`${identifier("/nowhere") != 0}`);
  return 0;
}
