#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// 拖动进度条时的小窗预览：按目标时间取一帧，带缓存，避免拖动时抖动。
@interface VPPreviewGenerator : NSObject
/// 视频显示宽高比（已考虑拍摄旋转），取不到时按 16:9
@property (nonatomic, readonly) CGFloat aspectRatio;

/// VLC 兜底取帧需要先知道时长，播放页拿到后回填
@property (nonatomic) double duration;

- (instancetype)initWithURL:(NSURL *)url;

/// completion 一定在主线程回调；取不到帧时 image 为 nil。
- (void)requestPreviewAtTime:(double)seconds completion:(void (^)(UIImage * _Nullable image))completion;
- (void)prefetchFramesForDuration:(double)duration fromTime:(double)current;
/// 用户点按/拖动时调用，后台铺帧会暂停 2.5 秒让路
- (void)noteUserInteraction;
/// 关播放页时收掉常驻预览播放器（内部丢后台释放）
- (void)shutdown;
/// 预览播放器要挂在这个视图上才能建出视频输出（传播放页的 view）
@property (nonatomic, weak, nullable) UIView *hostView;

@end


/// 自定义进度条：轨道 4pt，滑块 14pt（拖动时 18pt），整体点击高度 44pt。
@interface VPScrubBar : UIControl

@property (nonatomic) double progress;          // 0 ~ 1
@property (nonatomic) BOOL scrubEnabled;
@property (nonatomic, copy, nullable) void (^onScrub)(double ratio, BOOL began);
@property (nonatomic, copy, nullable) void (^onCommit)(double ratio);
/// 预览小窗按视频比例显示：竖屏视频就是竖的
@property (nonatomic) CGFloat videoAspectRatio;
/// 首次拖动还没解出帧时显示的底图（库缩略图）
@property (nonatomic, strong, nullable) UIImage *placeholderImage;

/// 拖动中由外部塞进来，用于气泡显示
- (void)updatePreviewImage:(nullable UIImage *)image timeText:(NSString *)timeText;
- (void)updatePreviewTimeText:(NSString *)timeText;

@end


/// 手势操作时中间弹出的轻提示。
@interface VPHUDView : UIView

@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *textLabel;

- (void)showIcon:(NSString *)symbol text:(NSString *)text;
- (void)showImage:(UIImage * _Nullable)image text:(NSString *)text;

@end

NS_ASSUME_NONNULL_END
