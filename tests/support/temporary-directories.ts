import { mkdtempSync as makeTemporaryDirectory, rmSync } from "node:fs";

// Temporary directories made by tests. The preload removes one made inside a
// test when that test ends, passed, failed, or timed out, and one made outside
// a test, or shared between tests, when the test process ends.
const testDirectories: string[] = [];
const processDirectories: string[] = [];
let insideTest = false;

/** `mkdtempSync` from `node:fs`, removed after the test that makes it. */
export function mkdtempSync(prefix: string): string {
  const directory = makeTemporaryDirectory(prefix);
  (insideTest ? testDirectories : processDirectories).push(directory);
  return directory;
}

/** A temporary directory that several tests share, removed when the test process ends. */
export function sharedTemporaryDirectory(prefix: string): string {
  const directory = makeTemporaryDirectory(prefix);
  processDirectories.push(directory);
  return directory;
}

export function startTest(): void {
  insideTest = true;
}

export function finishTest(): void {
  insideTest = false;
  removeAll(testDirectories);
}

export function finishProcess(): void {
  removeAll(processDirectories);
}

function removeAll(directories: string[]): void {
  for (const directory of directories.splice(0)) {
    rmSync(directory, { recursive: true, force: true });
  }
}
