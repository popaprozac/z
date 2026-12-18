import Foundation from "Foundation/Foundation.h";
import console from "std/console";

// `??` on a nullable NSString gives the string, or the fallback for nil,
// also along a chain. An Option of an Objective-C object is shared as a plain
// read shares it: a stored payload stays with its owner, and one a call made
// gives its reference to the result.

struct Profile {
  avatar?: Foundation.NSObject;
}

function saved(present: boolean): Foundation.NSString | null {
  if (present) return "ada";
  return null;
}

function loaded(present: boolean): Option<Foundation.NSObject> {
  if (present) return Option.some(Foundation.NSObject.new());
  return Option<Foundation.NSObject>.none;
}

// The result outlives the profile it came from.
function avatar(present: boolean, in spare: Foundation.NSObject): Foundation.NSObject {
  const profile = present ? Profile({ avatar: loaded(true) }) : Profile({});
  return profile.avatar ?? spare;
}

function main(): i32 {
  const missing = saved(false);
  const found = saved(true);
  const greeting: String = missing ?? "guest";
  const name: String = found ?? "guest";
  console.log(`Hello ${greeting} and ${name}`);
  const first: String = missing ?? found ?? "nobody";
  const last: String = missing ?? missing ?? "nobody";
  console.log(`names ${first} ${last}`);

  const spare = Foundation.NSObject.new();
  const pictured = Profile({ avatar: Option.some(Foundation.NSObject.new()) });
  const blank = Profile({});
  const shown = pictured.avatar ?? spare;
  const again = pictured.avatar ?? spare;
  const fell = blank.avatar ?? spare;
  const took = loaded(true) ?? spare;
  const made = loaded(false) ?? Foundation.NSObject.new();
  const chained = blank.avatar ?? loaded(false) ?? pictured.avatar ?? spare;
  const returned = avatar(true, in spare);
  const plain = avatar(false, in spare);
  console.log(`avatar ${shown == again} ${shown == spare} ${fell == spare} ${took == spare} ${made == spare} ${chained == shown} ${returned == spare} ${plain == spare}`);
  return 0;
}
