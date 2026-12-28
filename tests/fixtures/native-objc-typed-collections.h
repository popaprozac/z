#import <Foundation/Foundation.h>

// C functions whose collections say what they hold.
static inline NSArray<NSString *> *_Nonnull z_names(void) { return @[ @"one", @"two" ]; }
static inline NSDictionary<NSString *, NSArray<NSNumber *> *> *_Nullable z_counts(int empty) {
  return empty ? nil : @{ @"a" : @[ @1, @2 ] };
}
static inline int z_joined(NSArray<NSString *> *_Nonnull names, NSString *_Nonnull with) {
  return (int)[names componentsJoinedByString:with].length;
}
static inline int z_info(NSDictionary<NSString *, id> *_Nullable info) {
  return info == nil ? -1 : (int)info.count;
}
static inline int z_list(NSArray<id> *_Nonnull list) { return (int)list.count; }
