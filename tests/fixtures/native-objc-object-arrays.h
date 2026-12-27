#import <Foundation/Foundation.h>
#include <stdio.h>

@interface ZOAItem : NSObject
+ (id _Nonnull)item:(int)number;
+ (id<NSObject> _Nonnull)token:(int)number;
+ (int)numberOf:(id _Nonnull)item;
@end

@implementation ZOAItem {
  int _number;
}
+ (id _Nonnull)item:(int)number {
  ZOAItem *item = [ZOAItem new];
  item->_number = number;
  return item;
}
+ (id<NSObject> _Nonnull)token:(int)number { return [ZOAItem item:number]; }
+ (int)numberOf:(id _Nonnull)item { return ((ZOAItem *)item)->_number; }
- (void)dealloc { printf("released %d\n", _number); fflush(stdout); }
@end
