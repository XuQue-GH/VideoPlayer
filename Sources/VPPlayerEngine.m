#import "VPPlayerEngine.h"
#import "VPLog.h"
#import <MobileVLCKit/MobileVLCKit.h>
#import <AVFoundation/AVFoundation.h>

@interface VPPlayerEngine () <VLCMediaPlayerDelegate>
@property (nonatomic, readwrite) VPPlayerStatus status;
@property (nonatomic, readwrite) double currentTime;
@property (nonatomic, readwrite) double duration;
@end

@implementation VPPlayerEngine {
    VLCMediaPlayer *_player;
    NSURL *_url;
    NSTimer *_timer;
    BOOL _started;
    BOOL _stopping;
    NSDate *_timeLockUntil;
    double _lastPosition;
    BOOL _wasPlaying;
    BOOL _reportedEnd;
    BOOL _loggedVideoOut;
    BOOL _mutedBeforePause;
    NSDate *_resumeStartedAt;
    BOOL _loggedResumeLatency;
    __weak UIView *_drawableView;
}

/// 关闭播放页时不能在主线程释放 VLCMediaPlayer（MKV 会卡住主线程被看门狗杀掉），
/// 统一丢到后台串行队列里延迟释放；同时最多保留 2 个，避免内存一直涨。
+ (void)retirePlayer:(VLCMediaPlayer *)player {
    if (!player) { return; }
    static dispatch_queue_t queue;
    static NSMutableArray<VLCMediaPlayer *> *retired;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        queue = dispatch_queue_create("com.personal.videoplayer.retire", DISPATCH_QUEUE_SERIAL);
        retired = [NSMutableArray array];
    });
    player.delegate = nil;
    dispatch_async(queue, ^{
        [retired addObject:player];
        VPLogLine(@"Player", @"回收旧播放器，队列 %lu 个", (unsigned long)retired.count);
        while (retired.count > 2) {
            [retired removeObjectAtIndex:0]; // 真正释放发生在后台线程
        }
    });
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _status = VPPlayerStatusIdle;
        _speed = 1.0;
        _fitMode = VPFitModeAuto;
        _volume = 100;
        _player = [[VLCMediaPlayer alloc] init];
        _player.delegate = self;
        _player.scaleFactor = 0;
    }
    return self;
}

- (instancetype)initWithURL:(NSURL *)url {
    self = [self init];
    if (self) { [self loadURL:url]; }
    return self;
}

- (void)loadURL:(NSURL *)url {
    VPLogLine(@"Player", @"装载 %@", url.lastPathComponent ?: @"?");
    _stopping = YES;
    [_timer invalidate];
    _timer = nil;
    [_player stop];
    _player.drawable = nil;
    _url = url;
    _started = NO;
    _reportedEnd = NO;
    _loggedVideoOut = NO;
    _lastPosition = 0;
    _wasPlaying = NO;
    _timeLockUntil = nil;
    self.duration = 0;
    self.currentTime = 0;
    _player.media = [self freshMedia];
    _player.rate = self.speed;
    _stopping = NO;
    self.status = VPPlayerStatusIdle;
}

