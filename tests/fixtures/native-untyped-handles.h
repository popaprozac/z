#ifndef NATIVE_UNTYPED_HANDLES_H
#define NATIVE_UNTYPED_HANDLES_H

// Handles as Windows declares many of its own: every one is a `void *` to C,
// and only the name says which.

#include <stdio.h>
#include <stdlib.h>
#include <wchar.h>

typedef void *LPVOID;
typedef wchar_t WCHAR;
typedef const WCHAR *LPCWSTR;

typedef LPVOID ZNetSession;
typedef void *ZCryptAlgorithm;
typedef void *ZCryptKey;
typedef ZCryptKey *PZCryptKey;

static inline ZNetSession ZNetOpen(LPCWSTR agent, unsigned int access) {
  int *session = (int *)malloc(sizeof(int));
  if (session == NULL || agent == NULL || agent[0] == 0) {
    free(session);
    return NULL;
  }
  *session = (int)(wcslen(agent) + access);
  return session;
}

static inline int ZNetSize(ZNetSession session) { return *(int *)session; }

static inline int ZNetClose(ZNetSession session) {
  printf("closed session %d\n", *(int *)session);
  fflush(stdout);
  free(session);
  return 1;
}

static inline int ZCryptOpen(ZCryptAlgorithm *algorithm, LPCWSTR name, LPCWSTR provider, unsigned long flags) {
  *algorithm = NULL;
  if (provider != NULL || flags != 0 || wcscmp(name, L"SHA\u00e9") != 0) return 7;
  int *made = (int *)malloc(sizeof(int));
  if (made == NULL) return 8;
  *made = 256;
  *algorithm = made;
  return 0;
}

static inline int ZCryptImport(ZCryptAlgorithm algorithm, PZCryptKey key) {
  int *made = (int *)malloc(sizeof(int));
  *key = made;
  if (made == NULL) return 8;
  *made = *(int *)algorithm + 1;
  return 0;
}

static inline int ZCryptBits(ZCryptKey key) { return *(int *)key; }

static inline int ZCryptClose(ZCryptAlgorithm algorithm, unsigned long flags, short level) {
  printf("closed algorithm %d %lu %d\n", *(int *)algorithm, flags, level);
  fflush(stdout);
  free(algorithm);
  return 0;
}

static inline int ZCryptDestroyKey(ZCryptKey key) {
  printf("destroyed key %d\n", *(int *)key);
  fflush(stdout);
  free(key);
  return 0;
}

// No declaration: Z infers that this takes text.
static inline int ZTextUnits(LPCWSTR text) { return (int)wcslen(text); }

// Plain pointers, as a project writes them in its own header.
static inline int ZTextParts(const wchar_t *text, const WCHAR *between) {
  int parts = 1;
  for (; *text != 0; text += 1) parts += *text == between[0];
  return parts;
}

#endif
