// Parser coordinates remain UTF-16 after café and 😀.
import fs from "std/fs";
import { scheduler } from "std/async";
import { TextBuffer as Buffer } from "std/text";
import { thread } from "std/thread";

export trait Measured {
  function measure(): i32;
}

export trait Named {
  function name(): String;
}

struct LoadError {
  code: i32;
}

export struct Reading implements Measured {
  value: i32;

  function measure(): i32 {
    return this.value;
  }
}

export class Store<T: Measured & Named> implements Measured, Named {
  readings: Array<T>;
  private readonly label: String;

  constructor(in readings: Array<T>, label: String) throws LoadError {
    this.readings = readings;
    this.label = label;
  }

  public static function create(): Store<T> {
    return new Store<T>({ readings: Array<T>(), label: "" });
  }

  function append(inout this, reading: T): void {
    this.readings.push(reading);
  }

  private async function refresh(inout this, in replacement: T): void throws LoadError {
    this.readings.push(replacement);
  }

  deinit {}
}

export enum LoadState {
  ready Reading,
  empty,
}

@thread(main)
async function hop(in id: i32): i32 throws LoadError {
  return id;
}

@thread(main)
async function echo(in hopped: i32): i32 {
  return hopped;
}

@thread(main)
async function copyOnMain(id: i32): void {
  const copied = id;
}

export async function load(id: i32): Reading {
  await scheduler.yield();
  const hopped = try await hop(in id);
  const task = task echo(in hopped);
  task copyOnMain(id);
  const placed = await task;
  async scope {
    const observed = id;
  }
  return Reading({ value: id });
}

function inspect<T: Measured & Named>(
  in values: Array<Option<T>>,
  inout index: usize,
  out observed: boolean,
  visit: (in value: T) => T,
  history: T[4],
  window: AppKit.NSWindow | null
): view T throws LoadError {
  return values[index];
}

function consume(move this): i32 {
  return 0;
}

function writeValues(inout value: i32, out observed: i32): void {
  value = value + 1;
  observed = value;
}

function bodyShapes(value: i32): i32 {
  let observed: i32;
  if (value > 1) {
    observed = value;
  } else if (value == 1) observed = value + 1;
  else observed = 0;
  if (observed < 0) return -1;
  while (observed < 3) {
    observed = observed + 1;
    if (observed == 2) continue;
    if (observed == 3) break;
  }
  for (const item of [value, observed]) {
    observed = observed + item;
  }
  const state = LoadState.ready(Reading({ value: observed }));
  match (in state) {
    ready({ value: matchedValue }) => observed = matchedValue;
    empty => observed = 0;
  }
  const matched = match (state) {
    ready(reading) => {
      select reading.value;
    }
    empty => 0;
  };
  {
    const adjusted: i32 = value + 1;
    bodyShapes(adjusted);
  }
  return value;
}

function expressionShapes(value: i32): i32 {
  const unicodeMessage = `café 😀 ${value}`; const afterUnicode = value;
  const numberValue = 42;
  const stringValue = "ready";
  const trueValue = true;
  const falseValue = false;
  const emptyValue = null;
  const message = `reading ${value}: ${value != 0 ? "ready" : "empty"}`;
  const nestedMessage = `outer ${`inner ${value + 1}`}`;
  const copiedString = String.from(stringValue);
  const borrowedClosure = (in item: i32, amount): i32 => item + amount + value;
  const movedClosure = move (item: i32): i32 => item + value;
  const throwingClosure = (out item: i32): i32 throws LoadError => item;
  const blockClosure = move (in item: i32): i32 throws LoadError => {
    let adjusted = item;
    adjusted = adjusted + value;
    {
      const observed = adjusted;
      bodyShapes(observed);
      select observed;
      break;
      continue;
    }
    throw LoadError({ code: adjusted });
    return adjusted;
  };
  let mutableValue = value;
  let outputValue: i32;
  writeValues(inout mutableValue, out outputValue);
  const projectedReading = Reading({ value: mutableValue });
  const projectedState = LoadState.ready projectedReading;
  const values = [value, 42];
  const selected = values[0];
  const object = { value, label: "sample" };
  const arithmetic = value + 2 * 3 - 4 / 2 % 2;
  const shifted = arithmetic << 1 >> 1;
  const compared = shifted >= value && value != 0 || false;
  const bits = ~value & 7 ^ 2 | 1;
  const chosen = !false ? -value : true ? +value : 0;
  const blockChoice = if (value > 0) {
    select value;
  } else if (value < 0) {
    select -value;
  } else {
    const zero = 0;
    select zero;
  };
  const created = new Store<Reading>({ readings: [], label: "ready" });
  const weakValue = weak created;
  const attempted = attempt load(value);
  const awaitedAttempt = attempt await load(value);
  const tried = try load(value);
  const awaited = await load(value);
  const copy = copy stringValue;
  const move = move copy;
  bodyShapes(move.byteLength);
  const childTask = task load(value);
  bodyShapes(value: selected);
  return (object.value);
}

function main(): i32 {
  const reading = Reading({ value: 42 });
  return reading.measure();
}
