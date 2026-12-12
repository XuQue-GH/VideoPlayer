#import "VPPlayerViewController.h"
#import "VPLog.h"

/// 双击与 ±按钮的步长。HIG 不限定具体秒数，按用户要求固定 5 秒。
static const double kVPSeekStep = 5.0;
/// 横向拖动灵敏度：整屏拖动对应的 seek 距离再乘这个系数。0.5 表示半速。
static const double kVPSeekDragSensitivity = 0.25;
static const CGFloat kVPPlayButtonDiameter = 62.0;
static const CGFloat kVPTransportIconScale = 0.675; // 46.5pt → 41.85pt，点击区仍 50×50
#import "VPPlayerEngine.h"
#import "VPAVPlayerEngine.h"
#import "VPPlayerPieces.h"
#import "VPTheme.h"
#import "VPCastViewController.h"
#import <AVFoundation/AVFoundation.h>
#import <MediaPlayer/MediaPlayer.h>

typedef NS_ENUM(NSInteger, VPLoopMode) {
    VPLoopModeOff = 0,
    VPLoopModeAll,
    VPLoopModeOne
};

/// 全屏控件容器：只有按钮等子控件吃掉触摸，空白处返回 nil，
/// 让下面的手势层继续收到单击/双击/长按/拖动。
@interface VPChromeView : UIView
@end

@implementation VPChromeView
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return (hit == self) ? nil : hit;
}
@end

typedef NS_ENUM(NSInteger, VPDragAxis) {
    VPDragAxisNone = 0,
    VPDragAxisHorizontal
};

@interface VPPlayerViewController ()

@property (nonatomic, strong) NSArray<VPVideoItem *> *items;
@property (nonatomic) NSInteger index;
@property (nonatomic, strong) VPVideoItem *item;

@property (nonatomic, strong) VPPlayerEngine *engine;
@property (nonatomic, strong) VPPreviewGenerator *preview;
@property (nonatomic, strong) UIView *surface;
@property (nonatomic, strong) UIView *gestureLayer;

@property (nonatomic, strong) UIView *topScrimView;
@property (nonatomic, strong) UIView *bottomScrimView;
@property (nonatomic, strong) UIView *chrome;
@property (nonatomic, strong) UIView *topBar;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UIView *bottomBar;

@property (nonatomic, strong) UILabel *elapsedLabel;
@property (nonatomic, strong) UILabel *remainingLabel;
@property (nonatomic, strong) VPScrubBar *scrubBar;
@property (nonatomic, strong) UIButton *playButton;
@property (nonatomic, strong) UIButton *backButton;
@property (nonatomic, strong) UIButton *forwardButton;
@property (nonatomic, strong) UIButton *speedButton;
@property (nonatomic, strong) UIButton *fitButton;
@property (nonatomic, strong) UIButton *loopButton;
@property (nonatomic, strong) UIButton *orientationButton;
@property (nonatomic, strong) UIButton *lockButton;
@property (nonatomic, strong) UIButton *menuButton;
@property (nonatomic, strong) UIButton *unlockButton;

@property (nonatomic, strong) VPHUDView *hud;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) UIView *endedOverlay;
@property (nonatomic, strong) UIView *failedOverlay;

@property (nonatomic, strong) NSTimer *hideTimer;
@property (nonatomic, strong) NSTimer *hudTimer;
@property (nonatomic, strong) NSTimer *loadingTimer;

@property (nonatomic) BOOL controlsVisible;
@property (nonatomic) BOOL locked;
@property (nonatomic) BOOL didPrefetchFrames;
@property (nonatomic) BOOL didStartPlayback;
@property (nonatomic) BOOL viewHasAppeared;
@property (nonatomic) BOOL engineStartRequested;
@property (nonatomic) NSInteger engineLoadGeneration;
@property (nonatomic, weak) VPPlayerEngine *startedEngine;

// 拖动状态
@property (nonatomic) VPDragAxis dragAxis;
@property (nonatomic) double dragStartTime;
@property (nonatomic) double dragTargetTime;
@property (nonatomic) BOOL dragRejected;

@property (nonatomic) VPLoopMode loopMode;
@property (nonatomic) UIInterfaceOrientationMask orientationMask;
@property (nonatomic) UIInterfaceOrientation lastKnownInterfaceOrientation;
@property (nonatomic) BOOL pendingCloseAfterOrientation;

- (void)updateTimeLabelsForCurrentTime:(double)current duration:(double)duration;
- (void)flashImageNamed:(NSString *)name text:(NSString *)text;
- (void)castTapped;
- (void)applyOrientationIcon;
- (void)orientationTapped;
- (void)dismissForPendingCloseIfNeeded;
- (void)updateOrientationButton;
- (void)updateOrientationButtonForLandscape:(BOOL)landscape;
- (void)applyOrientationMask:(UIInterfaceOrientationMask)mask;
- (UIInterfaceOrientation)currentInterfaceOrientation;
- (UIWindowScene *)activeWindowScene;

@end

@implementation VPPlayerViewController

#pragma mark - 初始化

- (instancetype)initWithItem:(VPVideoItem *)item sequence:(NSArray<VPVideoItem *> *)sequence {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _items = sequence.count > 0 ? sequence : @[item];
        _index = [_items indexOfObject:item];
        if (_index == NSNotFound) { _index = 0; }
        _item = _items[_index];
        _controlsVisible = YES;
        _orientationMask = UIInterfaceOrientationMaskAllButUpsideDown;
        _loopMode = (VPLoopMode)[[NSUserDefaults standardUserDefaults] integerForKey:@"vp.loopMode"];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor blackColor];
    self.view.tintColor = [UIColor whiteColor];

    [self buildSurface];
    [self buildChrome];
    [self buildHUD];
    [self buildOverlays];
    [self addGestures];
    [self registerNotifications];

    self.preview = [[VPPreviewGenerator alloc] initWithURL:self.item.url];
    self.scrubBar.videoAspectRatio = self.preview.aspectRatio;
    [self loadPreviewPlaceholder];
    [self syncPreviewGeometry];
    VPLogSetContext([NSString stringWithFormat:@"播放 %@", self.item.name]);
    self.titleLabel.text = self.item.name;
    VPLogLine(@"PlayerUI", @"打开 %@ %.1f MB 时长 %.0f 秒 格式 %@",
              self.item.name, self.item.byteCount / 1024.0 / 1024.0, self.item.duration,
              self.item.fileExtension.uppercaseString ?: @"?");
    [self prepareEngineForItem:self.item autoStart:NO];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:YES animated:NO];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    self.viewHasAppeared = YES;
    if (!self.didStartPlayback) {
        self.didStartPlayback = YES;
        self.engineStartRequested = YES;
        [self startEngineIfReady];
        [self scheduleHide];
    }
    [self setNeedsStatusBarAppearanceUpdate];
    self.lastKnownInterfaceOrientation = [self currentInterfaceOrientation];
    [self updateOrientationButton];
}

- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator {
    [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
    __weak typeof(self) weakSelf = self;
    [coordinator animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        [weakSelf updateOrientationButton];
        [weakSelf.engine applyFitMode];
        // 用目标尺寸判断是否已经回到竖屏，比读 scene.interfaceOrientation 更可靠：
        // 后者在旋转动画完成时可能还没刷新，导致一直不 dismiss。
        BOOL portraitSize = size.height >= size.width;
        if (weakSelf.pendingCloseAfterOrientation && portraitSize) {
            [weakSelf dismissForPendingCloseIfNeeded];
        }
    }];
}

- (void)didReceiveMemoryWarning {
    [super didReceiveMemoryWarning];
    // 预览缓存和图片解码最占内存，内存警告时先清掉；后续按需重新生成
    [self.preview shutdown];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    // 弹投屏等面板也会走这里，不能顺手把播放停掉。
    if (self.isBeingDismissed || self.navigationController.isBeingDismissed) {
        VPLogLine(@"PlayerUI", @"关闭播放页 %@", self.item.name);
        self.engineLoadGeneration += 1;
        self.engineStartRequested = NO;
        [self.engine stop];
        [self.preview shutdown];
        [UIApplication sharedApplication].idleTimerDisabled = NO;
    }
}

