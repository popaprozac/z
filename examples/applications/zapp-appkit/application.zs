import AppKit from "AppKit/AppKit.h";
import console from "std/console";
import objc from "std/objc";
import { Mutex, Once, OnceLifetime } from "std/sync";
import { thread } from "std/thread";
import {
  Message,
  RouteError,
  Router,
} from "../message-router/router.zs";

export struct RuntimeState {
  started: i32;
  completed: i32;
  routedAction: i32;
}

// This class deliberately mixes synchronized model state with real AppKit
// identity. Only the UI-facing members require the main executor.
export class Application {
  readonly name: String;
  readonly state: Mutex<RuntimeState>;
  readonly router: Router;

  @thread(main)
  window: AppKit.NSWindow;

  @thread(main)
  statusLabel: AppKit.NSTextField;

  @thread(main)
  actionButton: AppKit.NSButton;

  @thread(main)
  actionConnection: objc.Connection;

  function beginWork(): i32 {
    return this.state.withLock((inout state): i32 => {
      state.started = state.started + 1;
      return state.started;
    });
  }

  function finishWork(ticket: i32): void {
    this.state.withLock((inout state): void => {
      state.completed = ticket;
    });
  }

  function completedWork(): i32 {
    return this.state.withLock(
      (in state): i32 => state.completed
    );
  }

  function recordAction(ticket: i32): void {
    this.state.withLock((inout state): void => {
      state.routedAction = ticket;
    });
  }

  function routedAction(): i32 {
    return this.state.withLock(
      (in state): i32 => state.routedAction
    );
  }

  function route(in message: Message): i32 throws RouteError {
    return try this.router.dispatch(in message);
  }

  @thread(main)
  function show(): void {
    this.window.center();
    this.window.makeKeyAndOrderFront(null);
  }

  @thread(main)
  function triggerAction(): void {
    this.actionButton.performClick(null);
  }

  @thread(main)
  function publish(ticket: i32): void {
    const status = `Ready after background job ${ticket}`;
    this.window.title = `${this.name} — ${status}`;
    this.statusLabel.stringValue = status;
    console.log(`published AppKit job ${ticket} on main`);
  }

  @thread(main)
  function close(): void {
    this.window.close();
  }
}

const application = Once<Application>();

@thread(main)
export function initializeApplication(
  value: Application
): OnceLifetime<Application> {
  return application.initialize(move value);
}

export function currentApplication(): Application {
  return application.get();
}

@thread(main)
export function publishApplicationStatus(
  ticket: i32
): void {
  const current = currentApplication();
  current.publish(ticket);
}

@thread(main)
export function closeApplication(): void {
  const current = currentApplication();
  console.log("closing AppKit window on main");
  current.close();
}
