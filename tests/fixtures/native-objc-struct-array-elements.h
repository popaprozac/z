#ifndef Z_NATIVE_OBJC_STRUCT_ARRAY_ELEMENTS_H
#define Z_NATIVE_OBJC_STRUCT_ARRAY_ELEMENTS_H
#import <Foundation/Foundation.h>
#include <stdlib.h>

static int z_tracked_live = 0;

@interface ZTracked : NSObject
@property(nonatomic) int tag;
@end

@implementation ZTracked
- (instancetype _Nonnull)init {
  self = [super init];
  if (self) z_tracked_live += 1;
  return self;
}
- (void)dealloc { z_tracked_live -= 1; }
@end

static inline int z_tracked_count(void) { return z_tracked_live; }

static void z_tracked_verify(void) {
  if (z_tracked_live != 0) abort();
}

static inline void z_tracked_watch(void) {
  atexit(z_tracked_verify);
}
#endif
