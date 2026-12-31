// Strict C11 on Linux declares nanosleep only for a POSIX program.
#if !defined(_WIN32)
#define _POSIX_C_SOURCE 200809L
#endif
#include "mainwork.h"
#include "host.h"

#include <stddef.h>
#include <stdio.h>

#if defined(_WIN32)
#include <windows.h>
typedef HANDLE host_thread;
typedef DWORD host_identity;
#define HOST_THREAD(name) static DWORD WINAPI name(LPVOID context)
static host_identity host_self(void) { return GetCurrentThreadId(); }
static bool host_same(host_identity left, host_identity right) { return left == right; }
static void host_sleep(int32_t milliseconds) { Sleep((DWORD)milliseconds); }
static bool host_start(host_thread *thread, LPTHREAD_START_ROUTINE run) {
  *thread = CreateThread(NULL, 0, run, NULL, 0, NULL);
  return *thread != NULL;
}
static void host_join(host_thread thread) {
  WaitForSingleObject(thread, INFINITE);
  CloseHandle(thread);
}
#else
#include <pthread.h>
#include <time.h>
typedef pthread_t host_thread;
typedef pthread_t host_identity;
#define HOST_THREAD(name) static void *name(void *context)
static host_identity host_self(void) { return pthread_self(); }
static bool host_same(host_identity left, host_identity right) { return pthread_equal(left, right) != 0; }
static void host_sleep(int32_t milliseconds) {
  struct timespec pause = { milliseconds / 1000, (long)(milliseconds % 1000) * 1000000L };
  nanosleep(&pause, NULL);
}
static bool host_start(host_thread *thread, void *(*run)(void *)) {
  return pthread_create(thread, NULL, run, NULL) == 0;
}
static void host_join(host_thread thread) { pthread_join(thread, NULL); }
#endif

static host_identity main_thread;
static bool answered;
static mainwork_runtime_status elsewhere;

void host_show(const char *text) {
  printf("%s%s\n", text, host_same(host_self(), main_thread) ? "" : " (off main)");
  fflush(stdout);
}

static bool host_is_main(void *context) {
  (void)context;
  return host_same(host_self(), main_thread);
}

#if defined(__APPLE__)
static bool host_claims_main(void *context) {
  (void)context;
  return true;
}
#endif

static void host_release(void *context, void *value, void (*finalize)(void *value)) {
  (void)context;
  finalize(value);
}

static const mainwork_runtime_config config = {
  .enqueue_release = host_release,
  .is_main_thread = host_is_main,
};

HOST_THREAD(start_elsewhere) {
  (void)context;
  elsewhere = mainwork_runtime_initialize(&config);
#if defined(__APPLE__)
  // macOS knows its main thread, so a wrong answer is refused too.
  const mainwork_runtime_config claimed = {
    .enqueue_release = host_release,
    .is_main_thread = host_claims_main,
  };
  if (elsewhere == MAINWORK_RUNTIME_WRONG_THREAD) elsewhere = mainwork_runtime_initialize(&claimed);
#endif
  return 0;
}

HOST_THREAD(ask) {
  (void)context;
  mainwork_ask();
  __atomic_store_n(&answered, true, __ATOMIC_RELEASE);
  return 0;
}

HOST_THREAD(stop_elsewhere) {
  (void)context;
  elsewhere = mainwork_runtime_shutdown();
  return 0;
}

int main(void) {
  main_thread = host_self();
  host_thread thread;
  const mainwork_runtime_config unnamed = { .enqueue_release = host_release };
  printf("no main thread: %d\n", mainwork_runtime_initialize(&unnamed) == MAINWORK_RUNTIME_INVALID_CONFIG);
  if (!host_start(&thread, start_elsewhere)) return 1;
  host_join(thread);
  printf("started elsewhere: %d\n", elsewhere == MAINWORK_RUNTIME_WRONG_THREAD);
  printf("started: %d\n", mainwork_runtime_initialize(&config) == MAINWORK_RUNTIME_OK);

  // The two steps are timers, so main has one due until both have run: then
  // only the job that shutdown cancels is left.
  int32_t next = mainwork_drain();
  while (next >= 0 && next < 1000) {
    host_sleep(next);
    next = mainwork_drain();
  }

  if (!host_start(&thread, ask)) return 2;
  while (!__atomic_load_n(&answered, __ATOMIC_ACQUIRE)) {
    mainwork_drain();
    host_sleep(1);
  }
  host_join(thread);

  if (!host_start(&thread, stop_elsewhere)) return 3;
  host_join(thread);
  printf("stopped elsewhere: %d\n", elsewhere == MAINWORK_RUNTIME_WRONG_THREAD);
  printf("stopped: %d\n", mainwork_runtime_shutdown() == MAINWORK_RUNTIME_OK);
  printf("stopped again: %d\n", mainwork_runtime_shutdown() == MAINWORK_RUNTIME_SHUT_DOWN);
  return 0;
}
