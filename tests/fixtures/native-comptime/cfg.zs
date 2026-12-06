import { build } from "std/build";

// Compile-time constants: a literal, and one built from a build fact.
export const TRACE: boolean = false;
export const VERBOSE: boolean = !build.release;
