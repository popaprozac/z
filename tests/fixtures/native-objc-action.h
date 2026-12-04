#ifndef Z_NATIVE_OBJC_ACTION_H
#define Z_NATIVE_OBJC_ACTION_H
#import <AppKit/AppKit.h>

@interface ZActionProbe : NSObject
+ (BOOL)item:(NSMenuItem * _Nonnull)item sends:(NSString * _Nonnull)name;
@end

@implementation ZActionProbe
+ (BOOL)item:(NSMenuItem * _Nonnull)item sends:(NSString * _Nonnull)name {
  return item.action == NSSelectorFromString(name);
}
@end

#endif
