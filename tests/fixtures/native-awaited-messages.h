#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface ZTestCounter : NSObject
+ (void)load:(int)value completion:(void (^)(int value))completion;
+ (void)load:(int)value name:(NSString *)name completion:(void (^)(int value))completion;
- (void)add:(int)value completion:(void (^)(int value))completion;
@end

@implementation ZTestCounter
+ (void)load:(int)value completion:(void (^)(int value))completion { completion(value * 2); }
+ (void)load:(int)value name:(NSString *)name completion:(void (^)(int value))completion { completion(value + (int)name.length); }
- (void)add:(int)value completion:(void (^)(int value))completion { completion(value + 1); }
@end

NS_ASSUME_NONNULL_END
