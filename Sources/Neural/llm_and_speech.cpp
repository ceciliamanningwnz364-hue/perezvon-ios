// NEVA 6.0 Ultra — Native C++17 Bridge for:
// 1. 494M Russian Sales LLM (Vikhr-Qwen-2.5-0.5B-instruct Q4_K_M via llama.cpp)
// 2. 240M Russian Speech Recognition (Sber GigaAM-v3 Punct CTC via sherpa-onnx)
// 3. Live On-Device Neural Russian TTS (Piper VITS INT8 via sherpa-onnx + espeak-ng)

#include "llama.h"
#include "sherpa-onnx/c-api/c-api.h"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

// ============================================================================
// 1. 494M Russian Sales LLM (llama.cpp)
// ============================================================================

namespace {
std::mutex g_llmMutex;
bool g_llamaBackendInit = false;
llama_model* g_llmModel = nullptr;
llama_context* g_llmCtx = nullptr;
}

extern "C" int loadSalesLLM(const char* modelPath) try {
    if (!modelPath || !modelPath[0]) return 0;
    std::lock_guard<std::mutex> lock(g_llmMutex);
    if (g_llmModel && g_llmCtx) return 1;

    if (!g_llamaBackendInit) {
        llama_backend_init();
        g_llamaBackendInit = true;
    }

    llama_model_params mparams = llama_model_default_params();
    // Run on ARM64 NEON + Apple Accelerate AMX CPU so live SIP calls never fail
    // with Metal BackgroundExecutionNotPermitted when the iPhone screen dims,
    // and keep peak RAM low (~430 MB total for 0.5B Q4_K_M).
    mparams.n_gpu_layers = 0;

    std::unique_ptr<llama_model, decltype(&llama_model_free)> model(
        llama_model_load_from_file(modelPath, mparams), llama_model_free);
    if (!model) return 0;

    llama_context_params cparams = llama_context_default_params();
    cparams.n_ctx = 1536;
    cparams.n_batch = 512;
    cparams.n_ubatch = 256;
    cparams.n_threads = 4;
    cparams.n_threads_batch = 4;

    llama_context* ctx = llama_init_from_model(model.get(), cparams);
    if (!ctx) {
        return 0;
    }

    g_llmModel = model.release();
    g_llmCtx = ctx;
    return 1;
} catch (...) {
    // Swift treats zero as a failed load and can use the fallback engine.
    return 0;
}

extern "C" int isSalesLLMReady(void) {
    std::lock_guard<std::mutex> lock(g_llmMutex);
    return (g_llmModel && g_llmCtx) ? 1 : 0;
}

extern "C" void unloadSalesLLM(void) {
    std::lock_guard<std::mutex> lock(g_llmMutex);
    if (g_llmCtx) {
        llama_free(g_llmCtx);
        g_llmCtx = nullptr;
    }
    if (g_llmModel) {
        llama_model_free(g_llmModel);
        g_llmModel = nullptr;
    }
}

