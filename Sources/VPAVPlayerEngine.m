#import "VPAVPlayerEngine.h"
#import "VPLog.h"
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>

#pragma mark - 承载画面

@interface VPAVSurfaceView : UIView
@end

@implementation VPAVSurfaceView
+ (Class)layerClass { return [AVPlayerLayer class]; }
@end

#pragma mark - 引擎

@interface VPAVPlayerEngine ()
{
    AVURLAsset *_avAsset;
    AVPlayerItem *_avItem;
    AVPlayer *_avPlayer;
    VPAVSurfaceView *_surface;
    __weak UIView *_hostView;
    id _timeObserver;
    id _endObserver;
    VPPlayerStatus _avStatus;
    double _avDuration;
    double _avCurrentTime;
    double _avVideoWidth;
    double _avVideoHeight;
    float _avSpeed;
    int _avVolume;
    BOOL _avMuted;
    VPFitMode _avFitMode;
    BOOL _avStarted;
    BOOL _avUserPaused;
    BOOL _avEnded;
}
- (void)setStatus:(VPPlayerStatus)status;
@end

@implementation VPAVPlayerEngine

+ (BOOL)canPlayURL:(NSURL *)url {
    if (!url.isFileURL) { return NO; }
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
    if (!asset.isPlayable) { return NO; }
    return [asset tracksWithMediaType:AVMediaTypeVideo].count > 0;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _avSpeed = 1.0f;
        _avVolume = 100;
        _avFitMode = VPFitModeAuto;
        _avStatus = VPPlayerStatusIdle;
    }
    return self;
}

- (void)dealloc {
    [self teardown];
}

#pragma mark - 装载

- (void)loadURL:(NSURL *)url {
    VPLogLine(@"Player", @"装载(AV) %@", url.lastPathComponent ?: @"?");
    [self teardown];

    _avAsset = [AVURLAsset URLAssetWithURL:url options:nil];
    _avItem = [AVPlayerItem playerItemWithAsset:_avAsset];
    _avPlayer = [AVPlayer playerWithPlayerItem:_avItem];
    _avPlayer.actionAtItemEnd = AVPlayerActionAtItemEndNone;
    _avPlayer.volume = _avVolume / 100.0;
    _avPlayer.muted = _avMuted;

    _avDuration = 0;
    _avCurrentTime = 0;
    _avStatus = VPPlayerStatusIdle;
    _avStarted = NO;
    _avUserPaused = NO;
    _avEnded = NO;

    [_avItem addObserver:self forKeyPath:@"status" options:NSKeyValueObservingOptionNew context:NULL];
    _endObserver = [[NSNotificationCenter defaultCenter] addObserverForName:AVPlayerItemDidPlayToEndTimeNotification
                                                                    object:_avItem
                                                                     queue:[NSOperationQueue mainQueue]
                                                                usingBlock:^(NSNotification *note) {
        [self handleEnded];
    }];

    __weak typeof(self) weakSelf = self;
    _timeObserver = [_avPlayer addPeriodicTimeObserverForInterval:CMTimeMakeWithSeconds(0.2, 600)
                                                           queue:dispatch_get_main_queue()
                                                      usingBlock:^(CMTime time) {
        [weakSelf tick];
    }];

    [self refreshVideoSize];
    [self attachSurfaceIfNeeded];
}

- (void)teardown {
    if (_timeObserver && _avPlayer) {
        [_avPlayer removeTimeObserver:_timeObserver];
    }
    _timeObserver = nil;
    if (_endObserver) {
        [[NSNotificationCenter defaultCenter] removeObserver:_endObserver];
        _endObserver = nil;
    }
    @try {
        if (_avItem) { [_avItem removeObserver:self forKeyPath:@"status"]; }
    } @catch (NSException *e) { }
    if (_avPlayer) { [_avPlayer pause]; }
    [_avItem cancelPendingSeeks];
    [_avPlayer replaceCurrentItemWithPlayerItem:nil];
    ((AVPlayerLayer *)_surface.layer).player = nil;
    _avItem = nil;
    _avPlayer = nil;
    _avAsset = nil;
}

- (void)refreshVideoSize {
    AVAssetTrack *track = [_avAsset tracksWithMediaType:AVMediaTypeVideo].firstObject;
    if (!track) { return; }
    CGSize natural = track.naturalSize;
    CGAffineTransform transform = track.preferredTransform;
    CGRect rect = CGRectApplyAffineTransform(CGRectMake(0, 0, natural.width, natural.height), transform);
    _avVideoWidth = fabs(rect.size.width);
    _avVideoHeight = fabs(rect.size.height);
    if (_avVideoHeight > 0) {
        VPLogLine(@"Player", @"画面(AV) %.0f×%.0f", _avVideoWidth, _avVideoHeight);
    }
}