- (void)dealloc {
    [self.preview shutdown];
    [self.hideTimer invalidate];
    [self.hudTimer invalidate];
    [self.loadingTimer invalidate];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

- (BOOL)prefersStatusBarHidden {
    // iOS 16 上状态栏一旦隐藏就再也回不来，播放器统一保持常显。
    return NO;
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return self.orientationMask ?: UIInterfaceOrientationMaskAllButUpsideDown;
}

- (BOOL)prefersHomeIndicatorAutoHidden {
    return NO;
}

#pragma mark - 构建界面

- (void)buildSurface {
    self.surface = [[UIView alloc] init];
    self.surface.translatesAutoresizingMaskIntoConstraints = NO;
    self.surface.backgroundColor = [UIColor blackColor];
    self.surface.clipsToBounds = YES;
    [self.view addSubview:self.surface];
    [NSLayoutConstraint activateConstraints:@[
        [self.surface.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.surface.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.surface.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.surface.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];

    self.gestureLayer = [[UIView alloc] init];
    self.gestureLayer.translatesAutoresizingMaskIntoConstraints = NO;
    self.gestureLayer.backgroundColor = [UIColor clearColor];
    [self.view addSubview:self.gestureLayer];
    [NSLayoutConstraint activateConstraints:@[
        [self.gestureLayer.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.gestureLayer.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.gestureLayer.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.gestureLayer.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];

    self.topScrimView = [[UIView alloc] init];
    self.topScrimView.translatesAutoresizingMaskIntoConstraints = NO;
    self.topScrimView.userInteractionEnabled = NO;
    [self.view addSubview:self.topScrimView];
    [NSLayoutConstraint activateConstraints:@[
        [self.topScrimView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.topScrimView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.topScrimView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.topScrimView.heightAnchor constraintEqualToConstant:150]
    ]];

    self.bottomScrimView = [[UIView alloc] init];
    self.bottomScrimView.translatesAutoresizingMaskIntoConstraints = NO;
    self.bottomScrimView.userInteractionEnabled = NO;
    [self.view addSubview:self.bottomScrimView];
    [NSLayoutConstraint activateConstraints:@[
        [self.bottomScrimView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.bottomScrimView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.bottomScrimView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [self.bottomScrimView.heightAnchor constraintEqualToConstant:300]
    ]];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self applyScrims];
    [self.engine applyFitMode];

    // 旋转或分屏后系统可能不会回调 viewDidAppear，这里按实际方向校正按钮；
    // 只有方向变化时才更新，避免按钮配置反复触发布局。
    UIInterfaceOrientation orientation = [self currentInterfaceOrientation];
    if (self.orientationButton && orientation != self.lastKnownInterfaceOrientation) {
        self.lastKnownInterfaceOrientation = orientation;
        [self updateOrientationButton];
    }

    // 旋转完成但过渡回调缺失时，用实际布局尺寸兜底；只在已经变成竖屏后 dismiss，
    // 不会像固定延时那样在横屏动画中途把页面移除。
    if (self.pendingCloseAfterOrientation &&
        self.view.window &&
        self.view.bounds.size.height >= self.view.bounds.size.width) {
        [self dismissForPendingCloseIfNeeded];
    }
}

- (void)applyScrims {
    [self.topScrimView.layer.sublayers makeObjectsPerformSelector:@selector(removeFromSuperlayer)];
    CAGradientLayer *top = [VPTheme topScrim];
    top.frame = self.topScrimView.bounds;
    [self.topScrimView.layer addSublayer:top];

    [self.bottomScrimView.layer.sublayers makeObjectsPerformSelector:@selector(removeFromSuperlayer)];
    CAGradientLayer *bottom = [VPTheme bottomScrim];
    bottom.frame = self.bottomScrimView.bounds;
    [self.bottomScrimView.layer addSublayer:bottom];
}

- (void)buildChrome {
    self.chrome = [[VPChromeView alloc] init];
    self.chrome.translatesAutoresizingMaskIntoConstraints = NO;
    self.chrome.backgroundColor = [UIColor clearColor];
    [self.view addSubview:self.chrome];
    [NSLayoutConstraint activateConstraints:@[
        [self.chrome.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.chrome.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.chrome.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.chrome.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];

    [self buildTopBar];
    [self buildBottomBar];
}

- (void)buildTopBar {
    self.topBar = [[UIView alloc] init];
    self.topBar.translatesAutoresizingMaskIntoConstraints = NO;
    [self.chrome addSubview:self.topBar];
    [NSLayoutConstraint activateConstraints:@[
        [self.topBar.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor constant:8],
        [self.topBar.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-8],
        [self.topBar.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:2],
        [self.topBar.heightAnchor constraintEqualToConstant:44]
    ]];

    UIButton *close = [self circleSymbolButton:@"xmark" pointSize:15];
    [close addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.topBar addSubview:close];
    close.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [close.leadingAnchor constraintEqualToAnchor:self.topBar.leadingAnchor],
        [close.centerYAnchor constraintEqualToAnchor:self.topBar.centerYAnchor],
        [close.widthAnchor constraintEqualToConstant:44],
        [close.heightAnchor constraintEqualToConstant:44]
    ]];

    self.menuButton = [self circleSymbolButton:@"ellipsis" pointSize:16];
    self.menuButton.showsMenuAsPrimaryAction = YES;
    __weak typeof(self) weakSelf = self;
    UIAction *castAction = [UIAction actionWithTitle:@"投屏"
                                              image:[UIImage systemImageNamed:@"airplayvideo"]
                                         identifier:nil
                                            handler:^(UIAction *action) {
        [weakSelf castTapped];
    }];
    self.menuButton.menu = [UIMenu menuWithTitle:@"" children:@[castAction]];
    [self.topBar addSubview:self.menuButton];
    self.menuButton.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [self.menuButton.trailingAnchor constraintEqualToAnchor:self.topBar.trailingAnchor],
        [self.menuButton.centerYAnchor constraintEqualToAnchor:self.topBar.centerYAnchor],
        [self.menuButton.widthAnchor constraintEqualToConstant:44],
        [self.menuButton.heightAnchor constraintEqualToConstant:44]
    ]];

    self.lockButton = [self circleSymbolButton:@"lock.open" pointSize:15];
    [self.lockButton addTarget:self action:@selector(lockTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.topBar addSubview:self.lockButton];
    self.lockButton.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [self.lockButton.trailingAnchor constraintEqualToAnchor:self.menuButton.leadingAnchor constant:-8],
        [self.lockButton.centerYAnchor constraintEqualToAnchor:self.topBar.centerYAnchor],
        [self.lockButton.widthAnchor constraintEqualToConstant:44],
        [self.lockButton.heightAnchor constraintEqualToConstant:44]
    ]];

    self.titleLabel = [[UILabel alloc] init];
    self.titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    self.titleLabel.textColor = [UIColor whiteColor];
    self.titleLabel.textAlignment = NSTextAlignmentCenter;
    self.titleLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
    self.titleLabel.layer.shadowColor = [UIColor blackColor].CGColor;
    self.titleLabel.layer.shadowOpacity = 0.45;
    self.titleLabel.layer.shadowRadius = 4;
    self.titleLabel.layer.shadowOffset = CGSizeMake(0, 1);
    [self.topBar addSubview:self.titleLabel];
    [NSLayoutConstraint activateConstraints:@[
        [self.titleLabel.centerXAnchor constraintEqualToAnchor:self.topBar.centerXAnchor],
        [self.titleLabel.centerYAnchor constraintEqualToAnchor:self.topBar.centerYAnchor],
        [self.titleLabel.leadingAnchor constraintGreaterThanOrEqualToAnchor:close.trailingAnchor constant:8],
        [self.titleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.lockButton.leadingAnchor constant:-8]
    ]];
}

- (void)buildBottomBar {
    self.bottomBar = [[UIView alloc] init];
    self.bottomBar.translatesAutoresizingMaskIntoConstraints = NO;
    [self.chrome addSubview:self.bottomBar];
    [NSLayoutConstraint activateConstraints:@[
        [self.bottomBar.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor constant:16],
        [self.bottomBar.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-16],
        [self.bottomBar.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-4]
    ]];

    // 时间
    self.elapsedLabel = [[UILabel alloc] init];
    self.elapsedLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightSemibold];
    self.elapsedLabel.textColor = [UIColor whiteColor];
    self.elapsedLabel.text = @"0:00";

    self.remainingLabel = [[UILabel alloc] init];
    self.remainingLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightMedium];
    self.remainingLabel.textColor = [UIColor colorWithWhite:1 alpha:0.68];
    self.remainingLabel.textAlignment = NSTextAlignmentRight;
    self.remainingLabel.text = @"--:--";

    UIView *timeRow = [[UIView alloc] init];
    timeRow.translatesAutoresizingMaskIntoConstraints = NO;
    [timeRow addSubview:self.elapsedLabel];
    [timeRow addSubview:self.remainingLabel];
    self.elapsedLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.remainingLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [self.elapsedLabel.leadingAnchor constraintEqualToAnchor:timeRow.leadingAnchor constant:2],
        [self.elapsedLabel.topAnchor constraintEqualToAnchor:timeRow.topAnchor],
        [self.elapsedLabel.bottomAnchor constraintEqualToAnchor:timeRow.bottomAnchor],
        [self.remainingLabel.trailingAnchor constraintEqualToAnchor:timeRow.trailingAnchor constant:-2],
        [self.remainingLabel.topAnchor constraintEqualToAnchor:timeRow.topAnchor],
        [self.remainingLabel.bottomAnchor constraintEqualToAnchor:timeRow.bottomAnchor],
        [timeRow.heightAnchor constraintEqualToConstant:18]
    ]];

    // 进度条
    self.scrubBar = [[VPScrubBar alloc] init];
    self.scrubBar.translatesAutoresizingMaskIntoConstraints = NO;
    __weak typeof(self) weakSelf = self;
    self.scrubBar.onScrub = ^(double ratio, BOOL began) {
        [weakSelf handleScrubToRatio:ratio began:began];
    };
    self.scrubBar.onCommit = ^(double ratio) {
        [weakSelf handleScrubCommit:ratio];
    };

    // 播放控制
    self.backButton = [self transportButton:@"gobackward" seconds:(NSInteger)kVPSeekStep];
    [self.backButton addTarget:self action:@selector(back5Tapped) forControlEvents:UIControlEventTouchUpInside];
    self.forwardButton = [self transportButton:@"goforward" seconds:(NSInteger)kVPSeekStep];
    [self.forwardButton addTarget:self action:@selector(forward5Tapped) forControlEvents:UIControlEventTouchUpInside];

    self.playButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.playButton.translatesAutoresizingMaskIntoConstraints = NO;
    self.playButton.backgroundColor = [UIColor whiteColor];
    self.playButton.tintColor = [UIColor blackColor];
    self.playButton.layer.cornerRadius = kVPPlayButtonDiameter / 2.0;
    self.playButton.layer.cornerCurve = kCACornerCurveContinuous;
    self.playButton.imageView.contentMode = UIViewContentModeScaleAspectFit;
    [self.playButton setImage:[UIImage systemImageNamed:@"play.fill"] forState:UIControlStateNormal];
    [self.playButton setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:26 weight:UIFontWeightBold] forImageInState:UIControlStateNormal];
    [self.playButton addTarget:self action:@selector(playTapped) forControlEvents:UIControlEventTouchUpInside];
    [NSLayoutConstraint activateConstraints:@[
        [self.playButton.widthAnchor constraintEqualToConstant:kVPPlayButtonDiameter],
        [self.playButton.heightAnchor constraintEqualToConstant:kVPPlayButtonDiameter]
    ]];

    UIStackView *transport = [[UIStackView alloc] initWithArrangedSubviews:@[self.backButton, self.playButton, self.forwardButton]];
    transport.translatesAutoresizingMaskIntoConstraints = NO;
    transport.axis = UILayoutConstraintAxisHorizontal;
    transport.alignment = UIStackViewAlignmentCenter;
    transport.distribution = UIStackViewDistributionEqualSpacing;
    transport.spacing = 36;
    UIView *transportHolder = [[UIView alloc] init];
    transportHolder.translatesAutoresizingMaskIntoConstraints = NO;
    [transportHolder addSubview:transport];
    [NSLayoutConstraint activateConstraints:@[
        [transport.centerXAnchor constraintEqualToAnchor:transportHolder.centerXAnchor],
        [transport.topAnchor constraintEqualToAnchor:transportHolder.topAnchor],
        [transport.bottomAnchor constraintEqualToAnchor:transportHolder.bottomAnchor],
        [transportHolder.heightAnchor constraintEqualToConstant:76]
    ]];

    // 工具栏
    self.speedButton = [self utilityButtonSymbol:nil title:@"1×" subtitle:nil];
    [self applySpeedIcon];
    [self.speedButton addTarget:self action:@selector(speedTapped) forControlEvents:UIControlEventTouchUpInside];
    self.fitButton = [self utilityButtonSymbol:nil title:@"画面" subtitle:nil];
    [self applyFitIcon];
    [self.fitButton addTarget:self action:@selector(fitTapped) forControlEvents:UIControlEventTouchUpInside];
    self.loopButton = [self utilityButtonSymbol:nil title:@"循环" subtitle:nil];
    [self applyLoopIcon];
    [self.loopButton addTarget:self action:@selector(loopTapped) forControlEvents:UIControlEventTouchUpInside];
    self.orientationButton = [self utilityButtonSymbol:nil title:@"横屏" subtitle:nil];
    [self applyOrientationIcon];
    [self.orientationButton addTarget:self action:@selector(orientationTapped) forControlEvents:UIControlEventTouchUpInside];
    UIStackView *utilities = [[UIStackView alloc] initWithArrangedSubviews:@[
        self.speedButton, self.fitButton, self.loopButton, self.orientationButton
    ]];
    utilities.translatesAutoresizingMaskIntoConstraints = NO;
    utilities.axis = UILayoutConstraintAxisHorizontal;
    utilities.distribution = UIStackViewDistributionFillEqually;
    utilities.alignment = UIStackViewAlignmentFill;
    [utilities.heightAnchor constraintEqualToConstant:52].active = YES;

    UIStackView *column = [[UIStackView alloc] initWithArrangedSubviews:@[timeRow, self.scrubBar, transportHolder, utilities]];
    column.translatesAutoresizingMaskIntoConstraints = NO;
    column.axis = UILayoutConstraintAxisVertical;
    column.spacing = 2;
    column.alignment = UIStackViewAlignmentFill;
    [self.bottomBar addSubview:column];
    [NSLayoutConstraint activateConstraints:@[
        [column.leadingAnchor constraintEqualToAnchor:self.bottomBar.leadingAnchor],
        [column.trailingAnchor constraintEqualToAnchor:self.bottomBar.trailingAnchor],
        [column.topAnchor constraintEqualToAnchor:self.bottomBar.topAnchor],
        [column.bottomAnchor constraintEqualToAnchor:self.bottomBar.bottomAnchor],
        [self.scrubBar.heightAnchor constraintEqualToConstant:30]
    ]];
}

