#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

static CGColorRef _Nullable z_kept_swatch = NULL;

// The header says who releases what these hand back.
static inline int z_swatch_make(double level, CGColorRef _Nullable *_Nonnull CF_RETURNS_RETAINED color) {
  if (level < 0) return -1;
  *color = CGColorCreateGenericGray(level, 1.0);
  return 0;
}

static inline void z_swatch_shared(CGColorRef _Nullable *_Nonnull CF_RETURNS_NOT_RETAINED color) {
  if (z_kept_swatch == NULL) z_kept_swatch = CGColorCreateGenericGray(0.25, 0.5);
  *color = z_kept_swatch;
}

// And here it doesn't.
static inline int z_swatch_copy(CFStringRef _Nonnull name, CFTypeRef _Nullable *_Nonnull found) {
  if (CFStringGetLength(name) == 0) return 1;
  *found = CFStringCreateWithFormat(NULL, NULL, CFSTR("swatch %@ in a text too long for a pointer"), name);
  return 0;
}

static inline void z_swatch_peek(CGColorRef _Nullable *_Nonnull color) { *color = z_kept_swatch; }
