#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@class VLCMediaPlayer;

typedef NS_ENUM(NSInteger, VPPlayerStatus) {
    VPPlayerStatusIdle = 0,
    VPPlayerStatusOpening,
    VPPlayerStatusPlaying,
    VPPlayerStatusPaused,
    VPPlayerStatusEnded,
    VPPlayerStatusFailed
};

typedef NS_ENUM(NSInteger, VPFitMode) {
    VPFitModeAuto = 0,   // 按片源比例自动选适应/填充
    VPFitModeFit,        // 完整显示，留黑边
    VPFitModeFill        // 铺满，裁掉边缘
};

/// 对 MobileVLCKit 的一层薄封装：状态机、续播提示、按比例适配、音轨。
/// 已知的 VLC 坑都在这里处理（播完 seek 需重建 media、开屏时间戳乱跳等）。
@interface VPPlayerEngine : NSObject

@property (nonatomic, readonly) VPPlayerStatus status;
@property (nonatomic, readonly) double currentTime;
@property (nonatomic, readonly) double duration;
@property (nonatomic, readonly) BOOL isPlaying;
@property (nonatomic, readonly) BOOL isBuffering;
@property (nonatomic, readonly) BOOL hasVideo;
@property (nonatomic, readonly) CGSize videoSize;
@property (nonatomic, readonly) NSString *errorText;

@property (nonatomic) float speed;             // 0.5 ~ 2.0
@property (nonatomic) VPFitMode fitMode;
@property (nonatomic) BOOL muted;
@property (nonatomic) int volume;              // 0 ~ 100

@property (nonatomic, copy, nullable) void (^onStatusChange)(void);
@property (nonatomic, copy, nullable) void (^onTimeChange)(void);
@property (nonatomic, copy, nullable) void (^onEnd)(void);

- (void)loadURL:(NSURL *)url;

/// 把播放器交给后台线程回收：MKV 在主线程释放会卡住，预览播放器同理。
+ (void)retirePlayer:(VLCMediaPlayer *)player;

- (instancetype)initWithURL:(NSURL *)url;

- (void)attachView:(UIView *)view;
- (void)detachView;

- (void)start;
- (void)startAtTime:(double)seconds;
- (void)stop;
- (void)retry;

- (void)togglePlay;
- (void)replay;
- (void)seekTo:(double)seconds;
- (void)skip:(double)seconds;

- (void)setSpeed:(float)speed;
- (void)cycleSpeed;
- (void)applyFitMode;

- (void)pauseForBackground;
- (void)reactivateAudio;

/// 音轨（返回空数组表示该文件没有对应轨道）
- (NSArray<NSString *> *)audioTrackNames;
- (NSArray<NSNumber *> *)audioTrackIndexes;
- (int)currentAudioTrackIndex;
- (void)selectAudioTrackIndex:(int)index;

@end

NS_ASSUME_NONNULL_END
