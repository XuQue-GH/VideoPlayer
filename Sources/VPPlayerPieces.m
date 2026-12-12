#import "VPPlayerPieces.h"
#import "VPTheme.h"
#import <AVFoundation/AVFoundation.h>
#import "VPLog.h"
#import <MobileVLCKit/MobileVLCKit.h>
#import "VPPlayerEngine.h"

#pragma mark - VPPreviewGenerator

@interface VPPreviewGenerator () <VLCMediaThumbnailerDelegate, VLCMediaPlayerDelegate>
@property (nonatomic, strong) AVURLAsset *asset;
@property (nonatomic, strong) AVAssetImageGenerator *generator;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, UIImage *> *cache;
@property (nonatomic, strong) NSMutableArray<NSNumber *> *cacheKeys;
@property (nonatomic) double pendingSeconds;
@property (nonatomic, copy) void (^pendingCompletion)(UIImage *);
@property (nonatomic) BOOL generating;
@property (nonatomic) BOOL loggedAssetInfo;
@property (nonatomic) BOOL loggedFirstSuccess;
@property (nonatomic, strong) NSURL *url;
@property (nonatomic) BOOL usesVLC;                 // AVFoundation 打不开的封装（MKV 等）走 VLC 取帧
@property (nonatomic, strong) VLCMediaThumbnailer *activeThumbnailer;
@property (nonatomic) double generationSeconds;
@property (nonatomic) NSInteger generationKey;
@property (nonatomic) NSInteger generationEpoch;
@property (nonatomic) NSInteger activeThumbnailEpoch;
@property (nonatomic, strong) NSMutableArray<NSNumber *> *prefetchQueue;
@property (nonatomic, strong) NSDate *lastInteraction;
// 常驻预览播放器：只给 MKV 这类 AVFoundation 打不开的文件用。
// 打开一次文件后靠 seek + 截图取帧，单帧几百毫秒，比每次重建 VLCMediaThumbnailer 快得多。
@property (nonatomic, strong) VLCMediaPlayer *previewPlayer;
@property (nonatomic, strong) UIView *previewDrawable;
@property (nonatomic) BOOL previewPlayerStarting;
@property (nonatomic) BOOL previewPlayerReady;
@property (nonatomic) BOOL previewPlayerFailed;
@property (nonatomic) BOOL awaitingSnapshot;
@property (nonatomic) double snapshotSeconds;
@property (nonatomic, strong) NSTimer *snapshotTimer;
@property (nonatomic) NSInteger snapshotCounter;

- (void)storeCachedImage:(UIImage *)image forKey:(NSNumber *)key;
- (void)clearCache;
@end

// 640×640 的预览帧解码后每张约 1.6 MB；限制 30 张，最坏约 48 MB。
// 拖动只需要当前时间附近几秒的帧，没必要把整条视频都留在内存里。
static const NSUInteger kVPPreviewCacheLimit = 30;

@implementation VPPreviewGenerator

- (instancetype)initWithURL:(NSURL *)url {
    self = [super init];
    if (self) {
        _url = url;
        _asset = [AVURLAsset URLAssetWithURL:url options:nil];
        _usesVLC = ([_asset tracksWithMediaType:AVMediaTypeVideo].count == 0);
        if (!_usesVLC) {
            _generator = [AVAssetImageGenerator assetImageGeneratorWithAsset:_asset];
            _generator.appliesPreferredTrackTransform = YES;
            _generator.maximumSize = CGSizeMake(640, 640);
            _generator.requestedTimeToleranceBefore = CMTimeMakeWithSeconds(0.25, 600);
            _generator.requestedTimeToleranceAfter = CMTimeMakeWithSeconds(0.25, 600);
        }
        _cache = [NSMutableDictionary dictionary];
        _cacheKeys = [NSMutableArray array];
        // 常驻预览播放器在这台机器上始终起不来（VLC 状态停在 Buffering，2.5 秒超时），
        // 还会多占一个解码器和内存，先停用，统一走缩略器 + 后台铺帧。
        _previewPlayerFailed = YES;
        _aspectRatio = [self computeAspectRatio];
    }
    return self;
}

