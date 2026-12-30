#import <CoreFoundation/CoreFoundation.h>

// Functions that report failure as Core Foundation's do: false or null, and an
// error that the caller releases.
static inline CFErrorRef _Nonnull shelf_error(CFIndex code) CF_RETURNS_RETAINED {
  return CFErrorCreate(NULL, CFSTR("shelf"), code, NULL);
}
static inline bool shelf_open(int books, CFErrorRef _Nullable *_Nullable error) {
  if (books > 0) return true;
  if (error != NULL) *error = shelf_error(books);
  return false;
}
static inline CFStringRef _Nullable shelf_title(int book, CFErrorRef _Nullable *_Nullable error) CF_RETURNS_RETAINED {
  if (book > 0) return CFStringCreateWithFormat(NULL, NULL, CFSTR("a title too long for a pointer: %d"), book);
  if (error != NULL) *error = shelf_error(book);
  return NULL;
}
// Fails without saying why.
static inline Boolean shelf_close(CFErrorRef _Nullable *_Nullable error) { (void)error; return false; }
// Its result can't show a failure, so the error is an ordinary output.
static inline int shelf_count(int books, CFErrorRef _Nullable *_Nullable error) {
  if (books < 0 && error != NULL) *error = shelf_error(books);
  return books < 0 ? 0 : books;
}
// Succeeds, and hands an error back all the same.
static inline bool shelf_warn(CFErrorRef _Nullable *_Nullable error) {
  if (error != NULL) *error = shelf_error(9);
  return true;
}
// The declaration keeps this one as C has it.
static inline bool shelf_check(int books, CFErrorRef _Nullable *_Nullable error) { return shelf_open(books, error); }
