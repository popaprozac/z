// Native bounded MPSC runtime emission. `await receiver.receive()` parks in
// the storage's one receive-waiter slot (the receiver is unique); async send
// waiters are a separate tier.
import { TextBuffer } from "std/text";

export function channelHandleDefinitions(in id: String): String {
  let output = TextBuffer();
  output.append(`typedef struct Z_ChannelStorage_${id} Z_ChannelStorage_${id};\n`);
  const kinds = Array<String>("Sender", "Receiver", "SyncSender", "SyncReceiver");
  for (const kind of kinds) {
    output.append(`typedef struct { Z_ChannelStorage_${id} *storage; } Z___z_Channel_${kind}_${id};\n`);
  }
  return output.finish();
}

export function channelRuntimeDeclarations(in id: String, in value: String, asyncReceive: boolean): String {
  let output = TextBuffer();
  const kinds = Array<String>("Sender", "Receiver", "SyncSender", "SyncReceiver");
  for (const kind of kinds) {
    output.append(`static __attribute__((unused)) void Z___z_Channel_${kind}_${id}_deinit(Z___z_Channel_${kind}_${id} *self);\n`);
  }
  const senders = Array<String>("Sender", "SyncSender");
  for (const kind of senders) {
    output.append(`static __attribute__((unused)) Z___z_Channel_${kind}_${id} Z___z_Channel_${kind}_${id}_retain(Z___z_Channel_${kind}_${id} self);\n`);
    output.append(`static __attribute__((unused)) void Z___z_Channel_${kind}_${id}_close(Z___z_Channel_${kind}_${id} self);\n`);
  }
  output.append(`static __attribute__((unused)) Z___z_Channel_Endpoints_${id} Z___z_Channel_Endpoints_${id}_bounded(size_t capacity);
static __attribute__((unused)) Z___z_Channel_SyncSender_${id} Z___z_Channel_Sender_${id}_sync(Z___z_Channel_Sender_${id} self);
static __attribute__((unused)) Z___z_Channel_SyncReceiver_${id} Z___z_Channel_Receiver_${id}_sync(Z___z_Channel_Receiver_${id} self);
static __attribute__((unused)) Z___z_Result_void___z_Channel_Closed_${id} Z___z_Channel_SyncSender_${id}_send(Z___z_Channel_SyncSender_${id} self, ${value} value);
static __attribute__((unused)) Z___z_Option_${id} Z___z_Channel_SyncReceiver_${id}_receive(Z___z_Channel_SyncReceiver_${id} self);
`);
  if (asyncReceive) {
    output.append(`static __attribute__((unused)) Z_AsyncInvocation z_channel_${id}_receive_start(Z_AsyncExecutor *executor, Z___z_Channel_Receiver_${id} receiver);\n`);
  }
  return output.finish();
}

// Every wake of the parked receive happens after the channel unlocks: whoever
// clears the slot under the lock owes the leaf its one report.
function appendReceiveWake(inout output: TextBuffer, asyncReceive: boolean, in unlock: String): void {
  if (!asyncReceive) {
    output.append(unlock);
    return;
  }
  output.append("  Z_AsyncTask *receive_waiter = s->receive_waiter;\n  s->receive_waiter = NULL;\n");
  output.append(unlock);
  output.append("  if (receive_waiter != NULL) z_stage1_async_report_external_completion(receive_waiter);\n");
}