extern "C" int generateSalesReply(
    const char* chatmlPrompt,
    int maxTokens,
    float temperature,
    char* outUTF8,
    int outCap
) {
    if (!chatmlPrompt || !outUTF8 || outCap <= 1) return 0;
    std::lock_guard<std::mutex> lock(g_llmMutex);
    if (!g_llmModel || !g_llmCtx) return 0;

    const llama_vocab* vocab = llama_model_get_vocab(g_llmModel);
    if (!vocab) return 0;

    const int32_t promptLen = static_cast<int32_t>(std::strlen(chatmlPrompt));
    if (promptLen <= 0) return 0;

    // Tokenize ChatML prompt (parse_special = true so <|im_start|> / <|im_end|> are recognized)
    std::vector<llama_token> tokens(static_cast<size_t>(promptLen) + 64);
    int32_t nTokens = llama_tokenize(
        vocab,
        chatmlPrompt,
        promptLen,
        tokens.data(),
        static_cast<int32_t>(tokens.size()),
        false,
        true
    );
    if (nTokens < 0) {
        tokens.resize(static_cast<size_t>(-nTokens) + 16);
        nTokens = llama_tokenize(
            vocab,
            chatmlPrompt,
            promptLen,
            tokens.data(),
            static_cast<int32_t>(tokens.size()),
            false,
            true
        );
    }
    if (nTokens <= 0) return 0;
    tokens.resize(static_cast<size_t>(nTokens));

    // Reserve room in 1536 context window for generated answer
    const int32_t genLimit = std::max(16, std::min(160, maxTokens));
    const size_t maxPromptTokens = static_cast<size_t>(1536 - genLimit - 16);
    if (tokens.size() > maxPromptTokens) {
        tokens.erase(tokens.begin(), tokens.begin() + static_cast<ptrdiff_t>(tokens.size() - maxPromptTokens));
    }

    // Clear KV cache cleanly for deterministic, leak-free turn generation
    llama_memory_clear(llama_get_memory(g_llmCtx), true);

    // Prefill prompt in chunks of <= 512 tokens
    const size_t chunkSize = 512;
    for (size_t off = 0; off < tokens.size(); off += chunkSize) {
        const int32_t n = static_cast<int32_t>(std::min(chunkSize, tokens.size() - off));
        llama_batch batch = llama_batch_get_one(tokens.data() + off, n);
        if (llama_decode(g_llmCtx, batch) != 0) {
            return 0;
        }
    }

    // Sampler chain: repetition penalty + top-k + top-p + min-p + temperature + dist
    llama_sampler_chain_params sparams = llama_sampler_chain_default_params();
    sparams.no_perf = true;
    llama_sampler* smpl = llama_sampler_chain_init(sparams);
    if (!smpl) return 0;

    const int32_t nVocab = llama_vocab_n_tokens(vocab);
    llama_sampler_chain_add(smpl, llama_sampler_init_penalties(nVocab, 64, 1.12f, 0.05f, 0.05f));
    llama_sampler_chain_add(smpl, llama_sampler_init_top_k(40));
    llama_sampler_chain_add(smpl, llama_sampler_init_top_p(0.90f, 1));
    llama_sampler_chain_add(smpl, llama_sampler_init_min_p(0.05f, 1));
    llama_sampler_chain_add(smpl, llama_sampler_init_temp(std::max(0.15f, std::min(1.1f, temperature))));
    llama_sampler_chain_add(smpl, llama_sampler_init_dist(42));

    std::string generated;
    generated.reserve(512);
    char pieceBuf[256];

    for (int i = 0; i < genLimit; i++) {
        llama_token nextTok = llama_sampler_sample(smpl, g_llmCtx, -1);
        if (llama_vocab_is_eog(vocab, nextTok)) {
            break;
        }
        int32_t nPiece = llama_token_to_piece(vocab, nextTok, pieceBuf, static_cast<int32_t>(sizeof(pieceBuf)), 0, false);
        if (nPiece > 0) {
            generated.append(pieceBuf, static_cast<size_t>(nPiece));
            // Stop cleanly if model outputs ChatML delimiter or role prefix
            if (generated.find("<|im_end|>") != std::string::npos ||
                generated.find("<|im_start|>") != std::string::npos ||
                generated.find("\nКлиент:") != std::string::npos) {
                break;
            }
        }
        llama_batch stepBatch = llama_batch_get_one(&nextTok, 1);
        if (llama_decode(g_llmCtx, stepBatch) != 0) {
            break;
        }
    }

    llama_sampler_free(smpl);

    // Strip any trailing stop marker
    for (const char* marker : {"<|im_end|>", "<|im_start|>", "\nКлиент:"}) {
        size_t pos = generated.find(marker);
        if (pos != std::string::npos) {
            generated.resize(pos);
        }
    }

    if (generated.empty()) {
        outUTF8[0] = '\0';
        return 0;
    }

    size_t copyLen = std::min(generated.size(), static_cast<size_t>(outCap - 1));
    // Avoid splitting a multi-byte UTF-8 character at the boundary
    while (copyLen > 0 && (static_cast<unsigned char>(generated[copyLen]) & 0xC0) == 0x80) {
        copyLen--;
    }
    std::memcpy(outUTF8, generated.data(), copyLen);
    outUTF8[copyLen] = '\0';
    return static_cast<int>(copyLen);
}

// ============================================================================
// 2. 240M Russian ASR — Sber GigaAM-v3 Punct CTC (sherpa-onnx)
// ============================================================================

