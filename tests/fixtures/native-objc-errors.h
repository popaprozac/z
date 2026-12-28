#ifndef Z_NATIVE_OBJC_ERRORS_H
#define Z_NATIVE_OBJC_ERRORS_H
#import <Foundation/Foundation.h>
#import <stdatomic.h>

NS_ASSUME_NONNULL_BEGIN

// Counts how many of these are alive.
@interface Page : NSObject
@property(readonly) int number;
@property(class, readonly) int alive;
- (instancetype)initWithNumber:(int)number;
@end

@interface Book : NSObject
// BOOL and an error.
- (BOOL)open:(int)page error:(NSError **)error;
// Nothing but the error.
- (BOOL)close:(NSError **)error;
// A nullable object and an error.
- (nullable Page *)page:(int)number error:(NSError **)error;
// An error that a failure leaves out.
- (BOOL)burn:(NSError **)error;
// An object filled through a pointer, next to the error.
- (BOOL)take:(Page * _Nullable * _Nonnull)page note:(NSString * _Nullable * _Nullable)note error:(NSError **)error;
// An object filled through a pointer, with no error.
- (int)peek:(Page * _Nullable * _Nullable)page;
- (void)last:(Page * _Nullable * _Nonnull)page;
// Doesn't report failure by its result.
- (BOOL)isOpen:(NSError **)error NS_SWIFT_NOTHROW;
- (int)count:(NSError **)error;
// The same call without the error, as Apple's older methods have.
- (nullable Page *)find:(int)number;
- (nullable Page *)find:(int)number error:(NSError **)error;
// Same number of arguments once the error is gone, different labels.
- (BOOL)save:(int)page atomically:(BOOL)atomically;
- (BOOL)save:(int)page options:(int)options error:(NSError **)error;
+ (nullable instancetype)bookWithPages:(int)pages error:(NSError **)error;
- (nullable instancetype)initWithPages:(int)pages error:(NSError **)error;
// Two arguments, though the first has a comma of its own.
- (void)review:(void (^)(NSDictionary<NSString *, NSNumber *> *notes, NSError *_Nullable error))done;
@end

@protocol Checker <NSObject>
- (BOOL)check:(int)value error:(NSError **)error;
@end

NS_SWIFT_UI_ACTOR
@interface Reader : NSObject
- (instancetype)init NS_DESIGNATED_INITIALIZER;
// The older one can still be overridden.
- (BOOL)check:(int)value;
- (BOOL)check:(int)value error:(NSError **)error;
- (BOOL)verify:(int)value error:(NSError **)error;
- (int)run;
@end


static atomic_int alive;
static NSError *failure(int code, NSString *text) {
  return [NSError errorWithDomain:@"book" code:code userInfo:@{ NSLocalizedDescriptionKey: text }];
}

@implementation Page
+ (int)alive { return alive; }
- (instancetype)initWithNumber:(int)number {
  if ((self = [super init])) { _number = number; alive++; }
  return self;
}
- (void)dealloc { alive--; }
@end

@implementation Book { int _pages; }
+ (nullable instancetype)bookWithPages:(int)pages error:(NSError **)error {
  if (pages <= 0) { if (error) *error = failure(1, @"a book needs pages"); return nil; }
  Book *book = [Book new]; book->_pages = pages; return book;
}
- (void)review:(void (^)(NSDictionary<NSString *, NSNumber *> *notes, NSError *_Nullable error))done {
  done(@{ @"pages" : @(_pages), @"stars" : @4 }, failure(8, @"too short"));
}
- (nullable instancetype)initWithPages:(int)pages error:(NSError **)error {
  if (pages <= 0) { if (error) *error = failure(3, @"a book needs pages"); return nil; }
  if ((self = [super init])) _pages = pages;
  return self;
}
- (BOOL)open:(int)page error:(NSError **)error {
  if (page <= _pages) return YES;
  if (error) *error = failure(page, @"no such page"); return NO;
}
- (BOOL)close:(NSError **)error { if (_pages == 3) return YES; if (error) *error = failure(9, @"stuck"); return NO; }
- (nullable Page *)page:(int)number error:(NSError **)error {
  if (number <= _pages) return [[Page alloc] initWithNumber:number];
  if (error) *error = failure(number, @"no such page"); return nil;
}
- (BOOL)burn:(NSError **)error { return NO; }
- (BOOL)take:(Page * _Nullable * _Nonnull)page note:(NSString * _Nullable * _Nullable)note error:(NSError **)error {
  *page = [[Page alloc] initWithNumber:7];
  if (note) *note = @"taken";
  if (_pages > 1) return YES;
  if (error) *error = failure(5, @"too thin"); return NO;
}
- (int)peek:(Page * _Nullable * _Nullable)page { if (page) *page = _pages > 1 ? [[Page alloc] initWithNumber:8] : nil; return page ? 1 : 0; }
- (void)last:(Page * _Nullable * _Nonnull)page { *page = [[Page alloc] initWithNumber:_pages]; }
- (BOOL)isOpen:(NSError **)error { if (error) *error = _pages > 1 ? nil : failure(2, @"thin"); return NO; }
- (int)count:(NSError **)error { if (error) *error = nil; return _pages; }
- (nullable Page *)find:(int)number { return nil; }
- (nullable Page *)find:(int)number error:(NSError **)error { return [self page:number error:error]; }
- (BOOL)save:(int)page atomically:(BOOL)atomically { return atomically; }
- (BOOL)save:(int)page options:(int)options error:(NSError **)error {
  if (options == 0) return YES; if (error) *error = failure(options, @"bad options"); return NO;
}
@end

@implementation Reader
- (instancetype)init { return [super init]; }
- (BOOL)check:(int)value { return NO; }
- (BOOL)check:(int)value error:(NSError **)error {
  if (value > 0) return YES; if (error) *error = failure(value, @"unchecked"); return NO;
}
- (BOOL)verify:(int)value error:(NSError **)error { return [self check:value error:error]; }
- (int)run { return [self check:1] ? 1 : 0; }
@end

NS_ASSUME_NONNULL_END
#endif
