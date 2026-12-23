#ifndef NEVA_BRIDGING_H
#define NEVA_BRIDGING_H

#include <stdint.h>
#include <stdlib.h>
#include <zlib.h>
#include "vosk_api.h"

#ifdef __cplusplus
extern "C" {
#endif

const char *nevaModuleError(void);

// Legacy RuBERT Tiny2 (optional if model.onnx is present)
int loadBrain(const char* path);
int embedPhrase(const int64_t* ids, int count, float* result);

// OpenVoice V2 HD Voice Cloning
int extractSpeakerEmbedding(const char* path, const int16_t* raw, int n, int sampleRate, float* outEmbedding256);
void* newVoice(const char* path, const int16_t* raw, int n);
void* newVoiceWithEmbedding(const char* path, const float* targetEmbedding256);
void freeVoice(void* ptr);
int applyVoice(void* ptr, const int16_t* raw, int n, int16_t* out, int cap);
int applyVoiceWithParams(void* ptr, const int16_t* raw, int n, int sampleRate, const float* srcEmbedding256, float tau, int16_t* out, int cap);

// NEVA 6.0 Ultra: 494M Russian Sales LLM (Vikhr-Qwen-2.5-0.5B-instruct via llama.cpp)
int loadSalesLLM(const char* modelPath);
int isSalesLLMReady(void);
int generateSalesReply(const char* chatmlPrompt, int maxTokens, float temperature, char* outUTF8, int outCap);
void unloadSalesLLM(void);

// NEVA 6.0 Ultra: 240M Russian ASR (Sber GigaAM-v3 Punct CTC via sherpa-onnx)
int loadGigaAM(const char* gigaamDir);
int isGigaAMReady(void);
int recognizeGigaAM(const int16_t* pcm, int sampleCount, int sampleRate, char* outUTF8, int outCap);
void unloadGigaAM(void);

// NEVA 6.0 Ultra: Live On-Device Neural Russian TTS (Piper VITS INT8 via sherpa-onnx)
int loadNeuralTTS(const char* ttsRootDir, const char* voiceName);
int isNeuralTTSReady(void);
int synthesizeNeuralTTS(const char* textUTF8, float speed, int16_t* outPCM, int capSamples, int* outSampleRate);
void unloadNeuralTTS(void);

#ifdef __cplusplus
}
#endif

#endif
