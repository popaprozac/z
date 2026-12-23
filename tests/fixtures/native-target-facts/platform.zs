import { target } from "std/target";

// Read in another module, a target fact is an ordinary boolean.
export const UNIX: boolean = target.macos || target.linux;
