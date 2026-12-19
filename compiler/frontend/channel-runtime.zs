// Native bounded MPSC runtime emission. `await receiver.receive()` parks in
// the storage's FIFO of receive waiters; async send waiters are a separate
// tier. A oneshot channel is a capacity-one channel whose sender's first
// successful send also closes it.
import { TextBuffer } from "std/text";

export function channelHandleDefinitions(in id: String, oneshot: boolean): String {
  let output = TextBuffer();
  output.append(`typedef struct Z_ChannelStorage_${id} Z_ChannelStorage_${id};\n`);
  let kinds = Array<String>("Sender", "Receiver", "SyncSender", "SyncReceiver");
  if (oneshot) kinds.push("OneshotSender");
  for (const kind of kinds) {
    output.append(`typedef struct { Z_ChannelStorage_${id} *storage; } Z___z_Channel_${kind}_${id};\n`);
  }
  return output.finish();
}

export function channelRuntimeDeclarations(in id: String, in value: String, asyncReceive: boolean, oneshot: boolean): String {
  let output = TextBuffer();
  let kinds = Array<String>("Sender", "Receiver", "SyncSender", "SyncReceiver");
  if (oneshot) kinds.push("OneshotSender");
  for (const kind of kinds) {
    output.append(`static __attribute__((unused)) void Z___z_Channel_${kind}_${id}_deinit(Z___z_Channel_${kind}_${id} *self);\n`);
  }
  if (oneshot) output.append(`static __attribute__((unused)) Z___z_Channel_OneshotSender_${id} Z___z_Channel_OneshotSender_${id}_retain(Z___z_Channel_OneshotSender_${id} self);
static __attribute__((unused)) Z___z_Channel_OneshotEndpoints_${id} Z___z_Channel_OneshotEndpoints_${id}_oneshot(void);
static __attribute__((unused)) Z___z_Result_void___z_Channel_Closed_${id} Z___z_Channel_OneshotSender_${id}_send(Z___z_Channel_OneshotSender_${id} self, ${value} value);
`);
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

// Every wake of a parked receive happens after the channel unlocks: whoever
// unlinks a waiter under the lock owes it its one report. A send hands its
// item to the longest-parked receive; a close wakes them all.
function appendReceiveWake(inout output: TextBuffer, in id: String, asyncReceive: boolean, all: boolean, in unlock: String): void {
  if (!asyncReceive) {
    output.append(unlock);
    return;
  }
  if (!all) {
    output.append(`  z_channel_${id}_receive_task *receive_waiter = z_channel_${id}_hand_off(s);\n`);
    output.append(unlock);
    output.append("  if (receive_waiter != NULL) z_stage1_async_report_external_completion(&receive_waiter->task);\n");
    return;
  }
  output.append(`  z_channel_${id}_receive_task *receive_waiters = s->receive_head;\n  s->receive_head = NULL;\n  s->receive_tail = NULL;\n`);
  output.append(unlock);
  output.append(`  while (receive_waiters != NULL) {
    z_channel_${id}_receive_task *next = receive_waiters->next;
    z_stage1_async_report_external_completion(&receive_waiters->task);
    receive_waiters = next;
  }
`);
}

export function channelRuntimeDefinitions(in id: String, in value: String, in cleanup: String, asyncReceive: boolean, oneshot: boolean): String {
  let output = TextBuffer();
  const full = asyncReceive ? "s->length + s->held == s->capacity" : "s->length == s->capacity";
  const receiveFields = asyncReceive
    ? `  struct z_channel_${id}_receive_task *receive_head, *receive_tail;\n  size_t held;\n  uint64_t sent, *sequences;\n`
    : "";
  // Each buffered item's send order, so a held item goes back where it was.
  const sequenceAllocation = asyncReceive
    ? "  s->sequences = (uint64_t *)calloc(capacity, sizeof(uint64_t));\n  if (s->sequences == NULL) { free(s->items); free(s); abort(); }\n"
    : "";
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
${receiveFields}};
`);
  // A receive that completes holds the item it was handed until its frame
  // takes it; `held` counts those items against the capacity, so one whose
  // frame is cancelled first can go back into the ring in send order.
  if (asyncReceive) output.append(`typedef struct z_channel_${id}_receive_task {
  Z_AsyncTask task;
  Z_ChannelStorage_${id} *storage;
  struct z_channel_${id}_receive_task *next;
  bool claimed;
  ${value} value;
  uint64_t sequence;
} z_channel_${id}_receive_task;
static void z_channel_${id}_claim(Z_ChannelStorage_${id} *s, z_channel_${id}_receive_task *frame) {
  frame->value = s->items[s->head];
  frame->sequence = s->sequences[s->head];
  frame->claimed = true;
  s->head = (s->head + 1) % s->capacity;
  s->length -= 1;
  s->held += 1;
}
// Under the lock: the front item goes to the longest-parked receive, which
// the caller reports after unlocking.
static z_channel_${id}_receive_task *z_channel_${id}_hand_off(Z_ChannelStorage_${id} *s) {
  z_channel_${id}_receive_task *waiter = s->receive_head;
  if (waiter == NULL || s->length == 0) return NULL;
  s->receive_head = waiter->next;
  if (s->receive_head == NULL) s->receive_tail = NULL;
  z_channel_${id}_claim(s, waiter);
  return waiter;
}
`);
  output.append(`static void z_channel_${id}_lock(Z_ChannelStorage_${id} *s) {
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
  appendReceiveWake(inout output, id, asyncReceive, true, `  z_channel_${id}_unlock(s);\n`);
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
${asyncReceive ? "  free(s->sequences);\n" : ""}  free(s);
}
static __attribute__((unused)) Z___z_Channel_Endpoints_${id} Z___z_Channel_Endpoints_${id}_bounded(size_t capacity) {
  if (capacity == 0 || capacity > SIZE_MAX / sizeof(${value})) abort();
  Z_ChannelStorage_${id} *s = (__typeof__(s))calloc(1, sizeof(*s));
  if (s == NULL) abort();
  s->items = (__typeof__(s->items))calloc(capacity, sizeof(${value}));
  if (s->items == NULL) { free(s); abort(); }
${sequenceAllocation}#if defined(_WIN32)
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
  let kinds = Array<String>("Sender", "Receiver", "SyncSender", "SyncReceiver");
  if (oneshot) kinds.push("OneshotSender");
  for (const kind of kinds) {
    const sender = kind != "Receiver" && kind != "SyncReceiver";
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
`);
      if (kind != "OneshotSender") output.append(`static __attribute__((unused)) void Z___z_Channel_${kind}_${id}_close(Z___z_Channel_${kind}_${id} self) { z_channel_${id}_close(self.storage); }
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
  while (${full} && !s->closed) {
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
${asyncReceive ? "  s->sequences[s->tail] = s->sent++;\n" : ""}  s->tail = (s->tail + 1) % s->capacity;
  s->length += 1;
#if defined(_WIN32)
  WakeConditionVariable(&s->readable);
#else
  if (pthread_cond_signal(&s->readable) != 0) abort();
#endif
`);
  appendReceiveWake(inout output, id, asyncReceive, false, `  z_channel_${id}_unlock(s);\n`);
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
  if (oneshot) appendOneshotSend(inout output, id, value, asyncReceive);
  if (asyncReceive) appendReceiveLeaf(inout output, id);
  return output.finish();
}

// The first send buffers its value and closes the channel in one step, so it
// never waits for room; the longest-parked receive is handed the value and
// any other receive wakes to the closed channel. A later send, or one after
// the receiver is gone, finds it closed and returns its value.
function appendOneshotSend(inout output: TextBuffer, in id: String, in value: String, asyncReceive: boolean): void {
  output.append(`static __attribute__((unused)) Z___z_Channel_OneshotEndpoints_${id} Z___z_Channel_OneshotEndpoints_${id}_oneshot(void) {
  Z___z_Channel_Endpoints_${id} pair = Z___z_Channel_Endpoints_${id}_bounded(1);
  return (Z___z_Channel_OneshotEndpoints_${id}){ .sender = { .storage = pair.sender.storage }, .receiver = pair.receiver };
}
static __attribute__((unused)) Z___z_Result_void___z_Channel_Closed_${id} Z___z_Channel_OneshotSender_${id}_send(Z___z_Channel_OneshotSender_${id} self, ${value} value) {
  Z_ChannelStorage_${id} *s = self.storage;
  z_channel_${id}_lock(s);
  if (s->closed) {
    z_channel_${id}_unlock(s);
    return (Z___z_Result_void___z_Channel_Closed_${id}){ .tag = Z___z_Result_void___z_Channel_Closed_${id}Tag_failure, .payload = { .failure = { .value = value } } };
  }
  s->items[s->tail] = value;
${asyncReceive ? "  s->sequences[s->tail] = s->sent++;\n" : ""}  s->tail = (s->tail + 1) % s->capacity;
  s->length += 1;
  s->closed = true;
#if defined(_WIN32)
  WakeAllConditionVariable(&s->readable);
#else
  if (pthread_cond_broadcast(&s->readable) != 0) abort();
#endif
`);
  let unlock = `  z_channel_${id}_unlock(s);\n`;
  if (asyncReceive) {
    output.append(`  z_channel_${id}_receive_task *handed = z_channel_${id}_hand_off(s);\n`);
    unlock = `  z_channel_${id}_unlock(s);\n  if (handed != NULL) z_stage1_async_report_external_completion(&handed->task);\n`;
  }
  appendReceiveWake(inout output, id, asyncReceive, true, unlock);
  output.append(`  return (Z___z_Result_void___z_Channel_Closed_${id}){ .tag = Z___z_Result_void___z_Channel_Closed_${id}Tag_success };
}
`);
}

// `await receiver.receive()`: a leaf task on the awaiting executor that holds
// its own storage reference. Its poll completes, holding the front item, when
// one is buffered, or when the channel is closed; otherwise it parks at the
// tail of the receive FIFO. A send hands the parked head its item, a close or
// its own cancellation unlinks it, and the report polls it again. A receive
// whose awaiting frame is cancelled before taking its item puts the item back
// in send order, and the next parked receive is handed the front one.
function appendReceiveLeaf(inout output: TextBuffer, in id: String): void {
  output.append(`// Runs on the leaf's executor thread, as its poll does.
static void z_channel_${id}_receive_request_cancel(Z_AsyncTask *task) {
  z_channel_${id}_receive_task *frame = (z_channel_${id}_receive_task *)task;
  Z_ChannelStorage_${id} *s = frame->storage;
  z_channel_${id}_lock(s);
  z_channel_${id}_receive_task *previous = NULL;
  z_channel_${id}_receive_task **link = &s->receive_head;
  while (*link != NULL && *link != frame) {
    previous = *link;
    link = &(*link)->next;
  }
  const bool parked = *link == frame;
  if (parked) {
    *link = frame->next;
    if (s->receive_tail == frame) s->receive_tail = previous;
  }
  z_channel_${id}_unlock(s);
  if (parked) z_stage1_async_report_external_completion(task);
}
static void z_channel_${id}_receive_poll(Z_AsyncTask *task) {
  z_channel_${id}_receive_task *frame = (z_channel_${id}_receive_task *)task;
  Z_ChannelStorage_${id} *s = frame->storage;
  if (task->cancellation_requested) {
    task->cancelled = true;
    task->completed = true;
    return;
  }
  z_channel_${id}_lock(s);
  if (!frame->claimed && s->length > 0) z_channel_${id}_claim(s, frame);
  if (frame->claimed || s->closed) {
    z_channel_${id}_unlock(s);
    task->completed = true;
    return;
  }
  z_stage1_async_begin_external_completion(task);
  frame->next = NULL;
  if (s->receive_tail == NULL) s->receive_head = frame;
  else s->receive_tail->next = frame;
  s->receive_tail = frame;
  z_channel_${id}_unlock(s);
}
static bool z_channel_${id}_receive_failed(Z_AsyncTask *task) { (void)task; return false; }
static void z_channel_${id}_receive_take_result(Z_AsyncTask *task, void *destination) {
  z_channel_${id}_receive_task *frame = (z_channel_${id}_receive_task *)task;
  Z_ChannelStorage_${id} *s = frame->storage;
  if (destination == NULL || !task->completed || task->cancelled) abort();
  Z___z_Option_${id} result = { .tag = Z___z_Option_${id}Tag_none };
  z_channel_${id}_lock(s);
  if (frame->claimed) {
    frame->claimed = false;
    s->held -= 1;
    result = (Z___z_Option_${id}){ .tag = Z___z_Option_${id}Tag_some, .payload = { .some = frame->value } };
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
  if (frame->claimed) {
    Z_ChannelStorage_${id} *s = frame->storage;
    z_channel_${id}_lock(s);
    frame->claimed = false;
    s->held -= 1;
    // Ahead of the first buffered item sent after it.
    size_t before = 0;
    while (before < s->length && s->sequences[(s->head + before) % s->capacity] < frame->sequence) before += 1;
    s->head = (s->head + s->capacity - 1) % s->capacity;
    for (size_t index = 0; index < before; index += 1) {
      const size_t to = (s->head + index) % s->capacity, from = (to + 1) % s->capacity;
      s->items[to] = s->items[from];
      s->sequences[to] = s->sequences[from];
    }
    const size_t slot = (s->head + before) % s->capacity;
    s->items[slot] = frame->value;
    s->sequences[slot] = frame->sequence;
    s->length += 1;
#if defined(_WIN32)
    WakeConditionVariable(&s->readable);
#else
    if (pthread_cond_signal(&s->readable) != 0) abort();
#endif
`);
  appendReceiveWake(inout output, id, true, false, `    z_channel_${id}_unlock(s);\n`);
  output.append(`  }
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
