import { CGRect } from "CoreGraphics/CoreGraphics.h";
import { NSFont } from "AppKit/AppKit.h";
import { NSProcessInfo } from "Foundation/Foundation.h";
import console from "std/console";

// Names imported by themselves come before the rest of their header, whose
// structs and enums their fields and properties use.
function area(rect: CGRect): f64 {
  return rect.size.width * rect.size.height;
}

function main(): i32 {
  const font = NSFont.systemFontOfSize(13);
  const box = font.boundingRectForFont;
  console.log(`${font.pointSize} ${area(box) > 0} ${box.size.width > font.pointSize}`);
  const process = NSProcessInfo.processInfo;
  console.log(`${process.processorCount > 0} ${process.operatingSystemVersionString.length > 0}`);
  return 0;
}
