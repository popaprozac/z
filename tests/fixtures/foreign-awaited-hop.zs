// `await` runs a main-only Objective-C class method or C function on
// thread.main from a worker, whether the header (Clang
// `swift_attr("@UIActor")`) or its `.zd` file marks it. executor-affinity.m
// answers -1000 when one is reached off main.
import native from "executor-affinity.h";
import { thread } from "std/thread";

@thread(main)
async function main(): i32 {
  const worker = thread.spawn(async (): isize => {
    const first = await native.ZAnnotatedMainObject.count();
    const second = await native.z_annotated_main_only(5);
    const third = await native.z_main_only(6);
    return first + second + third;
  });
  const total = await worker;
  return total == 18 ? 0 : 1;
}
