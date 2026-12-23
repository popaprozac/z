#ifndef Z_NATIVE_OBJC_OPTION_READS_H
#define Z_NATIVE_OBJC_OPTION_READS_H
#import <Foundation/Foundation.h>
#include <stdlib.h>

static int z_option_live = 0;

@protocol ZTagged <NSObject>
@property(nonatomic, readonly) int tag;
@end

@protocol ZTaggedVisitor <NSObject>
- (void)visit:(id<ZTagged> _Nonnull)tagged;
@end

@interface ZOptionTracked : NSObject <ZTagged>
@property(nonatomic) int tag;
+ (void)send:(int)tag to:(id<ZTaggedVisitor> _Nonnull)visitor;
@end

@implementation ZOptionTracked
- (instancetype _Nonnull)init {
  self = [super init];
  if (self) z_option_live += 1;
  return self;
}
+ (void)send:(int)tag to:(id<ZTaggedVisitor> _Nonnull)visitor {
  ZOptionTracked *tracked = [ZOptionTracked new];
  tracked.tag = tag;
  [visitor visit:tracked];
}
- (void)dealloc { z_option_live -= 1; }
@end

static inline int z_option_count(void) { return z_option_live; }

static void z_option_verify(void) {
  if (z_option_live != 0) abort();
}

static inline void z_option_watch(void) {
  atexit(z_option_verify);
}
#endif
