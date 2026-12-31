#ifndef Z_TEST_LENT_VALUES_H
#define Z_TEST_LENT_VALUES_H

#include <stdbool.h>
#include <stdint.h>

typedef struct ZLentPair { int32_t left; int32_t right; } ZLentPair;

static inline int32_t z_lent_number(int32_t value) { return value; }
static inline ZLentPair z_lent_pair(int32_t left) { ZLentPair pair = { left, left + 1 }; return pair; }
static inline int32_t z_lent_look(const int32_t *value) { return *value; }
static inline bool z_lent_yes(const bool *value) { return *value; }
static inline double z_lent_real(const double *value) { return *value; }
static inline int32_t z_lent_sum(const ZLentPair *pair) { return pair->left + pair->right; }

#define Z_LENT_MACRO 11
static const int32_t z_lent_limit = 9;
static inline bool z_lent_is_limit(const int32_t *value) { return value == &z_lent_limit; }

typedef enum ZLentLevel { Z_LENT_LOW, Z_LENT_HIGH } ZLentLevel;
static inline ZLentLevel z_lent_level(int32_t value) { return value > 0 ? Z_LENT_HIGH : Z_LENT_LOW; }

#endif
