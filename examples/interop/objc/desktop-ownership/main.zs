import console from "std/console";
import { thread } from "std/thread";
import AppKit from "AppKit/AppKit.h";
import { Document, Workspace } from "./model.zs";

class WindowController {
  window: AppKit.NSWindow;
  workspace: Workspace;

  @thread(main)
  function present(): void {
    console.log(`documents=${this.workspace.documentCount()}, active=${this.workspace.activeDocumentId()}`);
    this.workspace.eachDocument((in document) => {
      console.log(`document ${document.id}: ${document.title}`);
    });
    this.window.center();
    this.window.makeKeyAndOrderFront(null);
  }
}

function main(): i32 {
  let workspace = new Workspace({ documents: Array<Document>() });
  workspace.open(Document({ id: 1, title: "Welcome" }));
  workspace.open(Document({ id: 2, title: "Interop Notes" }));

  const app = AppKit.NSApplication.sharedApplication;
  app.setActivationPolicy(AppKit.NSApplicationActivationPolicyRegular);

  const frame = AppKit.NSMakeRect(0.0, 0.0, 720.0, 480.0);
  const style = AppKit.NSWindowStyleMaskTitled
    | AppKit.NSWindowStyleMaskClosable
    | AppKit.NSWindowStyleMaskMiniaturizable
    | AppKit.NSWindowStyleMaskResizable;
  const window = AppKit.NSWindow.alloc().initWithContentRect(
    frame,
    styleMask: style,
    backing: AppKit.NSBackingStoreBuffered,
    defer: false
  );

  const windowTitle = `Z Desktop Ownership Probe — ${workspace.documentCount()} documents`;
  window.title = windowTitle;
  const reflectedTitle: String = window.title;
  console.log(`native title copied back to Z: ${reflectedTitle}`);
  const controller = new WindowController({ window, workspace });
  controller.present();

  const panel = AppKit.NSOpenPanel.openPanel();
  panel.beginWithCompletionHandler(move (response) => {
    workspace.open(Document({ id: 3, title: "Panel Event" }));
    console.log(`panel response=${response}, documents=${workspace.documentCount()}`);
  });

  app.activate();
  app.run();
  return 0;
}
