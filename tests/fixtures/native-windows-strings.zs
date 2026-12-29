// HSTRING and BSTR are a String in Z, with their length. What a call with an
// HRESULT fills in can be the program's to drop, as its `.zd` says.
import console from "std/console";
import { TextBuffer } from "std/text";
import com from "./native-windows-strings.h";

function texts(): void throws com.HRESULT {
  const label = try com.CreateLabel("Größe 😀");
  console.log(`${try label.get_Text()}`);
  const word = "stored";
  try label.put_Text(word);
  console.log(`${try label.get_Text()} ${try label.get_Length()}`);
  try label.put_Text(`made ${word.byteLength}`);
  console.log(`${try label.get_Text()}`);
  try label.put_Text(word.byteLength > 3 ? "long" : word);
  console.log(`${try label.get_Text()}`);

  // A null one is empty, and an empty one is null.
  try label.put_Text("");
  const empty = try label.get_Text();
  console.log(`"${empty}" ${empty.byteLength} "${try label.get_Note()}"`);

  match (attempt label.put_Text("x")) {
    success => console.log("not refused");
    failure(status) => console.log(`refused ${status}`);
  }

  try label.put_Note(`a note ${1}`);
  console.log(`${try label.get_Note()}`);
  console.log(`${try label.Join("a", "-b-", `c${2}`)}`);
}

// A zero inside a text is a character like any other.
function zeros(): void throws com.HRESULT {
  let buffer = TextBuffer();
  buffer.append("one");
  buffer.appendAscii(0);
  buffer.append("two");
  const text = buffer.finish();
  const label = try com.CreateLabel(text);
  const same = try label.get_Text();
  console.log(`${try label.get_Length()} ${same.byteLength} ${same == text}`);
  try label.put_Note(text);
  const note = try label.get_Note();
  console.log(`${note.byteLength} ${note == text}`);
}

function outputs(): void throws com.HRESULT {
  const label = try com.CreateLabel("headtail");
  let head = `before ${1}`;
  let tail;
  try label.Split(4, out head, out tail);
  console.log(`${head} ${tail}`);
  match (attempt label.Split(9, out head, out tail)) {
    success => console.log("split past the end");
    failure(status) => console.log(`${status} "${head}" "${tail}"`);
  }
}

// The caller keeps the texts that it gives a closure.
function handlers(): void throws com.HRESULT {
  const label = try com.CreateLabel("first");
  try label.Rename("second", (sender, before, note): void throws com.HRESULT => {
    console.log(`${before} to ${try sender.get_Text()} "${note}"`);
  });
  try label.put_Note("noted");
  try label.Rename("", (sender, before, note): void throws com.HRESULT => {
    console.log(`${before} to "${try sender.get_Text()}" "${note}"`);
  });
}

function handles(): void throws com.HRESULT {
  const label = try com.CreateLabel("pens");
  let pen;
  try label.MakePen(2, out pen);
  if (pen != null) console.log(`drew ${label.Draw(pen)} live ${com.live_handles()}`);
  // The one before is dropped.
  try com.open_pen(3, out pen);
  if (pen != null) console.log(`drew ${label.Draw(pen)} live ${com.live_handles()}`);
  match (attempt com.open_pen(0, out pen)) {
    success => console.log("no width");
    failure(status) => console.log(`${status} ${pen == null} live ${com.live_handles()}`);
  }
  let stamp;
  try com.OpenStamp(6, out stamp);
  if (stamp != null) console.log(`pressed ${try com.PressStamp(stamp)} live ${com.live_handles()}`);
}

function main(): i32 {
  match (attempt texts()) { success => {} failure(status) => console.log(`failed ${status}`); }
  match (attempt zeros()) { success => {} failure(status) => console.log(`failed ${status}`); }
  match (attempt outputs()) { success => {} failure(status) => console.log(`failed ${status}`); }
  match (attempt handlers()) { success => {} failure(status) => console.log(`failed ${status}`); }
  match (attempt handles()) { success => {} failure(status) => console.log(`failed ${status}`); }
  console.log(`left ${com.live_labels()} ${com.live_texts()} ${com.live_handles()}`);
  return 0;
}