- (void)buildHUD {
    self.hud = [[VPHUDView alloc] initWithFrame:CGRectMake(0, 0, 140, 74)];
    self.hud.translatesAutoresizingMaskIntoConstraints = NO;
    self.hud.alpha = 0;
    [self.view addSubview:self.hud];
    [NSLayoutConstraint activateConstraints:@[
        [self.hud.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.hud.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor]
    ]];

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    self.spinner.translatesAutoresizingMaskIntoConstraints = NO;
    self.spinner.color = [UIColor whiteColor];
    self.spinner.hidesWhenStopped = YES;
    [self.view addSubview:self.spinner];
    [NSLayoutConstraint activateConstraints:@[
        [self.spinner.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.spinner.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor]
    ]];

    // 锁定后唯一保留的按钮，独立于 chrome，永远可点。
    self.unlockButton = [self circleSymbolButton:@"lock.fill" pointSize:15];
    self.unlockButton.translatesAutoresizingMaskIntoConstraints = NO;
    self.unlockButton.alpha = 0.6;
    self.unlockButton.hidden = YES;
    [self.unlockButton addTarget:self action:@selector(lockTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.unlockButton];
    [NSLayoutConstraint activateConstraints:@[
        [self.unlockButton.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor constant:8],
        [self.unlockButton.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:2],
        [self.unlockButton.widthAnchor constraintEqualToConstant:44],
        [self.unlockButton.heightAnchor constraintEqualToConstant:44]
    ]];
}

- (void)buildOverlays {
    self.endedOverlay = [self buildEndedOverlay];
    [self.view addSubview:self.endedOverlay];
    self.endedOverlay.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [self.endedOverlay.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.endedOverlay.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor]
    ]];
    self.endedOverlay.hidden = YES;

    self.failedOverlay = [self buildFailedOverlay];
    [self.view addSubview:self.failedOverlay];
    self.failedOverlay.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [self.failedOverlay.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.failedOverlay.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [self.failedOverlay.widthAnchor constraintLessThanOrEqualToConstant:330]
    ]];
    self.failedOverlay.hidden = YES;
}

- (UIView *)buildEndedOverlay {
    UIView *card = [[UIView alloc] init];
    card.backgroundColor = [UIColor colorWithWhite:0 alpha:0.62];
    card.layer.cornerRadius = 22;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.userInteractionEnabled = YES;

    UIButton *replay = [UIButton buttonWithType:UIButtonTypeSystem];
    replay.translatesAutoresizingMaskIntoConstraints = NO;
    replay.backgroundColor = [UIColor whiteColor];
    replay.tintColor = [UIColor blackColor];
    replay.layer.cornerRadius = 31;
    [replay setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:25 weight:UIFontWeightBold] forImageInState:UIControlStateNormal];
    [replay setImage:[UIImage systemImageNamed:@"arrow.counterclockwise"] forState:UIControlStateNormal];
    [replay addTarget:self action:@selector(replayTapped) forControlEvents:UIControlEventTouchUpInside];

    UILabel *title = [[UILabel alloc] init];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    title.text = @"播放结束";
    title.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    title.textColor = [UIColor colorWithWhite:1 alpha:0.85];
    title.textAlignment = NSTextAlignmentCenter;

    UIButton *next = [UIButton buttonWithType:UIButtonTypeSystem];
    next.translatesAutoresizingMaskIntoConstraints = NO;
    next.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    [next setTitle:@"下一个" forState:UIControlStateNormal];
    [next setImage:[UIImage systemImageNamed:@"forward.end.fill"] forState:UIControlStateNormal];
    next.tintColor = [VPTheme accent];
    next.configuration = nil;
    next.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    next.layer.cornerRadius = 22;
    next.contentEdgeInsets = UIEdgeInsetsMake(0, 18, 0, 18);
    [next setTitleColor:[VPTheme accent] forState:UIControlStateNormal];
    [next addTarget:self action:@selector(nextTapped) forControlEvents:UIControlEventTouchUpInside];
    next.imageEdgeInsets = UIEdgeInsetsMake(0, -6, 0, 0);
    next.titleEdgeInsets = UIEdgeInsetsMake(0, 6, 0, 0);
    next.hidden = self.items.count <= 1;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[replay, title, next]];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.spacing = 12;
    [card addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [replay.widthAnchor constraintEqualToConstant:62],
        [replay.heightAnchor constraintEqualToConstant:62],
        [next.heightAnchor constraintEqualToConstant:44],
        [next.widthAnchor constraintGreaterThanOrEqualToConstant:120],
        [stack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:28],
        [stack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-28],
        [stack.topAnchor constraintEqualToAnchor:card.topAnchor constant:24],
        [stack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-24]
    ]];
    return card;
}

