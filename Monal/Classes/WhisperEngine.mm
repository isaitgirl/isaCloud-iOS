//
//  WhisperEngine.mm
//  Monal
//
//  isaCloud: iOS port of the Android whisper_jni.cpp. Same progress logic (encoder heartbeat,
//  throttling, cancellation polled about every 20 ms) and the same whisper_full parameters.
//  JNI is replaced by blocks. No C++ leaks out of this file: the header is plain Objective-C.
//

#import "WhisperEngine.h"

#include "whisper.h"

#include <algorithm>
#include <atomic>
#include <cctype>
#include <climits>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <new>
#include <string>
#include <sys/stat.h>
#include <time.h>

NSErrorDomain const WhisperEngineErrorDomain = @"WhisperEngineErrorDomain";

namespace {

constexpr int64_t kProgressIntervalNs = 100 * 1000 * 1000; // 100 ms
constexpr int64_t kAbortIntervalNs = 20 * 1000 * 1000;     // 20 ms
constexpr int kProgressStepMilli = 5;                      // 0,5%
constexpr int kSampleRate = 16000;
constexpr double kWhisperChunkMs = 30000.0;                // whisper's 30 s window
constexpr const char kReplacementChar[] = "\xEF\xBF\xBD";  // U+FFFD

struct CallbackState {
    void (^onProgress)(float) = nil;
    BOOL (^isCancelled)(void) = nil;
    int64_t total_ms = 0;
    std::atomic<int64_t> last_t1_cs{0};
    std::atomic<float> chunk_start{0.0f};
    std::atomic<int> chunk_tokens{0};
    std::atomic<int> phase{0}; // 0 = idle, 1 = encoder, 2 = decoder
    std::atomic<int64_t> encoder_start_ns{0};
    std::atomic<int> last_progress_milli{-1};
    std::atomic<int64_t> last_progress_ns{0};
    std::atomic<int64_t> last_abort_check_ns{0};
    std::atomic<bool> cancelled{false};
};

// isaCloud: CLOCK_UPTIME_RAW does not advance while the system is suspended, so the heartbeat
// does not count time the app spent frozen. It only drives progress, never a timeout.
int64_t now_ns() {
    struct timespec ts;
    clock_gettime(CLOCK_UPTIME_RAW, &ts);
    return static_cast<int64_t>(ts.tv_sec) * 1000000000LL + static_cast<int64_t>(ts.tv_nsec);
}

void silent_log_callback(enum ggml_log_level, const char *, void *) {
    // isaCloud: internal whisper/ggml logs are suppressed so they do not pollute the app log.
}

void update_progress(CallbackState * cb, float progress) {
    if (cb == nullptr || cb->onProgress == nil || cb->cancelled.load()) {
        return;
    }
    if (progress < 0.0f) {
        progress = 0.0f;
    } else if (progress > 1.0f) {
        progress = 1.0f;
    }
    const int milli = static_cast<int>(progress * 1000.0f + 0.5f);
    const int previous = cb->last_progress_milli.load();
    if (previous >= 0) {
        if (milli <= previous) {
            return;
        }
        if (milli < 1000 && milli - previous < kProgressStepMilli) {
            return;
        }
    }
    const int64_t now = now_ns();
    if (previous >= 0 && milli < 1000 &&
            now - cb->last_progress_ns.load() < kProgressIntervalNs) {
        return;
    }
    cb->last_progress_milli.store(milli);
    cb->last_progress_ns.store(now);

    // isaCloud: a caller's block must never take the job down. ObjC exceptions are swallowed here
    // because they cannot unwind through whisper.cpp's C/C++ code.
    @try {
        cb->onProgress(progress);
    } @catch (NSException *exception) {
        // intentionally ignored
    }
}

bool abort_callback(void * user_data);

// isaCloud: fraction of the audio covered by the current 30 s chunk (1.0 for short audio).
float chunk_share(const CallbackState * cb) {
    if (cb == nullptr || cb->total_ms <= 0) {
        return 0.0f;
    }
    const float base = cb->chunk_start.load();
    const double remaining = static_cast<double>(cb->total_ms) * (1.0 - base);
    if (remaining <= 0.0) {
        return 0.0f;
    }
    const double chunk_ms = std::min(kWhisperChunkMs, std::max(1000.0, remaining));
    return static_cast<float>(std::min(1.0 - base, chunk_ms / static_cast<double>(cb->total_ms)));
}

// isaCloud: estimated overall progress inside the chunk (whisper calls progress_callback only once
// per 30 s chunk; on short audio it stayed at 0% and jumped to the end).
float chunk_overall_progress(const CallbackState * cb, float within_chunk) {
    const float base = std::min(0.97f, cb->chunk_start.load());
    const float share = chunk_share(cb);
    if (within_chunk < 0.0f) {
        within_chunk = 0.0f;
    } else if (within_chunk > 1.0f) {
        within_chunk = 1.0f;
    }
    const float overall = base + share * 0.95f * within_chunk;
    return std::min(0.97f, std::max(base, overall));
}

bool encoder_begin_callback(whisper_context *, whisper_state *, void * user_data) {
    auto * cb = static_cast<CallbackState *>(user_data);
    if (cb == nullptr) {
        return true;
    }
    if (abort_callback(user_data)) {
        return false;
    }
    cb->chunk_tokens.store(0);
    cb->phase.store(1);
    cb->encoder_start_ns.store(now_ns());
    update_progress(cb, chunk_overall_progress(cb, 0.05f));
    return true;
}

void logits_filter_callback(
        whisper_context *,
        whisper_state *,
        const whisper_token_data *,
        int,
        float *,
        void * user_data) {
    auto * cb = static_cast<CallbackState *>(user_data);
    if (cb == nullptr) {
        return;
    }
    cb->phase.store(2);
    const int tokens = cb->chunk_tokens.fetch_add(1) + 1;
    const float chunk_seconds = chunk_share(cb) * static_cast<float>(cb->total_ms) / 1000.0f;
    const float expected = std::max(12.0f, chunk_seconds * 3.5f);
    const float token_fraction =
            0.80f + 0.15f * std::min(1.0f, static_cast<float>(tokens) / expected);
    update_progress(cb, chunk_overall_progress(cb, token_fraction));
}

void new_segment_callback(whisper_context * ctx, whisper_state *, int, void * user_data) {
    auto * cb = static_cast<CallbackState *>(user_data);
    if (cb == nullptr || ctx == nullptr) {
        return;
    }
    const int n = whisper_full_n_segments(ctx);
    if (n > 0) {
        const int64_t t1 = whisper_full_get_segment_t1(ctx, n - 1);
        const int64_t prev = cb->last_t1_cs.load();
        if (t1 > prev) {
            cb->last_t1_cs.store(t1);
            if (cb->total_ms > 0) {
                float segment_fraction =
                        static_cast<float>(
                                (static_cast<double>(t1) * 10.0) /
                                static_cast<double>(cb->total_ms));
                if (segment_fraction > 1.0f) {
                    segment_fraction = 1.0f;
                }
                update_progress(
                        cb,
                        std::min(0.97f, std::max(0.0f, segment_fraction * 0.97f)));
            }
        }
    }
}

void progress_callback(whisper_context *, whisper_state *, int progress, void * user_data) {
    auto * cb = static_cast<CallbackState *>(user_data);
    if (cb == nullptr) {
        return;
    }
    float base = static_cast<float>(progress) / 100.0f;
    if (base < 0.0f) {
        base = 0.0f;
    } else if (base > 0.97f) {
        base = 0.97f;
    }
    cb->phase.store(0);
    cb->chunk_start.store(base);
    cb->chunk_tokens.store(0);
    update_progress(cb, base);
}

bool abort_callback(void * user_data) {
    auto * cb = static_cast<CallbackState *>(user_data);
    if (cb == nullptr) {
        return false;
    }
    if (cb->cancelled.load()) {
        return true;
    }
    const int64_t now = now_ns();
    // isaCloud: the CPU backend calls this per graph node; during the encoder we use it as a
    // heartbeat so the percentage moves while encoding runs (decoding has tokens instead).
    if (cb->phase.load() == 1 && cb->total_ms > 0 && cb->onProgress != nil) {
        const int64_t started = cb->encoder_start_ns.load();
        if (started > 0) {
            const float elapsed_ms = static_cast<float>(now - started) / 1000000.0f;
            const float within =
                    0.05f + 0.73f * (1.0f - std::exp(-elapsed_ms / 1500.0f));
            update_progress(cb, chunk_overall_progress(cb, within));
        }
    }
    if (cb->isCancelled == nil) {
        return false;
    }
    const int64_t last = cb->last_abort_check_ns.load();
    if (last != 0 && now - last < kAbortIntervalNs) {
        return false;
    }
    cb->last_abort_check_ns.store(now);

    BOOL cancelled = NO;
    @try {
        cancelled = cb->isCancelled();
    } @catch (NSException *exception) {
        cancelled = NO;
    }
    if (cancelled) {
        cb->cancelled.store(true);
        return true;
    }
    return false;
}

std::string trim(const std::string & value) {
    size_t begin = 0;
    size_t end = value.size();
    while (begin < end && std::isspace(static_cast<unsigned char>(value[begin])) != 0) {
        ++begin;
    }
    while (end > begin && std::isspace(static_cast<unsigned char>(value[end - 1])) != 0) {
        --end;
    }
    return value.substr(begin, end - begin);
}

bool starts_with_no_space(const std::string & value) {
    if (value.empty()) {
        return false;
    }
    switch (value[0]) {
        case '.':
        case ',':
        case '!':
        case '?':
        case ';':
        case ':':
        case ')':
        case ']':
        case '}':
        case '%':
            return true;
        default:
            return false;
    }
}

bool ends_open_punctuation(const std::string & value) {
    if (value.empty()) {
        return false;
    }
    switch (value.back()) {
        case '(':
        case '[':
        case '{':
            return true;
        default:
            return false;
    }
}

std::string join_segments(whisper_context * ctx) {
    std::string result;
    const int n = whisper_full_n_segments(ctx);
    for (int i = 0; i < n; ++i) {
        const char * raw = whisper_full_get_segment_text(ctx, i);
        if (raw == nullptr) {
            continue;
        }
        const std::string segment = trim(std::string(raw));
        if (segment.empty()) {
            continue;
        }
        if (!result.empty() && !ends_open_punctuation(result) && !starts_with_no_space(segment)) {
            result.push_back(' ');
        }
        result.append(segment);
    }
    return trim(result);
}

// isaCloud: makes the text valid UTF-8. Invalid bytes become U+FFFD and NUL is dropped, so the
// NSString is never nil and a sentence is not cut in the middle.
std::string utf8_clean(const std::string & input) {
    std::string out;
    out.reserve(input.size());
    const size_t n = input.size();
    size_t i = 0;
    while (i < n) {
        const unsigned char c = static_cast<unsigned char>(input[i]);
        if (c == 0) {
            ++i;
            continue;
        }
        if (c < 0x80) {
            out.push_back(static_cast<char>(c));
            ++i;
            continue;
        }
        size_t len = 0;
        uint32_t cp = 0;
        if ((c & 0xE0) == 0xC0) {
            len = 2;
            cp = c & 0x1F;
        } else if ((c & 0xF0) == 0xE0) {
            len = 3;
            cp = c & 0x0F;
        } else if ((c & 0xF8) == 0xF0) {
            len = 4;
            cp = c & 0x07;
        } else {
            out.append(kReplacementChar);
            ++i;
            continue;
        }
        if (i + len > n) {
            out.append(kReplacementChar);
            ++i;
            continue;
        }
        bool ok = true;
        for (size_t k = 1; k < len; ++k) {
            const unsigned char cc = static_cast<unsigned char>(input[i + k]);
            if ((cc & 0xC0) != 0x80) {
                ok = false;
                break;
            }
            cp = (cp << 6) | (cc & 0x3F);
        }
        if (ok) {
            const bool overlong = (len == 2 && cp < 0x80) || (len == 3 && cp < 0x800) ||
                    (len == 4 && cp < 0x10000);
            const bool surrogate = cp >= 0xD800 && cp <= 0xDFFF;
            const bool too_big = cp > 0x10FFFF;
            ok = !(overlong || surrogate || too_big);
        }
        if (ok) {
            out.append(input, i, len);
            i += len;
        } else {
            out.append(kReplacementChar);
            ++i;
        }
    }
    return out;
}

bool is_auto_language(const std::string & language) {
    if (language.empty()) {
        return true;
    }
    if (language.size() != 4) {
        return false;
    }
    return std::tolower(static_cast<unsigned char>(language[0])) == 'a' &&
           std::tolower(static_cast<unsigned char>(language[1])) == 'u' &&
           std::tolower(static_cast<unsigned char>(language[2])) == 't' &&
           std::tolower(static_cast<unsigned char>(language[3])) == 'o';
}

void set_error(NSError ** error, WhisperEngineError code, NSString * message) {
    if (error == nullptr) {
        return;
    }
    *error = [NSError errorWithDomain:WhisperEngineErrorDomain
                                 code:(NSInteger)code
                             userInfo:@{NSLocalizedDescriptionKey: message}];
}

} // namespace

