#ifndef Z_NATIVE_OBJC_CLOSURE_CAPTURES_H
#define Z_NATIVE_OBJC_CLOSURE_CAPTURES_H
#import <Foundation/Foundation.h>
#include <stdlib.h>

static int z_capture_live = 0;

@interface ZShape : NSObject
@end

@interface ZNamed : ZShape
@property(nonatomic) int length;
@end

@implementation ZShape
- (instancetype _Nonnull)init {
  self = [super init];
  if (self) z_capture_live += 1;
  return self;
}
- (void)dealloc { z_capture_live -= 1; }
@end

@implementation ZNamed
@end

static inline int z_capture_count(void) { return z_capture_live; }

static void z_capture_verify(void) {
  if (z_capture_live != 0) abort();
}

static inline void z_capture_watch(void) {
  atexit(z_capture_verify);
}
#endif
