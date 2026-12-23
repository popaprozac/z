// Implements executor-affinity.h for tests that run its main-only calls: each
// main-only entry point answers -1000 when it is reached off the main thread.
#import "executor-affinity.h"

static NSInteger mainOnly(NSInteger value) {
  return [NSThread isMainThread] ? value : -1000;
}

@implementation ZAnnotatedMainObject
+ (instancetype)shared { return [[self alloc] init]; }
+ (NSInteger)count { return mainOnly(7); }
- (NSInteger)value { return mainOnly(1); }
@end

@implementation ZDeclaredMainObject
+ (instancetype)shared { return [[self alloc] init]; }
- (NSInteger)value { return mainOnly(2); }
@end

@implementation ZMethodMainObject
+ (instancetype)shared { return [[self alloc] init]; }
- (NSInteger)refresh { return mainOnly(3); }
@end

@implementation ZAnnotatedMethodObject
+ (instancetype)shared { return [[self alloc] init]; }
- (NSInteger)refresh { return mainOnly(4); }
@end

NSInteger z_annotated_main_only(NSInteger value) { return mainOnly(value); }
NSInteger z_main_only(NSInteger value) { return mainOnly(value); }