- (void)dealloc {
    [_timer invalidate];
    _stopping = YES;
    VLCMediaPlayer *player = _player;
    _player = nil;
    if (player) {
        player.delegate = nil;
        player.drawable = nil;
        [VPPlayerEngine retirePlayer:player];
    }
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (VLCMedia *)freshMedia {
    VLCMedia *media = [VLCMedia mediaWithURL:_url];
    // 纯本地播放：不让 VLC 去碰网络相关的模块，也避免它弹标题字幕遮挡画面。
    [media addOption:@":no-video-title-show"];
    return media;
}

static NSString *VPStatusName(VPPlayerStatus status) {
    switch (status) {
        case VPPlayerStatusIdle: return @"idle";
        case VPPlayerStatusOpening: return @"opening";
        case VPPlayerStatusPlaying: return @"playing";
        case VPPlayerStatusPaused: return @"paused";
        case VPPlayerStatusEnded: return @"ended";
        case VPPlayerStatusFailed: return @"failed";
    }
    return @"?";
}

- (void)setStatus:(VPPlayerStatus)status {
    if (_status == status) { return; }
    VPLogLine(@"Player", @"状态 %@ -> %@", VPStatusName(_status), VPStatusName(status));
    _status = status;
    if (self.onStatusChange) { self.onStatusChange(); }
}

- (BOOL)isPlaying {
    return _player.isPlaying;
}

- (BOOL)isBuffering {
    return _status == VPPlayerStatusOpening;
}

- (BOOL)hasVideo {
    return _player.hasVideoOut;
}

- (CGSize)videoSize {
    return _player.videoSize;
}

- (NSString *)errorText {
    return @"这个文件打不开。可能是文件损坏，或者用了当前引擎不支持的封装/编码。";
}

#pragma mark - 生命周期

- (void)attachView:(UIView *)view {
    _drawableView = view;
    view.backgroundColor = [UIColor blackColor];
    view.clipsToBounds = YES;
    _player.drawable = view;
    [self applyFitMode];
}

- (void)detachView {
    if (_player.drawable == _drawableView) {
        _player.drawable = nil;
    }
    _drawableView = nil;
}

- (void)start {
    if (_started) {
        [_player play];
        return;
    }
    _started = YES;
    _stopping = NO;
    _reportedEnd = NO;
    VPLogLine(@"Player", @"开始播放 %@", _url.lastPathComponent ?: @"?");
    self.status = VPPlayerStatusOpening;
    [self activateAudio];
    [UIApplication sharedApplication].idleTimerDisabled = YES;
    [self applyFitMode];
    [_player play];
    [self startTimer];
}

- (void)startAtTime:(double)seconds {
    [self start];
    if (seconds < 3.0) { return; }
    _timeLockUntil = [NSDate dateWithTimeIntervalSinceNow:1.4];
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf applySeekTo:seconds];
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || self->_stopping) { return; }
        [self applySeekTo:seconds];
        if (self->_player.isPlaying) {
            self.status = VPPlayerStatusPlaying;
        }
        self->_timeLockUntil = nil;
    });
}

- (void)stop {
    VPLogLine(@"Player", @"停止播放");
    _stopping = YES;
    [_timer invalidate];
    _timer = nil;
    [_player stop];
    _player.drawable = nil;
    [UIApplication sharedApplication].idleTimerDisabled = NO;
    [self deactivateAudio];
    self.status = VPPlayerStatusIdle;
}

- (void)retry {
    _stopping = NO;
    _reportedEnd = NO;
    self.status = VPPlayerStatusOpening;
    _player.media = [self freshMedia];
    [_player play];
    [self startTimer];
}

#pragma mark - 播放控制

- (void)togglePlay {
    if (self.status == VPPlayerStatusFailed) {
        [self retry];
        return;
    }
    if (self.status == VPPlayerStatusEnded) {
        [self replay];
        return;
    }
    // 不能看 _player.isPlaying：VLC 的状态是异步的，快速连点时它还没翻转，
    // 第二次点击会被当成又一次暂停/又一次播放，视频要等好几轮状态切换才响应。
    // 以我们自己的 status 为准，点一下就是一次明确的意图。
    VPLogLine(@"Player", @"切换播放：音频会话=%@",
              [AVAudioSession sharedInstance].category ?: @"?");
    BOOL shouldPause = (self.status == VPPlayerStatusPlaying || self.status == VPPlayerStatusOpening);
    if (shouldPause) {
        // VLC 的暂停是异步的，声音往往还会再响零点几秒。
        // 先立刻静音，再让它慢慢停，听感上就是「按下即停」。
        _mutedBeforePause = _player.audio.muted;
        _player.audio.muted = YES;
        [_player pause];
        self.status = VPPlayerStatusPaused;
        // VLC 暂停时会顺手把 iOS 音频会话关掉，恢复时再开会多花半秒到一秒。
        // 暂停后马上把会话重新激活并保持住，恢复播放时音频输出就不用重建。
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self2 = weakSelf;
            if (!self2 || self2.status != VPPlayerStatusPaused) { return; }
            [self2 activateAudio];
            VPLogLine(@"Player", @"暂停后保持音频会话=%@",
                      [AVAudioSession sharedInstance].category ?: @"?");
        });
    } else {
        [self activateAudio];
        _player.audio.muted = _mutedBeforePause ?: self.muted;
        [_player play];
        self.status = VPPlayerStatusPlaying;
        _resumeStartedAt = [NSDate date];
        _loggedResumeLatency = NO;
        // 轻推一下音量，促使 VLC 立刻把音频输出拉起来，而不是等下一次时钟同步
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.04 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self2 = weakSelf;
            if (!self2 || self2.status != VPPlayerStatusPlaying) { return; }
            self2->_player.audio.volume = self2.volume;
        });
    }
}