export function channelRuntimeDefinitions(in id: String, in value: String, in cleanup: String, asyncReceive: boolean): String {
  let output = TextBuffer();
  output.append(`struct Z_ChannelStorage_${id} {
#if defined(_WIN32)
  SRWLOCK mutex;
  CONDITION_VARIABLE readable, writable;
#else
  pthread_mutex_t mutex;
  pthread_cond_t readable, writable;
#endif
  size_t references, senders, capacity, head, tail, length;
  bool closed;
  ${value} *items;
${asyncReceive ? "  Z_AsyncTask *receive_waiter;\n" : ""}};
static void z_channel_${id}_lock(Z_ChannelStorage_${id} *s) {
  if (s == NULL) abort();
#if defined(_WIN32)
  AcquireSRWLockExclusive(&s->mutex);
#else
  if (pthread_mutex_lock(&s->mutex) != 0) abort();
#endif
}
static void z_channel_${id}_unlock(Z_ChannelStorage_${id} *s) {
#if defined(_WIN32)
  ReleaseSRWLockExclusive(&s->mutex);
#else
  if (pthread_mutex_unlock(&s->mutex) != 0) abort();
#endif
}
static void z_channel_${id}_close(Z_ChannelStorage_${id} *s) {
  z_channel_${id}_lock(s);
  s->closed = true;
#if defined(_WIN32)
  WakeAllConditionVariable(&s->readable);
  WakeAllConditionVariable(&s->writable);
#else
  if (pthread_cond_broadcast(&s->readable) != 0) abort();
  if (pthread_cond_broadcast(&s->writable) != 0) abort();
#endif
`);
  appendReceiveWake(inout output, asyncReceive, `  z_channel_${id}_unlock(s);\n`);
  output.append(`}
static void z_channel_${id}_release(Z_ChannelStorage_${id} *s) {
  if (__atomic_sub_fetch(&s->references, 1, __ATOMIC_ACQ_REL) != 0) return;
  while (s->length > 0) {
    size_t index = s->head;
    (void)index;
    ${cleanup}
    s->head = (s->head + 1) % s->capacity;
    s->length -= 1;
  }
#if !defined(_WIN32)
  if (pthread_cond_destroy(&s->readable) != 0) abort();
  if (pthread_cond_destroy(&s->writable) != 0) abort();
  if (pthread_mutex_destroy(&s->mutex) != 0) abort();
#endif
  free(s->items);
  free(s);
}
static __attribute__((unused)) Z___z_Channel_Endpoints_${id} Z___z_Channel_Endpoints_${id}_bounded(size_t capacity) {
  if (capacity == 0 || capacity > SIZE_MAX / sizeof(${value})) abort();
  Z_ChannelStorage_${id} *s = (__typeof__(s))calloc(1, sizeof(*s));
  if (s == NULL) abort();
  s->items = (__typeof__(s->items))calloc(capacity, sizeof(${value}));
  if (s->items == NULL) { free(s); abort(); }
#if defined(_WIN32)
  InitializeSRWLock(&s->mutex);
  InitializeConditionVariable(&s->readable);
  InitializeConditionVariable(&s->writable);
#else
  if (pthread_mutex_init(&s->mutex, NULL) != 0
    || pthread_cond_init(&s->readable, NULL) != 0
    || pthread_cond_init(&s->writable, NULL) != 0) abort();
#endif
  s->references = 2;
  s->senders = 1;
  s->capacity = capacity;
  return (Z___z_Channel_Endpoints_${id}){ .sender = { .storage = s }, .receiver = { .storage = s } };
}
`);
  const kinds = Array<String>("Sender", "Receiver", "SyncSender", "SyncReceiver");
  for (const kind of kinds) {
    const sender = kind == "Sender" || kind == "SyncSender";
    output.append(`static __attribute__((unused)) void Z___z_Channel_${kind}_${id}_deinit(Z___z_Channel_${kind}_${id} *self) {
  if (self == NULL || self->storage == NULL) return;
  Z_ChannelStorage_${id} *s = self->storage;
  self->storage = NULL;
`);
    if (sender) {
      output.append(`  if (__atomic_sub_fetch(&s->senders, 1, __ATOMIC_ACQ_REL) == 0) z_channel_${id}_close(s);\n`);
    } else output.append(`  z_channel_${id}_close(s);\n`);
    output.append(`  z_channel_${id}_release(s);\n}\n`);
    if (sender) {
      output.append(`static __attribute__((unused)) Z___z_Channel_${kind}_${id} Z___z_Channel_${kind}_${id}_retain(Z___z_Channel_${kind}_${id} self) {
  if (self.storage == NULL) abort();
  __atomic_add_fetch(&self.storage->references, 1, __ATOMIC_RELAXED);
  __atomic_add_fetch(&self.storage->senders, 1, __ATOMIC_RELAXED);
  return self;
}
static __attribute__((unused)) void Z___z_Channel_${kind}_${id}_close(Z___z_Channel_${kind}_${id} self) { z_channel_${id}_close(self.storage); }
`);
    }
  }
  output.append(`static __attribute__((unused)) Z___z_Channel_SyncSender_${id} Z___z_Channel_Sender_${id}_sync(Z___z_Channel_Sender_${id} self) {
  self = Z___z_Channel_Sender_${id}_retain(self);
  return (Z___z_Channel_SyncSender_${id}){ .storage = self.storage };
}
static __attribute__((unused)) Z___z_Channel_SyncReceiver_${id} Z___z_Channel_Receiver_${id}_sync(Z___z_Channel_Receiver_${id} self) {
  if (self.storage == NULL) abort();
  return (Z___z_Channel_SyncReceiver_${id}){ .storage = self.storage };
}
static __attribute__((unused)) Z___z_Result_void___z_Channel_Closed_${id} Z___z_Channel_SyncSender_${id}_send(Z___z_Channel_SyncSender_${id} self, ${value} value) {
  Z_ChannelStorage_${id} *s = self.storage;
  z_channel_${id}_lock(s);
  while (s->length == s->capacity && !s->closed) {
#if defined(_WIN32)
    if (!SleepConditionVariableSRW(&s->writable, &s->mutex, INFINITE, 0)) abort();
#else
    if (pthread_cond_wait(&s->writable, &s->mutex) != 0) abort();
#endif
  }
  if (s->closed) {
    z_channel_${id}_unlock(s);
    return (Z___z_Result_void___z_Channel_Closed_${id}){ .tag = Z___z_Result_void___z_Channel_Closed_${id}Tag_failure, .payload = { .failure = { .value = value } } };
  }
  s->items[s->tail] = value;
  s->tail = (s->tail + 1) % s->capacity;
  s->length += 1;
#if defined(_WIN32)
  WakeConditionVariable(&s->readable);
#else
  if (pthread_cond_signal(&s->readable) != 0) abort();
#endif
`);
  appendReceiveWake(inout output, asyncReceive, `  z_channel_${id}_unlock(s);\n`);
  output.append(`  return (Z___z_Result_void___z_Channel_Closed_${id}){ .tag = Z___z_Result_void___z_Channel_Closed_${id}Tag_success };
}
static __attribute__((unused)) Z___z_Option_${id} Z___z_Channel_SyncReceiver_${id}_receive(Z___z_Channel_SyncReceiver_${id} self) {
  Z_ChannelStorage_${id} *s = self.storage;
  z_channel_${id}_lock(s);
  while (s->length == 0 && !s->closed) {
#if defined(_WIN32)
    if (!SleepConditionVariableSRW(&s->readable, &s->mutex, INFINITE, 0)) abort();
#else
    if (pthread_cond_wait(&s->readable, &s->mutex) != 0) abort();
#endif
  }
  if (s->length == 0) {
    z_channel_${id}_unlock(s);
    return (Z___z_Option_${id}){ .tag = Z___z_Option_${id}Tag_none };
  }
  ${value} value = s->items[s->head];
  s->head = (s->head + 1) % s->capacity;
  s->length -= 1;
#if defined(_WIN32)
  WakeConditionVariable(&s->writable);
#else
  if (pthread_cond_signal(&s->writable) != 0) abort();
#endif
  z_channel_${id}_unlock(s);
  return (Z___z_Option_${id}){ .tag = Z___z_Option_${id}Tag_some, .payload = { .some = value } };
}
`);
  if (asyncReceive) appendReceiveLeaf(inout output, id);
  return output.finish();
}

