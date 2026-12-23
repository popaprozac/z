#ifndef Z_NATIVE_OBJC_OVERLOADED_MEMBERS_H
#define Z_NATIVE_OBJC_OVERLOADED_MEMBERS_H
#import <Foundation/Foundation.h>
#import <objc/message.h>
#include <stdint.h>

// Calls a registered target's method by its selector, as a control does.
__attribute__((swift_attr("@MainActor")))
@interface ZOverloadControl : NSObject
- (instancetype _Nonnull)initWithValue:(int32_t)value NS_DESIGNATED_INITIALIZER;
- (instancetype _Nonnull)init NS_UNAVAILABLE;
- (int32_t)value;
- (int32_t)scaled:(int32_t)value;
- (int32_t)fireScaled:(int32_t)value;
- (void)registerNumberTarget:(id _Nonnull)target selector:(SEL _Nonnull)selector;
- (void)registerObjectTarget:(id _Nonnull)target selector:(SEL _Nonnull)selector;
- (int32_t)fireNumber:(int32_t)value;
- (int32_t)fireObject:(ZOverloadControl *_Nonnull)object;
- (void)invalidate;
@end

@implementation ZOverloadControl {
  int32_t _value;
  __weak id _target;
  SEL _selector;
}
- (instancetype _Nonnull)initWithValue:(int32_t)value {
  self = [super init];
  if (self) _value = value;
  return self;
}
- (int32_t)value { return _value; }
- (int32_t)scaled:(int32_t)value { return value; }
- (int32_t)fireScaled:(int32_t)value { return [self scaled:value]; }
- (void)registerNumberTarget:(id _Nonnull)target selector:(SEL _Nonnull)selector { _target = target; _selector = selector; }
- (void)registerObjectTarget:(id _Nonnull)target selector:(SEL _Nonnull)selector { _target = target; _selector = selector; }
- (int32_t)fireNumber:(int32_t)value {
  return ((int32_t (*)(id, SEL, int32_t))objc_msgSend)(_target, _selector, value);
}
- (int32_t)fireObject:(ZOverloadControl *_Nonnull)object {
  return ((int32_t (*)(id, SEL, ZOverloadControl *))objc_msgSend)(_target, _selector, object);
}
- (void)invalidate { _target = nil; _selector = NULL; }
@end

@protocol ZOverloadReader <NSObject>
- (int32_t)readNumber:(int32_t)value;
- (int32_t)readControl:(ZOverloadControl *_Nonnull)control;
@end

@interface ZOverloadDriver : NSObject
+ (int32_t)drive:(id<ZOverloadReader> _Nonnull)reader control:(ZOverloadControl *_Nonnull)control;
@end

@implementation ZOverloadDriver
+ (int32_t)drive:(id<ZOverloadReader> _Nonnull)reader control:(ZOverloadControl *_Nonnull)control {
  return [reader readNumber:4] * 1000 + [reader readControl:control];
}
@end
#endif
