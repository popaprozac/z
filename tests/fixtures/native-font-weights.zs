import AppKit from "AppKit/AppKit.h";
import console from "std/console";

function heavier(left: AppKit.NSFontWeight, right: AppKit.NSFontWeight): AppKit.NSFontWeight {
  return left > right ? left : right;
}

// AppKit's weights are numbers that its headers name and only the library has.
function main(): i32 {
  const weights = [AppKit.NSFontWeightRegular, AppKit.NSFontWeightBold];
  const heaviest = heavier(weights[0], weights[1]);
  console.log(`${AppKit.NSFontWeightRegular} ${heaviest == AppKit.NSFontWeightBold}`);
  const regular = AppKit.NSFont.systemFontOfSize(13, weight: AppKit.NSFontWeightRegular);
  const bold = AppKit.NSFont.systemFontOfSize(13, weight: AppKit.NSFontWeightBold);
  console.log(`${regular.fontDescriptor.symbolicTraits == bold.fontDescriptor.symbolicTraits}`);
  return 0;
}
