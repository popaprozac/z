#ifndef Z_NATIVE_OBJC_SUBCLASS_KVO_INIT_H
#define Z_NATIVE_OBJC_SUBCLASS_KVO_INIT_H
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <stdbool.h>
#include <stdlib.h>

static int z_kvo_live = 0;
static int z_kvo_changes = 0;

// Observes itself from its initializer, as AppKit controls such as
// NSSearchField do: the runtime then swaps the instance's class for a
// generated subclass of the Z class before the Z initializer sees it.
__attribute__((swift_attr("@MainActor")))
@interface ZKvoObserved : NSObject
@property(nonatomic) int value;
- (instancetype _Nonnull)initWithValue:(int)value NS_DESIGNATED_INITIALIZER;
- (instancetype _Nonnull)init NS_UNAVAILABLE;
@end

@implementation ZKvoObserved
- (instancetype _Nonnull)initWithValue:(int)value {
  self = [super init];
  if (self) {
    _value = value;
    [self addObserver:self forKeyPath:@"value" options:0 context:NULL];
    z_kvo_live += 1;
  }
  return self;
}
- (void)observeValueForKeyPath:(NSString *_Nullable)keyPath
                      ofObject:(id _Nullable)object
                        change:(NSDictionary<NSKeyValueChangeKey, id> *_Nullable)change
                       context:(void *_Nullable)context {
  (void)keyPath; (void)object; (void)change; (void)context;
  z_kvo_changes += 1;
}
- (void)dealloc {
  [self removeObserver:self forKeyPath:@"value"];
  z_kvo_live -= 1;
}
@end

static inline int z_kvo_count(void) { return z_kvo_live; }
static inline int z_kvo_change_count(void) { return z_kvo_changes; }

// True when observation replaced the instance's class with a subclass.
static inline bool z_kvo_swapped(ZKvoObserved *_Nonnull object) {
  return object_getClass(object) != [object class];
}
#endif
