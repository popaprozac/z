import { TextBuffer } from "std/text";
import { conditionWait } from "./async-executor-wait-runtime.zs";

// Whom a task on main works for: a worker, by its number, or the program
// itself, 1. What a task starts works for the same one, and a worker knows
// whose work started it.
export function workerRequestRuntime(): String {
  return `#ifdef __cplusplus
static thread_local uint64_t z_stage1_requester = 1;
#else
static _Thread_local uint64_t z_stage1_requester = 1;
#endif
typedef struct Z_WorkerLine {
  uint64_t number;
  uint64_t parent;
  struct Z_WorkerLine *next;
} Z_WorkerLine;
static Z_WorkerLine *z_stage1_workers = NULL;
static uint64_t z_stage1_last_worker = 1;
#if defined(_WIN32)
static SRWLOCK z_stage1_workers_mutex = SRWLOCK_INIT;
static void z_stage1_workers_lock(void) { AcquireSRWLockExclusive(&z_stage1_workers_mutex); }
static void z_stage1_workers_unlock(void) { ReleaseSRWLockExclusive(&z_stage1_workers_mutex); }
#else
static pthread_mutex_t z_stage1_workers_mutex = PTHREAD_MUTEX_INITIALIZER;
static void z_stage1_workers_lock(void) { if (pthread_mutex_lock(&z_stage1_workers_mutex) != 0) abort(); }
static void z_stage1_workers_unlock(void) { if (pthread_mutex_unlock(&z_stage1_workers_mutex) != 0) abort(); }
#endif
// Listed from before its thread starts until it has been joined.
static __attribute__((unused)) void z_stage1_worker_add(Z_WorkerLine *worker) {
  z_stage1_workers_lock();
  z_stage1_last_worker += 1;
  worker->number = z_stage1_last_worker;
  worker->parent = z_stage1_requester;
  worker->next = z_stage1_workers;
  z_stage1_workers = worker;
  z_stage1_workers_unlock();
}
// Workers it leaves running then count as started by its parent.
static __attribute__((unused)) void z_stage1_worker_remove(Z_WorkerLine *worker) {
  z_stage1_workers_lock();
  Z_WorkerLine **link = &z_stage1_workers;
  while (*link != NULL) {
    if (*link == worker) {
      *link = worker->next;
      continue;
    }
    if ((*link)->parent == worker->number) (*link)->parent = worker->parent;
    link = &(*link)->next;
  }
  z_stage1_workers_unlock();
}
static __attribute__((unused)) bool z_stage1_async_is_main_thread(void);
static __attribute__((unused)) void z_stage1_async_main_serve(uint64_t worker);

`;
}

// What a wait for a worker runs when main is already running a task.
export function mainServeRuntime(timers: boolean): String {
  let output = TextBuffer();
  output.append(`// Whether the worker, or one started for it, asked for this. A worker's number
// is above its parent's.
static bool z_stage1_worker_asked(uint64_t requester, uint64_t worker) {
  if (requester <= worker) return requester == worker;
  z_stage1_workers_lock();
  while (requester > worker) {
    const Z_WorkerLine *line = z_stage1_workers;
    while (line != NULL && line->number != requester) line = line->next;
    requester = line == NULL ? 0 : line->parent;
  }
  z_stage1_workers_unlock();
  return requester == worker;
}

static Z_AsyncTask *z_stage1_async_next_for(Z_AsyncExecutor *executor, uint64_t worker) {
  Z_AsyncTask *task = executor->head;
  while (task != NULL && !z_stage1_worker_asked(task->requester, worker)) task = task->next;
  return task;
}

// One step of a wait for a worker inside a poll on main. It runs only what
// that worker asked main for, directly or through workers it started: anything
// else could change what the waiting code is using, and stays queued.
static void z_stage1_async_main_serve(uint64_t worker) {
  Z_AsyncExecutor *executor = z_stage1_main_executor;
  Z_AsyncTask *completed = NULL;
  Z_AsyncTask *posted = NULL;
  Z_AsyncTask *cancelled = NULL;
  z_stage1_async_external_lock(executor);
  for (;;) {
    Z_AsyncTask **end = &completed;
    Z_AsyncTask **link = &executor->external_completions;
    while (*link != NULL) {
      Z_AsyncTask *task = *link;
      if (!z_stage1_worker_asked(task->requester, worker)) {
        link = &task->completion_next;
        continue;
      }
      *link = task->completion_next;
      task->completion_next = NULL;
      task->completion_queued = false;
      *end = task;
      end = &task->completion_next;
    }
    Z_AsyncTask *last = NULL;
    end = &posted;
    link = &executor->posted_head;
    while (*link != NULL) {
      Z_AsyncTask *task = *link;
      if (!z_stage1_worker_asked(task->requester, worker)) {
        last = task;
        link = &task->posted_next;
        continue;
      }
      *link = task->posted_next;
      task->posted_next = NULL;
      *end = task;
      end = &task->posted_next;
    }
    executor->posted_tail = last;
    end = &cancelled;
    link = &executor->cancellations;
    while (*link != NULL) {
      Z_AsyncTask *task = *link;
      if (!z_stage1_worker_asked(task->requester, worker)) {
        link = &task->cancel_next;
        continue;
      }
      *link = task->cancel_next;
      task->cancel_next = NULL;
      *end = task;
      end = &task->cancel_next;
    }
    if (completed != NULL || posted != NULL || cancelled != NULL) break;
    if (z_stage1_async_next_for(executor, worker) != NULL) break;
`);
  if (timers) output.append(`    const Z_AsyncTask *timer = executor->timers;
    while (timer != NULL && !z_stage1_worker_asked(timer->requester, worker)) timer = timer->timer_next;
    if (timer != NULL && timer->wake_at_ms <= z_stage1_async_now_ms()) break;
`);
  output.append(conditionWait(timers, "timer"));
  output.append(`  }
  z_stage1_async_external_unlock(executor);
  (void)z_stage1_async_settle(executor, completed, posted, cancelled);
`);
  if (timers) output.append(`  const uint64_t due = z_stage1_async_now_ms();
  Z_AsyncTask **waiting = &executor->timers;
  while (*waiting != NULL && (*waiting)->wake_at_ms <= due) {
    Z_AsyncTask *task = *waiting;
    if (!z_stage1_worker_asked(task->requester, worker)) {
      waiting = &task->timer_next;
      continue;
    }
    *waiting = task->timer_next;
    task->timer_scheduled = false;
    task->timer_next = NULL;
    z_stage1_async_enqueue(executor, task);
  }
`);
  output.append(`  Z_AsyncTask *ready = z_stage1_async_next_for(executor, worker);
  if (ready == NULL) return;
  z_stage1_async_remove_queued(ready);
  z_stage1_async_poll_task(executor, ready);
}

`);
  return output.finish();
}