@implementation WhisperEngine {
    whisper_context * _ctx;
    NSInteger _threads;
}

- (nullable instancetype)initWithModelPath:(NSString *)path threads:(NSInteger)threads error:(NSError **)error {
    self = [super init];
    if (self == nil) {
        return nil;
    }
    _ctx = nullptr;
    _threads = threads;
    try {
        if (path == nil) {
            set_error(error, WhisperEngineErrorModel, @"Caminho do modelo Whisper inválido");
            return nil;
        }
        if (threads <= 0) {
            set_error(error, WhisperEngineErrorModel, @"Número de threads inválido");
            return nil;
        }
        const char * chars = path.fileSystemRepresentation;
        if (chars == nullptr || chars[0] == '\0') {
            set_error(error, WhisperEngineErrorModel, @"Caminho do modelo Whisper vazio");
            return nil;
        }
        const std::string file_path(chars);
        struct stat st {};
        if (::stat(file_path.c_str(), &st) != 0 || !S_ISREG(st.st_mode) || st.st_size <= 0) {
            set_error(error, WhisperEngineErrorModel, @"Arquivo de modelo Whisper inválido");
            return nil;
        }

        whisper_log_set(silent_log_callback, nullptr);
        whisper_context_params cparams = whisper_context_default_params();
        cparams.use_gpu = false;
        cparams.flash_attn = false;

        whisper_context * ctx = whisper_init_from_file_with_params(file_path.c_str(), cparams);
        if (ctx == nullptr) {
            set_error(error, WhisperEngineErrorModel, @"Falha ao carregar o modelo Whisper");
            return nil;
        }
        _ctx = ctx;
        return self;
    } catch (const std::bad_alloc &) {
        set_error(error, WhisperEngineErrorModel, @"Memória insuficiente para carregar o modelo Whisper");
        return nil;
    } catch (...) {
        set_error(error, WhisperEngineErrorModel, @"Falha inesperada ao carregar o modelo Whisper");
        return nil;
    }
}

