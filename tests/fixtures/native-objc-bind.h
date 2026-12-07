#ifndef Z_NATIVE_OBJC_BIND_H
#define Z_NATIVE_OBJC_BIND_H
#import <Foundation/Foundation.h>
#include <stdint.h>

@protocol ZBindSource <NSObject>
- (int32_t)count;
@end

@protocol ZBindDelegate <NSObject>
- (void)changed:(int32_t)value;
@end

// Two zeroing weak protocol properties, read on each call.
@interface ZBindOwner : NSObject
@property(nonatomic, weak, nullable) id<ZBindSource> source;
@property(nonatomic, weak, nullable) id<ZBindDelegate> delegate;
- (int32_t)total;
- (void)announce:(int32_t)value;
- (BOOL)bound;
@end

@implementation ZBindOwner
- (int32_t)total {
  id<ZBindSource> source = self.source;
  return source == nil ? -1 : [source count];
}
- (void)announce:(int32_t)value { [self.delegate changed:value]; }
- (BOOL)bound { return self.source != nil || self.delegate != nil; }
@end
#endif
