import Foundation from "Foundation/Foundation.h";
import console from "std/console";

function shown(in version: Foundation.NSOperatingSystemVersion): String {
  return `${version.majorVersion}.${version.minorVersion}.${version.patchVersion}`;
}

// Apple's own version number is a struct that C names by its typedef alone.
function main(): i32 {
  const process = Foundation.NSProcessInfo.processInfo;
  const version = process.operatingSystemVersion;
  if (version.majorVersion >= 13) console.log("13 or later");
  const oldest = Foundation.NSOperatingSystemVersion({ majorVersion: 10, minorVersion: 15, patchVersion: 7 });
  const newest = Foundation.NSOperatingSystemVersion({ majorVersion: 999, minorVersion: 0, patchVersion: 0 });
  console.log(`${shown(oldest)} ${process.isOperatingSystemAtLeastVersion(oldest)}`);
  console.log(`${shown(newest)} ${process.isOperatingSystemAtLeastVersion(newest)}`);
  return 0;
}