- (UIView *)buildFailedOverlay {
    UIView *card = [[UIView alloc] init];
    card.backgroundColor = [UIColor colorWithWhite:0 alpha:0.78];
    card.layer.cornerRadius = 20;
    card.layer.cornerCurve = kCACornerCurveContinuous;

    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"exclamationmark.triangle.fill"]];
    icon.tintColor = [VPTheme danger];
    icon.contentMode = UIViewContentModeScaleAspectFit;

    UILabel *title = [[UILabel alloc] init];
    title.text = @"这个视频打不开";
    title.font = [UIFont systemFontOfSize:16 weight:UIFontWeightBold];
    title.textColor = [UIColor whiteColor];
    title.textAlignment = NSTextAlignmentCenter;

    UILabel *message = [[UILabel alloc] init];
    message.text = @"文件可能损坏，或者用了当前引擎不支持的封装、编码。";
    message.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    message.textColor = [VPTheme secondaryLabel];
    message.numberOfLines = 0;
    message.textAlignment = NSTextAlignmentCenter;

    UIButton *retry = [UIButton buttonWithType:UIButtonTypeSystem];
    [retry setTitle:@"重新试一次" forState:UIControlStateNormal];
    retry.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    [retry setTitleColor:[UIColor blackColor] forState:UIControlStateNormal];
    retry.backgroundColor = [UIColor whiteColor];
    retry.layer.cornerRadius = 22;
    retry.contentEdgeInsets = UIEdgeInsetsMake(0, 26, 0, 26);
    [retry addTarget:self action:@selector(retryTapped) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[icon, title, message, retry]];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.spacing = 12;
    [card addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [icon.widthAnchor constraintEqualToConstant:30],
        [icon.heightAnchor constraintEqualToConstant:30],
        [retry.heightAnchor constraintGreaterThanOrEqualToConstant:44],
        [stack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:24],
        [stack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-24],
        [stack.topAnchor constraintEqualToAnchor:card.topAnchor constant:24],
        [stack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-24]
    ]];
    return card;
}

#pragma mark - 控件工厂

- (UIButton *)circleSymbolButton:(NSString *)symbol pointSize:(CGFloat)size {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    button.tintColor = [UIColor whiteColor];
    button.backgroundColor = [UIColor colorWithWhite:0 alpha:0.34];
    button.layer.cornerRadius = 22;
    [button setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:size weight:UIFontWeightSemibold] forImageInState:UIControlStateNormal];
    [button setImage:[UIImage systemImageNamed:symbol] forState:UIControlStateNormal];
    return button;
}

- (UIButton *)transportButton:(NSString *)symbol seconds:(NSInteger)seconds {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    button.tintColor = [UIColor whiteColor];
    [button setImage:[self seekIconNamed:symbol seconds:seconds pointSize:kVPPlayButtonDiameter * kVPTransportIconScale] forState:UIControlStateNormal];
    [NSLayoutConstraint activateConstraints:@[
        [button.widthAnchor constraintEqualToConstant:50],
        [button.heightAnchor constraintEqualToConstant:50]
    ]];
    return button;
}

/// 快退 / 快进按钮图标：胶囊描边 + 实心三角 + 数字 5。
/// SF Symbols 没有 5 秒的版本，整套自己画；快进时只镜像箭头位置，数字始终正向。
- (UIImage *)seekIconNamed:(NSString *)symbol seconds:(NSInteger)seconds pointSize:(CGFloat)pointSize {
    BOOL forward = [symbol containsString:@"forward"];
    CGFloat S = pointSize;

    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.opaque = NO;
    format.scale = [UIScreen mainScreen].scale;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(S, S) format:format];

    NSString *text = [NSString stringWithFormat:@"%ld", (long)seconds];
    UIFont *font = [UIFont systemFontOfSize:S * 0.30 weight:UIFontWeightBold];
    NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
    paragraph.alignment = NSTextAlignmentCenter;
    NSDictionary *attributes = @{
        NSFontAttributeName: font,
        NSForegroundColorAttributeName: [UIColor whiteColor],
        NSParagraphStyleAttributeName: paragraph
    };
    CGSize textSize = [text sizeWithAttributes:attributes];

    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [[UIColor whiteColor] setStroke];
        [[UIColor whiteColor] setFill];

        // 胶囊：宽 94%、高 49%，两端全圆角
        UIBezierPath *pill = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(S * 0.03, S * 0.255, S * 0.94, S * 0.49)
                                                      cornerRadius:S * 0.245];
        pill.lineWidth = S * 0.034;
        [pill stroke];

        // 三角：快退指左，快进指右
        UIBezierPath *triangle = [UIBezierPath bezierPath];
        if (forward) {
            [triangle moveToPoint:CGPointMake(S * 0.84, S * 0.5)];
            [triangle addLineToPoint:CGPointMake(S * 0.68, S * 0.385)];
            [triangle addLineToPoint:CGPointMake(S * 0.68, S * 0.615)];
        } else {
            [triangle moveToPoint:CGPointMake(S * 0.16, S * 0.5)];
            [triangle addLineToPoint:CGPointMake(S * 0.32, S * 0.385)];
            [triangle addLineToPoint:CGPointMake(S * 0.32, S * 0.615)];
        }
        [triangle closePath];
        [triangle fill];

        // 数字贴在没有三角的那一侧，按字高（capHeight）做光学居中
        CGFloat centerX = forward ? S * 0.365 : S * 0.635;
        CGFloat baselineY = S * 0.5 + font.capHeight / 2.0;
        [text drawAtPoint:CGPointMake(centerX - textSize.width / 2.0, baselineY - font.ascender)
           withAttributes:attributes];
    }];
}

- (void)applyIconNamed:(NSString *)name toButton:(UIButton *)button {
    UIImage *icon = [UIImage imageNamed:name];
    if (!icon || !button) { return; }
    UIButtonConfiguration *config = button.configuration;
    if (!config) { return; }
    config.image = [icon imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    config.imagePlacement = NSDirectionalRectEdgeTop;
    config.imagePadding = 3;
    config.titleAlignment = UIButtonConfigurationTitleAlignmentCenter;
    button.configuration = config;
}

- (void)applySpeedIcon {
    [self applyIconNamed:@"VPSpeedIcon" toButton:self.speedButton];
}

- (void)applyFitIcon {
    [self applyIconNamed:@"VPFitIcon" toButton:self.fitButton];
}

- (void)applyLoopIcon {
    [self applyIconNamed:@"VPLoopIcon" toButton:self.loopButton];
}

- (void)applyOrientationIcon {
    [self applyIconNamed:@"VPOrientationIcon" toButton:self.orientationButton];
}

- (UIButton *)utilityButtonSymbol:(NSString * _Nullable)symbol title:(NSString *)title subtitle:(NSString *)subtitle {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [self updateUtilityButton:button symbol:symbol title:title subtitle:subtitle active:NO];
    return button;
}

- (void)updateUtilityButton:(UIButton *)button symbol:(NSString * _Nullable)symbol title:(NSString *)title subtitle:(NSString *)subtitle active:(BOOL)active {
    UIButtonConfiguration *config = [UIButtonConfiguration plainButtonConfiguration];
    config.imagePlacement = NSDirectionalRectEdgeTop;
    config.imagePadding = 3;
    config.titleAlignment = UIButtonConfigurationTitleAlignmentCenter;
    UIColor *tint = active ? [VPTheme accent] : [UIColor colorWithWhite:1 alpha:0.92];
    config.baseForegroundColor = tint;
    config.contentInsets = NSDirectionalEdgeInsetsMake(4, 0, 4, 0);

    NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
    paragraph.alignment = NSTextAlignmentCenter;
    if (subtitle.length > 0) {
        config.attributedTitle = [[NSAttributedString alloc] initWithString:title
                                                                 attributes:@{NSFontAttributeName: [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightBold],
                                                                              NSForegroundColorAttributeName: tint,
                                                                              NSParagraphStyleAttributeName: paragraph}];
        config.attributedSubtitle = [[NSAttributedString alloc] initWithString:subtitle
                                                                    attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:11 weight:UIFontWeightMedium],
                                                                                 NSForegroundColorAttributeName: (active ? tint : [VPTheme secondaryLabel]),
                                                                                 NSParagraphStyleAttributeName: paragraph}];
        config.image = nil;
        config.imagePadding = 0;
    } else {
        if (symbol.length > 0) {
            config.image = [UIImage systemImageNamed:symbol];
            config.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIFontWeightSemibold];
        } else {
            config.image = nil;
        }
        config.attributedTitle = [[NSAttributedString alloc] initWithString:title
                                                                 attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:11 weight:UIFontWeightMedium],
                                                                              NSForegroundColorAttributeName: (active ? tint : [VPTheme secondaryLabel]),
                                                                              NSParagraphStyleAttributeName: paragraph}];
    }
    button.configuration = config;
}

