#include <jni.h>
#include <android/log.h>
#include <mutex>
#include <string>
#include <vector>

#include "whisper.h"

#define TAG "PepperWhisper"
#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, TAG, __VA_ARGS__)
#define LOGW(...) __android_log_print(ANDROID_LOG_WARN, TAG, __VA_ARGS__)

namespace {
std::mutex g_mutex;
whisper_context *g_ctx = nullptr;
std::string g_loaded_path;
}  // namespace

extern "C" JNIEXPORT jboolean JNICALL
Java_com_runyourluck_pepper_WhisperNative_init(JNIEnv *env, jobject, jstring model_path) {
    const char *path = env->GetStringUTFChars(model_path, nullptr);
    std::lock_guard<std::mutex> lock(g_mutex);
    if (g_ctx != nullptr && g_loaded_path == path) {
        env->ReleaseStringUTFChars(model_path, path);
        return JNI_TRUE;
    }
    if (g_ctx != nullptr) {
        whisper_free(g_ctx);
        g_ctx = nullptr;
        g_loaded_path.clear();
    }
    whisper_context_params cparams = whisper_context_default_params();
    cparams.use_gpu = false;
    LOGI("Loading model %s", path);
    g_ctx = whisper_init_from_file_with_params(path, cparams);
    const bool ok = g_ctx != nullptr;
    if (ok) {
        g_loaded_path = path;
    } else {
        LOGW("Failed to load %s", path);
    }
    env->ReleaseStringUTFChars(model_path, path);
    return ok ? JNI_TRUE : JNI_FALSE;
}

extern "C" JNIEXPORT void JNICALL
Java_com_runyourluck_pepper_WhisperNative_free(JNIEnv *, jobject) {
    std::lock_guard<std::mutex> lock(g_mutex);
    if (g_ctx != nullptr) {
        whisper_free(g_ctx);
        g_ctx = nullptr;
        g_loaded_path.clear();
    }
}

extern "C" JNIEXPORT jstring JNICALL
Java_com_runyourluck_pepper_WhisperNative_transcribe(
        JNIEnv *env, jobject, jfloatArray audio, jstring language, jint threads) {
    std::lock_guard<std::mutex> lock(g_mutex);
    if (g_ctx == nullptr) {
        return env->NewStringUTF("");
    }

    const jsize n = env->GetArrayLength(audio);
    jfloat *samples = env->GetFloatArrayElements(audio, nullptr);
    const char *lang = env->GetStringUTFChars(language, nullptr);

    whisper_full_params params = whisper_full_default_params(WHISPER_SAMPLING_GREEDY);
    params.print_realtime = false;
    params.print_progress = false;
    params.print_timestamps = false;
    params.print_special = false;
    params.translate = false;
    params.n_threads = threads > 0 ? threads : 2;
    params.no_context = true;
    params.single_segment = false;
    params.language = lang;
    params.detect_language = (std::string(lang) == "auto");

    std::string text;
    if (whisper_full(g_ctx, params, samples, n) == 0) {
        const int segments = whisper_full_n_segments(g_ctx);
        for (int i = 0; i < segments; ++i) {
            const char *piece = whisper_full_get_segment_text(g_ctx, i);
            if (piece != nullptr) text += piece;
        }
    } else {
        LOGW("whisper_full failed");
    }

    env->ReleaseStringUTFChars(language, lang);
    env->ReleaseFloatArrayElements(audio, samples, JNI_ABORT);
    return env->NewStringUTF(text.c_str());
}
