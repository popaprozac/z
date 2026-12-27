// Closures as COM event handlers, from the C header alone.
import console from "std/console";
import com from "./native-com-handlers.h";

class Visits {
  count: i32;
}

// The closure keeps what it captures until the view lets go of it.
function events(): void throws com.HRESULT {
  const view = try com.CreateView();
  const visits = new Visits({ count: 0 });
  const token = try view.add_Visiting(move (sender, args): void throws com.HRESULT => {
    visits.count = visits.count + 1;
    const address = try args.get_Address();
    if (address == "view://blocked") try args.put_Cancel(true);
    if (address == "view://nested") try sender.Visit("view://inner");
    console.log(`visiting ${address} ${visits.count}`);
  });
  try view.Visit("view://café");
  try view.Visit("view://nested");
  match (attempt view.Visit("view://blocked")) {
    success => console.log("went");
    failure(status) => console.log(`blocked ${status}`);
  }
  try view.remove_Visiting(token);
  try view.Visit("view://silent");
  try view.add_Closed(move (sender, args) => {
    console.log(`closed ${args == null} ${visits.count}`);
  });
  try view.Close();
}

// What a handler throws goes back to the caller of the event.
function thrown(): void throws com.HRESULT {
  const view = try com.CreateView();
  try view.add_Visiting((sender, args): void throws com.HRESULT => {
    throw -5;
  });
  match (attempt view.Visit("view://a")) {
    success => console.log("went");
    failure(status) => console.log(`thrown ${status}`);
  }
  match (attempt view.add_Visiting((sender, args) => {})) {
    success(_) => console.log("two handlers");
    failure(status) => console.log(`refused ${status}`);
  }
}

// A handler that removes itself is dropped after its call, not during it.
function once(): void throws com.HRESULT {
  const view = try com.CreateView();
  const visits = new Visits({ count: 0 });
  try view.add_Visiting(move (sender, args): void throws com.HRESULT => {
    try sender.remove_Visiting(com.EventToken({ value: 7 }));
    visits.count = visits.count + 1;
    console.log(`once ${visits.count}`);
  });
  try view.Visit("view://a");
  try view.Visit("view://b");
}

function report(status: com.HRESULT, text: String, changed: boolean, reason: com.ViewReason): void {
  const typed = reason == com.ViewReason_Typed;
  console.log(`script ${status} "${text}" ${changed} ${typed}`);
}

// Calls that answer once: text, numbers, and an object that may be missing.
function answers(): void throws com.HRESULT {
  const view = try com.CreateView();
  try view.RunScript("1 + 1 é", report);
  try view.RunScript("", (status, text, changed, reason) => report(status, text, changed, reason));
  const prefix = "never";
  match (attempt view.RunScript("!", move (status, text, changed, reason) => console.log(prefix))) {
    success => console.log("ran");
    failure(status) => console.log(`not run ${status}`);
  }
  const answers = Array<boolean>(false, true);
  for (const fails of answers) {
    try view.Capture(fails, (status, capture): void throws com.HRESULT => {
      if (capture == null) {
        console.log(`no capture ${status}`);
        return;
      }
      try capture.Visit("view://captured");
      console.log("captured");
    });
  }
  try com.CreateViewLater("main", (status, created) => {
    if (created != null) console.log(`created ${status}`);
  });
}

function main(): i32 {
  match (attempt events()) { success => {} failure(status) => console.log(`failed ${status}`); }
  match (attempt thrown()) { success => {} failure(status) => console.log(`failed ${status}`); }
  match (attempt once()) { success => {} failure(status) => console.log(`failed ${status}`); }
  match (attempt answers()) { success => {} failure(status) => console.log(`failed ${status}`); }
  console.log(`objects left ${com.view_live_objects()}`);
  return 0;
}