namespace {
std::mutex g_asrMutex;
const SherpaOnnxOfflineRecognizer* g_gigaRecognizer = nullptr;
}

extern "C" int loadGigaAM(const char* gigaamDir) try {
    if (!gigaamDir || !gigaamDir[0]) return 0;
    std::lock_guard<std::mutex> lock(g_asrMutex);
    if (g_gigaRecognizer) return 1;

    std::string root(gigaamDir);
    std::string modelPath = root + "/model.int8.onnx";
    std::string tokensPath = root + "/tokens.txt";

    SherpaOnnxOfflineRecognizerConfig cfg;
    std::memset(&cfg, 0, sizeof(cfg));
    cfg.feat_config.sample_rate = 16000;
    cfg.feat_config.feature_dim = 64;
    cfg.model_config.nemo_ctc.model = modelPath.c_str();
    cfg.model_config.tokens = tokensPath.c_str();
    cfg.model_config.num_threads = 2;
    cfg.model_config.debug = 0;
    cfg.model_config.provider = "cpu";
    cfg.decoding_method = "greedy_search";
    cfg.max_active_paths = 4;

    g_gigaRecognizer = SherpaOnnxCreateOfflineRecognizer(&cfg);
    return g_gigaRecognizer ? 1 : 0;
} catch (...) {
    // Swift treats zero as a failed load and can use the fallback engine.
    return 0;
}

extern "C" int isGigaAMReady(void) {
    std::lock_guard<std::mutex> lock(g_asrMutex);
    return g_gigaRecognizer ? 1 : 0;
}

extern "C" void unloadGigaAM(void) {
    std::lock_guard<std::mutex> lock(g_asrMutex);
    if (g_gigaRecognizer) {
        SherpaOnnxDestroyOfflineRecognizer(g_gigaRecognizer);
        g_gigaRecognizer = nullptr;
    }
}

extern "C" int recognizeGigaAM(
    const int16_t* pcm,
    int sampleCount,
    int sampleRate,
    char* outUTF8,
    int outCap
) {
    if (!pcm || sampleCount < 400 || sampleRate <= 0 || !outUTF8 || outCap <= 1) return 0;
    std::lock_guard<std::mutex> lock(g_asrMutex);
    if (!g_gigaRecognizer) return 0;

    std::vector<float> samples(static_cast<size_t>(sampleCount));
    for (int i = 0; i < sampleCount; i++) {
        samples[static_cast<size_t>(i)] = static_cast<float>(pcm[i]) / 32768.0f;
    }

    const SherpaOnnxOfflineStream* stream = SherpaOnnxCreateOfflineStream(g_gigaRecognizer);
    if (!stream) return 0;

    // sherpa-onnx automatically resamples 8 kHz telephony PCM -> 16 kHz internally
    SherpaOnnxAcceptWaveformOffline(stream, sampleRate, samples.data(), sampleCount);
    SherpaOnnxDecodeOfflineStream(g_gigaRecognizer, stream);

    const SherpaOnnxOfflineRecognizerResult* res = SherpaOnnxGetOfflineStreamResult(stream);
    int written = 0;
    if (res && res->text && res->text[0]) {
        size_t len = std::strlen(res->text);
        size_t copyLen = std::min(len, static_cast<size_t>(outCap - 1));
        while (copyLen > 0 && (static_cast<unsigned char>(res->text[copyLen]) & 0xC0) == 0x80) {
            copyLen--;
        }
        std::memcpy(outUTF8, res->text, copyLen);
        outUTF8[copyLen] = '\0';
        written = static_cast<int>(copyLen);
    } else {
        outUTF8[0] = '\0';
    }

    if (res) SherpaOnnxDestroyOfflineRecognizerResult(res);
    SherpaOnnxDestroyOfflineStream(stream);
    return written;
}

// ============================================================================
// 3. Live On-Device Neural Russian TTS — Piper VITS INT8 (sherpa-onnx)
// ============================================================================

namespace {
std::mutex g_ttsMutex;
const SherpaOnnxOfflineTts* g_neuralTTS = nullptr;
std::string g_loadedVoice;
}

