#ifndef Z_NATIVE_OBJC_CONSTRUCTOR_BRIDGES_H
#define Z_NATIVE_OBJC_CONSTRUCTOR_BRIDGES_H
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
@interface ZCtorBridge : NSObject {
  NSString *_last;
}
- (int)required:(void (^)(int value))handler;
- (void)record:(NSString *)text;
- (NSString *)last;
- (int)measure:(NSData *)data;
@end
NS_ASSUME_NONNULL_END

@implementation ZCtorBridge
- (int)required:(void (^ _Nonnull)(int))handler {
  handler(9);
  return 2;
}
- (void)record:(NSString *_Nonnull)text { _last = [text copy]; }
- (NSString *_Nonnull)last { return _last == nil ? @"" : _last; }
- (int)measure:(NSData *_Nonnull)data { return (int)data.length; }
@end
#endif
