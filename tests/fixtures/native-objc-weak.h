#ifndef Z_NATIVE_OBJC_WEAK_H
#define Z_NATIVE_OBJC_WEAK_H
#import <Foundation/Foundation.h>
#include <stdint.h>

@protocol ZWeakTask <NSObject>
- (int32_t)value;
@end

@protocol ZWeakHandler <NSObject>
- (void)start:(id<ZWeakTask> _Nonnull)task;
@end

@interface ZWeakTaskObject : NSObject <ZWeakTask>
@end

@implementation ZWeakTaskObject
- (int32_t)value { return 42; }
@end

@interface ZWeakDriver : NSObject
@property(nonatomic, strong, nullable) id<ZWeakTask> kept;
- (void)drive:(id<ZWeakHandler> _Nonnull)handler keep:(BOOL)keep;
@end

@implementation ZWeakDriver
- (void)drive:(id<ZWeakHandler> _Nonnull)handler keep:(BOOL)keep {
  ZWeakTaskObject *task = [ZWeakTaskObject new];
  if (keep) self.kept = task;
  [handler start:task];
}
@end
#endif