extern "C" int loadNeuralTTS(const char* ttsRootDir, const char* voiceName) try {
    if (!ttsRootDir || !ttsRootDir[0] || !voiceName || !voiceName[0]) return 0;
    std::lock_guard<std::mutex> lock(g_ttsMutex);

    std::string voice(voiceName);
    if (voice != "dmitri" && voice != "denis" && voice != "natasha" && voice != "irina") {
        voice = "dmitri";
    }
    if (voice == "natasha") {
        // Female neural voice bundled as irina (high-clarity Russian Piper INT8)
        voice = "irina";
    }
    if (g_neuralTTS && g_loadedVoice == voice) {
        return 1;
    }

    if (g_neuralTTS) {
        SherpaOnnxDestroyOfflineTts(g_neuralTTS);
        g_neuralTTS = nullptr;
        g_loadedVoice.clear();
    }

    std::string root(ttsRootDir);
    std::string modelPath = root + "/" + voice + "/model.int8.onnx";
    std::string tokensPath = root + "/" + voice + "/tokens.txt";
    std::string espeakDir = root + "/espeak-ng-data";

    SherpaOnnxOfflineTtsConfig cfg;
    std::memset(&cfg, 0, sizeof(cfg));
    cfg.model.vits.model = modelPath.c_str();
    cfg.model.vits.tokens = tokensPath.c_str();
    cfg.model.vits.data_dir = espeakDir.c_str();
    cfg.model.vits.noise_scale = 0.68f;
    cfg.model.vits.noise_scale_w = 0.82f;
    cfg.model.vits.length_scale = 0.96f;
    cfg.model.num_threads = 2;
    cfg.model.debug = 0;
    cfg.model.provider = "cpu";
    cfg.max_num_sentences = 2;
    cfg.silence_scale = 0.18f;

    g_neuralTTS = SherpaOnnxCreateOfflineTts(&cfg);
    if (!g_neuralTTS) return 0;
    g_loadedVoice = voice;
    return 1;
} catch (...) {
    // Swift treats zero as a failed load and can use the fallback engine.
    return 0;
}

extern "C" int isNeuralTTSReady(void) {
    std::lock_guard<std::mutex> lock(g_ttsMutex);
    return g_neuralTTS ? 1 : 0;
}

extern "C" void unloadNeuralTTS(void) {
    std::lock_guard<std::mutex> lock(g_ttsMutex);
    if (g_neuralTTS) {
        SherpaOnnxDestroyOfflineTts(g_neuralTTS);
        g_neuralTTS = nullptr;
        g_loadedVoice.clear();
    }
}

extern "C" int synthesizeNeuralTTS(
    const char* textUTF8,
    float speed,
    int16_t* outPCM,
    int capSamples,
    int* outSampleRate
) {
    if (!textUTF8 || !textUTF8[0] || !outPCM || capSamples <= 0) return 0;
    std::lock_guard<std::mutex> lock(g_ttsMutex);
    if (!g_neuralTTS) return 0;

    float safeSpeed = std::max(0.75f, std::min(1.30f, speed));
    const SherpaOnnxGeneratedAudio* audio = SherpaOnnxOfflineTtsGenerate(g_neuralTTS, textUTF8, 0, safeSpeed);
    if (!audio || !audio->samples || audio->n <= 0) {
        if (audio) SherpaOnnxDestroyOfflineTtsGeneratedAudio(audio);
        return 0;
    }

    int count = std::min(audio->n, capSamples);
    if (outSampleRate) {
        *outSampleRate = audio->sample_rate > 0 ? audio->sample_rate : 22050;
    }

    // Peak-normalize cleanly to warm, crisp speech level without clipping
    float peak = 0.001f;
    for (int i = 0; i < count; i++) {
        float a = std::fabs(audio->samples[i]);
        if (a > peak) peak = a;
    }
    float scale = std::min(30000.0f, 27500.0f / peak);
    for (int i = 0; i < count; i++) {
        float v = audio->samples[i] * scale;
        v = std::max(-32000.0f, std::min(32000.0f, v));
        outPCM[i] = static_cast<int16_t>(v);
    }

    SherpaOnnxDestroyOfflineTtsGeneratedAudio(audio);
    return count;
}

#pragma clang diagnostic pop
