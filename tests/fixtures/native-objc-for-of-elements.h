#ifndef Z_NATIVE_OBJC_FOR_OF_ELEMENTS_H
#define Z_NATIVE_OBJC_FOR_OF_ELEMENTS_H
#import <Foundation/Foundation.h>
#include <stdlib.h>

static int z_for_of_live = 0;

@interface ZForOfItem : NSObject
@property(nonatomic) int tag;
@end

@implementation ZForOfItem
- (instancetype _Nonnull)init {
  self = [super init];
  if (self) z_for_of_live += 1;
  return self;
}
- (void)dealloc { z_for_of_live -= 1; }
@end

static inline int z_for_of_count(void) { return z_for_of_live; }

static void z_for_of_verify(void) {
  if (z_for_of_live != 0) abort();
}

static inline void z_for_of_watch(void) {
  atexit(z_for_of_verify);
}
#endif