#pragma mark - 画面

- (void)attachView:(UIView *)view {
    _hostView = view;
    if (!_surface) {
        _surface = [[VPAVSurfaceView alloc] initWithFrame:view.bounds];
    }
    _surface.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _surface.frame = view.bounds;
    _surface.userInteractionEnabled = NO;
    if (_surface.superview != view) {
        [view insertSubview:_surface atIndex:0];
    }
    [self attachSurfaceIfNeeded];
    [self applyFitMode];
}

- (void)attachSurfaceIfNeeded {
    if (_surface && _avPlayer) {
        ((AVPlayerLayer *)_surface.layer).player = _avPlayer;
        ((AVPlayerLayer *)_surface.layer).videoGravity = AVLayerVideoGravityResizeAspect;
    }
}

- (void)detachView {
    ((AVPlayerLayer *)_surface.layer).player = nil;
    [_surface removeFromSuperview];
    _hostView = nil;
}

- (void)applyFitMode {
    if (!_surface) { return; }
    AVPlayerLayer *layer = (AVPlayerLayer *)_surface.layer;
    VPFitMode mode = _avFitMode;
    if (mode == VPFitModeAuto) {
        double ratio = _avVideoHeight > 0 ? _avVideoWidth / _avVideoHeight : 1.78;
        mode = (ratio >= 2.0 && ratio <= 2.40) ? VPFitModeFill : VPFitModeFit;
    }
    layer.videoGravity = (mode == VPFitModeFill) ? AVLayerVideoGravityResizeAspectFill
                                                 : AVLayerVideoGravityResizeAspect;
    _surface.frame = _hostView.bounds;
}

- (void)setFitMode:(VPFitMode)fitMode {
    _avFitMode = fitMode;
    [self applyFitMode];
}

- (VPFitMode)fitMode { return _avFitMode; }

#pragma mark - 状态

- (VPPlayerStatus)status { return _avStatus; }

- (void)setStatus:(VPPlayerStatus)status {
    if (_avStatus == status) { return; }
    _avStatus = status;
    VPLogLine(@"Player", @"AV 状态 -> %ld", (long)status);
    if (self.onStatusChange) { self.onStatusChange(); }
}

- (double)currentTime { return _avCurrentTime; }
- (double)duration { return _avDuration; }

- (BOOL)isPlaying {
    return _avPlayer.timeControlStatus == AVPlayerTimeControlStatusPlaying;
}

- (BOOL)isBuffering {
    return _avPlayer.timeControlStatus == AVPlayerTimeControlStatusWaitingToPlayAtSpecifiedRate;
}

- (BOOL)hasVideo { return _avVideoWidth > 0 && _avVideoHeight > 0; }
- (CGSize)videoSize { return CGSizeMake(_avVideoWidth, _avVideoHeight); }
- (NSString *)errorText {
    if (_avItem.status == AVPlayerItemStatusFailed) {
        return _avItem.error.localizedDescription ?: @"无法播放";
    }
    return nil;
}

#pragma mark - 播放控制

- (void)start {
    if (!_avPlayer) { return; }
    _avStarted = YES;
    _avUserPaused = NO;
    _avEnded = NO;
    [self activateAudio];
    [self setStatus:VPPlayerStatusOpening];
    [_avPlayer play];
    if (fabs(_avSpeed - 1.0) > 0.01) { _avPlayer.rate = _avSpeed; }
    VPLogLine(@"Player", @"开始播放(AV) rate=%.2f", _avPlayer.rate);
}

- (void)startAtTime:(double)seconds {
    [self start];
    if (seconds >= 3) { [self seekTo:seconds]; }
}

- (void)stop {
    _avStarted = NO;
    [_avPlayer pause];
    [self setStatus:VPPlayerStatusIdle];
}

- (void)retry {
    if (!_avAsset.URL) { return; }
    NSURL *url = _avAsset.URL;
    [self loadURL:url];
    if (_surface) { [self attachSurfaceIfNeeded]; }
    [self start];
}

- (void)togglePlay {
    if (_avEnded) { [self replay]; return; }
    if (_avStatus == VPPlayerStatusFailed) { [self retry]; return; }
    if (!_avPlayer) { return; }
    if (_avUserPaused) {
        _avUserPaused = NO;
        _avEnded = NO;
        [self activateAudio];
        [_avPlayer play];
        if (fabs(_avSpeed - 1.0) > 0.01) { _avPlayer.rate = _avSpeed; }
        [self setStatus:VPPlayerStatusPlaying];
        VPLogLine(@"Player", @"恢复(AV) 即刻");
    } else {
        _avUserPaused = YES;
        [_avPlayer pause];
        [self setStatus:VPPlayerStatusPaused];
        VPLogLine(@"Player", @"暂停(AV) 即刻");
    }
}

