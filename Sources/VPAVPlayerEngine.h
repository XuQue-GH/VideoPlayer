#import "VPPlayerEngine.h"

NS_ASSUME_NONNULL_BEGIN

/// 基于 AVPlayer 的播放引擎，给 MP4/MOV 这类系统原生支持的容器用。
/// 暂停/恢复走 AVPlayer，音频管线不重建，按下去立刻停、立刻响 —— 和系统播放器一致。
/// MKV/AVI 等 AVFoundation 解不了的格式仍然走 VPPlayerEngine（VLC）。
@interface VPAVPlayerEngine : VPPlayerEngine

/// 该文件能否交给 AVFoundation 播放（有视频轨且 asset 可播放）
+ (BOOL)canPlayURL:(NSURL *)url;

@end

NS_ASSUME_NONNULL_END
