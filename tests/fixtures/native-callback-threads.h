#ifndef Z_NATIVE_CALLBACK_THREADS_H
#define Z_NATIVE_CALLBACK_THREADS_H

#include <stddef.h>
#include <stdint.h>
#if defined(_WIN32)
#include <windows.h>
#else
#include <pthread.h>
#endif

typedef int32_t (*z_ct_event)(int32_t value, void *data);
typedef void (*z_ct_release)(void *data);

// What a library keeps between calls, and the work it gives another thread.
static z_ct_event z_ct_kept_handler;
static void *z_ct_kept_data;
static z_ct_release z_ct_kept_release;

static inline int32_t z_ct_fire(int32_t value) { return z_ct_kept_handler(value, z_ct_kept_data); }
static inline void z_ct_drop(void) { z_ct_kept_release(z_ct_kept_data); z_ct_kept_handler = NULL; }

static inline void z_ct_on_event(z_ct_event handler, void *data, z_ct_release release) {
  z_ct_kept_handler = handler; z_ct_kept_data = data; z_ct_kept_release = release;
}
static inline void z_ct_on_plain_event(z_ct_event handler, void *data, z_ct_release release) {
  z_ct_on_event(handler, data, release);
}
static inline void z_ct_on_any_event(z_ct_event handler, void *data, z_ct_release release) {
  z_ct_on_event(handler, data, release);
}

#if defined(_WIN32)
static DWORD WINAPI z_ct_thread(LPVOID work) { ((void (*)(void))work)(); return 0; }
static inline void z_ct_run_elsewhere(void (*work)(void)) {
  HANDLE thread = CreateThread(NULL, 0, z_ct_thread, (LPVOID)work, 0, NULL);
  WaitForSingleObject(thread, INFINITE);
  CloseHandle(thread);
}
#else
static void *z_ct_thread(void *work) { ((void (*)(void))work)(); return NULL; }
static inline void z_ct_run_elsewhere(void (*work)(void)) {
  pthread_t thread;
  pthread_create(&thread, NULL, z_ct_thread, (void *)work);
  pthread_join(thread, NULL);
}
#endif

static void z_ct_fire_five(void) { (void)z_ct_fire(5); }
static inline void z_ct_fire_elsewhere(void) { z_ct_run_elsewhere(z_ct_fire_five); }
static inline void z_ct_drop_elsewhere(void) { z_ct_run_elsewhere(z_ct_drop); }

static inline int32_t z_ct_visit(z_ct_event visit, void *data) { return visit(1, data) + visit(2, data); }
static inline void z_ct_visit_elsewhere(z_ct_event visit, void *data) {
  z_ct_kept_handler = visit;
  z_ct_kept_data = data;
  z_ct_run_elsewhere(z_ct_fire_five);
}

#endif