- (void)replay {
    _avEnded = NO;
    _avUserPaused = NO;
    [_avPlayer seekToTime:kCMTimeZero toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero];
    _avCurrentTime = 0;
    [self activateAudio];
    [_avPlayer play];
    if (fabs(_avSpeed - 1.0) > 0.01) { _avPlayer.rate = _avSpeed; }
    [self setStatus:VPPlayerStatusPlaying];
}

- (void)seekTo:(double)seconds {
    if (!_avPlayer) { return; }
    double target = MAX(0, seconds);
    if (_avDuration > 0) { target = MIN(target, _avDuration - 0.05); }
    _avCurrentTime = MAX(0, target);
    [_avPlayer seekToTime:CMTimeMakeWithSeconds(MAX(0, target), 600)
          toleranceBefore:kCMTimeZero
           toleranceAfter:kCMTimeZero];
    if (_avEnded) {
        _avEnded = NO;
        _avUserPaused = NO;
        [_avPlayer play];
        if (fabs(_avSpeed - 1.0) > 0.01) { _avPlayer.rate = _avSpeed; }
        [self setStatus:VPPlayerStatusPlaying];
    }
}

- (void)skip:(double)seconds {
    [self seekTo:_avCurrentTime + seconds];
}

- (void)setSpeed:(float)speed {
    _avSpeed = MAX(0.5f, MIN(2.0f, speed));
    if (_avPlayer && _avPlayer.timeControlStatus != AVPlayerTimeControlStatusPaused) {
        _avPlayer.rate = _avSpeed;
    }
}

- (float)speed { return _avSpeed; }

- (void)cycleSpeed {
    static const float steps[] = {0.5f, 0.75f, 1.0f, 1.25f, 1.5f, 2.0f};
    int count = (int)(sizeof(steps) / sizeof(steps[0]));
    int current = 0;
    for (int i = 0; i < count; i++) {
        if (fabs(steps[i] - _avSpeed) < 0.01) { current = i; break; }
    }
    [self setSpeed:steps[(current + 1) % count]];
}

- (void)setVolume:(int)volume {
    _avVolume = MAX(0, MIN(100, volume));
    _avPlayer.volume = _avVolume / 100.0;
}

- (int)volume { return _avVolume; }

- (void)setMuted:(BOOL)muted {
    _avMuted = muted;
    _avPlayer.muted = muted;
}

- (BOOL)muted { return _avMuted; }

- (void)pauseForBackground {
    if (_avPlayer.timeControlStatus == AVPlayerTimeControlStatusPaused) { return; }
    [_avPlayer pause];
    [self setStatus:VPPlayerStatusPaused];
}

- (void)reactivateAudio { [self activateAudio]; }

- (void)activateAudio {
    AVAudioSession *session = [AVAudioSession sharedInstance];
    NSError *categoryError = nil;
    NSError *activeError = nil;
    [session setCategory:AVAudioSessionCategoryPlayback mode:AVAudioSessionModeMoviePlayback options:0 error:&categoryError];
    [session setActive:YES error:&activeError];
    if (categoryError || activeError) {
        VPLogLine(@"Player", @"音频会话异常 category=%@ active=%@",
                  categoryError.localizedDescription ?: @"ok",
                  activeError.localizedDescription ?: @"ok");
    }
}

#pragma mark - 回调

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (object == _avItem && [keyPath isEqualToString:@"status"]) {
        AVPlayerItemStatus itemStatus = _avItem.status;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (itemStatus == AVPlayerItemStatusFailed) {
                VPLogLine(@"Player", @"AV 失败 %@", _avItem.error.localizedDescription ?: @"?");
                [self setStatus:VPPlayerStatusFailed];
            } else if (itemStatus == AVPlayerItemStatusReadyToPlay) {
                [self refreshVideoSize];
                if (self->_avStarted && !self->_avUserPaused && !self->_avEnded) {
                    [self setStatus:VPPlayerStatusPlaying];
                }
            }
        });
    }
}

