#ifndef Z_NATIVE_OBJC_ADAPT_IN_CONSTRUCTOR_H
#define Z_NATIVE_OBJC_ADAPT_IN_CONSTRUCTOR_H
#import <Foundation/Foundation.h>
#include <stdint.h>
#include <string.h>

@protocol ZCtorSource <NSObject>
- (int32_t)count;
@end

// A weak property for objc.bind, a retaining slot for objc.adapt, and an
// add/remove pair for objc.register.
@interface ZCtorTable : NSObject {
  id<ZCtorSource> _kept;
  id<ZCtorSource> _registered;
}
@property(nonatomic, weak, nullable) id<ZCtorSource> source;
- (void)keep:(id<ZCtorSource> _Nonnull)source;
- (void)addSource:(id<ZCtorSource> _Nonnull)source name:(const char *_Nonnull)name;
- (void)removeSourceForName:(const char *_Nonnull)name;
- (int32_t)total;
@end

@implementation ZCtorTable
- (void)keep:(id<ZCtorSource> _Nonnull)source { _kept = source; }
- (void)addSource:(id<ZCtorSource> _Nonnull)source name:(const char *_Nonnull)name {
  (void)name;
  _registered = source;
}
- (void)removeSourceForName:(const char *_Nonnull)name {
  (void)name;
  _registered = nil;
}
- (int32_t)total {
  id<ZCtorSource> source = self.source;
  return (source == nil ? 0 : [source count]) * 100
    + (_kept == nil ? 0 : [_kept count]) * 10
    + (_registered == nil ? 0 : [_registered count]);
}
@end
#endif