- (void)replay {
    // VLC 播完后直接 play 不一定会从头开始，必须重建 media。
    _stopping = YES;
    [_player stop];
    _player.media = [self freshMedia];
    _stopping = NO;
    _reportedEnd = NO;
    _lastPosition = 0;
    _wasPlaying = NO;
    _timeLockUntil = nil;
    self.status = VPPlayerStatusOpening;
    _player.rate = self.speed;
    [self applyFitMode];
    [_player play];
    if (!_timer) { [self startTimer]; }
}

- (void)seekTo:(double)seconds {
    double target = seconds;
    if (self.duration > 0) {
        target = MIN(MAX(0, seconds), self.duration);
    } else {
        target = MAX(0, seconds);
    }
    if (self.status == VPPlayerStatusEnded) {
        [self seekFromEndedTo:target];
        return;
    }
    _player.time = [VLCTime timeWithInt:(int)llround(target * 1000.0)];
}

- (void)seekFromEndedTo:(double)target {
    // 结束态直接改 time 会被 VLC 忽略，重建媒体后再定位两次。
    _stopping = YES;
    [_player stop];
    _player.media = [self freshMedia];
    _stopping = NO;
    _reportedEnd = NO;
    self.status = VPPlayerStatusOpening;
    _timeLockUntil = [NSDate dateWithTimeIntervalSinceNow:1.2];
    _player.rate = self.speed;
    [self applyFitMode];
    [_player play];
    if (!_timer) { [self startTimer]; }

    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf applySeekTo:target];
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.7 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || self->_stopping) { return; }
        [self applySeekTo:target];
        self->_timeLockUntil = nil;
        if (self->_player.isPlaying) {
            self.status = VPPlayerStatusPlaying;
        }
    });
}

- (void)applySeekTo:(double)target {
    VPLogLine(@"Player", @"定位到 %.1f 秒", target);
    _player.time = [VLCTime timeWithInt:(int)llround(target * 1000.0)];
    _lastPosition = self.duration > 0 ? MIN(MAX(target / self.duration, 0), 1) : 0;
}

- (void)skip:(double)seconds {
    if (self.duration <= 0) {
        if (seconds < 0) {
            [_player jumpBackward:(int)llround(-seconds)];
        } else {
            [_player jumpForward:(int)llround(seconds)];
        }
        return;
    }
    [self seekTo:self.currentTime + seconds];
}

#pragma mark - 音视频参数

- (void)setSpeed:(float)speed {
    _speed = MIN(MAX(speed, 0.5f), 2.0f);
    _player.rate = _speed;
}

- (void)cycleSpeed {
    NSArray<NSNumber *> *speeds = @[@0.5, @0.75, @1.0, @1.25, @1.5, @2.0];
    NSUInteger index = 2;
    for (NSUInteger i = 0; i < speeds.count; i++) {
        if (fabs(speeds[i].floatValue - self.speed) < 0.01) { index = i; break; }
    }
    self.speed = speeds[(index + 1) % speeds.count].floatValue;
}

- (void)setFitMode:(VPFitMode)fitMode {
    _fitMode = fitMode;
    [self applyFitMode];
}

- (void)setMuted:(BOOL)muted {
    _muted = muted;
    _player.audio.muted = muted;
}

- (void)setVolume:(int)volume {
    _volume = MIN(MAX(volume, 0), 100);
    _player.audio.volume = _volume;
    if (_volume > 0 && _muted) {
        self.muted = NO;
    }
}

