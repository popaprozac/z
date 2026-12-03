// A function and an enum with a function payload, for the importer to store.

export type Work = (value: i32) => i32;

export enum Step {
  run Work,
  skip,
}

export function triple(value: i32): i32 { return value * 3; }

export function three(): i32 { return 3; }

export function apply(in step: Step, value: i32): i32 {
  match (in step) {
    run(work) => return work(value);
    skip => return value;
  }
}
