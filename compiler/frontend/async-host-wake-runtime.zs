import { TextBuffer } from "std/text";

// Platforms where an executor on the main thread can be driven by a loop the
// program hands that thread to (AppKit, a Win32 message loop, or any Linux
// loop that watches a file descriptor).
export function hostWakePlatforms(): String {
  return "defined(__APPLE__) || defined(_WIN32) || defined(__linux__)";
}

// A queued host wake must outlive its executor without keeping stack-owned
// executor storage alive. Only the creating main thread reads/invalidates the
// pointer; workers retain the ticket while publishing under external_mutex.
//
// Apple wakes the main dispatch queue, so any executor made on main runs
// inside AppKit. Windows and Linux wake only the program's main executor:
// Windows through a message-only window that every message loop dispatches
// to, Linux through one descriptor a loop watches before calling
// thread.drainMain().
export function asyncHostWakeRuntime(timers: boolean, hops: boolean, runLoop: boolean): String {
  let output = TextBuffer();
  // Only an executor made on main has a wake on Apple, and main may be
  // waiting for it in its run loop.
  const runLoopSignal = runLoop ? "  if (wake != NULL) z_stage1_main_run_loop_signal();\n" : "";
  output.append(`
#if ${hostWakePlatforms()}
#if defined(__linux__)
#include <errno.h>
#include <sys/epoll.h>
#include <sys/eventfd.h>
#include <sys/timerfd.h>
#include <time.h>
#include <unistd.h>
#endif
struct Z_AsyncHostWake {
  size_t refcount;
  Z_AsyncExecutor *executor;
  bool enabled;
  bool scheduled;
  // A drain inside a poll of its own executor ran nothing; the poll's end
  // asks the host loop again.
  bool deferred;
  bool draining;
  uint64_t timer_generation;
  uint64_t timer_deadline;
  // What embeds the executor, held while a wake runs it (a TaskScope's).
  void *owner;
  void (*retain_owner)(void *owner);
  void (*release_owner)(void *owner);
#if defined(_WIN32)
  HWND window;
  ATOM window_class;
#elif defined(__linux__)
  int event_fd;
  int timer_fd;
  int poll_fd;
#endif
};
static bool z_stage1_async_run_one(Z_AsyncExecutor *executor);
static void z_stage1_async_external_lock(Z_AsyncExecutor *executor);
static void z_stage1_async_external_unlock(Z_AsyncExecutor *executor);
static void z_stage1_async_host_arm_timer(Z_AsyncExecutor *executor);
static void z_stage1_async_host_signal(Z_AsyncExecutor *executor);
static __attribute__((unused)) Z_AsyncHostWake *z_stage1_async_host_retain(Z_AsyncHostWake *wake) {
  __atomic_add_fetch(&wake->refcount, 1, __ATOMIC_RELAXED);
  return wake;
}
static __attribute__((unused)) void z_stage1_async_host_release(Z_AsyncHostWake *wake) {
  if (__atomic_fetch_sub(&wake->refcount, 1, __ATOMIC_ACQ_REL) == 1) free(wake);
}
`);
  if (hops) {
    output.append(`static bool z_stage1_async_host_polling(Z_AsyncExecutor *executor) {
  return executor == z_stage1_main_executor && z_stage1_main_executor_polls != 0;
}
`);
  } else {
    output.append("static bool z_stage1_async_host_polling(Z_AsyncExecutor *executor) { (void)executor; return false; }\n");
  }
  output.append(`
// Runs the executor's ready work for the host's loop, on the executor's own
// thread. Inside one of its polls (a nested loop, such as a modal dialog a
// task opened) it runs nothing, as a main-queue block nested in another does
// on Apple, which would otherwise poll a frame still executing.
static __attribute__((unused)) void z_stage1_async_host_drain(Z_AsyncHostWake *wake) {
  Z_AsyncExecutor *executor = wake->executor;
  if (executor == NULL) return;
  z_stage1_async_external_lock(executor);
  wake->scheduled = false;
  z_stage1_async_external_unlock(executor);
  if (wake->draining || z_stage1_async_host_polling(executor)) {
    wake->deferred = true;
    return;
  }
  void *owner = wake->owner;
  void (*release_owner)(void *) = wake->release_owner;
  if (owner != NULL) wake->retain_owner(owner);
  wake->draining = true;
  while (z_stage1_async_run_one(executor)) {}
  wake->draining = false;
  z_stage1_async_host_arm_timer(executor);
  if (owner != NULL) release_owner(owner);
}
// A poll of the main executor ended at depth zero: hand the host loop what a
// declined drain left, and the timer a task may have added.
static __attribute__((unused)) void z_stage1_async_host_resume(Z_AsyncExecutor *executor) {
  Z_AsyncHostWake *wake = executor->host_wake;
  if (wake == NULL || wake->draining) return;
  z_stage1_async_host_arm_timer(executor);
  if (!wake->deferred) return;
  wake->deferred = false;
  z_stage1_async_external_lock(executor);
  z_stage1_async_host_signal(executor);
  z_stage1_async_external_unlock(executor);
}
#endif
#if defined(__APPLE__)
static void z_stage1_async_host_perform(void *context) {
  Z_AsyncHostWake *wake = (Z_AsyncHostWake *)context;
  if (!pthread_main_np()) abort();
  z_stage1_async_host_drain(wake);
  z_stage1_async_host_release(wake);
}
static void z_stage1_async_host_init(Z_AsyncExecutor *executor) {
  executor->host_wake = NULL;
  if (!pthread_main_np()) return;
  Z_AsyncHostWake *wake = (Z_AsyncHostWake *)calloc(1, sizeof(*wake));
  if (wake == NULL) abort();
  wake->refcount = 1;
  wake->executor = executor;
  executor->host_wake = wake;
}
static void z_stage1_async_host_destroy(Z_AsyncExecutor *executor) {
  Z_AsyncHostWake *wake = executor->host_wake;
  if (wake == NULL) return;
  if (!pthread_main_np()) abort();
  wake->executor = NULL;
  executor->host_wake = NULL;
  z_stage1_async_host_release(wake);
}
// Called with the executor's external lock held. One ticket is outstanding
// at a time: a host that never runs its main queue keeps one, not one per
// signal, and a running one drains everything queued before it.
static void z_stage1_async_host_signal(Z_AsyncExecutor *executor) {
  Z_AsyncHostWake *wake = executor->host_wake;
${runLoopSignal}  if (wake == NULL || !wake->enabled || wake->scheduled) return;
  wake->scheduled = true;
  dispatch_async_f(dispatch_get_main_queue(), z_stage1_async_host_retain(wake), z_stage1_async_host_perform);
}
static __attribute__((unused)) void z_stage1_async_host_enable(Z_AsyncExecutor *executor) {
  // Ordinary command-line drivers wait on the condition variable. Do not leave
  // dispatch tickets accumulating on a main queue they never run.
  z_stage1_async_external_lock(executor);
  if (executor->host_wake != NULL) executor->host_wake->enabled = true;
  z_stage1_async_external_unlock(executor);
}
static __attribute__((unused)) void z_stage1_async_host_attach_main(Z_AsyncExecutor *executor) {
  z_stage1_async_host_enable(executor);
}
#elif defined(_WIN32) || defined(__linux__)
static void z_stage1_async_host_init(Z_AsyncExecutor *executor) { executor->host_wake = NULL; }
// Only the main executor has a wake there. It lives for a program; a library's
// shutdown takes it down on main, so nothing calls into code its host unloads.
static void z_stage1_async_host_destroy(Z_AsyncExecutor *executor) {
  Z_AsyncHostWake *wake = executor->host_wake;
  if (wake == NULL) return;
  executor->host_wake = NULL;
#if defined(_WIN32)
  const HINSTANCE module = (HINSTANCE)GetWindowLongPtrW(wake->window, GWLP_HINSTANCE);
  if (!DestroyWindow(wake->window)) abort();
  if (!UnregisterClassW((LPCWSTR)(ULONG_PTR)wake->window_class, module)) abort();
#else
  if (close(wake->poll_fd) != 0 || close(wake->event_fd) != 0 || close(wake->timer_fd) != 0) abort();
#endif
  z_stage1_async_host_release(wake);
}
static __attribute__((unused)) void z_stage1_async_host_enable(Z_AsyncExecutor *executor) { (void)executor; }
#endif
#if defined(_WIN32)
#define Z_ASYNC_HOST_WAKE_MESSAGE (WM_APP + 0x5A)
static LRESULT CALLBACK z_stage1_async_host_window_procedure(HWND window, UINT message, WPARAM wparam, LPARAM lparam) {
  if (message == Z_ASYNC_HOST_WAKE_MESSAGE || message == WM_TIMER) {
    Z_AsyncHostWake *wake = (Z_AsyncHostWake *)GetWindowLongPtrW(window, GWLP_USERDATA);
    if (wake != NULL) {
      if (message == WM_TIMER) {
        KillTimer(window, 1);
        wake->timer_deadline = 0;
      }
      z_stage1_async_host_drain(wake);
    }
    return 0;
  }
  return DefWindowProcW(window, message, wparam, lparam);
}
// A message-only window on main: every loop that dispatches messages, modal
// loops included, delivers the posted wake and the timer to it.
static __attribute__((unused)) void z_stage1_async_host_attach_main(Z_AsyncExecutor *executor) {
  if (executor->host_wake != NULL) return;
  HMODULE module = NULL;
  if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
      (LPCWSTR)(void *)z_stage1_async_host_window_procedure, &module)) abort();
  WNDCLASSW window_class;
  memset(&window_class, 0, sizeof(window_class));
  window_class.lpfnWndProc = z_stage1_async_host_window_procedure;
  window_class.hInstance = module;
  // Named after this copy of the procedure: a program and a library linked
  // into it share a module, and each must get its own wakes.
  wchar_t class_name[64];
  wsprintfW(class_name, L"ZMainExecutorWake%p", (void *)z_stage1_async_host_window_procedure);
  window_class.lpszClassName = class_name;
  const ATOM registered = RegisterClassW(&window_class);
  if (registered == 0) abort();
  HWND window = CreateWindowExW(0, (LPCWSTR)(ULONG_PTR)registered, L"", 0, 0, 0, 0, 0, HWND_MESSAGE, NULL, module, NULL);
  if (window == NULL) abort();
  Z_AsyncHostWake *wake = (Z_AsyncHostWake *)calloc(1, sizeof(*wake));
  if (wake == NULL) abort();
  wake->refcount = 1;
  wake->executor = executor;
  wake->enabled = true;
  wake->window = window;
  wake->window_class = registered;
  SetWindowLongPtrW(window, GWLP_USERDATA, (LONG_PTR)wake);
  z_stage1_async_external_lock(executor);
  executor->host_wake = wake;
  z_stage1_async_external_unlock(executor);
}
// Called with the executor's external lock held, from any thread.
static void z_stage1_async_host_signal(Z_AsyncExecutor *executor) {
  Z_AsyncHostWake *wake = executor->host_wake;
  if (wake == NULL || !wake->enabled || wake->scheduled) return;
  wake->scheduled = PostMessageW(wake->window, Z_ASYNC_HOST_WAKE_MESSAGE, 0, 0) != 0;
}
#elif defined(__linux__)
// One descriptor, readable while main work is ready or a timer is due: an
// eventfd for wakes and a timerfd for the next deadline, inside an epoll set.
static __attribute__((unused)) void z_stage1_async_host_attach_main(Z_AsyncExecutor *executor) {
  if (executor->host_wake != NULL) return;
  Z_AsyncHostWake *wake = (Z_AsyncHostWake *)calloc(1, sizeof(*wake));
  if (wake == NULL) abort();
  wake->refcount = 1;
  wake->executor = executor;
  wake->enabled = true;
  wake->event_fd = eventfd(0, EFD_NONBLOCK | EFD_CLOEXEC);
  wake->timer_fd = timerfd_create(CLOCK_MONOTONIC, TFD_NONBLOCK | TFD_CLOEXEC);
  wake->poll_fd = epoll_create1(EPOLL_CLOEXEC);
  if (wake->event_fd < 0 || wake->timer_fd < 0 || wake->poll_fd < 0) abort();
  struct epoll_event event;
  memset(&event, 0, sizeof(event));
  event.events = EPOLLIN;
  event.data.fd = wake->event_fd;
  if (epoll_ctl(wake->poll_fd, EPOLL_CTL_ADD, wake->event_fd, &event) != 0) abort();
  event.data.fd = wake->timer_fd;
  if (epoll_ctl(wake->poll_fd, EPOLL_CTL_ADD, wake->timer_fd, &event) != 0) abort();
  z_stage1_async_external_lock(executor);
  executor->host_wake = wake;
  z_stage1_async_external_unlock(executor);
}
// Called with the executor's external lock held, from any thread.
static void z_stage1_async_host_signal(Z_AsyncExecutor *executor) {
  Z_AsyncHostWake *wake = executor->host_wake;
  if (wake == NULL || !wake->enabled || wake->scheduled) return;
  const uint64_t one = 1;
  if (write(wake->event_fd, &one, sizeof(one)) == (ssize_t)sizeof(one)) wake->scheduled = true;
  else if (errno != EAGAIN) abort();
}
// Before a drain: consume both readiness sources, so a loop that calls back
// only when the descriptor is readable does not spin.
static __attribute__((unused)) void z_stage1_async_host_clear(Z_AsyncHostWake *wake) {
  uint64_t count = 0;
  while (read(wake->event_fd, &count, sizeof(count)) == (ssize_t)sizeof(count)) {}
  if (read(wake->timer_fd, &count, sizeof(count)) == (ssize_t)sizeof(count)) wake->timer_deadline = 0;
}
#elif !defined(__APPLE__)
static void z_stage1_async_host_init(Z_AsyncExecutor *executor) { (void)executor; }
static void z_stage1_async_host_destroy(Z_AsyncExecutor *executor) { (void)executor; }
static void z_stage1_async_host_signal(Z_AsyncExecutor *executor) { (void)executor; }
static __attribute__((unused)) void z_stage1_async_host_enable(Z_AsyncExecutor *executor) { (void)executor; }
static __attribute__((unused)) void z_stage1_async_host_attach_main(Z_AsyncExecutor *executor) { (void)executor; }
#endif
`);
  if (timers) {
    output.append(`
#if defined(__APPLE__)
typedef struct {
  Z_AsyncHostWake *wake;
  uint64_t generation;
} Z_AsyncHostTimer;
static void z_stage1_async_host_timer_perform(void *context) {
  Z_AsyncHostTimer *timer = (Z_AsyncHostTimer *)context;
  Z_AsyncHostWake *wake = timer->wake;
  const bool current = wake->executor != NULL && timer->generation == wake->timer_generation;
  free(timer);
  if (current) {
    wake->timer_deadline = 0;
    z_stage1_async_host_perform(wake);
  } else z_stage1_async_host_release(wake);
}
#endif
#if ${hostWakePlatforms()}
static void z_stage1_async_host_arm_timer(Z_AsyncExecutor *executor) {
  Z_AsyncHostWake *wake = executor->host_wake;
  // A wake no host loop services arms nothing, as it signals nothing.
  if (wake == NULL || !wake->enabled) return;
  const uint64_t deadline = executor->timers == NULL ? 0 : executor->timers->wake_at_ms;
  if (deadline == wake->timer_deadline) return;
  wake->timer_deadline = deadline;
  wake->timer_generation += 1;
#if defined(__linux__)
  struct itimerspec when;
  memset(&when, 0, sizeof(when));
  // An absolute CLOCK_MONOTONIC deadline, the clock z_stage1_async_now_ms reads.
  when.it_value.tv_sec = (time_t)(deadline / UINT64_C(1000));
  when.it_value.tv_nsec = (long)((deadline % UINT64_C(1000)) * UINT64_C(1000000));
  if (timerfd_settime(wake->timer_fd, deadline == 0 ? 0 : TFD_TIMER_ABSTIME, &when, NULL) != 0) abort();
#else
  if (deadline == 0) {
#if defined(_WIN32)
    KillTimer(wake->window, 1);
#endif
    return;
  }
  const uint64_t now = z_stage1_async_now_ms();
  const uint64_t remaining = deadline > now ? deadline - now : 0;
#if defined(_WIN32)
  const UINT milliseconds = remaining > UINT64_C(0x7FFFFFFF) ? 0x7FFFFFFF : (UINT)remaining;
  if (SetTimer(wake->window, 1, milliseconds, NULL) == 0) abort();
#else
  Z_AsyncHostTimer *timer = (Z_AsyncHostTimer *)malloc(sizeof(*timer));
  if (timer == NULL) abort();
  timer->wake = z_stage1_async_host_retain(wake);
  timer->generation = wake->timer_generation;
  const int64_t nanoseconds = remaining > (uint64_t)INT64_MAX / UINT64_C(1000000)
    ? INT64_MAX : (int64_t)(remaining * UINT64_C(1000000));
  dispatch_after_f(dispatch_time(DISPATCH_TIME_NOW, nanoseconds), dispatch_get_main_queue(),
    timer, z_stage1_async_host_timer_perform);
#endif
#endif
}
#endif
`);
  } else {
    output.append(`#if ${hostWakePlatforms()}
static void z_stage1_async_host_arm_timer(Z_AsyncExecutor *executor) { (void)executor; }
#endif
`);
  }
  return output.finish();
}
