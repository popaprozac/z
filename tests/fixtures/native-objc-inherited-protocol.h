#ifndef Z_NATIVE_OBJC_INHERITED_PROTOCOL_H
#define Z_NATIVE_OBJC_INHERITED_PROTOCOL_H
#import <Foundation/Foundation.h>
#include <stdint.h>

@interface ZInheritedNote : NSObject
@property(nonatomic) int32_t value;
@end

@implementation ZInheritedNote
@end

@protocol ZInheritedBase <NSObject>
- (int32_t)scaled:(int32_t)value;
@optional
- (int32_t)measure:(ZInheritedNote *_Nonnull)note;
@end

@protocol ZInheritedChild <ZInheritedBase>
@optional
- (void)childChanged:(int32_t)value;
@end

// Reaches a ZInheritedChild only through that protocol, as AppKit reaches a
// text view delegate for NSTextDelegate's textDidChange:.
@interface ZInheritedDriver : NSObject
+ (int32_t)answers:(id<ZInheritedChild> _Nonnull)child;
+ (int32_t)drive:(id<ZInheritedChild> _Nonnull)child;
@end

@implementation ZInheritedDriver
// 1: conforms to the parent protocol; 2: answers the parent's optional
// method; 4: answers the child's own.
+ (int32_t)answers:(id<ZInheritedChild> _Nonnull)child {
  return ([child conformsToProtocol:@protocol(ZInheritedBase)] ? 1 : 0)
    | ([child respondsToSelector:@selector(measure:)] ? 2 : 0)
    | ([child respondsToSelector:@selector(childChanged:)] ? 4 : 0);
}
+ (int32_t)drive:(id<ZInheritedChild> _Nonnull)child {
  [child childChanged:5];
  ZInheritedNote *note = [ZInheritedNote new];
  note.value = 9;
  return [child scaled:6] * 100 + [child measure:note];
}
@end
#endif
