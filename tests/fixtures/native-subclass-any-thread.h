#ifndef Z_NATIVE_SUBCLASS_ANY_THREAD_H
#define Z_NATIVE_SUBCLASS_ANY_THREAD_H
#import <Foundation/Foundation.h>
#include <stdbool.h>

// A class for the main thread that, as AppKit does while it prints, asks some
// things of itself on another thread.
__attribute__((swift_attr("@MainActor")))
@interface ZPrinted : NSObject
- (instancetype _Nonnull)init NS_DESIGNATED_INITIALIZER;
- (int)rows;
- (int)rowsInColumn:(int)column;
@end

@implementation ZPrinted
// Asks before the Z constructor is done: the answer is this class's own.
- (instancetype _Nonnull)init {
  self = [super init];
  if (self && [self rows] != -1) abort();
  return self;
}
- (int)rows { return -1; }
- (int)rowsInColumn:(int)column { return column; }
@end

// What `rows` and `rowsInColumn:` add up to on `threads` other threads at once, each asking `times` times.
static inline long z_rows_elsewhere(ZPrinted *_Nonnull printed, int threads, int times) {
  __block long sum = 0;
  dispatch_group_t group = dispatch_group_create();
  for (int thread = 0; thread < threads; thread += 1) {
    dispatch_group_enter(group);
    [NSThread detachNewThreadWithBlock:^{
      long own = 0;
      for (int time = 0; time < times; time += 1) {
        if ([NSThread isMainThread]) abort();
        own += [printed rows] + [printed rowsInColumn:2];
      }
      @synchronized(group) { sum += own; }
      dispatch_group_leave(group);
    }];
  }
  dispatch_group_wait(group, DISPATCH_TIME_FOREVER);
  return sum;
}
#endif
