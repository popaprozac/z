#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
#define ZMAIN __attribute__((swift_attr("@UIActor")))
// Each answers "off main" when it is reached on another thread.
@interface ZNames : NSObject
+ (NSString *)greet:(NSString *)name ZMAIN;
+ (nullable NSString *)find:(NSString *)name ZMAIN;
@end
@implementation ZNames
+ (NSString *)greet:(NSString *)name {
  return NSThread.isMainThread ? [@"hello, " stringByAppendingString:name] : @"off main";
}
+ (nullable NSString *)find:(NSString *)name {
  if (!NSThread.isMainThread) return @"off main";
  return name.length > 3 ? [name stringByAppendingString:@"!"] : nil;
}
@end
static NSString *z_shout(NSString *name) ZMAIN;
static NSString *z_shout(NSString *name) {
  return NSThread.isMainThread ? name.uppercaseString : @"off main";
}
NS_ASSUME_NONNULL_END
