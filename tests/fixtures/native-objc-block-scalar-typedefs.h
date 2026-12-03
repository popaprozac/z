#ifndef Z_NATIVE_OBJC_BLOCK_SCALAR_TYPEDEFS_H
#define Z_NATIVE_OBJC_BLOCK_SCALAR_TYPEDEFS_H
#import <Foundation/Foundation.h>
#include <stdio.h>

// Spelled like AppKit's NSModalResponse: a typedef of NSInteger (`long`),
// which is not the same C type as Z's `int64_t` (`long long`).
typedef NSInteger ZResponse;
typedef long ZScore;

NS_ASSUME_NONNULL_BEGIN
@protocol ZAsker <NSObject>
- (void)askWithCompletion:(void (^)(void))completion;
@end

@interface ZSheetHost : NSObject
- (void)beginWithHandler:(void (^)(ZResponse response))handler;
- (void)end:(ZResponse)code;
- (ZScore)score:(ZScore (^)(ZResponse value))scorer;
- (BOOL)check:(BOOL (^)(ZResponse value))predicate;
- (void)driveAsker:(id<ZAsker>)asker;
@end
NS_ASSUME_NONNULL_END

@implementation ZSheetHost {
  void (^_pending)(ZResponse);
}
- (void)beginWithHandler:(void (^ _Nonnull)(ZResponse))handler {
  _pending = [handler copy];
}
- (void)end:(ZResponse)code {
  void (^pending)(ZResponse) = _pending;
  _pending = nil;
  if (pending != nil) pending(code);
}
- (ZScore)score:(ZScore (^ _Nonnull)(ZResponse))scorer {
  return scorer(41);
}
- (BOOL)check:(BOOL (^ _Nonnull)(ZResponse))predicate {
  return predicate(3);
}
- (void)driveAsker:(id<ZAsker> _Nonnull)asker {
  @autoreleasepool {
    [asker askWithCompletion:^{
      printf("asker done\n");
      fflush(stdout);
    }];
  }
}
@end
#endif
