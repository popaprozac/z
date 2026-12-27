#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Nothing says whether two threads may use one of these at once.
@interface ZBTPlain : NSObject
@property(nonatomic) int value;
@end

// The header says they may.
NS_SWIFT_SENDABLE
@interface ZBTSafe : NSObject
@property(nonatomic, readonly) int value;
@end

// The contract says they may.
@interface ZBTPromised : NSObject
@property(nonatomic, readonly) int value;
@end

// Only the main thread may use these.
NS_SWIFT_UI_ACTOR
@interface ZBTMainOnly : NSObject
+ (int)value;
@end

@interface ZBT : NSObject
// Eight threads call the block at once.
+ (void)everywhere:(int)times handler:(void (^)(int value))handler;
+ (void)onceElsewhere:(void (^)(int value))handler;
+ (void)callerHere:(void (^)(int value))handler;
+ (void)callerElsewhere:(void (^)(int value))handler;
// No contract says which thread calls these two.
+ (void)here:(void (^)(int value))handler;
+ (void)elsewhere:(void (^)(int value))handler;
// Calls the block here and keeps it, until another thread lets go of it.
+ (void)keep:(void (^)(int value))handler;
+ (void)dropElsewhere;
// Runs what was sent to the main thread.
+ (void)settle;
@end

NS_ASSUME_NONNULL_END

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wnullability-completeness"
@implementation ZBTPlain
@end
@implementation ZBTSafe
- (int)value { return 3; }
@end
@implementation ZBTPromised
- (int)value { return 4; }
@end
@implementation ZBTMainOnly
+ (int)value { return 5; }
@end

static void (^ZBTKept)(int);

@implementation ZBT
+ (void)onAnotherThread:(void (^)(void))work {
  dispatch_semaphore_t done = dispatch_semaphore_create(0);
  NSThread *thread = [[NSThread alloc] initWithBlock:^{ @autoreleasepool { work(); } dispatch_semaphore_signal(done); }];
  [thread start];
  dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
}
+ (void)everywhere:(int)times handler:(void (^)(int))handler {
  dispatch_group_t group = dispatch_group_create();
  for (int each = 0; each < 8; each++) {
    dispatch_group_enter(group);
    [NSThread detachNewThreadWithBlock:^{ for (int n = 0; n < times; n++) handler(each); dispatch_group_leave(group); }];
  }
  dispatch_group_wait(group, DISPATCH_TIME_FOREVER);
}
+ (void)onceElsewhere:(void (^)(int))handler { [self onAnotherThread:^{ handler(7); }]; }
+ (void)callerHere:(void (^)(int))handler { handler(1); handler(2); }
+ (void)callerElsewhere:(void (^)(int))handler { [self onAnotherThread:^{ handler(3); }]; }
+ (void)here:(void (^)(int))handler { handler(1); handler(2); }
+ (void)elsewhere:(void (^)(int))handler { [self onAnotherThread:^{ handler(3); }]; }
+ (void)keep:(void (^)(int))handler { ZBTKept = [handler copy]; handler(6); }
+ (void)dropElsewhere { [self onAnotherThread:^{ ZBTKept = nil; }]; }
+ (void)settle { CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, false); }
@end
#pragma clang diagnostic pop