#pragma mark - 手势

- (void)addGestures {
    UITapGestureRecognizer *single = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleSingleTap:)];

    UITapGestureRecognizer *doubleTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleDoubleTap:)];
    doubleTap.numberOfTapsRequired = 2;
    [single requireGestureRecognizerToFail:doubleTap];

    UILongPressGestureRecognizer *longPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleLongPress:)];
    longPress.minimumPressDuration = 0.38;

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
    pan.maximumNumberOfTouches = 1;

    [self.gestureLayer addGestureRecognizer:single];
    [self.gestureLayer addGestureRecognizer:doubleTap];
    [self.gestureLayer addGestureRecognizer:longPress];
    [self.gestureLayer addGestureRecognizer:pan];
}

- (void)handleSingleTap:(UITapGestureRecognizer *)gesture {
    if (self.locked) {
        [self flashIcon:@"lock.fill" text:@"已锁定 · 点左上角解锁"];
        return;
    }
    [self toggleControls];
}

- (void)handleDoubleTap:(UITapGestureRecognizer *)gesture {
    if (self.locked) { return; }
    NSNumber *doubleTapSetting = [[NSUserDefaults standardUserDefaults] objectForKey:@"vp.doubleTapEnabled"];
    if (doubleTapSetting && !doubleTapSetting.boolValue) { return; }
    CGPoint point = [gesture locationInView:self.gestureLayer];
    double delta = point.x < CGRectGetMidX(self.gestureLayer.bounds) ? -kVPSeekStep : kVPSeekStep;
    VPLogLine(@"PlayerUI", @"双击跳转 %.0f 秒", delta);
    [self.engine skip:delta];
    [self flashIcon:(delta < 0 ? @"gobackward" : @"goforward")
               text:(delta < 0 ? @"−5 秒" : @"+5 秒")];
    [self showControlsTemporarily];
}

- (void)handleLongPress:(UILongPressGestureRecognizer *)gesture {
    if (self.locked) { return; }
    NSNumber *longPressSetting = [[NSUserDefaults standardUserDefaults] objectForKey:@"vp.longPressEnabled"];
    if (longPressSetting && !longPressSetting.boolValue) { return; }
    if (gesture.state == UIGestureRecognizerStateBegan) {
        [self.engine setSpeed:2.0f];
        [self flashImageNamed:@"VPSpeedIcon" text:@"2× 倍速"];
    } else if (gesture.state == UIGestureRecognizerStateEnded ||
               gesture.state == UIGestureRecognizerStateCancelled) {
        [self.engine setSpeed:[self savedSpeed]];
        [self hideHUDAnimated];
        [self refreshUtilityButtons];
    }
}

- (void)handlePan:(UIPanGestureRecognizer *)gesture {
    if (self.locked) { return; }
    CGPoint translation = [gesture translationInView:self.gestureLayer];
    CGSize size = self.gestureLayer.bounds.size;

    if (gesture.state == UIGestureRecognizerStateBegan) {
        self.dragAxis = VPDragAxisNone;
        self.dragStartTime = self.engine.currentTime;
        self.dragRejected = NO;
    }

    if (gesture.state == UIGestureRecognizerStateChanged) {
        if (self.dragAxis == VPDragAxisNone) {
            if (hypot(translation.x, translation.y) < 12) { return; }
            // 只认横向拖动；上下滑不再做任何事，直接放弃这次手势
            if (fabs(translation.x) <= fabs(translation.y)) {
                self.dragRejected = YES;
                return;
            }
            self.dragAxis = VPDragAxisHorizontal;
            [self cancelHide];
        }
        if (self.dragRejected) { return; }
        if (self.dragAxis == VPDragAxisHorizontal) {
            double duration = self.engine.duration > 0 ? self.engine.duration : self.item.duration;
            if (duration <= 0) { return; }
            double range = MIN(MAX(duration, 60), 480);
            double delta = (translation.x / MAX(size.width, 1)) * range * kVPSeekDragSensitivity;
            double target = MIN(MAX(0, self.dragStartTime + delta), duration);
            self.dragTargetTime = target;
            [self showHUDIcon:@"arrow.left.and.right"
                         text:[NSString stringWithFormat:@"%@  %@", VPElapsedClock(target), VPSignedClock(delta)]];
            [self.preview requestPreviewAtTime:target completion:^(UIImage *image) {
                [self.scrubBar updatePreviewImage:image timeText:VPElapsedClock(target)];
            }];
            [self.scrubBar setProgress:(target / duration)];
        }
    }

    if (gesture.state == UIGestureRecognizerStateEnded ||
        gesture.state == UIGestureRecognizerStateCancelled) {
        if (self.dragAxis == VPDragAxisHorizontal) {
            [self.engine seekTo:self.dragTargetTime];
        }
        self.dragAxis = VPDragAxisNone;
        [self scheduleHUDHideAfter:0.5];
        [self showControlsTemporarily];
    }
}

- (void)handleScrubToRatio:(double)ratio began:(BOOL)began {
    [self.preview noteUserInteraction];
    double duration = self.engine.duration > 0 ? self.engine.duration : self.item.duration;
    if (duration <= 0) { return; }
    double target = MIN(MAX(ratio * duration, 0), duration);
    self.dragTargetTime = target;
    self.dragAxis = VPDragAxisHorizontal;
    [self cancelHide];
    // 底部时间码始终由实际播放时间刷新，这里只更新气泡和预览的目标时间。
    [self.scrubBar updatePreviewTimeText:VPElapsedClock(target)];
    if (began) { [self.scrubBar updatePreviewImage:nil timeText:VPElapsedClock(target)]; }
    __weak typeof(self) weakSelf = self;
    [self.preview requestPreviewAtTime:target completion:^(UIImage *image) {
        [weakSelf.scrubBar updatePreviewImage:image timeText:VPElapsedClock(target)];
    }];
}

- (void)handleScrubCommit:(double)ratio {
    double duration = self.engine.duration > 0 ? self.engine.duration : self.item.duration;
    self.dragAxis = VPDragAxisNone;
    if (duration <= 0) { return; }
    double target = MIN(MAX(ratio * duration, 0), duration);
    [self.engine seekTo:target];
    [self showControlsTemporarily];
}

#pragma mark - 播放控制动作

- (void)closeTapped {
    if (self.pendingCloseAfterOrientation) { return; }
    VPLogLine(@"PlayerUI", @"点关闭");

    // 横屏退出时先把方向复位为竖屏。否则播放页被移除后，
    // 下面的视频库会留在一个横向窗口里，出现整体被旋转 90° 的错位。
    if (UIInterfaceOrientationIsLandscape([self currentInterfaceOrientation])) {
        self.pendingCloseAfterOrientation = YES;
        self.orientationMask = UIInterfaceOrientationMaskPortrait;
        [self setNeedsUpdateOfSupportedInterfaceOrientations];

        UIWindowScene *scene = [self activeWindowScene];
        if (!scene) {
            // 没有可用的窗口场景时不会再有旋转回调，直接退出。
            [self dismissForPendingCloseIfNeeded];
            return;
        }

        UIWindowSceneGeometryPreferencesIOS *preferences =
            [[UIWindowSceneGeometryPreferencesIOS alloc] initWithInterfaceOrientations:UIInterfaceOrientationMaskPortrait];
        __weak typeof(self) weakSelf = self;
        [scene requestGeometryUpdateWithPreferences:preferences errorHandler:^(NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                VPLogLine(@"PlayerUI", @"退出前转竖屏失败：%@", error.localizedDescription ?: @"未知错误");
                [weakSelf dismissForPendingCloseIfNeeded];
            });
        }];
        // 不设固定延时兜底：旋转完成后由 viewWillTransitionToSize 的 completion 统一 dismiss，
        // 固定 0.8 秒可能在旋转动画结束前就把页面移除，反而留下横屏错位。
        return;
    }

    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)dismissForPendingCloseIfNeeded {
    if (!self.pendingCloseAfterOrientation) { return; }
    self.pendingCloseAfterOrientation = NO;
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)lockTapped {
    self.locked = !self.locked;
    VPLogLine(@"PlayerUI", @"锁定 = %@", self.locked ? @"是" : @"否");
    if (self.locked) {
        self.controlsVisible = NO;
        [self cancelHide];
    } else {
        self.controlsVisible = YES;
    }
    [self applyChromeVisibilityAnimated:YES];
    if (self.locked) {
        [self flashIcon:@"lock.fill" text:@"已锁定，误触不会暂停"];
    } else {
        [self showControlsTemporarily];
    }
}

