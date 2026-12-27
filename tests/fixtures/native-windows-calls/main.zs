// Plain Windows functions: bytes with a length, handles that are `void *`,
// UTF-16 text, and the error Windows keeps for the last call.
import console from "std/console";
import windows from "./calls.h";

function digest(in bytes: Array<u8>): String throws i32 {
  let algorithm: windows.BCRYPT_ALG_HANDLE | null = null;
  try windows.BCryptOpenAlgorithmProvider(out algorithm, "SHA256", null, 0);
  if (algorithm == null) return "no algorithm";
  let hash: windows.BCRYPT_HASH_HANDLE | null = null;
  try windows.BCryptCreateHash(algorithm, out hash, null, null);
  if (hash == null) return "no hash";
  try windows.BCryptHashData(hash, bytes);
  let sum: u8[32] = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
  try windows.BCryptFinishHash(hash, inout sum);
  return `${sum[0]} ${sum[1]} ${sum[31]}`;
}

function main(): i32 {
  let bytes = Array<u8>();
  bytes.push(97);
  bytes.push(98);
  bytes.push(99);
  match (attempt digest(bytes)) {
    success(text) => console.log(text);
    failure(code) => console.log(`failed ${code}`);
  }
  match (attempt digestNamed("no such algorithm")) {
    success => console.log("opened");
    failure(code) => console.log(`failed ${code}`);
  }
  const deleted = windows.DeleteFileW("no such file é.txt");
  const code = windows.GetLastError();
  console.log(`${deleted} ${code}`);
  return 0;
}

function digestNamed(in name: String): void throws i32 {
  let algorithm: windows.BCRYPT_ALG_HANDLE | null = null;
  try windows.BCryptOpenAlgorithmProvider(out algorithm, name, null, 0);
}