- (CGFloat)computeAspectRatio {
    AVAssetTrack *track = [self.asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
    if (!track) { return 16.0 / 9.0; }
    CGSize natural = track.naturalSize;
    CGRect rect = CGRectApplyAffineTransform(CGRectMake(0, 0, natural.width, natural.height), track.preferredTransform);
    CGFloat w = fabs(rect.size.width);
    CGFloat h = fabs(rect.size.height);
    if (w < 1 || h < 1) { return 16.0 / 9.0; }
    return w / h;
}

/// 按插入顺序淘汰旧帧，避免整表清空导致拖动时刚看过的位置又变黑。
- (void)storeCachedImage:(UIImage *)image forKey:(NSNumber *)key {
    if (!image || !key) { return; }
    if (self.cache[key]) {
        [self.cacheKeys removeObject:key];
    }
    self.cache[key] = image;
    [self.cacheKeys addObject:key];
    while (self.cacheKeys.count > kVPPreviewCacheLimit) {
        NSNumber *oldest = self.cacheKeys.firstObject;
        if (!oldest) { break; }
        [self.cacheKeys removeObjectAtIndex:0];
        [self.cache removeObjectForKey:oldest];
    }
}

- (void)clearCache {
    [self.cache removeAllObjects];
    [self.cacheKeys removeAllObjects];
}

/// 拖动时每秒会来几十次请求，不能每次都排进队列——那样解码永远追不上手指，
/// 结果全部因过期被丢掉，小窗就一直黑着。这里只保留「最新位置」一个任务：
/// 在途任务结束后，如果手指已经移到别处，再按最新位置解一帧。
- (void)requestPreviewAtTime:(double)seconds completion:(void (^)(UIImage *))completion {
    if (!isfinite(seconds) || seconds < 0) { seconds = 0; }
    NSInteger key = (NSInteger)llround(seconds * 2.0); // 0.5 秒一档
    UIImage *cached = self.cache[@(key)];
    if (cached) { completion(cached); return; }

    // 还没有这一帧时，先把附近已经解出来的帧显示出来，别让小窗空着等
    UIImage *nearby = [self nearestCachedImageForSeconds:seconds tolerance:2.5];
    if (nearby) { completion(nearby); }

    self.pendingSeconds = seconds;
    self.pendingCompletion = completion;
    if (!self.generating) { [self startNextGeneration]; }
}

- (UIImage *)nearestCachedImageForSeconds:(double)seconds tolerance:(double)tolerance {
    UIImage *best = nil;
    double bestGap = tolerance + 0.001;
    for (NSNumber *key in self.cache) {
        double t = key.doubleValue / 2.0;
        double gap = fabs(t - seconds);
        if (gap < bestGap) { bestGap = gap; best = self.cache[key]; }
    }
    return best;
}

/// MKV 这类只能靠 VLC 取帧的文件，进播放页后先在后台把整条进度铺一遍（1 秒一帧，最多 120 帧），
/// 拖动时优先命中附近已解好的帧，体感就不再是一格一格等。
- (void)noteUserInteraction {
    self.lastInteraction = [NSDate date];
}

- (void)prefetchFramesForDuration:(double)duration fromTime:(double)current {
    if (!self.usesVLC || duration <= 0.5) { return; }
    // 一秒一帧，最多 120 帧；从当前播放位置向两边扩散，手最容易拖到的地方先铺好
    NSInteger maxFrames = 120;
    NSInteger total = (NSInteger)floor(duration);
    if (total > maxFrames) { total = maxFrames; }
    NSMutableArray<NSNumber *> *targets = [NSMutableArray array];
    NSInteger center = (NSInteger)llround(MIN(MAX(current, 0.5), duration - 0.5));
    [targets addObject:@((double)center)];
    for (NSInteger offset = 1; targets.count < (NSUInteger)total; offset++) {
        BOOL added = NO;
        NSInteger right = center + offset;
        NSInteger left = center - offset;
        if (right <= (NSInteger)duration - 1) { [targets addObject:@((double)right)]; added = YES; }
        if (left >= 1 && targets.count < (NSUInteger)total) { [targets addObject:@((double)left)]; added = YES; }
        if (!added) { break; }
    }
    self.prefetchQueue = targets;
    [self pumpPrefetch];
}

- (void)pumpPrefetch {
    if (self.generating || self.pendingCompletion || self.prefetchQueue.count == 0) { return; }
    // 用户刚点过播放/暂停或正在拖动时，铺帧让路，别和主解码抢资源
    if (self.lastInteraction && [[NSDate date] timeIntervalSinceDate:self.lastInteraction] < 2.5) {
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf pumpPrefetch];
        });
        return;
    }
    NSNumber *target = self.prefetchQueue.firstObject;
    NSInteger key = (NSInteger)llround(target.doubleValue * 2.0);
    if (self.cache[@(key)]) {
        [self.prefetchQueue removeObjectAtIndex:0];
        [self pumpPrefetch];
        return;
    }
    VPLogLine(@"Preview", @"后台铺帧 %.1fs", target.doubleValue);
    [self startVLCGenerationForSeconds:target.doubleValue];
}