- (void)applyFitMode {
    UIView *view = _drawableView;
    CGSize size = _player.videoSize;
    if (!view || size.width <= 0 || size.height <= 0) {
        _player.scaleFactor = 0;
        return;
    }

    VPFitMode mode = self.fitMode;
    if (mode == VPFitModeAuto) {
        // HIG：2:1 ~ 2.40:1 的宽银幕片源用填充更自然，其余保持完整画面。
        double ratio = size.width / size.height;
        mode = (ratio >= 2.0 && ratio <= 2.40) ? VPFitModeFill : VPFitModeFit;
    }

    if (mode == VPFitModeFit) {
        _player.scaleFactor = 0;
        return;
    }

    CGFloat scale = view.window.screen.scale ?: [UIScreen mainScreen].scale;
    CGFloat widthScale = (view.bounds.size.width * scale) / size.width;
    CGFloat heightScale = (view.bounds.size.height * scale) / size.height;
    _player.scaleFactor = (float)MAX(widthScale, heightScale);
}

#pragma mark - 音频会话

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

- (void)deactivateAudio {
    [[AVAudioSession sharedInstance] setActive:NO withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:NULL];
}

- (void)pauseForBackground {
    if (!_player.isPlaying) { return; }
    [_player pause];
    self.status = VPPlayerStatusPaused;
}

- (void)reactivateAudio {
    [self activateAudio];
}

#pragma mark - 轨道

- (NSArray<NSString *> *)audioTrackNames {
    return _player.audioTrackNames ?: @[];
}

- (NSArray<NSNumber *> *)audioTrackIndexes {
    return _player.audioTrackIndexes ?: @[];
}

- (int)currentAudioTrackIndex {
    return _player.currentAudioTrackIndex;
}

- (void)selectAudioTrackIndex:(int)index {
    _player.currentAudioTrackIndex = index;
}

- (NSArray<NSString *> *)subtitleTrackNames {
    return _player.videoSubTitlesNames ?: @[];
}

- (NSArray<NSNumber *> *)subtitleTrackIndexes {
    return _player.videoSubTitlesIndexes ?: @[];
}

- (int)currentSubtitleTrackIndex {
    return _player.currentVideoSubTitleIndex;
}

- (void)selectSubtitleTrackIndex:(int)index {
    _player.currentVideoSubTitleIndex = index;
}

- (NSString *)loadSidecarSubtitle {
    NSString *directory = _url.URLByDeletingLastPathComponent.path;
    NSString *base = _url.lastPathComponent.stringByDeletingPathExtension;
    NSArray<NSString *> *extensions = @[@"srt", @"ass", @"ssa", @"vtt", @"sub"];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *ext in extensions) {
        NSString *path = [directory stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.%@", base, ext]];
        if ([fm fileExistsAtPath:path]) {
            [_player addPlaybackSlave:[NSURL fileURLWithPath:path] type:VLCMediaPlaybackSlaveTypeSubtitle enforce:YES];
            return path.lastPathComponent;
        }
    }
    return nil;
}

- (BOOL)addExternalSubtitleURL:(NSURL *)url {
    BOOL scoped = [url startAccessingSecurityScopedResource];
    int result = [_player addPlaybackSlave:url type:VLCMediaPlaybackSlaveTypeSubtitle enforce:YES];
    if (scoped) { [url stopAccessingSecurityScopedResource]; }
    return result == 0;
}

#pragma mark - 定时刷新

- (void)startTimer {
    [_timer invalidate];
    _timer = [NSTimer timerWithTimeInterval:0.25 target:self selector:@selector(tick) userInfo:nil repeats:YES];
    [[NSRunLoop mainRunLoop] addTimer:_timer forMode:NSRunLoopCommonModes];
}

