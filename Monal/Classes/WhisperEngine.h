//
//  WhisperEngine.h
//  Monal
//
//  isaCloud: Objective-C facade over whisper.cpp (local audio transcription).
//  This header exposes no C++ and does not import whisper.h; only the .mm uses the engine.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSErrorDomain const WhisperEngineErrorDomain;

typedef NS_ERROR_ENUM(WhisperEngineErrorDomain, WhisperEngineError) {
    WhisperEngineErrorModel = 1,      // model missing, invalid, or not enough memory to load it
    WhisperEngineErrorFailed = 2,     // transcription or result preparation failed
    WhisperEngineErrorCancelled = 3   // cancelled through isCancelled
};

/// whisper.cpp context for one transcription job. One at a time: create, use, close.
/// Methods are synchronous and must run off the main thread.
@interface WhisperEngine : NSObject

/// Loads the ggml model. Fails with WhisperEngineErrorModel if the file cannot be opened.
- (nullable instancetype)initWithModelPath:(NSString *)path threads:(NSInteger)threads error:(NSError **)error;

/// Transcribes 16 kHz mono Float32 PCM. An empty `language` or "auto" means automatic detection.
/// `onProgress` receives 0..1, monotonic (may be called from another thread). `isCancelled` is
/// polled about every 20 ms during the encoder and decoding.
/// Do not call -close from inside either block.
- (nullable NSString *)transcribeSamples:(const float *)samples
                                   count:(NSInteger)count
                                language:(NSString *)language
                              onProgress:(nullable void (^)(float progress))onProgress
                             isCancelled:(nullable BOOL (^)(void))isCancelled
                                   error:(NSError **)error;

/// Frees the context. Also called from dealloc.
- (void)close;

@end

NS_ASSUME_NONNULL_END
