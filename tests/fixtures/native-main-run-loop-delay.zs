// With no channel or other thread, main's only wait is a delay. In a program
// that imports Objective-C it waits in Apple's main run loop, so a block
// queued on the main queue runs while the delay is pending. A block queued
// after main's last wait never runs: the program exits when main returns.
// Native only.
import AppKit from "AppKit/AppKit.h";
import console from "std/console";
import { delay } from "std/time";

@thread(main)
async function pause(): void {
  AppKit.NSOperationQueue.mainQueue.addOperationWithBlock((): void => {
    console.log("main-queue block ran");
  });
  await delay(50);
  console.log("delay done");
  AppKit.NSOperationQueue.mainQueue.addOperationWithBlock((): void => {
    console.log("a block queued after main's last wait ran");
  });
}

async function main(): i32 {
  await pause();
  return 0;
}
