// Features that arrived in different macOS versions: one that every tested
// system has, and one that none has yet.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface ZNLamp : NSObject
@property(nonatomic) int level;
@property(nonatomic) int warmth API_AVAILABLE(macos(13.5));
- (int)brighten:(int)amount;
- (int)pulse:(int)times API_AVAILABLE(macos(13.5));
- (int)hover:(int)height API_AVAILABLE(macos(99.0));
@end

API_AVAILABLE(macos(13.5))
@interface ZNGlass : NSObject
- (int)tint:(int)amount;
@end

API_AVAILABLE(macos(99.0))
@interface ZNHologram : NSObject
+ (int)depth;
@end

@interface ZNShade : NSObject
- (int)lower:(int)amount API_AVAILABLE(macos(99.0));
@end

API_AVAILABLE_BEGIN(macos(99.0))
static inline int zn_region(int value) { return value + 7; }
API_AVAILABLE_END

static inline int zn_plain(int value) { return value + 1; }
API_AVAILABLE(macos(13.5)) static inline int zn_recent(int value) { return value + 2; }
API_AVAILABLE(macos(99.0)) static inline int zn_future(int value) { return value + 3; }

API_DEPRECATED("use zn_plain", macos(10.0, 11.0)) static inline int zn_old(int value) { return value + 4; }
__attribute__((availability(macos, obsoleted=12.0))) static inline int zn_gone(int value) { return value + 5; }
API_UNAVAILABLE(macos) static inline int zn_never(int value) { return value + 6; }

NS_ASSUME_NONNULL_END

@implementation ZNLamp
- (int)brighten:(int)amount { self.level += amount; return self.level; }
- (int)pulse:(int)times { return times * 10; }
- (int)hover:(int)height { return height; }
@end
@implementation ZNShade
- (int)lower:(int)amount { return -amount; }
@end
@implementation ZNGlass
- (int)tint:(int)amount { return amount * 2; }
@end
@implementation ZNHologram
+ (int)depth { return 3; }
@end