- (void)castTapped {
    // VLC 的输出走 drawable，系统 AirPlay 只能带走音频，不能把 VLC 画面投到电视。
    // 先明确告知，避免用户以为选了设备却没画面。
    if (![self.engine isKindOfClass:[VPAVPlayerEngine class]]) {
        UIAlertController *alert = [UIAlertController
            alertControllerWithTitle:@"当前格式不支持 AirPlay 视频投屏"
                             message:@"MP4/MOV 可以直接投屏；MKV/AVI 等 VLC 解码格式，请在控制中心使用「屏幕镜像」。"
                      preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"知道了"
                                                  style:UIAlertActionStyleDefault
                                                handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }

    VPCastViewController *cast = [[VPCastViewController alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:cast];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    nav.navigationBar.prefersLargeTitles = NO;
    UISheetPresentationController *sheet = nav.sheetPresentationController;
    // 内容只有一张设备卡片，用内容高度而不是固定半屏，避免下面留一大片空白。
    UISheetPresentationControllerDetent *castDetent =
        [UISheetPresentationControllerDetent customDetentWithIdentifier:@"VPCastSheet"
            resolver:^CGFloat(id<UISheetPresentationControllerDetentResolutionContext> context) {
                return 170.0;
            }];
    sheet.detents = @[castDetent];
    sheet.prefersGrabberVisible = YES;
    sheet.preferredCornerRadius = 20;
    [self presentViewController:nav animated:YES completion:nil];
    [self showControlsTemporarily];
}

- (void)playTapped {
    VPLogLine(@"PlayerUI", @"点播放/暂停，当前状态 %ld", (long)self.engine.status);
    [self.preview noteUserInteraction];
    [self.engine togglePlay];
    [self showControlsTemporarily];
}

- (void)back5Tapped {
    [self.engine skip:-kVPSeekStep];
    [self flashIcon:@"gobackward" text:@"−5 秒"];
    [self showControlsTemporarily];
}

- (void)forward5Tapped {
    [self.engine skip:kVPSeekStep];
    [self flashIcon:@"goforward" text:@"+5 秒"];
    [self showControlsTemporarily];
}

- (void)replayTapped {
    [self.engine replay];
    [self refreshAllControls];
    [self scheduleHide];
}

- (void)nextTapped {
    [self playNextItem];
}

- (void)retryTapped {
    [self.engine retry];
    self.failedOverlay.hidden = YES;
    [self updateLoadingIndicator];
}

- (void)speedTapped {
    [self.engine cycleSpeed];
    VPLogLine(@"PlayerUI", @"倍速 = %.2fx", self.engine.speed);
    [[NSUserDefaults standardUserDefaults] setDouble:self.engine.speed forKey:@"vp.speed"];
    [self refreshUtilityButtons];
    [self flashImageNamed:@"VPSpeedIcon" text:[self speedText]];
    [self showControlsTemporarily];
}

- (void)fitTapped {
    VPFitMode next;
    switch (self.engine.fitMode) {
        case VPFitModeAuto: next = VPFitModeFit; break;
        case VPFitModeFit: next = VPFitModeFill; break;
        default: next = VPFitModeAuto; break;
    }
    self.engine.fitMode = next;
    [[NSUserDefaults standardUserDefaults] setInteger:next forKey:@"vp.fitMode"];
    [self refreshUtilityButtons];
    [self flashImageNamed:@"VPFitIcon" text:[self fitText]];
    [self showControlsTemporarily];
}

- (void)loopTapped {
    self.loopMode = (VPLoopMode)((self.loopMode + 1) % 3);
    [[NSUserDefaults standardUserDefaults] setInteger:self.loopMode forKey:@"vp.loopMode"];
    [self refreshUtilityButtons];
    [self flashImageNamed:@"VPLoopIcon" text:[self loopText]];
    [self showControlsTemporarily];
}

#pragma mark - 横竖屏

- (UIWindowScene *)activeWindowScene {
    UIWindowScene *scene = self.view.window.windowScene;
    if (scene) { return scene; }

    // 旧式 AppDelegate 生命周期下 view.window.windowScene 可能为空，
    // 从 connectedScenes 里取当前前台场景，避免横屏按钮直接失效。
    UIWindowScene *fallback = nil;
    for (UIScene *candidate in [UIApplication sharedApplication].connectedScenes) {
        if (![candidate isKindOfClass:[UIWindowScene class]]) { continue; }
        if (!fallback) { fallback = (UIWindowScene *)candidate; }
        if (candidate.activationState == UISceneActivationStateForegroundActive) {
            return (UIWindowScene *)candidate;
        }
    }
    return fallback;
}

- (UIInterfaceOrientation)currentInterfaceOrientation {
    UIWindowScene *scene = [self activeWindowScene];
    if (scene && scene.interfaceOrientation != UIInterfaceOrientationUnknown) {
        return scene.interfaceOrientation;
    }
    CGSize size = self.view.bounds.size;
    return size.width > size.height ? UIInterfaceOrientationLandscapeLeft : UIInterfaceOrientationPortrait;
}

- (void)updateOrientationButtonForLandscape:(BOOL)landscape {
    if (!self.orientationButton) { return; }
    [self updateUtilityButton:self.orientationButton
                       symbol:nil
                        title:(landscape ? @"竖屏" : @"横屏")
                     subtitle:nil
                       active:NO];
    [self applyOrientationIcon];
}

- (void)updateOrientationButton {
    [self updateOrientationButtonForLandscape:UIInterfaceOrientationIsLandscape([self currentInterfaceOrientation])];
}

- (void)orientationTapped {
    UIInterfaceOrientation current = [self currentInterfaceOrientation];
    BOOL toLandscape = UIInterfaceOrientationIsPortrait(current);
    UIInterfaceOrientationMask target = toLandscape ? UIInterfaceOrientationMaskLandscape : UIInterfaceOrientationMaskPortrait;
    [self applyOrientationMask:target];
}

- (void)applyOrientationMask:(UIInterfaceOrientationMask)mask {
    self.orientationMask = mask;
    [self setNeedsUpdateOfSupportedInterfaceOrientations];

    UIWindowScene *scene = [self activeWindowScene];
    __weak typeof(self) weakSelf = self;

    if (scene) {
        UIWindowSceneGeometryPreferencesIOS *preferences =
            [[UIWindowSceneGeometryPreferencesIOS alloc] initWithInterfaceOrientations:mask];
        [scene requestGeometryUpdateWithPreferences:preferences errorHandler:^(NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                VPLogLine(@"PlayerUI", @"横竖屏切换失败：%@", error.localizedDescription ?: @"未知错误");
                weakSelf.orientationMask = UIInterfaceOrientationMaskAllButUpsideDown;
                [weakSelf setNeedsUpdateOfSupportedInterfaceOrientations];
                [weakSelf updateOrientationButton];
                [weakSelf flashIcon:@"exclamationmark.triangle" text:@"切换失败"];
            });
        }];
    } else {
        // 兼容旧式窗口生命周期：没有 window scene 时用 UIKit 旧入口刷新方向。
        // iOS 16 已不支持 setValue:forKey:@"orientation"，这里只走公开的旧入口。
        VPLogLine(@"PlayerUI", @"没有 window scene，使用旧式方向刷新");
        dispatch_async(dispatch_get_main_queue(), ^{
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
            [UIViewController attemptRotationToDeviceOrientation];
#pragma clang diagnostic pop
            [weakSelf setNeedsUpdateOfSupportedInterfaceOrientations];
            [weakSelf updateOrientationButton];
        });
    }

    // 先按目标方向更新按钮，旋转完成后 viewWillTransition 会再按实际方向校正。
    [self updateOrientationButtonForLandscape:(mask & UIInterfaceOrientationMaskLandscape) != 0];
    [self showControlsTemporarily];
}

#pragma mark - 顺序播放

- (BOOL)playNextItemAllowingWrap:(BOOL)allowWrap {
    if (self.items.count <= 1) { return NO; }
    NSInteger next = self.index + 1;
    if (next >= (NSInteger)self.items.count) {
        if (!allowWrap) { return NO; }
        next = 0;
    }
    self.index = next;
    [self reloadCurrentItem];
    return YES;
}

- (void)playNextItem {
    // 手动点「下一个」和「顺序」循环允许从最后一个绕回第一个。
    [self playNextItemAllowingWrap:YES];
}

