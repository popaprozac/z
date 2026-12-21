import { afterAll, afterEach, beforeEach, setDefaultTimeout } from "bun:test";
import { finishProcess, finishTest, sharedTemporaryDirectory, startTest } from "./temporary-directories.ts";

const configuredTimeout = Number(process.env.Z_BUN_TEST_TIMEOUT_MS ?? "60000");

if (!Number.isFinite(configuredTimeout) || configuredTimeout <= 0) {
  throw new Error("Z_BUN_TEST_TIMEOUT_MS must be a positive number");
}

setDefaultTimeout(configuredTimeout);

// Every z a test starts keeps its machine-wide cache in this run's own
// directory, never the user's; a test that needs another location sets it.
process.env.Z_CACHE_DIR = sharedTemporaryDirectory("/tmp/z-test-cache-");

// Remove the temporary directories tests make, even when a test fails.
beforeEach(startTest);
afterEach(finishTest);
afterAll(finishProcess);
