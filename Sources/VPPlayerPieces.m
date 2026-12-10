#import "VPPlayerPieces.h"
#import "VPTheme.h"
#import <AVFoundation/AVFoundation.h>
#import "VPLog.h"

#pragma mark - VPPreviewGenerator

@interface VPPreviewGenerator ()
@property (nonatomic, strong) AVURLAsset *asset;
@property (nonatomic, strong) AVAssetImageGenerator *generator;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, UIImage *> *cache;
@property (nonatomic) double pendingSeconds;
@property (nonatomic, copy) void (^pendingCompletion)(UIImage *);
@property (nonatomic) BOOL generating;
@property (nonatomic) BOOL loggedAssetInfo;
@property (nonatomic) BOOL loggedFirstSuccess;
@end

@implementation VPPreviewGenerator

- (instancetype)initWithURL:(NSURL *)url {
    self = [super init];
    if (self) {
        _asset = [AVURLAsset URLAssetWithURL:url options:nil];
        _generator = [AVAssetImageGenerator assetImageGeneratorWithAsset:_asset];
        _generator.appliesPreferredTrackTransform = YES;
        _generator.maximumSize = CGSizeMake(400, 260);
        _generator.requestedTimeToleranceBefore = CMTimeMakeWithSeconds(0.25, 600);
        _generator.requestedTimeToleranceAfter = CMTimeMakeWithSeconds(0.25, 600);
        _cache = [NSMutableDictionary dictionary];
    }
    return self;
}

/// 拖动时每秒会来几十次请求，不能每次都排进队列——那样解码永远追不上手指，
/// 结果全部因过期被丢掉，小窗就一直黑着。这里只保留「最新位置」一个任务：
/// 在途任务结束后，如果手指已经移到别处，再按最新位置解一帧。
- (void)requestPreviewAtTime:(double)seconds completion:(void (^)(UIImage *))completion {
    if (!isfinite(seconds) || seconds < 0) { seconds = 0; }
    NSInteger key = (NSInteger)llround(seconds * 2.0); // 0.5 秒一档
    UIImage *cached = self.cache[@(key)];
    if (cached) { completion(cached); return; }

    self.pendingSeconds = seconds;
    self.pendingCompletion = completion;
    if (!self.generating) { [self startNextGeneration]; }
}

- (void)startNextGeneration {
    if (!self.pendingCompletion || self.generating) { return; }
    self.generating = YES;
    [self logAssetInfoOnce];

    double seconds = self.pendingSeconds;
    NSInteger key = (NSInteger)llround(seconds * 2.0);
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
            if (!self2) { return; }
            self2.generating = NO;
            if (ui) {
                if (self2.cache.count > 80) { [self2.cache removeAllObjects]; }
                self2.cache[@(key)] = ui;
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

- (void)logAssetInfoOnce {
    if (self.loggedAssetInfo) { return; }
    self.loggedAssetInfo = YES;

    AVAssetTrack *track = [self.asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
    if (!track) {
        VPLogLine(@"Preview", @"没有视频轨，无法取帧");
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
@end

@implementation VPScrubBar

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _progress = 0;
        _scrubEnabled = YES;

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
    _bubble = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 184, 124)];
    _bubble.backgroundColor = [UIColor clearColor];
    _bubble.hidden = YES;
    _bubble.userInteractionEnabled = NO;
    [self addSubview:_bubble];

    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 184, 112)];
    card.backgroundColor = [UIColor blackColor];
    card.layer.cornerRadius = 12;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.layer.borderWidth = 0.5;
    card.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.18].CGColor;
    card.clipsToBounds = YES;
    [_bubble addSubview:card];

    _bubbleImage = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, 184, 112)];
    _bubbleImage.contentMode = UIViewContentModeScaleAspectFill;
    _bubbleImage.clipsToBounds = YES;
    [card addSubview:_bubbleImage];

    _bubblePlaceholder = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 184, 112)];
    _bubblePlaceholder.text = @"预览";
    _bubblePlaceholder.textColor = [UIColor colorWithWhite:1.0 alpha:0.35];
    _bubblePlaceholder.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    _bubblePlaceholder.textAlignment = NSTextAlignmentCenter;
    [card addSubview:_bubblePlaceholder];

    _bubbleLabel = [[UILabel alloc] initWithFrame:CGRectMake(8, 112 - 26, 168, 20)];
    _bubbleLabel.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightSemibold];
    _bubbleLabel.textColor = [UIColor whiteColor];
    _bubbleLabel.textAlignment = NSTextAlignmentLeft;
    [card addSubview:_bubbleLabel];

    UIView *arrow = [[UIView alloc] initWithFrame:CGRectMake(184 / 2.0 - 6, 110, 12, 12)];
    arrow.backgroundColor = [UIColor blackColor];
    arrow.transform = CGAffineTransformMakeRotation(M_PI_4);
    arrow.layer.borderWidth = 0.5;
    arrow.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.18].CGColor;
    [_bubble insertSubview:arrow belowSubview:card];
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
        CGFloat bubbleWidth = 184;
        CGFloat x = width * ratio - bubbleWidth / 2.0;
        x = MIN(MAX(x, 0), MAX(0, width - bubbleWidth));
        self.bubble.frame = CGRectMake(x, -128, bubbleWidth, 124);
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
    self.bubbleImage.image = image;
    self.bubblePlaceholder.hidden = (image != nil);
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
    self.iconView.image = [UIImage systemImageNamed:symbol];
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