// `await receiver.receive()`: a leaf task on the awaiting executor that holds
// its own storage reference. Its poll completes when an item is buffered or
// the channel is closed, and otherwise parks in `receive_waiter`; a sync
// send, a close, or its own cancellation clears the slot and reports it, and
// the report polls it again. The item leaves the ring only in take_result, so
// a receive whose awaiting frame is cancelled before it resumes leaves the
// message for the next receive.
function appendReceiveLeaf(inout output: TextBuffer, in id: String): void {
  output.append(`typedef struct z_channel_${id}_receive_task {
  Z_AsyncTask task;
  Z_ChannelStorage_${id} *storage;
} z_channel_${id}_receive_task;
// Runs on the leaf's executor thread, as its poll does.
static void z_channel_${id}_receive_request_cancel(Z_AsyncTask *task) {
  Z_ChannelStorage_${id} *s = ((z_channel_${id}_receive_task *)task)->storage;
  z_channel_${id}_lock(s);
  const bool parked = s->receive_waiter == task;
  if (parked) s->receive_waiter = NULL;
  z_channel_${id}_unlock(s);
  if (parked) z_stage1_async_report_external_completion(task);
}
static void z_channel_${id}_receive_poll(Z_AsyncTask *task) {
  Z_ChannelStorage_${id} *s = ((z_channel_${id}_receive_task *)task)->storage;
  if (task->cancellation_requested) {
    task->cancelled = true;
    task->completed = true;
    return;
  }
  z_channel_${id}_lock(s);
  if (s->length > 0 || s->closed) {
    z_channel_${id}_unlock(s);
    task->completed = true;
    return;
  }
  if (s->receive_waiter != NULL) abort();
  z_stage1_async_begin_external_completion(task);
  s->receive_waiter = task;
  z_channel_${id}_unlock(s);
}
static bool z_channel_${id}_receive_failed(Z_AsyncTask *task) { (void)task; return false; }
static void z_channel_${id}_receive_take_result(Z_AsyncTask *task, void *destination) {
  Z_ChannelStorage_${id} *s = ((z_channel_${id}_receive_task *)task)->storage;
  if (destination == NULL || !task->completed || task->cancelled) abort();
  Z___z_Option_${id} result = { .tag = Z___z_Option_${id}Tag_none };
  z_channel_${id}_lock(s);
  if (s->length > 0) {
    result = (Z___z_Option_${id}){ .tag = Z___z_Option_${id}Tag_some, .payload = { .some = s->items[s->head] } };
    s->head = (s->head + 1) % s->capacity;
    s->length -= 1;
#if defined(_WIN32)
    WakeConditionVariable(&s->writable);
#else
    if (pthread_cond_signal(&s->writable) != 0) abort();
#endif
  }
  z_channel_${id}_unlock(s);
  *(Z___z_Option_${id} *)destination = result;
}
static void z_channel_${id}_receive_take_error(Z_AsyncTask *task, void *destination) { (void)task; (void)destination; }
// A popped leaf completes only after its report is drained and it polls
// again, so destroying it waits for that report.
static void z_channel_${id}_receive_destroy(Z_AsyncTask *task) {
  if (task == NULL) return;
  z_channel_${id}_receive_task *frame = (z_channel_${id}_receive_task *)task;
  task->waiter = NULL;
  if (!task->completed) {
    z_stage1_async_request_cancel(task);
    if (!task->queued && !task->external_completion) z_stage1_async_enqueue(task->executor, task);
    while (!task->completed) if (!z_stage1_async_drive_one(task->executor)) abort();
  }
  z_stage1_async_remove_queued(task);
  if (task->completion_queued) abort();
  z_channel_${id}_release(frame->storage);
  free(frame);
}
static __attribute__((unused)) Z_AsyncInvocation z_channel_${id}_receive_start(Z_AsyncExecutor *executor, Z___z_Channel_Receiver_${id} receiver) {
  if (executor == NULL || receiver.storage == NULL) abort();
  z_channel_${id}_receive_task *frame = (z_channel_${id}_receive_task *)calloc(1, sizeof(*frame));
  if (frame == NULL) abort();
  frame->task.poll = z_channel_${id}_receive_poll;
  frame->task.request_cancel = z_channel_${id}_receive_request_cancel;
  frame->task.executor = executor;
  frame->task.external_resume = true;
  __atomic_add_fetch(&receiver.storage->references, 1, __ATOMIC_RELAXED);
  frame->storage = receiver.storage;
  return (Z_AsyncInvocation){ .task = &frame->task, .failed = z_channel_${id}_receive_failed,
    .take_result = z_channel_${id}_receive_take_result, .take_error = z_channel_${id}_receive_take_error,
    .destroy = z_channel_${id}_receive_destroy, .callable_context = NULL, .release_context = NULL };
}
`);
}
