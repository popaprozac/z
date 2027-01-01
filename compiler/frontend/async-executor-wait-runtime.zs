import { TextBuffer } from "std/text";

// The owner thread manages timers; external publishers share only the completion
// queue and count under external_mutex. Wait on either source, never read that
// queue unlocked or treat a spurious wake as executor exhaustion.
export function asyncExecutorWaitRuntime(timers: boolean, hops: boolean, runLoop: boolean): String {
  let output = TextBuffer();
  output.append(`
static void z_stage1_async_init_condition(Z_AsyncExecutor *executor) {
#if defined(_WIN32)
  InitializeConditionVariable(&executor->external_condition);
#elif defined(__APPLE__)
  if (pthread_cond_init(&executor->external_condition, NULL) != 0) abort();
#else
`);
  if (timers) output.append(`
  pthread_condattr_t attributes;
  if (pthread_condattr_init(&attributes) != 0) abort();
  if (pthread_condattr_setclock(&attributes, CLOCK_MONOTONIC) != 0) abort();
  if (pthread_cond_init(&executor->external_condition, &attributes) != 0) abort();
  if (pthread_condattr_destroy(&attributes) != 0) abort();
`);
  else output.append("  if (pthread_cond_init(&executor->external_condition, NULL) != 0) abort();\n");
  output.append(`
#endif
}
static bool z_stage1_async_wait_for_work(Z_AsyncExecutor *executor) {
  z_stage1_async_external_lock(executor);
  if (executor->external_completions == NULL && executor->active_external_callbacks == 0
`);
  if (timers) output.append("      && executor->timers == NULL\n");
  // Posted tasks and cross-thread cancellations are work too.
  if (hops) output.append("      && executor->posted_head == NULL && executor->cancellations == NULL\n");
  output.append(`
  ) {
    z_stage1_async_external_unlock(executor);
    return false;
  }
  if (executor->external_completions == NULL`);
  if (hops) output.append(" && executor->posted_head == NULL && executor->cancellations == NULL");
  output.append(`) {
`);
  if (runLoop) {
    // Counted before the unlock: a wake published after the check above
    // then signals the run loop's source.
    output.append(`
#if defined(__APPLE__)
    if (z_stage1_main_run_loop_waits_here()) {
      double seconds = 1.0e10;
`);
    if (timers) output.append(`      if (executor->timers != NULL) {
        const uint64_t now = z_stage1_async_now_ms();
        const uint64_t deadline_ms = executor->timers->wake_at_ms;
        seconds = deadline_ms > now ? (double)(deadline_ms - now) / 1000.0 : 0.0;
      }
`);
    output.append(`      z_stage1_main_run_loop_enter();
      z_stage1_async_external_unlock(executor);
      z_stage1_main_run_loop_wait(seconds);
      return true;
    }
#endif
`);
  }
  output.append(conditionWait(timers, "executor->timers"));
  output.append(`  }
  z_stage1_async_external_unlock(executor);
  // Timeout and spurious wakes both require another predicate check by the
  // driver. False is reserved for no remaining source of work.
  return true;
}

`);
  return output.finish();
}

