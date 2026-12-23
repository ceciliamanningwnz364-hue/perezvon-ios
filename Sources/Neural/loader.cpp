// The app links only Vosk. Keep Sherpa's private copy of OpenFst in its own image.
#include "NevaBridging.h"
#include <dlfcn.h>
#include <string>

namespace {
struct Module {
    void *handle;
    std::string error;
    Module() : handle(dlopen("@executable_path/Frameworks/NevaAI.framework/NevaAI",
                             RTLD_NOW | RTLD_LOCAL)) {
        if (!handle) {
            const char *why = dlerror();
            error = why ? why : "NevaAI.framework";
        }
    }
};
Module &module() {
    static Module m;
    return m;
}
}

extern "C" const char *nevaModuleError() {
    auto &m = module();
    return m.handle ? nullptr : m.error.c_str();
}

// Each proxy uses the original header's ABI and returns zero on loader errors.
#define FORWARD(R, NAME, PARAMS, ARGS) \
extern "C" R NAME PARAMS { \
    static auto fn = module().handle ? reinterpret_cast<decltype(&NAME)>(dlsym(module().handle, #NAME)) : nullptr; \
    if (fn) return fn ARGS; \
    return R(); \
}
using VoiceHandle = void *;
FORWARD(int, loadBrain, (const char* path), (path))
FORWARD(int, embedPhrase, (const int64_t* ids, int count, float* result), (ids, count, result))
FORWARD(int, extractSpeakerEmbedding, (const char* path, const int16_t* raw, int n, int sampleRate, float* outEmbedding256), (path, raw, n, sampleRate, outEmbedding256))
FORWARD(VoiceHandle, newVoice, (const char* path, const int16_t* raw, int n), (path, raw, n))
FORWARD(VoiceHandle, newVoiceWithEmbedding, (const char* path, const float* targetEmbedding256), (path, targetEmbedding256))
FORWARD(void, freeVoice, (void* ptr), (ptr))
FORWARD(int, applyVoice, (void* ptr, const int16_t* raw, int n, int16_t* out, int cap), (ptr, raw, n, out, cap))
FORWARD(int, applyVoiceWithParams, (void* ptr, const int16_t* raw, int n, int sampleRate, const float* srcEmbedding256, float tau, int16_t* out, int cap), (ptr, raw, n, sampleRate, srcEmbedding256, tau, out, cap))
FORWARD(int, loadSalesLLM, (const char* modelPath), (modelPath))
FORWARD(int, isSalesLLMReady, (void), ())
FORWARD(int, generateSalesReply, (const char* chatmlPrompt, int maxTokens, float temperature, char* outUTF8, int outCap), (chatmlPrompt, maxTokens, temperature, outUTF8, outCap))
FORWARD(void, unloadSalesLLM, (void), ())
FORWARD(int, loadGigaAM, (const char* gigaamDir), (gigaamDir))
FORWARD(int, isGigaAMReady, (void), ())
FORWARD(int, recognizeGigaAM, (const int16_t* pcm, int sampleCount, int sampleRate, char* outUTF8, int outCap), (pcm, sampleCount, sampleRate, outUTF8, outCap))
FORWARD(void, unloadGigaAM, (void), ())
FORWARD(int, loadNeuralTTS, (const char* ttsRootDir, const char* voiceName), (ttsRootDir, voiceName))
FORWARD(int, isNeuralTTSReady, (void), ())
FORWARD(int, synthesizeNeuralTTS, (const char* textUTF8, float speed, int16_t* outPCM, int capSamples, int* outSampleRate), (textUTF8, speed, outPCM, capSamples, outSampleRate))
FORWARD(void, unloadNeuralTTS, (void), ())
