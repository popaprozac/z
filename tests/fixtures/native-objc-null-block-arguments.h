#ifndef Z_NATIVE_OBJC_NULL_BLOCK_ARGUMENTS_H
#define Z_NATIVE_OBJC_NULL_BLOCK_ARGUMENTS_H
#import <Foundation/Foundation.h>

#define Z_UI_ACTOR __attribute__((swift_attr("@UIActor")))

NS_ASSUME_NONNULL_BEGIN
@interface ZBlockTaker : NSObject
- (int)optional:(void (^ _Nullable)(int value))handler;
- (int)attributed:(int)seed handler:(Z_UI_ACTOR void (^ _Nullable)(int value))handler;
- (int)required:(void (^)(int value))handler;
@end
NS_ASSUME_NONNULL_END

@implementation ZBlockTaker
- (int)optional:(void (^ _Nullable)(int))handler {
  if (handler == nil) return 0;
  handler(4);
  return 1;
}
- (int)attributed:(int)seed handler:(void (^ _Nullable)(int))handler {
  if (handler == nil) return seed;
  handler(seed);
  return seed + 1;
}
- (int)required:(void (^ _Nonnull)(int))handler {
  handler(9);
  return 2;
}
@end
#endif