- (void)startNextGeneration {
    if (!self.pendingCompletion || self.generating) { return; }
    [self logAssetInfoOnce];

    double seconds = self.pendingSeconds;
    if (self.usesVLC) {
        [self startVLCGenerationForSeconds:seconds];
        return;
    }
    self.generating = YES;
    NSInteger key = (NSInteger)llround(seconds * 2.0);
    NSInteger epoch = self.generationEpoch;
    CMTime time = CMTimeMakeWithSeconds(seconds, 600);
    __weak typeof(self) weakSelf = self;

    [self.generator generateCGImagesAsynchronouslyForTimes:@[[NSValue valueWithCMTime:time]]
                                        completionHandler:^(CMTime requestedTime, CGImageRef image, CMTime actualTime, AVAssetImageGeneratorResult result, NSError *error) {
        UIImage *ui = nil;
        if (result == AVAssetImageGeneratorSucceeded && image != NULL) {
            ui = [UIImage imageWithCGImage:image];
        } else {
            VPLogLine(@"Preview", @"取帧失败 %.2fs result=%ld %@ %ld %@", seconds, (long)result,
                      error.domain ?: @"-", (long)error.code, error.localizedDescription ?: @"-");
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self2 = weakSelf;
            if (!self2 || self2.generationEpoch != epoch) { return; }
            self2.generating = NO;
            if (ui) {
                [self2 storeCachedImage:ui forKey:@(key)];
                if (!self2.loggedFirstSuccess) {
                    self2.loggedFirstSuccess = YES;
                    VPLogLine(@"Preview", @"首帧成功 %.2fs %.0fx%.0f", seconds, ui.size.width, ui.size.height);
                }
            }
            void (^completion)(UIImage *) = self2.pendingCompletion;
            if (fabs(self2.pendingSeconds - seconds) <= 0.25) {
                self2.pendingCompletion = nil;
                if (completion) { completion(ui); }
            } else {
                [self2 startNextGeneration];
            }
        });
    }];
}

#pragma mark VLC 取帧（MKV / AVI 等）

- (void)startVLCGenerationForSeconds:(double)seconds {
    if (self.duration <= 0) {
        VPLogLine(@"Preview", @"VLC 取帧跳过：时长未知");
        void (^completion)(UIImage *) = self.pendingCompletion;
        self.pendingCompletion = nil;
        if (completion) { completion(nil); }
        return;
    }
    self.generating = YES;
    self.generationSeconds = seconds;
    self.generationKey = (NSInteger)llround(seconds * 2.0);

    if (self.previewPlayerFailed) {
        [self startVLCThumbnailerForSeconds:seconds];
        return;
    }
    if (self.previewPlayerReady) {
        [self requestSnapshotForSeconds:seconds];
        return;
    }

    [self ensurePreviewPlayer];
    __weak typeof(self) weakSelf = self;
    [self.snapshotTimer invalidate];
    self.snapshotTimer = [NSTimer scheduledTimerWithTimeInterval:2.5 repeats:NO block:^(NSTimer *timer) {
        __strong typeof(weakSelf) self2 = weakSelf;
        if (!self2 || self2.previewPlayerReady || !self2.generating) { return; }
        VPLogLine(@"Preview", @"预览播放器启动超时，本次播放退回缩略器");
        [self2 shutdown];   // 起不来就彻底放弃，别让后面每次预览都白等
        [self2 startVLCThumbnailerForSeconds:self2.generationSeconds];
    }];
}

