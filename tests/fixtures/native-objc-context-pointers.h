#ifndef Z_NATIVE_OBJC_CONTEXT_POINTERS_H
#define Z_NATIVE_OBJC_CONTEXT_POINTERS_H
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
@protocol ZNamed
- (NSString *)named;
@end

@interface ZTag : NSObject <ZNamed>
+ (instancetype)tagWithNumber:(int)number;
@end

// The shapes of NSPasteboard's `writeObjects:` and of NSPrintOperation's
// `runOperationModalForWindow:delegate:didRunSelector:contextInfo:`.
NS_SWIFT_UI_ACTOR
@interface ZShelf : NSObject
@property (copy) NSArray<id<ZNamed>> *tags;
- (instancetype)init NS_DESIGNATED_INITIALIZER;
- (NSString *)write:(NSArray<id<ZNamed>> *)tags;
- (int)runWithDelegate:(nullable id)delegate didRun:(nullable SEL)didRun contextInfo:(nullable void *)contextInfo;
// Nothing says that this one may be null.
- (int)fill:(void *)buffer;
// Bytes, and how many there are.
- (int)sum:(nullable const void *)bytes length:(NSUInteger)length;
@end

@implementation ZTag { int _number; }
+ (instancetype)tagWithNumber:(int)number {
  ZTag *tag = [[self alloc] init];
  tag->_number = number;
  return tag;
}
- (NSString *)named { return [NSString stringWithFormat:@"tag %d", _number]; }
@end

@implementation ZShelf
- (instancetype)init {
  self = [super init];
  if (self) _tags = @[];
  return self;
}
- (NSString *)write:(NSArray<id<ZNamed>> *)tags {
  NSMutableArray<NSString *> *names = [NSMutableArray array];
  for (id<ZNamed> tag in tags) [names addObject:[tag named]];
  return [names componentsJoinedByString:@", "];
}
- (int)runWithDelegate:(nullable id)delegate didRun:(nullable SEL)didRun contextInfo:(nullable void *)contextInfo {
  return (delegate == nil) + (didRun == NULL) * 2 + (contextInfo == NULL) * 4;
}
- (int)fill:(void *)buffer { return buffer != NULL; }
- (int)sum:(nullable const void *)bytes length:(NSUInteger)length { return bytes == NULL ? 0 : (int)length; }
@end
NS_ASSUME_NONNULL_END
#endif
