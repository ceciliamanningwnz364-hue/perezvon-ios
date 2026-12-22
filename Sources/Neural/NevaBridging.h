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

// OpenVoice V2 upgraded API:
// - extractSpeakerEmbedding: cleans reference audio with high-pass + VAD + multi-chunk averaging -> 256 floats
// - newVoiceWithEmbedding: loads converter & target speaker embedding [256]
// - computeAverageEmbedding: computes averaged source speaker embedding [256] from concatenated wideband PCM
// - applyVoiceWithParams: converts 22050 Hz (or 8000 Hz) PCM using explicit src_se (or auto), tau (0.1..0.45)
int extractSpeakerEmbedding(const char* path, const int16_t* raw, int n, int sampleRate, float* outEmbedding256);
void* newVoice(const char* path, const int16_t* raw, int n);
void* newVoiceWithEmbedding(const char* path, const float* targetEmbedding256);
void freeVoice(void* ptr);
int applyVoice(void* ptr, const int16_t* raw, int n, int16_t* out, int cap);
int applyVoiceWithParams(void* ptr, const int16_t* raw, int n, int sampleRate, const float* srcEmbedding256, float tau, int16_t* out, int cap);

#ifdef __cplusplus
}
#endif

#endif