#pragma mark 常驻预览播放器

- (void)ensurePreviewPlayer {
    if (self.previewPlayer || self.previewPlayerStarting) { return; }
    self.previewPlayerStarting = YES;

    UIView *host = self.hostView;
    if (!host) { host = UIApplication.sharedApplication.windows.firstObject; }
    if (!host) {
        self.previewPlayerFailed = YES;
        VPLogLine(@"Preview", @"预览播放器没有可挂载的视图，退回缩略器");
        if (self.generating) { [self startVLCThumbnailerForSeconds:self.generationSeconds]; }
        return;
    }
    UIView *drawable = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 2, 2)];
    drawable.alpha = 0.01;
    drawable.userInteractionEnabled = NO;
    [host addSubview:drawable];

    VLCMedia *media = [VLCMedia mediaWithURL:self.url];
    [media addOption:@":no-audio"];
    VLCMediaPlayer *player = [[VLCMediaPlayer alloc] init];
    player.delegate = self;
    player.drawable = drawable;
    player.media = media;
    self.previewPlayer = player;
    self.previewDrawable = drawable;
    [player play];
    VPLogLine(@"Preview", @"常驻预览播放器启动");
}

- (void)mediaPlayerStateChanged:(NSNotification *)notification {
    if (notification.object != self.previewPlayer) { return; }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (notification.object != self.previewPlayer) { return; }
        VLCMediaPlayerState state = self.previewPlayer.state;
        VPLogLine(@"Preview", @"预览器状态 %ld", (long)state);
        if (state == VLCMediaPlayerStatePlaying) {
            if (!self.previewPlayerReady) {
                [self.previewPlayer pause];
                self.previewPlayerReady = YES;
                self.previewPlayerStarting = NO;
                [self.snapshotTimer invalidate];
                self.snapshotTimer = nil;
                VPLogLine(@"Preview", @"预览播放器就绪");
                if (self.generating) { [self requestSnapshotForSeconds:self.generationSeconds]; }
            }
        } else if (state == VLCMediaPlayerStateError) {
            if (!self.previewPlayerFailed) {
                self.previewPlayerFailed = YES;
                VPLogLine(@"Preview", @"预览播放器报错，退回缩略器");
                if (self.generating) { [self startVLCThumbnailerForSeconds:self.generationSeconds]; }
            }
        }
    });
}

- (void)requestSnapshotForSeconds:(double)seconds {
    self.snapshotSeconds = seconds;
    self.awaitingSnapshot = YES;
    [self.previewPlayer setTime:[VLCTime timeWithNumber:@(seconds * 1000.0)]];

    [self attemptSnapshotWithRetries:6];
}

/// seek 之后 vout 需要一点时间刷出新画面，等播放器时间真的到位再截图，避免抓到上一帧
- (void)attemptSnapshotWithRetries:(NSInteger)retries {
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.06 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self2 = weakSelf;
        if (!self2 || !self2.awaitingSnapshot) { return; }

        double current = self2.previewPlayer.time.intValue / 1000.0;
        if (fabs(current - self2.snapshotSeconds) > 0.4 && retries > 0) {
            [self2 attemptSnapshotWithRetries:retries - 1];
            return;
        }

        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
                          [NSString stringWithFormat:@"vp-snap-%ld.jpg", (long)self2.snapshotCounter++]];
        [self2.previewPlayer saveVideoSnapshotAt:path withWidth:640 andHeight:0];

        [self2.snapshotTimer invalidate];
        self2.snapshotTimer = [NSTimer scheduledTimerWithTimeInterval:0.7 repeats:NO block:^(NSTimer *timer) {
            __strong typeof(weakSelf) self3 = weakSelf;
            if (!self3 || !self3.awaitingSnapshot) { return; }
            self3.awaitingSnapshot = NO;
            VPLogLine(@"Preview", @"预览播放器截图超时 %.1fs", self3.snapshotSeconds);
            [self3 startVLCThumbnailerForSeconds:self3.snapshotSeconds];
        }];
    });
}

