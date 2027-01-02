#ifndef Z_NATIVE_NSOBJECT_SUBCLASS_H
#define Z_NATIVE_NSOBJECT_SUBCLASS_H
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
@interface ZPost : NSObject
// Calls `ended:`, as the sender of an action or a notification does.
+ (void)end:(id)target with:(ZPost *)post;
+ (BOOL)is:(id)left equalTo:(id)right;
+ (void)keep:(id)object;
+ (void)dropElsewhere;
@end

@protocol ZEnding
- (void)ended:(ZPost *)post;
@end

static id _Nullable z_post_kept;

@implementation ZPost
+ (void)end:(id)target with:(ZPost *)post { [(id<ZEnding>)target ended:post]; }
+ (BOOL)is:(id)left equalTo:(id)right { return [left isEqual:right]; }
+ (void)keep:(id)object { z_post_kept = object; }
+ (void)dropElsewhere {
  dispatch_semaphore_t done = dispatch_semaphore_create(0);
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
    z_post_kept = nil;
    dispatch_semaphore_signal(done);
  });
  dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
}
@end
NS_ASSUME_NONNULL_END
#endif
