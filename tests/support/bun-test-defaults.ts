import { afterAll, afterEach, beforeEach, setDefaultTimeout } from "bun:test";
import { finishProcess, finishTest, startTest } from "./temporary-directories.ts";

const configuredTimeout = Number(process.env.Z_BUN_TEST_TIMEOUT_MS ?? "60000");

if (!Number.isFinite(configuredTimeout) || configuredTimeout <= 0) {
  throw new Error("Z_BUN_TEST_TIMEOUT_MS must be a positive number");
}

setDefaultTimeout(configuredTimeout);

// Remove the temporary directories tests make, even when a test fails.
beforeEach(startTest);
afterEach(finishTest);
afterAll(finishProcess);