- (void)mediaPlayerSnapshot:(NSNotification *)notification {
    if (notification.object != self.previewPlayer || !self.awaitingSnapshot) { return; }
    UIImage *image = self.previewPlayer.lastSnapshot;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.awaitingSnapshot) { return; }
        self.awaitingSnapshot = NO;
        [self.snapshotTimer invalidate];
        self.snapshotTimer = nil;
        if (image) {
            VPLogLine(@"Preview", @"预览播放器截图 %.1fs %.0fx%.0f", self.snapshotSeconds, image.size.width, image.size.height);
            [self finishVLCGenerationWithImage:image];
        } else {
            [self startVLCThumbnailerForSeconds:self.snapshotSeconds];
        }
    });
}

- (void)shutdown {
    self.generationEpoch += 1;
    self.generating = NO;
    self.pendingCompletion = nil;
    self.pendingSeconds = 0;
    [self clearCache];
    [self.prefetchQueue removeAllObjects];
    [self.generator cancelAllCGImageGeneration];
    self.activeThumbnailer.delegate = nil;
    self.activeThumbnailer = nil;

    [self.snapshotTimer invalidate];
    self.snapshotTimer = nil;
    self.awaitingSnapshot = NO;
    VLCMediaPlayer *player = self.previewPlayer;
    self.previewPlayer = nil;
    self.previewPlayerReady = NO;
    self.previewPlayerStarting = NO;
    if (player) {
        player.delegate = nil;
        player.drawable = nil;
        [VPPlayerEngine retirePlayer:player];
    }
    [self.previewDrawable removeFromSuperview];
    self.previewDrawable = nil;
    self.previewPlayerFailed = YES;   // 收掉后本次播放不再重建，走缩略器兜底
}

- (void)dealloc {
    [self shutdown];
}

- (void)startVLCThumbnailerForSeconds:(double)seconds {
    self.generationSeconds = seconds;
    self.generationKey = (NSInteger)llround(seconds * 2.0);
    VLCMedia *media = [VLCMedia mediaWithURL:self.url];
    VLCMediaThumbnailer *thumbnailer = [VLCMediaThumbnailer thumbnailerWithMedia:media andDelegate:self];
    thumbnailer.thumbnailWidth = 640;
    thumbnailer.thumbnailHeight = 640;
    thumbnailer.snapshotPosition = (float)MIN(MAX(seconds / self.duration, 0.0), 0.995);
    self.activeThumbnailer = thumbnailer;
    self.activeThumbnailEpoch = self.generationEpoch;
    [thumbnailer fetchThumbnail];
}

- (void)mediaThumbnailer:(VLCMediaThumbnailer *)mediaThumbnailer didFinishThumbnail:(CGImageRef)thumbnail {
    if (mediaThumbnailer != self.activeThumbnailer) { return; }
    NSInteger epoch = self.activeThumbnailEpoch;
    UIImage *image = thumbnail ? [UIImage imageWithCGImage:thumbnail] : nil;
    if (!image) { VPLogLine(@"Preview", @"VLC 取帧失败 %.2fs", self.generationSeconds); }
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self2 = weakSelf;
        if (!self2 || self2.generationEpoch != epoch) { return; }
        [self2 finishVLCGenerationWithImage:image];
    });
}

- (void)mediaThumbnailerDidTimeOut:(VLCMediaThumbnailer *)mediaThumbnailer {
    if (mediaThumbnailer != self.activeThumbnailer) { return; }
    NSInteger epoch = self.activeThumbnailEpoch;
    VPLogLine(@"Preview", @"VLC 取帧超时 %.2fs", self.generationSeconds);
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self2 = weakSelf;
        if (!self2 || self2.generationEpoch != epoch) { return; }
        [self2 finishVLCGenerationWithImage:nil];
    });
}