- (void)tick {
    if (!_avPlayer) { return; }
    double t = CMTimeGetSeconds(_avPlayer.currentTime);
    if (isfinite(t) && t >= 0) { _avCurrentTime = t; }
    CMTime d = _avItem.duration;
    if (CMTIME_IS_VALID(d)) {
        double seconds = CMTimeGetSeconds(d);
        if (isfinite(seconds) && seconds > 0) { _avDuration = seconds; }
    }
    if (_avStarted && !_avUserPaused && !_avEnded) {
        if (_avPlayer.timeControlStatus == AVPlayerTimeControlStatusPlaying) {
            if (_avStatus != VPPlayerStatusPlaying) { [self setStatus:VPPlayerStatusPlaying]; }
        } else if (_avPlayer.timeControlStatus == AVPlayerTimeControlStatusWaitingToPlayAtSpecifiedRate) {
            if (_avStatus != VPPlayerStatusOpening) { [self setStatus:VPPlayerStatusOpening]; }
        }
    }
    if (self.onTimeChange) { self.onTimeChange(); }
}

- (void)handleEnded {
    _avEnded = YES;
    _avCurrentTime = _avDuration;
    [self setStatus:VPPlayerStatusEnded];
    VPLogLine(@"Player", @"播放结束(AV)");
    if (self.onEnd) { self.onEnd(); }
}

#pragma mark - 轨道

- (AVMediaSelectionGroup *)audibleGroup {
    return [_avAsset mediaSelectionGroupForMediaCharacteristic:AVMediaCharacteristicAudible];
}

- (AVMediaSelectionGroup *)legibleGroup {
    return [_avAsset mediaSelectionGroupForMediaCharacteristic:AVMediaCharacteristicLegible];
}

- (NSArray<NSString *> *)audioTrackNames {
    AVMediaSelectionGroup *group = [self audibleGroup];
    NSMutableArray *names = [NSMutableArray array];
    for (AVMediaSelectionOption *option in group.options) {
        [names addObject:option.displayName ?: @"音轨"];
    }
    return names;
}

- (NSArray<NSNumber *> *)audioTrackIndexes {
    NSMutableArray *indexes = [NSMutableArray array];
    for (NSUInteger i = 0; i < [self audioTrackNames].count; i++) {
        [indexes addObject:@(i + 1)];
    }
    return indexes;
}

- (int)currentAudioTrackIndex {
    AVMediaSelectionGroup *group = [self audibleGroup];
    AVMediaSelectionOption *option = [_avItem.currentMediaSelection selectedMediaOptionInMediaSelectionGroup:group];
    NSUInteger index = [group.options indexOfObject:option];
    return (index == NSNotFound) ? 0 : (int)index + 1;
}

- (void)selectAudioTrackIndex:(int)index {
    AVMediaSelectionGroup *group = [self audibleGroup];
    if (!group || index <= 0) { return; }
    NSUInteger i = (NSUInteger)(index - 1);
    if (i >= group.options.count) { return; }
    [_avItem selectMediaOption:group.options[i] inMediaSelectionGroup:group];
    VPLogLine(@"Player", @"切换音轨(AV) %d", index);
}

- (NSArray<NSString *> *)subtitleTrackNames {
    AVMediaSelectionGroup *group = [self legibleGroup];
    NSMutableArray *names = [NSMutableArray array];
    for (AVMediaSelectionOption *option in group.options) {
        [names addObject:option.displayName ?: @"字幕"];
    }
    return names;
}

- (NSArray<NSNumber *> *)subtitleTrackIndexes {
    NSMutableArray *indexes = [NSMutableArray array];
    for (NSUInteger i = 0; i < [self subtitleTrackNames].count; i++) {
        [indexes addObject:@(i + 1)];
    }
    return indexes;
}

- (int)currentSubtitleTrackIndex {
    AVMediaSelectionGroup *group = [self legibleGroup];
    AVMediaSelectionOption *option = [_avItem.currentMediaSelection selectedMediaOptionInMediaSelectionGroup:group];
    NSUInteger index = [group.options indexOfObject:option];
    return (index == NSNotFound) ? 0 : (int)index + 1;
}

- (void)selectSubtitleTrackIndex:(int)index {
    AVMediaSelectionGroup *group = [self legibleGroup];
    if (!group) { return; }
    if (index <= 0) {
        [_avItem selectMediaOption:nil inMediaSelectionGroup:group];
        return;
    }
    NSUInteger i = (NSUInteger)(index - 1);
    if (i >= group.options.count) { return; }
    [_avItem selectMediaOption:group.options[i] inMediaSelectionGroup:group];
}

- (NSString *)loadSidecarSubtitle { return nil; }

- (BOOL)addExternalSubtitleURL:(NSURL *)url {
    VPLogLine(@"Player", @"AV 引擎不支持外挂字幕，忽略 %@", url.lastPathComponent);
    return NO;
}

@end