#pragma mark - 引擎装载

- (VPPlayerEngine *)makeEngineForItem:(VPVideoItem *)item useAVPlayer:(BOOL)useAV {
    VPLogLine(@"Player", @"引擎=%@", useAV ? @"AVPlayer" : @"VLC");
    VPPlayerEngine *engine = useAV ? [[VPAVPlayerEngine alloc] initWithURL:item.url]
                                   : [[VPPlayerEngine alloc] initWithURL:item.url];
    double savedSpeed = [[NSUserDefaults standardUserDefaults] doubleForKey:@"vp.speed"];
    if (savedSpeed >= 0.5 && savedSpeed <= 2.0) {
        engine.speed = (float)savedSpeed;
    }
    NSInteger fit = [[NSUserDefaults standardUserDefaults] integerForKey:@"vp.fitMode"];
    engine.fitMode = (VPFitMode)fit;

    __weak typeof(self) weakSelf = self;
    engine.onStatusChange = ^{ [weakSelf engineStatusChanged]; };
    engine.onTimeChange = ^{ [weakSelf engineTimeChanged]; };
    engine.onEnd = ^{ [weakSelf engineDidEnd]; };
    return engine;
}

/// 引擎预检要在后台读轨道，避免主线程同步等 AVURLAsset。
/// autoStart=YES 用于切换视频；首次进入播放页则由 viewDidAppear 决定何时开始。
- (void)prepareEngineForItem:(VPVideoItem *)item autoStart:(BOOL)autoStart {
    self.engineLoadGeneration += 1;
    NSInteger generation = self.engineLoadGeneration;
    self.engine = nil;
    self.startedEngine = nil;
    if (autoStart) { self.engineStartRequested = YES; }

    [self.loadingTimer invalidate];
    self.loadingTimer = nil;
    __weak typeof(self) weakSelf = self;
    self.loadingTimer = [NSTimer scheduledTimerWithTimeInterval:2.0 repeats:NO block:^(NSTimer *timer) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || self.engine || self.engineLoadGeneration != generation) { return; }
        [self.spinner startAnimating];
    }];

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        BOOL useAV = [VPAVPlayerEngine canPlayURL:item.url];
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            if (!self || self.engineLoadGeneration != generation) { return; }
            if (![self.item.url.path isEqualToString:item.url.path]) { return; }
            self.engine = [self makeEngineForItem:item useAVPlayer:useAV];
            [self refreshAllControls];
            [self startEngineIfReady];
        });
    });
}

- (void)startEngineIfReady {
    if (!self.engine || !self.engineStartRequested || !self.viewHasAppeared) { return; }
    if (self.startedEngine == self.engine) { return; }
    self.engineStartRequested = NO;
    [self startEnginePlayback];
}

- (void)reloadCurrentItem {
    [self.engine stop];
    [self.engine detachView];
    self.engine = nil;
    [self.surface.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];

    self.item = self.items[self.index];
    self.didPrefetchFrames = NO;
    self.didStartPlayback = YES;
    self.titleLabel.text = self.item.name;

    [self.preview shutdown];
    self.preview = [[VPPreviewGenerator alloc] initWithURL:self.item.url];
    self.scrubBar.videoAspectRatio = self.preview.aspectRatio;
    [self loadPreviewPlaceholder];
    [self syncPreviewGeometry];
    self.endedOverlay.hidden = YES;
    self.failedOverlay.hidden = YES;
    [self prepareEngineForItem:self.item autoStart:YES];
    [self showControlsTemporarily];
}

- (void)startEnginePlayback {
    if (!self.engine || self.startedEngine == self.engine) { return; }
    self.startedEngine = self.engine;
    [self.engine attachView:self.surface];
    self.didPrefetchFrames = NO;
    self.titleLabel.text = self.item.name;
    [self.engine start];
    [self updateLoadingIndicator];
}

#pragma mark - 引擎回调

- (void)engineStatusChanged {
    [self syncPreviewGeometry];
    VPLogSetContext([NSString stringWithFormat:@"播放 %@ %.0f/%.0f 秒",
                     self.item.name, self.engine.currentTime, self.engine.duration]);
    VPPlayerStatus status = self.engine.status;
    self.endedOverlay.hidden = !(status == VPPlayerStatusEnded && self.loopMode == VPLoopModeOff);
    self.failedOverlay.hidden = (status != VPPlayerStatusFailed);
    [self updateLoadingIndicator];
    [self refreshPlayButton];
    [self refreshUtilityButtons];

    if (status == VPPlayerStatusPlaying && !self.didPrefetchFrames) {
        self.didPrefetchFrames = YES;
        [self.preview prefetchFramesForDuration:self.engine.duration fromTime:self.engine.currentTime];
    }

    if (status == VPPlayerStatusPlaying) {
        [self scheduleHide];
    } else if (status == VPPlayerStatusPaused || status == VPPlayerStatusEnded || status == VPPlayerStatusFailed) {
        [self cancelHide];
        [self showControlsTemporarily];
    }
}

/// 视频尺寸和时长可能要到真正解码后才知道（MKV 之类 AVFoundation 读不出来），
/// 拿到后同步给预览：竖屏视频显示竖屏小窗，VLC 取帧也需要时长算位置。
- (void)loadPreviewPlaceholder {
    __weak typeof(self) weakSelf = self;
    VPVideoItem *item = self.item;
    [[VPLibrary shared] thumbnailForItem:item completion:^(UIImage *image) {
        if (image && weakSelf.item == item) { weakSelf.scrubBar.placeholderImage = image; }
    }];
}

- (void)syncPreviewGeometry {
    CGSize size = self.engine.videoSize;
    if (size.width > 1 && size.height > 1) {
        CGFloat ratio = size.width / size.height;
        if (fabs(self.scrubBar.videoAspectRatio - ratio) > 0.01) {
            self.scrubBar.videoAspectRatio = ratio;
        }
    }
    double duration = self.engine.duration;
    if (duration > 0 && fabs(self.preview.duration - duration) > 0.5) {
        self.preview.duration = duration;
    }
}

- (void)updateTimeLabelsForCurrentTime:(double)current duration:(double)duration {
    BOOL atEnd = duration > 0 && current >= duration - 0.0001;
    if (duration > 0) {
        current = MIN(MAX(current, 0), duration);
    } else {
        current = MAX(current, 0);
    }
    self.elapsedLabel.text = atEnd ? VPClock(duration) : VPElapsedClock(current);
    self.remainingLabel.text = VPRemainingClock(current, duration);
}

- (void)engineTimeChanged {
    double duration = self.engine.duration > 0 ? self.engine.duration : self.item.duration;
    double current = self.engine.currentTime;

    // 时间码永远跟实际播放时间走；拖动时也只让气泡/预览显示目标时间，
    // 不用目标时间去改底部两个标签。
    [self updateTimeLabelsForCurrentTime:current duration:duration];

    // 进度条本身在拖动时归手指控制，避免计时器把它拉回当前播放位置。
    if (self.dragAxis != VPDragAxisHorizontal) {
        self.scrubBar.progress = duration > 0 ? MIN(MAX(current / duration, 0), 1) : 0;
        self.scrubBar.scrubEnabled = duration > 0;
    }
}

- (void)engineDidEnd {
    switch (self.loopMode) {
        case VPLoopModeOne:
            [self.engine replay];
            break;
        case VPLoopModeAll:
            if (self.items.count > 1) { [self playNextItem]; } else { [self.engine replay]; }
            break;
        case VPLoopModeOff:
        default: {
            BOOL autoNext = YES;
            NSNumber *saved = [[NSUserDefaults standardUserDefaults] objectForKey:@"vp.autoNext"];
            if (saved) { autoNext = saved.boolValue; }
            BOOL didAdvance = autoNext ? [self playNextItemAllowingWrap:NO] : NO;
            if (!didAdvance) {
                double duration = self.engine.duration > 0 ? self.engine.duration : self.item.duration;
                [self updateTimeLabelsForCurrentTime:duration duration:duration];
                self.scrubBar.progress = 1;
                self.endedOverlay.hidden = NO;
                [self showControlsTemporarily];
            }
            break;
        }
    }
}

#pragma mark - 界面刷新

- (void)refreshAllControls {
    [self refreshPlayButton];
    [self refreshUtilityButtons];
    [self updateLoadingIndicator];
    self.elapsedLabel.text = @"0:00";
    self.remainingLabel.text = VPRemainingClock(0, self.item.duration);
    self.scrubBar.progress = 0;
    self.scrubBar.scrubEnabled = self.engine.duration > 0;
    self.endedOverlay.hidden = YES;
    self.failedOverlay.hidden = YES;
    self.titleLabel.text = self.item.name;
}