- (void)finishVLCGenerationWithImage:(UIImage *)image {
    self.activeThumbnailer = nil;
    self.generating = NO;

    double seconds = self.generationSeconds;
    NSInteger key = self.generationKey;
    if (image) {
        [self storeCachedImage:image forKey:@(key)];
        if (!self.loggedFirstSuccess) {
            self.loggedFirstSuccess = YES;
            VPLogLine(@"Preview", @"VLC 首帧成功 %.2fs %.0fx%.0f", seconds, image.size.width, image.size.height);
        }
    }

    if (!self.pendingCompletion) {
        if (self.prefetchQueue.count > 0 &&
            fabs(self.prefetchQueue.firstObject.doubleValue - seconds) < 0.01) {
            [self.prefetchQueue removeObjectAtIndex:0];
        }
        [self pumpPrefetch];
        return;
    }

    void (^completion)(UIImage *) = self.pendingCompletion;
    if (fabs(self.pendingSeconds - seconds) <= 0.35) {
        self.pendingCompletion = nil;
        if (completion) { completion(image); }
        [self pumpPrefetch];
    } else {
        [self startNextGeneration];
    }
}

- (void)logAssetInfoOnce {
    if (self.loggedAssetInfo) { return; }
    self.loggedAssetInfo = YES;

    AVAssetTrack *track = [self.asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
    if (!track) {
        VPLogLine(@"Preview", @"没有视频轨，改用 VLC 取帧");
        return;
    }
    char code[5] = {0};
    if (track.formatDescriptions.count > 0) {
        CMFormatDescriptionRef desc = (__bridge CMFormatDescriptionRef)track.formatDescriptions.firstObject;
        FourCharCode sub = CMFormatDescriptionGetMediaSubType(desc);
        code[0] = (char)(sub >> 24);
        code[1] = (char)(sub >> 16);
        code[2] = (char)(sub >> 8);
        code[3] = (char)sub;
    }
    CGSize size = track.naturalSize;
    VPLogLine(@"Preview", @"视频轨 '%s' %.0fx%.0f", code, size.width, size.height);
}

@end

#pragma mark - VPScrubBar

@interface VPScrubBar () {
    double _dragRatio;
    BOOL _dragging;
}
@property (nonatomic, strong) UIView *trackBackground;
@property (nonatomic, strong) UIView *trackFill;
@property (nonatomic, strong) UIView *thumb;
@property (nonatomic, strong) UIView *bubble;
@property (nonatomic, strong) UIImageView *bubbleImage;
@property (nonatomic, strong) UILabel *bubbleLabel;
@property (nonatomic, strong) UILabel *bubblePlaceholder;
@property (nonatomic, strong) UIView *bubbleCard;
@property (nonatomic, strong) UIView *bubbleArrow;
@end

@implementation VPScrubBar

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _progress = 0;
        _scrubEnabled = YES;
        _videoAspectRatio = 16.0 / 9.0;

        _trackBackground = [[UIView alloc] init];
        _trackBackground.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.22];
        _trackBackground.layer.cornerRadius = 2.0;
        _trackBackground.userInteractionEnabled = NO;
        [self addSubview:_trackBackground];

        _trackFill = [[UIView alloc] init];
        _trackFill.backgroundColor = [UIColor whiteColor];
        _trackFill.layer.cornerRadius = 2.0;
        _trackFill.userInteractionEnabled = NO;
        [self addSubview:_trackFill];

        _thumb = [[UIView alloc] init];
        _thumb.backgroundColor = [UIColor whiteColor];
        _thumb.layer.cornerRadius = 7.0;
        _thumb.layer.shadowColor = [UIColor blackColor].CGColor;
        _thumb.layer.shadowOpacity = 0.35;
        _thumb.layer.shadowRadius = 3;
        _thumb.layer.shadowOffset = CGSizeMake(0, 1);
        _thumb.userInteractionEnabled = NO;
        [self addSubview:_thumb];

        [self buildBubble];
    }
    return self;
}

