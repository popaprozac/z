import console from "std/console";
import { TaskScope } from "std/async";
import { thread } from "std/thread";
import { delay } from "std/time";

// Main's work runs while a loop the program handed the main thread to owns
// it: a Win32 message loop on Windows (the message-only window wakes it), and
// elsewhere a loop that waits on main's wake descriptor (Linux) or briefly
// (macOS) and calls thread.drainMain(). Native only.

function sleepMs(ms: i32): void = raw c {
#if defined(_WIN32)
  Sleep((DWORD)ms);
#else
  struct timespec pause = { ms / 1000, (long)(ms % 1000) * 1000000L };
  nanosleep(&pause, NULL);
#endif
}

function hostLoopState(stop: boolean): boolean = raw c {
  static int stopped = 0;
  if (stop) {
    stopped = 1;
#if defined(_WIN32)
    PostQuitMessage(0);
#endif
  }
  return stopped != 0;
}

function runsMessageLoop(): boolean = raw c {
#if defined(_WIN32)
  return true;
#else
  return false;
#endif
}

function pumpMessages(): void = raw c {
#if defined(_WIN32)
  MSG message;
  while (GetMessageW(&message, NULL, 0, 0) > 0) {
    TranslateMessage(&message);
    DispatchMessageW(&message);
  }
#endif
}

// Waits until main's descriptor is readable or the timeout passes (-1: no
// timer, wait for a wake). The runtime includes <sys/epoll.h> on Linux, and
// the descriptor is an epoll set, so epoll_wait watches it as poll() would.
function waitForMain(descriptor: i32, timeout: i32): void = raw c {
#if defined(__linux__)
  struct epoll_event event;
  if (epoll_wait(descriptor, &event, 1, timeout) < 0 && errno != EINTR) abort();
#elif defined(_WIN32)
  // Not reached: Windows runs the message loop. MinGW's nanosleep needs
  // libwinpthread, which programs don't link.
  (void)descriptor;
  (void)timeout;
  Sleep(1);
#else
  (void)descriptor;
  (void)timeout;
  struct timespec pause = { 0, 1000000L };
  nanosleep(&pause, NULL);
#endif
}

function hello(): void on thread.main {
  console.log("worker hopped to main");
  // Inside a poll of main's executor, a drain runs nothing.
  const nested = thread.drainMain();
  console.log("nested drain returned");
}

async function hopToMain(): i32 {
  sleepMs(20);
  await on thread.main hello();
  return 7;
}

function runHostLoop(): void {
  if (runsMessageLoop()) {
    pumpMessages();
    return;
  }
  const descriptor = match (thread.mainWakeDescriptor()) {
    some(value) => value;
    none => -1;
  };
  while (!hostLoopState(false)) {
    const next = thread.drainMain();
    const timeout = match (next) {
      some(milliseconds) => milliseconds > 1000 ? 1000 : i32(milliseconds);
      none => -1;
    };
    if (!hostLoopState(false)) waitForMain(descriptor, timeout);
  }
}

function main(): i32 {
  const tasks = new TaskScope();
  tasks.schedule(thread.main, async move (): void => {
    const worker = thread.spawn(async move (): i32 => await hopToMain());
    const value = await worker;
    console.log(`worker got ${value}`);
    await delay(30);
    console.log("delay fired");
    hostLoopState(true);
  });
  // Still pending when the loop returns: dropping the scope cancels it.
  tasks.schedule(thread.main, async move (): void => {
    await delay(120000);
    console.log("long job finished");
  });
  runHostLoop();
  console.log("host loop returned");
  return 0;
}
