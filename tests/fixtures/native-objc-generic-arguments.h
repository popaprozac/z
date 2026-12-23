#ifndef Z_NATIVE_OBJC_GENERIC_ARGUMENTS_H
#define Z_NATIVE_OBJC_GENERIC_ARGUMENTS_H
#import <Foundation/Foundation.h>
#include <stdlib.h>

static int z_generic_live = 0;

__attribute__((swift_attr("@MainActor")))
@interface ZGenericTracked : NSObject
@property(nonatomic) int tag;
- (instancetype _Nonnull)initWithTag:(int)tag NS_DESIGNATED_INITIALIZER;
- (instancetype _Nonnull)init NS_UNAVAILABLE;
@end

@implementation ZGenericTracked
- (instancetype _Nonnull)initWithTag:(int)tag {
  self = [super init];
  if (self) {
    _tag = tag;
    z_generic_live += 1;
  }
  return self;
}
- (void)dealloc { z_generic_live -= 1; }
@end

// Not main-bound, so a pool closure can read it.
@interface ZGenericPlain : NSObject
@property(nonatomic) int tag;
- (instancetype _Nonnull)initWithTag:(int)tag;
@end

@implementation ZGenericPlain
- (instancetype _Nonnull)initWithTag:(int)tag {
  self = [super init];
  if (self) {
    _tag = tag;
    z_generic_live += 1;
  }
  return self;
}
- (void)dealloc { z_generic_live -= 1; }
@end

static inline int z_generic_count(void) { return z_generic_live; }

static void z_generic_verify(void) {
  if (z_generic_live != 0) abort();
}

static inline void z_generic_watch(void) {
  atexit(z_generic_verify);
}
#endif