- (void)buildBubble {
    _bubble = [[UIView alloc] initWithFrame:CGRectZero];
    _bubble.backgroundColor = [UIColor clearColor];
    _bubble.hidden = YES;
    _bubble.userInteractionEnabled = NO;
    [self addSubview:_bubble];

    _bubbleCard = [[UIView alloc] initWithFrame:CGRectZero];
    _bubbleCard.backgroundColor = [UIColor blackColor];
    _bubbleCard.layer.cornerRadius = 12;
    _bubbleCard.layer.cornerCurve = kCACornerCurveContinuous;
    _bubbleCard.layer.borderWidth = 0.5;
    _bubbleCard.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.18].CGColor;
    _bubbleCard.clipsToBounds = YES;
    [_bubble addSubview:_bubbleCard];

    _bubbleImage = [[UIImageView alloc] initWithFrame:CGRectZero];
    _bubbleImage.contentMode = UIViewContentModeScaleAspectFill;
    _bubbleImage.clipsToBounds = YES;
    [_bubbleCard addSubview:_bubbleImage];

    _bubblePlaceholder = [[UILabel alloc] initWithFrame:CGRectZero];
    _bubblePlaceholder.text = @"预览";
    _bubblePlaceholder.textColor = [UIColor colorWithWhite:1.0 alpha:0.35];
    _bubblePlaceholder.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    _bubblePlaceholder.textAlignment = NSTextAlignmentCenter;
    [_bubbleCard addSubview:_bubblePlaceholder];

    _bubbleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _bubbleLabel.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightSemibold];
    _bubbleLabel.textColor = [UIColor whiteColor];
    _bubbleLabel.textAlignment = NSTextAlignmentLeft;
    [_bubbleCard addSubview:_bubbleLabel];

    _bubbleArrow = [[UIView alloc] initWithFrame:CGRectZero];
    _bubbleArrow.backgroundColor = [UIColor blackColor];
    _bubbleArrow.transform = CGAffineTransformMakeRotation(M_PI_4);
    _bubbleArrow.layer.borderWidth = 0.5;
    _bubbleArrow.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.18].CGColor;
    [_bubble insertSubview:_bubbleArrow belowSubview:_bubbleCard];
}

/// 预览卡片按视频比例算尺寸：横屏视频是横的，竖屏视频就是竖的。
- (CGSize)bubbleCardSize {
    CGFloat maxWidth = 184, maxHeight = 240;
    CGFloat ratio = self.videoAspectRatio > 0 ? self.videoAspectRatio : 16.0 / 9.0;
    ratio = MIN(MAX(ratio, 0.45), 2.4);

    CGFloat w = maxWidth;
    CGFloat h = w / ratio;
    if (h > maxHeight) { h = maxHeight; w = h * ratio; }
    if (h < 56) { h = 56; w = h * ratio; }
    return CGSizeMake(round(w), round(h));
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = CGRectGetWidth(self.bounds);
    CGFloat midY = CGRectGetHeight(self.bounds) / 2.0;
    CGFloat ratio = _dragging ? _dragRatio : self.progress;
    ratio = MIN(MAX(ratio, 0), 1);

    self.trackBackground.frame = CGRectMake(0, midY - 2, width, 4);
    self.trackFill.frame = CGRectMake(0, midY - 2, width * ratio, 4);

    CGFloat thumbSize = _dragging ? 18 : 14;
    self.thumb.bounds = CGRectMake(0, 0, thumbSize, thumbSize);
    self.thumb.center = CGPointMake(width * ratio, midY);
    self.thumb.layer.cornerRadius = thumbSize / 2.0;

    if (_dragging) {
        CGSize card = [self bubbleCardSize];
        CGFloat bubbleWidth = card.width;
        CGFloat cardHeight = card.height;
        CGFloat x = width * ratio - bubbleWidth / 2.0;
        x = MIN(MAX(x, 0), MAX(0, width - bubbleWidth));

        self.bubble.frame = CGRectMake(x, -(cardHeight + 10), bubbleWidth, cardHeight + 10);
        self.bubbleCard.frame = CGRectMake(0, 0, bubbleWidth, cardHeight);
        self.bubbleImage.frame = self.bubbleCard.bounds;
        self.bubblePlaceholder.frame = self.bubbleCard.bounds;
        self.bubbleLabel.frame = CGRectMake(8, cardHeight - 24, bubbleWidth - 16, 18);
        self.bubbleArrow.frame = CGRectMake(bubbleWidth / 2.0 - 6, cardHeight - 5, 12, 12);
    }
}

- (void)setProgress:(double)progress {
    _progress = progress;
    [self setNeedsLayout];
}