// Sleeps until the executor is signaled or `timer`, when there is one, is due.
// With the executor's external lock held.
export function conditionWait(timers: boolean, in timer: String): String {
  let output = TextBuffer();
  if (timers) {
    output.append(`
    if (${timer} != NULL) {
      const uint64_t now = z_stage1_async_now_ms();
      const uint64_t deadline_ms = ${timer}->wake_at_ms;
      const uint64_t remaining = deadline_ms > now ? deadline_ms - now : 0;
#if defined(_WIN32)
      const DWORD timeout = remaining >= (uint64_t)INFINITE ? INFINITE - 1 : (DWORD)remaining;
      if (!SleepConditionVariableCS(&executor->external_condition, &executor->external_mutex, timeout)
          && GetLastError() != ERROR_TIMEOUT) abort();
#else
      // Bound conversion to time_t even for a saturated language-level delay.
      const uint64_t chunk = remaining > UINT64_C(86400000) ? UINT64_C(86400000) : remaining;
      struct timespec deadline = {
        .tv_sec = (time_t)(chunk / UINT64_C(1000)),
        .tv_nsec = (long)((chunk % UINT64_C(1000)) * UINT64_C(1000000))
      };
#if defined(__APPLE__)
      const int waited = pthread_cond_timedwait_relative_np(
        &executor->external_condition, &executor->external_mutex, &deadline);
#else
      struct timespec clock;
      if (clock_gettime(CLOCK_MONOTONIC, &clock) != 0) abort();
      deadline.tv_sec += clock.tv_sec;
      deadline.tv_nsec += clock.tv_nsec;
      if (deadline.tv_nsec >= 1000000000L) {
        deadline.tv_sec += 1;
        deadline.tv_nsec -= 1000000000L;
      }
      const int waited = pthread_cond_timedwait(
        &executor->external_condition, &executor->external_mutex, &deadline);
#endif
      if (waited != 0 && waited != ETIMEDOUT) abort();
#endif
    } else
`);
  }
  output.append(`
    {
#if defined(_WIN32)
      if (!SleepConditionVariableCS(&executor->external_condition, &executor->external_mutex, INFINITE)) abort();
#else
      if (pthread_cond_wait(&executor->external_condition, &executor->external_mutex) != 0) abort();
#endif
    }
`);
  return output.finish();
}

// On Apple, main waits for Z work inside its run loop in a program that
// imports foreign code, so main-queue blocks, main-run-loop timers, and
// delegates run meanwhile. Only outside every poll on main: nothing the loop
// runs can then poll an executor while one of its frames is still executing.
// A wake signals one source on the main run loop; the program still exits
// when main returns, whatever main-queue work is left.
export function mainRunLoopWaitRuntime(): String {
  return `#if defined(__APPLE__)
static __thread size_t z_stage1_async_poll_depth = 0;
static CFRunLoopSourceRef z_stage1_main_run_loop_source = NULL;
static size_t z_stage1_main_run_loop_waits = 0;
static void z_stage1_main_run_loop_perform(void *info) { (void)info; }
static __attribute__((unused)) bool z_stage1_main_run_loop_waits_here(void) {
  return pthread_main_np() != 0 && z_stage1_async_poll_depth == 0;
}
// Before the waiter releases what guards its check.
static __attribute__((unused)) void z_stage1_main_run_loop_enter(void) {
  if (z_stage1_main_run_loop_source == NULL) {
    CFRunLoopSourceContext context;
    memset(&context, 0, sizeof(context));
    context.perform = z_stage1_main_run_loop_perform;
    z_stage1_main_run_loop_source = CFRunLoopSourceCreate(NULL, 0, &context);
    if (z_stage1_main_run_loop_source == NULL) abort();
    CFRunLoopAddSource(CFRunLoopGetMain(), z_stage1_main_run_loop_source, kCFRunLoopCommonModes);
  }
  __atomic_add_fetch(&z_stage1_main_run_loop_waits, 1, __ATOMIC_SEQ_CST);
}
static void z_stage1_main_run_loop_wake(void) {
  CFRunLoopSourceSignal(z_stage1_main_run_loop_source);
  CFRunLoopWakeUp(CFRunLoopGetMain());
}
// From any thread, with the woken executor's lock held.
static __attribute__((unused)) void z_stage1_main_run_loop_signal(void) {
  if (__atomic_load_n(&z_stage1_main_run_loop_waits, __ATOMIC_SEQ_CST) != 0) z_stage1_main_run_loop_wake();
}
// Returns once the loop has handled a source (a wake, a main-queue block) or
// the timeout has passed.
static __attribute__((unused)) void z_stage1_main_run_loop_wait(double seconds) {
  CFRunLoopRunInMode(kCFRunLoopDefaultMode, seconds, true);
  // A wait nested in a callback of an outer one may have taken its wake.
  if (__atomic_sub_fetch(&z_stage1_main_run_loop_waits, 1, __ATOMIC_SEQ_CST) != 0) z_stage1_main_run_loop_wake();
}
#endif
`;
}
