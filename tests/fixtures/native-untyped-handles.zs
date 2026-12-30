import console from "std/console";
import native from "./native-untyped-handles.h";

function sessions(): void {
  const refused = native.ZNetOpen("", 1);
  if (refused == null) console.log("no session");
  const name = "agent";
  const session = native.ZNetOpen(`${name} é`, 100);
  if (session == null) return;
  console.log(`session ${native.ZNetSize(session)}`);
}

function keyBits(in algorithmName: String): i32 throws i32 {
  let algorithm: native.ZCryptAlgorithm | null = null;
  try native.ZCryptOpen(out algorithm, algorithmName, null);
  if (algorithm == null) return 0;
  let key: native.ZCryptKey | null = null;
  try native.ZCryptImport(algorithm, out key);
  if (key == null) return 0;
  return native.ZCryptBits(key);
}

function show(in algorithmName: String): void {
  match (attempt keyBits(algorithmName)) {
    success(bits) => console.log(`${bits} bits`);
    failure(code) => console.log(`failed ${code}`);
  }
}

function closeEarly(): void throws i32 {
  let algorithm: native.ZCryptAlgorithm | null = null;
  try native.ZCryptOpen(out algorithm, "SHAé", null);
  if (algorithm == null) return;
  console.log(`close ${native.ZCryptClose(move algorithm)}`);
}

function main(): i32 {
  sessions();
  show("SHAé");
  show("MD5");
  match (attempt closeEarly()) { success => {} failure(code) => console.log(`failed ${code}`); }
  console.log(`${native.ZTextUnits("héllo")}`);
  console.log(`${native.ZTextParts("größe é und", "é")}`);
  return 0;
}