- (void)setScrubEnabled:(BOOL)scrubEnabled {
    _scrubEnabled = scrubEnabled;
    self.userInteractionEnabled = scrubEnabled;
    self.alpha = scrubEnabled ? 1.0 : 0.45;
}

- (void)updatePreviewImage:(UIImage *)image timeText:(NSString *)timeText {
    if (image) {
        self.bubbleImage.image = image;
        self.bubbleImage.alpha = 1.0;
        self.bubblePlaceholder.hidden = YES;
    } else if (self.placeholderImage) {
        self.bubbleImage.image = self.placeholderImage;
        self.bubbleImage.alpha = 0.5;
        self.bubblePlaceholder.hidden = YES;
    } else {
        self.bubbleImage.image = nil;
        self.bubblePlaceholder.hidden = NO;
    }
    self.bubbleLabel.text = [NSString stringWithFormat:@"  %@", timeText];
}

- (void)updatePreviewTimeText:(NSString *)timeText {
    self.bubbleLabel.text = [NSString stringWithFormat:@"  %@", timeText];
}

#pragma mark - 触摸

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    // 视觉只有 4pt 高，但可点区域拉到 44pt。
    CGRect hit = CGRectInset(self.bounds, 0, -(44 - CGRectGetHeight(self.bounds)) / 2.0);
    return CGRectContainsPoint(hit, point);
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!self.scrubEnabled) { return; }
    [self beginDragAtPoint:[touches.anyObject locationInView:self]];
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!_dragging) { return; }
    [self updateDragAtPoint:[touches.anyObject locationInView:self]];
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!_dragging) { return; }
    [self updateDragAtPoint:[touches.anyObject locationInView:self]];
    [self endDrag];
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!_dragging) { return; }
    [self endDrag];
}

- (void)beginDragAtPoint:(CGPoint)point {
    _dragging = YES;
    _dragRatio = [self ratioForPoint:point];
    self.bubble.hidden = NO;
    [self setNeedsLayout];
    if (self.onScrub) { self.onScrub(_dragRatio, YES); }
}

- (void)updateDragAtPoint:(CGPoint)point {
    _dragRatio = [self ratioForPoint:point];
    [self setNeedsLayout];
    if (self.onScrub) { self.onScrub(_dragRatio, NO); }
}

- (void)endDrag {
    _dragging = NO;
    self.bubble.hidden = YES;
    double ratio = _dragRatio;
    [self setNeedsLayout];
    if (self.onCommit) { self.onCommit(ratio); }
}

- (double)ratioForPoint:(CGPoint)point {
    CGFloat width = MAX(CGRectGetWidth(self.bounds), 1);
    return MIN(MAX(point.x / width, 0), 1);
}

@end

#pragma mark - VPHUDView

@implementation VPHUDView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor colorWithWhite:0 alpha:0.72];
        self.layer.cornerRadius = 14;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.userInteractionEnabled = NO;

        _iconView = [[UIImageView alloc] init];
        _iconView.contentMode = UIViewContentModeScaleAspectFit;
        _iconView.tintColor = [UIColor whiteColor];
        [self addSubview:_iconView];

        _textLabel = [[UILabel alloc] init];
        _textLabel.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightSemibold];
        _textLabel.textColor = [UIColor whiteColor];
        _textLabel.textAlignment = NSTextAlignmentCenter;
        [self addSubview:_textLabel];
    }
    return self;
}

- (void)showIcon:(NSString *)symbol text:(NSString *)text {
    [self showImage:[UIImage systemImageNamed:symbol] text:text];
}

- (void)showImage:(UIImage * _Nullable)image text:(NSString *)text {
    self.iconView.image = [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    self.textLabel.text = text;
    [self invalidateIntrinsicContentSize];
    [self setNeedsLayout];
}

- (CGSize)intrinsicContentSize {
    CGSize textSize = [self.textLabel sizeThatFits:CGSizeMake(260, CGFLOAT_MAX)];
    return CGSizeMake(MAX(112, textSize.width + 40), 74);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = CGRectGetWidth(self.bounds);
    self.iconView.frame = CGRectMake((width - 22) / 2.0, 13, 22, 22);
    self.textLabel.frame = CGRectMake(10, 41, width - 20, 20);
}

@end
