#ifndef NEVA_BRIDGING_H
#define NEVA_BRIDGING_H

#include <stdint.h>
#include <stdlib.h>
#include <zlib.h>
#include "vosk_api.h"

#ifdef __cplusplus
extern "C" {
#endif

int loadBrain(const char* path);
int embedPhrase(const int64_t* ids, int count, float* result);
void* newVoice(const char* path, const int16_t* raw, int n);
void freeVoice(void* ptr);
int applyVoice(void* ptr, const int16_t* raw, int n, int16_t* out, int cap);

#ifdef __cplusplus
}
#endif

#endif
