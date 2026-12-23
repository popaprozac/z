#ifndef Z_FOREIGN_SHARED_HEADER_IDENTITY_H
#define Z_FOREIGN_SHARED_HEADER_IDENTITY_H
typedef struct ZPoint { float x; float y; } ZPoint;
typedef struct ZBox { ZPoint origin; ZPoint size; } ZBox;
typedef enum ZMode { ZModeOff = 0, ZModeOn = 1 } ZMode;
#endif