- (void)tick {
    BOOL locked = _timeLockUntil && [NSDate date].timeIntervalSince1970 < _timeLockUntil.timeIntervalSince1970;
    if (!locked) {
        _timeLockUntil = nil;
        double seconds = _player.time.intValue / 1000.0;
        if (isfinite(seconds) && seconds >= 0) {
            _currentTime = seconds;
        }
    }

    double length = _player.media.length.intValue / 1000.0;
    if (isfinite(length) && length > 0) {
        _duration = length;
    }

    if (self.fitMode == VPFitModeAuto || self.fitMode == VPFitModeFill) {
        [self applyFitMode];
    }

    BOOL playing = _player.isPlaying;
    if (playing && self.status == VPPlayerStatusOpening) {
        self.status = VPPlayerStatusPlaying;
    }

    if (_wasPlaying && !playing && self.status == VPPlayerStatusPlaying) {
        if (_lastPosition >= 0.97 || (self.duration > 0 && self.currentTime >= self.duration - 1.0)) {
            [self finish];
        }
    }
    _wasPlaying = playing;
    _lastPosition = _player.position;

    if (self.onTimeChange) { self.onTimeChange(); }
}

- (void)finish {
    if (_stopping || _reportedEnd) { return; }
    VPLogLine(@"Player", @"播放结束 %@", _url.lastPathComponent ?: @"?");
    _reportedEnd = YES;
    self.status = VPPlayerStatusEnded;
    if (self.onEnd) { self.onEnd(); }
}

#pragma mark - VLCMediaPlayerDelegate

- (void)mediaPlayerStateChanged:(NSNotification *)aNotification {
    dispatch_async(dispatch_get_main_queue(), ^{
        VLCMediaPlayerState state = self->_player.state;
        VPLogLine(@"Player", @"VLC 状态 %ld", (long)state);
        switch (state) {
            case VLCMediaPlayerStateOpening:
            case VLCMediaPlayerStateBuffering:
                if (self.status != VPPlayerStatusPaused) {
                    self.status = VPPlayerStatusOpening;
                }
                break;
            case VLCMediaPlayerStatePlaying:
                VPLogLine(@"Player", @"播放中 rate=%.2f 音量=%d", self->_player.rate, self->_player.audio.volume);
                if (!self->_loggedVideoOut) {
                    self->_loggedVideoOut = YES;
                    CGSize videoSize = self->_player.videoSize;
                    VPLogLine(@"Player", @"画面输出=%@ 尺寸=%.0fx%.0f",
                              self->_player.hasVideoOut ? @"有" : @"无", videoSize.width, videoSize.height);
                }
                self.status = VPPlayerStatusPlaying;
                [self applyPlaybackPreferences];
                break;
            case VLCMediaPlayerStatePaused:
                self.status = VPPlayerStatusPaused;
                break;
            case VLCMediaPlayerStateStopped:
                if (self->_stopping) { return; }
                if (self->_lastPosition >= 0.97 || self->_player.position >= 0.97) {
                    [self finish];
                }
                break;
            case VLCMediaPlayerStateError:
                VPLogLine(@"Player", @"VLC 报错 文件=%@ 时长=%.1f",
                          self->_url.lastPathComponent ?: @"?", self->_player.media.length.intValue / 1000.0);
                self.status = VPPlayerStatusFailed;
                break;
            default:
                break;
        }
    });
}

- (void)mediaPlayerTimeChanged:(NSNotification *)aNotification {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->_timeLockUntil) { return; }
        if (!self->_loggedResumeLatency && self->_resumeStartedAt) {
            self->_loggedResumeLatency = YES;
            VPLogLine(@"Player", @"恢复播放后首个时钟回调 %.2f 秒",
                      -[self->_resumeStartedAt timeIntervalSinceNow]);
        }
        double seconds = self->_player.time.intValue / 1000.0;
        if (isfinite(seconds) && seconds >= 0) {
            self->_currentTime = seconds;
        }
    });
}

- (void)applyPlaybackPreferences {
    // 这里什么都不要做。
    // 暂停后 VLC 的 rate 读出来可能是 0，这里一旦重设成 1.0，
    // libvlc 会当成一次变速：时钟重置、解码器重排，约 1 秒后进入 Buffering，
    // 声音和画面就是这时候晚回来的。倍速/音量/静音都由 setter 负责，恢复播放时不需要补设。
}

@end