- (void)refreshPlayButton {
    NSString *symbol;
    switch (self.engine.status) {
        case VPPlayerStatusEnded:
            symbol = @"arrow.counterclockwise";
            break;
        case VPPlayerStatusPaused:
        case VPPlayerStatusFailed:
            symbol = @"play.fill";
            break;
        case VPPlayerStatusPlaying:
        case VPPlayerStatusOpening:
            // 只认我们自己的状态。isPlaying 是 VLC 的异步属性，
            // 刚点下去还没翻过来，图标会慢半拍甚至显示反。
            symbol = @"pause.fill";
            break;
        default:
            symbol = @"play.fill";
            break;
    }
    [self.playButton setImage:[UIImage systemImageNamed:symbol] forState:UIControlStateNormal];
}

- (void)refreshUtilityButtons {
    if (!self.engine) { return; }
    [self updateUtilityButton:self.speedButton symbol:nil title:[self speedText] subtitle:nil active:(fabs(self.engine.speed - 1.0) > 0.01)];
    [self applySpeedIcon];
    [self updateUtilityButton:self.fitButton symbol:nil title:[self fitText] subtitle:nil active:(self.engine.fitMode != VPFitModeAuto)];
    [self applyFitIcon];
    [self updateUtilityButton:self.loopButton
                       symbol:nil
                        title:[self loopText]
                     subtitle:nil
                       active:(self.loopMode != VPLoopModeOff)];
    [self applyLoopIcon];
}

- (NSString *)speedText {
    float speed = self.engine.speed;
    if (fabs(speed - 1.0) < 0.01) { return @"1×"; }
    if (fabs(speed - roundf(speed)) < 0.01) {
        return [NSString stringWithFormat:@"%.0f×", speed];
    }
    return [NSString stringWithFormat:@"%.2f×", speed];
}

- (NSString *)fitText {
    switch (self.engine.fitMode) {
        case VPFitModeFit: return @"适应";
        case VPFitModeFill: return @"填充";
        default: return @"自动";
    }
}

- (NSString *)loopText {
    switch (self.loopMode) {
        case VPLoopModeOne: return @"单个";
        case VPLoopModeAll: return @"顺序";
        default: return @"关闭";
    }
}

- (double)savedSpeed {
    double speed = [[NSUserDefaults standardUserDefaults] doubleForKey:@"vp.speed"];
    if (speed < 0.5 || speed > 2.0) { return 1.0; }
    return speed;
}

#pragma mark - 控件显隐

- (void)toggleControls {
    self.controlsVisible = !self.controlsVisible;
    [self applyChromeVisibilityAnimated:YES];
    if (self.controlsVisible) {
        [self scheduleHide];
    } else {
        [self cancelHide];
    }
}

- (void)showControlsTemporarily {
    self.controlsVisible = YES;
    [self applyChromeVisibilityAnimated:YES];
    [self scheduleHide];
}

- (void)applyChromeVisibilityAnimated:(BOOL)animated {
    BOOL visible = self.controlsVisible && !self.locked;
    CGFloat alpha = visible ? 1.0 : 0.0;
    void (^changes)(void) = ^{
        self.chrome.alpha = alpha;
        self.topScrimView.alpha = alpha;
        self.bottomScrimView.alpha = alpha;
    };
    if (animated) {
        [UIView animateWithDuration:0.2 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:changes completion:nil];
    } else {
        changes();
    }
    self.chrome.userInteractionEnabled = visible;
    self.unlockButton.hidden = !self.locked;
    [self.view bringSubviewToFront:self.unlockButton];
}

- (void)scheduleHide {
    [self cancelHide];
    if (!self.engine.isPlaying || self.locked) { return; }
    __weak typeof(self) weakSelf = self;
    self.hideTimer = [NSTimer scheduledTimerWithTimeInterval:4.0 repeats:NO block:^(NSTimer *timer) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || !self.engine.isPlaying || self.locked) { return; }
        self.controlsVisible = NO;
        [self applyChromeVisibilityAnimated:YES];
    }];
}

- (void)cancelHide {
    [self.hideTimer invalidate];
    self.hideTimer = nil;
}

#pragma mark - HUD

- (void)showHUDImage:(UIImage * _Nullable)image text:(NSString *)text {
    [self.hud showImage:image text:text];
    [self.hudTimer invalidate];
    self.hudTimer = nil;
    if (self.hud.alpha < 0.99) {
        [UIView animateWithDuration:0.12 animations:^{ self.hud.alpha = 1.0; }];
    }
}

- (void)showHUDIcon:(NSString *)symbol text:(NSString *)text {
    [self showHUDImage:[UIImage systemImageNamed:symbol] text:text];
}

- (void)flashIcon:(NSString *)symbol text:(NSString *)text {
    [self showHUDIcon:symbol text:text];
    [self scheduleHUDHideAfter:1.2];
}

- (void)flashImageNamed:(NSString *)name text:(NSString *)text {
    UIImage *image = [UIImage imageNamed:name];
    if (!image) {
        // 资源缺失时按用途退回系统符号，避免 HUD 只剩文字或显示错图标。
        NSString *fallback = @"rectangle.arrowtriangle.2.inward";
        if ([name isEqualToString:@"VPSpeedIcon"]) {
            fallback = @"speedometer";
        } else if ([name isEqualToString:@"VPLoopIcon"]) {
            fallback = @"repeat";
        }
        [self flashIcon:fallback text:text];
        return;
    }
    [self showHUDImage:image text:text];
    [self scheduleHUDHideAfter:1.2];
}

- (void)scheduleHUDHideAfter:(NSTimeInterval)delay {
    [self.hudTimer invalidate];
    __weak typeof(self) weakSelf = self;
    self.hudTimer = [NSTimer scheduledTimerWithTimeInterval:delay repeats:NO block:^(NSTimer *timer) {
        [weakSelf hideHUDAnimated];
    }];
}

- (void)hideHUDAnimated {
    [self.hudTimer invalidate];
    self.hudTimer = nil;
    [UIView animateWithDuration:0.2 animations:^{ self.hud.alpha = 0; }];
}

#pragma mark - 加载指示

- (void)updateLoadingIndicator {
    BOOL opening = (self.engine.status == VPPlayerStatusOpening);
    if (opening) {
        // HIG：只有等待超过 2 秒才需要转圈，瞬间打开的不要闪一下。
        if (!self.loadingTimer.isValid) {
            __weak typeof(self) weakSelf = self;
            self.loadingTimer = [NSTimer scheduledTimerWithTimeInterval:2.0 repeats:NO block:^(NSTimer *timer) {
                __strong typeof(weakSelf) self = weakSelf;
                if (self.engine.status == VPPlayerStatusOpening) {
                    [self.spinner startAnimating];
                }
            }];
        }
    } else {
        [self.loadingTimer invalidate];
        self.loadingTimer = nil;
        [self.spinner stopAnimating];
    }
}

#pragma mark - 通知

- (void)registerNotifications {
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center addObserver:self selector:@selector(appDidEnterBackground) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [center addObserver:self selector:@selector(appWillEnterForeground) name:UIApplicationWillEnterForegroundNotification object:nil];
    [center addObserver:self selector:@selector(audioRouteChanged:) name:AVAudioSessionRouteChangeNotification object:nil];
    [center addObserver:self selector:@selector(audioInterrupted:) name:AVAudioSessionInterruptionNotification object:nil];
}

- (void)appDidEnterBackground {
    [self.engine pauseForBackground];
    [self showControlsTemporarily];
}

- (void)appWillEnterForeground {
    [self reactivateAudioIfNeeded];
}

- (void)reactivateAudioIfNeeded {
    VPPlayerStatus status = self.engine.status;
    if (status == VPPlayerStatusPlaying || status == VPPlayerStatusPaused || status == VPPlayerStatusOpening) {
        [self.engine reactivateAudio];
    }
}

- (void)audioRouteChanged:(NSNotification *)note {
    NSNumber *reason = note.userInfo[AVAudioSessionRouteChangeReasonKey];
    if (reason.integerValue != AVAudioSessionRouteChangeReasonOldDeviceUnavailable) { return; }

    // 切到 AirPlay 时系统也会报「旧设备不可用」，但这不是拔耳机。
    // 如果当前输出已经是 AirPlay，继续播放，否则投屏一接上就会被这里暂停。
    BOOL isAirPlay = NO;
    for (AVAudioSessionPortDescription *output in [AVAudioSession sharedInstance].currentRoute.outputs) {
        if ([output.portType isEqualToString:AVAudioSessionPortAirPlay]) {
            isAirPlay = YES;
            break;
        }
    }
    if (isAirPlay) { return; }

    // 拔耳机立刻暂停，避免突然外放。
    [self.engine pauseForBackground];
    [self showControlsTemporarily];
}

- (void)audioInterrupted:(NSNotification *)note {
    NSNumber *type = note.userInfo[AVAudioSessionInterruptionTypeKey];
    if (type.integerValue == AVAudioSessionInterruptionTypeBegan) {
        [self.engine pauseForBackground];
        [self showControlsTemporarily];
    } else {
        [self reactivateAudioIfNeeded];
    }
}

@end
