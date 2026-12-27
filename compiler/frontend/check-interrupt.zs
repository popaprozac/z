// Lets a server stop a long check when its client sends something. The check
// asks between modules and between functions, so nothing it is part way
// through is left behind; what it returns once stopped is only fit to be
// dropped.

// Operation 0 stops watching standard input and answers whether a check was
// stopped, 1 starts watching, 2 answers whether to stop, and 3 whether input
// arrives within `milliseconds`. No public std API waits with a timeout, so
// this compiler-private helper declares the POSIX `poll` it needs, with a
// `struct pollfd` laid out the same way; the prototype takes `void *` so no
// local type is part of a function type, which C++ would reject. A poll
// failure reports input, so the read that follows reports the error.
// shortcut: Windows reports no input, so a check there starts as soon as the
// queued messages are handled and runs to its end; wait on the console handle
// when Windows matters.
@raw(c)
function interruptStep(operation: i32, milliseconds: i32): i32 {
  static int watching = 0;
  static int stopped = 0;
  if (operation == 0) {
    const int answer = stopped;
    watching = 0;
    stopped = 0;
    return answer;
  }
  if (operation == 1) {
    watching = 1;
    stopped = 0;
    return 0;
  }
  if (operation == 2 && (!watching || stopped)) return stopped;
#if defined(_WIN32)
  (void)milliseconds;
  return 0;
#else
#if defined(__APPLE__)
  typedef unsigned int z_check_descriptor_count;
#else
  typedef unsigned long z_check_descriptor_count;
#endif
  struct z_check_poll_descriptor { int fd; short events; short revents; };
  extern int poll(void *descriptors, z_check_descriptor_count count, int timeout);
  struct z_check_poll_descriptor input = { 0, 1, 0 };
  const int ready = poll(&input, 1, milliseconds) != 0;
  if (operation == 2) stopped = ready;
  return ready;
#endif
}

// Whether standard input has bytes to read within `milliseconds`.
export function inputReadyWithin(milliseconds: i32): boolean {
  return interruptStep(3, milliseconds) != 0;
}

// From here until `endInterruptibleCheck`, input on standard input stops the
// check.
export function beginInterruptibleCheck(): void {
  const _ = interruptStep(1, 0);
}

// Whether input stopped the check since `beginInterruptibleCheck`.
export function endInterruptibleCheck(): boolean {
  return interruptStep(0, 0) != 0;
}

// Whether the check should stop: always false unless a server watches.
export function checkInterrupted(): boolean {
  return interruptStep(2, 0) != 0;
}