- (nullable NSString *)transcribeSamples:(const float *)samples
                                   count:(NSInteger)count
                                language:(NSString *)language
                              onProgress:(nullable void (^)(float))onProgress
                             isCancelled:(nullable BOOL (^)(void))isCancelled
                                   error:(NSError **)error {
    // isaCloud: one job at a time. The lock also makes close() wait for the job to finish (never
    // call close() from inside onProgress/isCancelled).
    @synchronized (self) {
        try {
            if (_ctx == nullptr) {
                set_error(error, WhisperEngineErrorFailed, @"Contexto Whisper inválido");
                return nil;
            }
            if (samples == nullptr) {
                set_error(error, WhisperEngineErrorFailed, @"Amostras de áudio inválidas");
                return nil;
            }
            if (count <= 0) {
                return @"";
            }
            if (count > INT_MAX) {
                set_error(error, WhisperEngineErrorFailed, @"Áudio longo demais para transcrever");
                return nil;
            }
            const int n_samples = static_cast<int>(count);

            std::string lang;
            if (language != nil) {
                const char * chars = language.UTF8String;
                if (chars != nullptr) {
                    lang.assign(chars);
                }
            }

            CallbackState cb;
            cb.onProgress = onProgress;
            cb.isCancelled = isCancelled;

            whisper_full_params params = whisper_full_default_params(WHISPER_SAMPLING_GREEDY);
            params.strategy = WHISPER_SAMPLING_GREEDY;
            // isaCloud: whisper.cpp's greedy default is best_of=5 in the temperature fallback; on a
            // phone that multiplies the cost by 5 on hard audio. One decoder is enough.
            params.greedy.best_of = 1;
            params.n_threads = static_cast<int>(_threads);
            params.translate = false;
            params.no_context = true;
            params.print_special = false;
            params.print_progress = false;
            params.print_realtime = false;
            params.print_timestamps = false;
            params.token_timestamps = false;
            params.suppress_blank = true;
            params.detect_language = false;
            params.language = is_auto_language(lang) ? nullptr : lang.c_str();

            if (onProgress != nil || isCancelled != nil) {
                cb.total_ms = (static_cast<int64_t>(n_samples) * 1000LL) / kSampleRate;
                params.new_segment_callback = new_segment_callback;
                params.new_segment_callback_user_data = &cb;
                params.progress_callback = progress_callback;
                params.progress_callback_user_data = &cb;
                params.encoder_begin_callback = encoder_begin_callback;
                params.encoder_begin_callback_user_data = &cb;
                params.logits_filter_callback = logits_filter_callback;
                params.logits_filter_callback_user_data = &cb;
                params.abort_callback = abort_callback;
                params.abort_callback_user_data = &cb;
            }

            const int result = whisper_full(_ctx, params, samples, n_samples);
            if (cb.cancelled.load()) {
                set_error(error, WhisperEngineErrorCancelled, @"Transcrição cancelada");
                return nil;
            }
            if (result != 0) {
                set_error(error, WhisperEngineErrorFailed, @"Falha ao transcrever o áudio");
                return nil;
            }

            const std::string text = utf8_clean(join_segments(_ctx));
            update_progress(&cb, 1.0f);
            NSString * result_string = [NSString stringWithUTF8String:text.c_str()];
            if (result_string == nil) {
                set_error(error, WhisperEngineErrorFailed, @"Falha ao preparar o texto transcrito");
            }
            return result_string;
        } catch (const std::bad_alloc &) {
            set_error(error, WhisperEngineErrorFailed, @"Memória insuficiente durante a transcrição");
            return nil;
        } catch (...) {
            set_error(error, WhisperEngineErrorFailed, @"Falha inesperada durante a transcrição");
            return nil;
        }
    }
}

- (void)close {
    @synchronized (self) {
        if (_ctx != nullptr) {
            whisper_free(_ctx);
            _ctx = nullptr;
        }
    }
}

- (void)dealloc {
    [self close];
}

@end
