#import "VPLibraryViewController.h"
#import "VPLibrary.h"
#import "VPTheme.h"
#import "VPPlayerViewController.h"
#import "VPSettingsViewController.h"
#import "VPPhotoImporter.h"
#import "VPLog.h"
#import "VPDetailViewController.h"
#import "VPDiagnosticsViewController.h"
#import "VPAlbumStore.h"
#import "VPAlbumCell.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "VPAppDelegate.h"

#pragma mark - 单元格

@interface VPVideoCell : UITableViewCell
@property (nonatomic, strong) UIImageView *thumbnail;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *detailLabel;
@property (nonatomic, strong) UIImageView *placeholderIcon;
- (void)configureWithItem:(VPVideoItem *)item;
@end

@implementation VPVideoCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.contentView.backgroundColor = [UIColor clearColor];
        self.selectionStyle = UITableViewCellSelectionStyleDefault;
        UIView *selected = [[UIView alloc] init];
        selected.backgroundColor = [UIColor colorWithWhite:1 alpha:0.06];
        self.selectedBackgroundView = selected;

        _thumbnail = [[UIImageView alloc] init];
        _thumbnail.translatesAutoresizingMaskIntoConstraints = NO;
        _thumbnail.contentMode = UIViewContentModeScaleAspectFill;
        _thumbnail.clipsToBounds = YES;
        _thumbnail.backgroundColor = [VPTheme cardRaised];
        _thumbnail.layer.cornerRadius = 8;
        _thumbnail.layer.cornerCurve = kCACornerCurveContinuous;
        _thumbnail.layer.borderWidth = 0.5;
        _thumbnail.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.10].CGColor;
        [self.contentView addSubview:_thumbnail];

        _placeholderIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"film"]];
        _placeholderIcon.translatesAutoresizingMaskIntoConstraints = NO;
        _placeholderIcon.tintColor = [UIColor colorWithWhite:1 alpha:0.30];
        _placeholderIcon.contentMode = UIViewContentModeScaleAspectFit;
        [_thumbnail addSubview:_placeholderIcon];

        _nameLabel = [[UILabel alloc] init];
        _nameLabel.translatesAutoresizingMaskIntoConstraints = NO;
        _nameLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
        _nameLabel.textColor = [UIColor whiteColor];
        _nameLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
        [self.contentView addSubview:_nameLabel];

        _detailLabel = [[UILabel alloc] init];
        _detailLabel.translatesAutoresizingMaskIntoConstraints = NO;
        _detailLabel.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightRegular];
        _detailLabel.textColor = [VPTheme secondaryLabel];
        [self.contentView addSubview:_detailLabel];

        [NSLayoutConstraint activateConstraints:@[
            [_thumbnail.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
            [_thumbnail.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
            [_thumbnail.widthAnchor constraintEqualToConstant:104],
            [_thumbnail.heightAnchor constraintEqualToConstant:59],

            [_placeholderIcon.centerXAnchor constraintEqualToAnchor:_thumbnail.centerXAnchor],
            [_placeholderIcon.centerYAnchor constraintEqualToAnchor:_thumbnail.centerYAnchor],
            [_placeholderIcon.widthAnchor constraintEqualToConstant:22],
            [_placeholderIcon.heightAnchor constraintEqualToConstant:22],

            [_nameLabel.leadingAnchor constraintEqualToAnchor:_thumbnail.trailingAnchor constant:14],
            [_nameLabel.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],
            [_nameLabel.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:16],

            [_detailLabel.leadingAnchor constraintEqualToAnchor:_nameLabel.leadingAnchor],
            [_detailLabel.trailingAnchor constraintEqualToAnchor:_nameLabel.trailingAnchor],
            [_detailLabel.topAnchor constraintEqualToAnchor:_nameLabel.bottomAnchor constant:3]
        ]];
    }
    return self;
}

- (void)configureWithItem:(VPVideoItem *)item {
    self.nameLabel.text = item.name;
    self.detailLabel.text = item.subtitleText;
    self.thumbnail.image = nil;
    self.placeholderIcon.hidden = NO;
    self.thumbnail.backgroundColor = [VPTheme cardRaised];

    __weak typeof(self) weakSelf = self;
    [[VPLibrary shared] thumbnailForItem:item completion:^(UIImage *image) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) { return; }
        if (image) {
            self.thumbnail.image = image;
            self.placeholderIcon.hidden = YES;
        }
    }];
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.thumbnail.image = nil;
    self.placeholderIcon.hidden = NO;
}

@end

#pragma mark - 视频库

typedef NS_ENUM(NSInteger, VPLibraryMode) {
    VPLibraryModeVideos = 0,
    VPLibraryModeAlbums
};

@interface VPLibraryViewController () <UITableViewDataSource, UITableViewDelegate, UIDocumentPickerDelegate>
@property (nonatomic) VPLibraryMode mode;
@property (nonatomic, strong) UIView *modeBar;
@property (nonatomic, strong) UISegmentedControl *modeControl;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIView *emptyView;
@property (nonatomic, strong) UIImageView *emptyIconView;
@property (nonatomic, strong) UILabel *emptyTitleLabel;
@property (nonatomic, strong) UILabel *emptyDetailLabel;
@property (nonatomic, strong) UIButton *emptyActionButton;
@property (nonatomic, strong) UIView *importOverlay;
@property (nonatomic, strong) UIView *importCard;
@property (nonatomic, strong) UILabel *importTitleLabel;
@property (nonatomic, strong) UILabel *importDetailLabel;
@property (nonatomic, strong) UIProgressView *importProgressView;
@property (nonatomic, strong) UIActivityIndicatorView *importSpinner;
@property (nonatomic, strong) UIButton *importCancelButton;
@property (nonatomic, strong) NSLayoutConstraint *importCancelHeight;
@property (nonatomic, strong) NSLayoutConstraint *importCancelSpacing;
@property (nonatomic, strong, nullable) VPPhotoImporter *photoImporter;
@property (nonatomic) BOOL importCancelling;
@property (nonatomic) NSInteger importLoadingToken;
@end

@implementation VPLibraryViewController

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return UIInterfaceOrientationMaskPortrait;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [VPTheme background];
    self.title = @"视频";

    [self configureNavigationBar];
    [self buildModeBar];
    [self buildTableView];
    [self buildEmptyView];
    [self buildImportOverlay];
    [self.view bringSubviewToFront:self.modeBar];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(libraryItemUpdated:)
                                                 name:@"VPLibraryItemUpdated"
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(albumsChanged:)
                                                 name:VPAlbumStoreDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(handleImportNotification:)
                                                 name:@"VPImportExternalFiles"
                                               object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    NSMutableArray<NSURL *> *pending = [VPAppDelegate pendingOpenURLs];
    if (pending.count > 0) {
        NSArray<NSURL *> *urls = [pending copy];
        [pending removeAllObjects];
        [self handleImportURLs:urls move:YES];
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    VPLogSetContext(@"视频库");
    [self.navigationController setNavigationBarHidden:NO animated:animated];
    [[VPLibrary shared] reload];
    [self.tableView reloadData];
    [self updateEmptyState];
    [self applyNavBarAppearance];
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

- (void)configureNavigationBar {
    UINavigationBarAppearance *appearance = [[UINavigationBarAppearance alloc] init];
    [appearance configureWithTransparentBackground];
    appearance.backgroundColor = [VPTheme background];
    appearance.titleTextAttributes = @{NSForegroundColorAttributeName: [UIColor whiteColor]};
    appearance.largeTitleTextAttributes = @{NSForegroundColorAttributeName: [UIColor whiteColor],
                                           NSFontAttributeName: [UIFont systemFontOfSize:34 weight:UIFontWeightBold]};
    appearance.shadowColor = [UIColor clearColor];
    self.navigationItem.scrollEdgeAppearance = appearance;
    self.navigationItem.standardAppearance = appearance;
    self.navigationController.navigationBar.tintColor = [VPTheme accent];
    self.navigationController.navigationBar.prefersLargeTitles = YES;
    self.navigationItem.leftBarButtonItem = nil;

    UIBarButtonItem *settings = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"gearshape"]
                                                                style:UIBarButtonItemStylePlain
                                                               target:self
                                                               action:@selector(openSettings)];
    UIBarButtonItem *add = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"plus"]
                                                           style:UIBarButtonItemStylePlain
                                                          target:nil
                                                          action:nil];
    add.menu = [self importMenu];
    UIBarButtonItem *sort = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"arrow.up.arrow.down"]
                                                             style:UIBarButtonItemStylePlain
                                                            target:self
                                                            action:@selector(sortTapped)];
    UIBarButtonItem *diagnostics = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"doc.text.magnifyingglass"]
                                                                    style:UIBarButtonItemStylePlain
                                                                   target:self
                                                                   action:@selector(diagnosticsTapped)];
    diagnostics.accessibilityLabel = @"诊断日志";
    // 数组顺序是从右往左排：诊断放在排序左边（临时入口，方便这阵子取日志）
    self.navigationItem.rightBarButtonItems = @[settings, add, sort, diagnostics];
}

- (void)applyNavBarAppearance {
    UINavigationBarAppearance *appearance = [[UINavigationBarAppearance alloc] init];
    [appearance configureWithTransparentBackground];
    appearance.backgroundColor = [VPTheme background];
    appearance.titleTextAttributes = @{NSForegroundColorAttributeName: [UIColor whiteColor]};
    appearance.largeTitleTextAttributes = @{NSForegroundColorAttributeName: [UIColor whiteColor]};
    appearance.shadowColor = [UIColor clearColor];
    self.navigationItem.scrollEdgeAppearance = appearance;
    self.navigationItem.standardAppearance = appearance;
}

- (void)buildModeBar {
    self.modeBar = [[UIView alloc] init];
    self.modeBar.translatesAutoresizingMaskIntoConstraints = NO;
    self.modeBar.backgroundColor = [VPTheme background];

    self.modeControl = [[UISegmentedControl alloc] initWithItems:@[@"全部视频", @"相册"]];
    self.modeControl.translatesAutoresizingMaskIntoConstraints = NO;
    self.modeControl.selectedSegmentIndex = VPLibraryModeVideos;
    self.modeControl.selectedSegmentTintColor = [VPTheme cardRaised];
    self.modeControl.backgroundColor = [VPTheme card];
    [self.modeControl setTitleTextAttributes:@{
        NSForegroundColorAttributeName: [VPTheme secondaryLabel],
        NSFontAttributeName: [UIFont systemFontOfSize:14 weight:UIFontWeightMedium]
    } forState:UIControlStateNormal];
    [self.modeControl setTitleTextAttributes:@{
        NSForegroundColorAttributeName: [UIColor whiteColor],
        NSFontAttributeName: [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold]
    } forState:UIControlStateSelected];
    [self.modeControl addTarget:self action:@selector(modeChanged:) forControlEvents:UIControlEventValueChanged];
    [self.modeBar addSubview:self.modeControl];

    UIView *rule = [[UIView alloc] init];
    rule.translatesAutoresizingMaskIntoConstraints = NO;
    rule.backgroundColor = [VPTheme separator];
    [self.modeBar addSubview:rule];
    [self.view addSubview:self.modeBar];

    [NSLayoutConstraint activateConstraints:@[
        [self.modeBar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.modeBar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.modeBar.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.modeBar.heightAnchor constraintEqualToConstant:52],

        [self.modeControl.leadingAnchor constraintEqualToAnchor:self.modeBar.leadingAnchor constant:16],
        [self.modeControl.trailingAnchor constraintEqualToAnchor:self.modeBar.trailingAnchor constant:-16],
        [self.modeControl.centerYAnchor constraintEqualToAnchor:self.modeBar.centerYAnchor],
        [self.modeControl.heightAnchor constraintEqualToConstant:32],

        [rule.leadingAnchor constraintEqualToAnchor:self.modeBar.leadingAnchor],
        [rule.trailingAnchor constraintEqualToAnchor:self.modeBar.trailingAnchor],
        [rule.bottomAnchor constraintEqualToAnchor:self.modeBar.bottomAnchor],
        [rule.heightAnchor constraintEqualToConstant:0.5]
    ]];
}

- (void)buildTableView {
    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    self.tableView.backgroundColor = [VPTheme background];
    self.tableView.separatorColor = [VPTheme separator];
    self.tableView.separatorInset = UIEdgeInsetsMake(0, 16, 0, 16);
    self.tableView.rowHeight = 91;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.contentInset = UIEdgeInsetsMake(0, 0, 24, 0);
    [self.tableView registerClass:[VPVideoCell class] forCellReuseIdentifier:@"video"];
    [self.tableView registerClass:[VPAlbumCell class] forCellReuseIdentifier:@"album"];
    [self.view addSubview:self.tableView];
    [NSLayoutConstraint activateConstraints:@[
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.topAnchor constraintEqualToAnchor:self.modeBar.bottomAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];
}

- (void)buildEmptyView {
    self.emptyView = [[UIView alloc] init];
    self.emptyView.translatesAutoresizingMaskIntoConstraints = NO;
    self.emptyView.hidden = YES;

    self.emptyIconView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"play.rectangle.on.rectangle"]];
    self.emptyIconView.translatesAutoresizingMaskIntoConstraints = NO;
    self.emptyIconView.tintColor = [UIColor colorWithWhite:1 alpha:0.28];
    self.emptyIconView.contentMode = UIViewContentModeScaleAspectFit;

    self.emptyTitleLabel = [[UILabel alloc] init];
    self.emptyTitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.emptyTitleLabel.font = [UIFont systemFontOfSize:20 weight:UIFontWeightSemibold];
    self.emptyTitleLabel.textColor = [UIColor whiteColor];
    self.emptyTitleLabel.textAlignment = NSTextAlignmentCenter;

    self.emptyDetailLabel = [[UILabel alloc] init];
    self.emptyDetailLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.emptyDetailLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    self.emptyDetailLabel.textColor = [VPTheme secondaryLabel];
    self.emptyDetailLabel.numberOfLines = 0;
    self.emptyDetailLabel.textAlignment = NSTextAlignmentCenter;

    self.emptyActionButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.emptyActionButton.translatesAutoresizingMaskIntoConstraints = NO;
    self.emptyActionButton.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    [self.emptyActionButton setTitleColor:[UIColor blackColor] forState:UIControlStateNormal];
    self.emptyActionButton.backgroundColor = [UIColor whiteColor];
    self.emptyActionButton.layer.cornerRadius = 22;
    self.emptyActionButton.contentEdgeInsets = UIEdgeInsetsMake(11, 26, 11, 26);
    [self.emptyActionButton addTarget:self action:@selector(emptyActionTapped) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[
        self.emptyIconView, self.emptyTitleLabel, self.emptyDetailLabel, self.emptyActionButton
    ]];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.spacing = 14;
    [stack setCustomSpacing:6 afterView:self.emptyIconView];
    [stack setCustomSpacing:22 afterView:self.emptyDetailLabel];
    [self.emptyView addSubview:stack];
    [self.view addSubview:self.emptyView];

    [NSLayoutConstraint activateConstraints:@[
        [self.emptyView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:32],
        [self.emptyView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-32],
        [self.emptyView.topAnchor constraintEqualToAnchor:self.modeBar.bottomAnchor],
        [self.emptyView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [self.emptyIconView.widthAnchor constraintEqualToConstant:64],
        [self.emptyIconView.heightAnchor constraintEqualToConstant:64],

        [stack.leadingAnchor constraintEqualToAnchor:self.emptyView.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:self.emptyView.trailingAnchor],
        [stack.centerYAnchor constraintEqualToAnchor:self.emptyView.centerYAnchor],
        [self.emptyActionButton.heightAnchor constraintGreaterThanOrEqualToConstant:44]
    ]];

    [self configureEmptyStateForVideos];
}

- (void)configureEmptyStateForVideos {
    self.emptyIconView.image = [UIImage systemImageNamed:@"play.rectangle.on.rectangle"];
    self.emptyTitleLabel.text = @"还没有视频";
    self.emptyDetailLabel.text = @"点右上角 + 从「相册」或「文件」导入。\n也可以把视频拖进「文件」App 里的「视频播放器」文件夹，\n或者用数据线在电脑上直接拷进来。";
    [self.emptyActionButton setTitle:@"导入视频" forState:UIControlStateNormal];
    self.emptyActionButton.menu = [self importMenu];
    self.emptyActionButton.showsMenuAsPrimaryAction = YES;
}

- (void)configureEmptyStateForAlbums {
    self.emptyIconView.image = [UIImage systemImageNamed:@"rectangle.stack.badge.plus"];
    self.emptyTitleLabel.text = @"还没有相册";
    self.emptyDetailLabel.text = @"点下方按钮新建一个相册。\n相册会保存在本机。";
    [self.emptyActionButton setTitle:@"新建相册" forState:UIControlStateNormal];
    self.emptyActionButton.menu = nil;
    self.emptyActionButton.showsMenuAsPrimaryAction = NO;
}

- (void)emptyActionTapped {
    if (self.mode == VPLibraryModeAlbums) {
        [self createAlbumTapped];
    }
}

- (void)buildImportOverlay {
    self.importOverlay = [[UIView alloc] init];
    self.importOverlay.translatesAutoresizingMaskIntoConstraints = NO;
    self.importOverlay.backgroundColor = [UIColor colorWithWhite:0 alpha:0.62];
    self.importOverlay.hidden = YES;

    self.importCard = [[UIView alloc] init];
    self.importCard.translatesAutoresizingMaskIntoConstraints = NO;
    self.importCard.backgroundColor = [VPTheme card];
    self.importCard.layer.cornerRadius = 18;
    self.importCard.layer.cornerCurve = kCACornerCurveContinuous;
    self.importCard.layer.borderWidth = 0.5;
    self.importCard.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.08].CGColor;

    self.importTitleLabel = [[UILabel alloc] init];
    self.importTitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.importTitleLabel.text = @"正在导入";
    self.importTitleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    self.importTitleLabel.textColor = [UIColor whiteColor];
    self.importTitleLabel.textAlignment = NSTextAlignmentCenter;

    self.importDetailLabel = [[UILabel alloc] init];
    self.importDetailLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.importDetailLabel.text = @"准备中…";
    self.importDetailLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    self.importDetailLabel.textColor = [VPTheme secondaryLabel];
    self.importDetailLabel.textAlignment = NSTextAlignmentCenter;
    self.importDetailLabel.numberOfLines = 2;
    self.importDetailLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;

    self.importProgressView = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    self.importProgressView.translatesAutoresizingMaskIntoConstraints = NO;
    self.importProgressView.progressTintColor = [VPTheme accent];
    self.importProgressView.trackTintColor = [UIColor colorWithWhite:1 alpha:0.16];
    self.importProgressView.layer.cornerRadius = 2;
    self.importProgressView.clipsToBounds = YES;

    self.importSpinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.importSpinner.translatesAutoresizingMaskIntoConstraints = NO;
    self.importSpinner.color = [VPTheme secondaryLabel];
    self.importSpinner.hidesWhenStopped = NO;
    self.importSpinner.hidden = YES;

    self.importCancelButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.importCancelButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.importCancelButton setTitle:@"取消" forState:UIControlStateNormal];
    self.importCancelButton.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    [self.importCancelButton setTitleColor:[VPTheme accent] forState:UIControlStateNormal];
    [self.importCancelButton setTitleColor:[VPTheme tertiaryLabel] forState:UIControlStateDisabled];
    [self.importCancelButton addTarget:self action:@selector(cancelImportTapped) forControlEvents:UIControlEventTouchUpInside];

    UIView *rule = [[UIView alloc] init];
    rule.translatesAutoresizingMaskIntoConstraints = NO;
    rule.backgroundColor = [VPTheme separator];

    [self.importCard addSubview:self.importTitleLabel];
    [self.importCard addSubview:self.importDetailLabel];
    [self.importCard addSubview:self.importProgressView];
    [self.importCard addSubview:self.importSpinner];
    [self.importCard addSubview:rule];
    [self.importCard addSubview:self.importCancelButton];
    [self.importOverlay addSubview:self.importCard];
    [self.view addSubview:self.importOverlay];

    self.importCancelHeight = [self.importCancelButton.heightAnchor constraintEqualToConstant:44];
    self.importCancelSpacing = [rule.topAnchor constraintEqualToAnchor:self.importProgressView.bottomAnchor constant:26];

    [NSLayoutConstraint activateConstraints:@[
        [self.importOverlay.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.importOverlay.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.importOverlay.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.importOverlay.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [self.importCard.centerXAnchor constraintEqualToAnchor:self.importOverlay.centerXAnchor],
        [self.importCard.centerYAnchor constraintEqualToAnchor:self.importOverlay.centerYAnchor],
        [self.importCard.widthAnchor constraintEqualToConstant:300],
        [self.importCard.widthAnchor constraintLessThanOrEqualToAnchor:self.view.widthAnchor constant:-48],

        [self.importTitleLabel.topAnchor constraintEqualToAnchor:self.importCard.topAnchor constant:22],
        [self.importTitleLabel.leadingAnchor constraintEqualToAnchor:self.importCard.leadingAnchor constant:20],
        [self.importTitleLabel.trailingAnchor constraintEqualToAnchor:self.importCard.trailingAnchor constant:-20],

        [self.importDetailLabel.topAnchor constraintEqualToAnchor:self.importTitleLabel.bottomAnchor constant:6],
        [self.importDetailLabel.leadingAnchor constraintEqualToAnchor:self.importCard.leadingAnchor constant:20],
        [self.importDetailLabel.trailingAnchor constraintEqualToAnchor:self.importCard.trailingAnchor constant:-20],

        [self.importProgressView.topAnchor constraintEqualToAnchor:self.importDetailLabel.bottomAnchor constant:20],
        [self.importProgressView.leadingAnchor constraintEqualToAnchor:self.importCard.leadingAnchor constant:20],
        [self.importProgressView.trailingAnchor constraintEqualToAnchor:self.importCard.trailingAnchor constant:-20],
        [self.importProgressView.heightAnchor constraintEqualToConstant:4],

        [self.importSpinner.centerXAnchor constraintEqualToAnchor:self.importProgressView.centerXAnchor],
        [self.importSpinner.centerYAnchor constraintEqualToAnchor:self.importProgressView.centerYAnchor],
        [self.importSpinner.widthAnchor constraintEqualToConstant:20],
        [self.importSpinner.heightAnchor constraintEqualToConstant:20],

        [rule.leadingAnchor constraintEqualToAnchor:self.importCard.leadingAnchor],
        [rule.trailingAnchor constraintEqualToAnchor:self.importCard.trailingAnchor],
        [rule.heightAnchor constraintEqualToConstant:0.5],

        [self.importCancelButton.topAnchor constraintEqualToAnchor:rule.bottomAnchor],
        [self.importCancelButton.leadingAnchor constraintEqualToAnchor:self.importCard.leadingAnchor constant:8],
        [self.importCancelButton.trailingAnchor constraintEqualToAnchor:self.importCard.trailingAnchor constant:-8],
        self.importCancelHeight,
        [self.importCard.bottomAnchor constraintEqualToAnchor:self.importCancelButton.bottomAnchor constant:6]
    ]];
}

#pragma mark - 数据

- (void)libraryItemUpdated:(NSNotification *)note {
    if (self.mode != VPLibraryModeVideos) { return; }
    NSInteger index = [[VPLibrary shared].items indexOfObject:note.object];
    if (index != NSNotFound) {
        NSIndexPath *path = [NSIndexPath indexPathForRow:index inSection:0];
        [self.tableView reloadRowsAtIndexPaths:@[path] withRowAnimation:UITableViewRowAnimationNone];
    }
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (self.mode == VPLibraryModeAlbums) {
        return [VPAlbumStore shared].albums.count;
    }
    return [VPLibrary shared].items.count;
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    return self.mode == VPLibraryModeAlbums ? 44 : 0;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    if (self.mode != VPLibraryModeAlbums) { return nil; }

    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, tableView.bounds.size.width, 44)];
    header.backgroundColor = [VPTheme background];

    UILabel *label = [[UILabel alloc] init];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.text = @"我的相册";
    label.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    label.textColor = [VPTheme secondaryLabel];
    [header addSubview:label];

    UIButton *add = [UIButton buttonWithType:UIButtonTypeSystem];
    add.translatesAutoresizingMaskIntoConstraints = NO;
    [add setTitle:@"新建" forState:UIControlStateNormal];
    [add setImage:[UIImage systemImageNamed:@"plus"] forState:UIControlStateNormal];
    add.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    add.tintColor = [VPTheme accent];
    add.contentEdgeInsets = UIEdgeInsetsMake(0, 10, 0, 0);
    add.imageEdgeInsets = UIEdgeInsetsMake(0, 0, 0, 6);
    add.titleEdgeInsets = UIEdgeInsetsMake(0, 6, 0, 0);
    [add addTarget:self action:@selector(createAlbumTapped) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:add];

    [NSLayoutConstraint activateConstraints:@[
        [label.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:16],
        [label.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],

        [add.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-8],
        [add.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],
        [add.heightAnchor constraintEqualToConstant:44],
        [add.widthAnchor constraintGreaterThanOrEqualToConstant:64]
    ]];
    return header;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    return self.mode == VPLibraryModeAlbums ? 76 : 91;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.mode == VPLibraryModeAlbums) {
        VPAlbumCell *cell = [tableView dequeueReusableCellWithIdentifier:@"album" forIndexPath:indexPath];
        [cell configureWithAlbum:[VPAlbumStore shared].albums[indexPath.row]];
        return cell;
    }
    VPVideoCell *cell = [tableView dequeueReusableCellWithIdentifier:@"video" forIndexPath:indexPath];
    [cell configureWithItem:[VPLibrary shared].items[indexPath.row]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.mode == VPLibraryModeAlbums) {
        // 相册内容页和加视频在后续阶段接入。
        return;
    }
    VPVideoItem *item = [VPLibrary shared].items[indexPath.row];
    VPLogLine(@"LibraryUI", @"点开列表项 %@", item.name);
    [self playItem:item];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.mode == VPLibraryModeAlbums) { return nil; }
    VPVideoItem *item = [VPLibrary shared].items[indexPath.row];
    UIContextualAction *delete = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive
                                                                         title:@"删除"
                                                                       handler:^(UIContextualAction *action, UIView *sourceView, void (^completionHandler)(BOOL)) {
        completionHandler(YES);
        [self confirmDeleteItem:item completion:^(BOOL ok) {}];
    }];
    delete.backgroundColor = [VPTheme danger];
    return [UISwipeActionsConfiguration configurationWithActions:@[delete]];
}

- (UIContextMenuConfiguration *)tableView:(UITableView *)tableView contextMenuConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath point:(CGPoint)point {
    if (self.mode == VPLibraryModeAlbums) { return nil; }
    VPVideoItem *item = [VPLibrary shared].items[indexPath.row];
    return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil actionProvider:^UIMenu *(NSArray<UIMenuElement *> *suggestedActions) {
        UIAction *detail = [UIAction actionWithTitle:@"详情" image:[UIImage systemImageNamed:@"info.circle"] identifier:nil handler:^(UIAction *action) {
            [self openDetailForItem:item];
        }];
        UIAction *rename = [UIAction actionWithTitle:@"重命名" image:[UIImage systemImageNamed:@"square.and.pencil"] identifier:nil handler:^(UIAction *action) {
            [self presentRenameForItem:item];
        }];
        UIAction *remove = [UIAction actionWithTitle:@"删除" image:[UIImage systemImageNamed:@"trash"] identifier:nil handler:^(UIAction *action) {
            [self confirmDeleteItem:item completion:^(BOOL finished) {}];
        }];
        remove.attributes = UIMenuElementAttributesDestructive;
        return [UIMenu menuWithTitle:item.name children:@[detail, rename, remove]];
    }];
}

- (void)openDetailForItem:(VPVideoItem *)item {
    VPDetailViewController *detail = [[VPDetailViewController alloc] initWithItem:item];
    [self.navigationController pushViewController:detail animated:YES];
}

- (void)presentRenameForItem:(VPVideoItem *)item {
    NSString *message = item.fileExtension.length > 0
        ? [NSString stringWithFormat:@"扩展名 .%@ 保持不变", item.fileExtension]
        : nil;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"重命名"
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.text = item.name;
        textField.clearButtonMode = UITextFieldViewModeWhileEditing;
        textField.autocapitalizationType = UITextAutocapitalizationTypeNone;
        textField.autocorrectionType = UITextAutocorrectionTypeNo;
        textField.returnKeyType = UIReturnKeyDone;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *text = alert.textFields.firstObject.text ?: @"";
        NSString *reason = nil;
        BOOL ok = [[VPLibrary shared] renameItem:item toBaseName:text error:&reason];
        if (!ok) {
            [weakSelf presentRenameError:reason ?: @"改名失败"];
            return;
        }
        [weakSelf.tableView reloadData];
        [weakSelf updateEmptyState];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)presentRenameError:(NSString *)message {
    // 等重命名输入框收完再弹，避免 present 撞在一起
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"改名失败"
                                                                       message:message
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    });
}

- (void)confirmDeleteItem:(VPVideoItem *)item completion:(void (^)(BOOL))completion {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"删除这个视频？"
                                                                   message:[NSString stringWithFormat:@"「%@」会从本机彻底删除，不能恢复。", item.name]
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"删除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        VPLogLine(@"LibraryUI", @"确认删除 %@", item.name);
        BOOL ok = [[VPLibrary shared] deleteItem:item];
        [self.tableView reloadData];
        [self updateEmptyState];
        if (completion) { completion(ok); }
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) {
        if (completion) { completion(NO); }
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)updateEmptyState {
    BOOL albumMode = self.mode == VPLibraryModeAlbums;
    NSUInteger count = albumMode ? [VPAlbumStore shared].albums.count : [VPLibrary shared].items.count;
    BOOL empty = count == 0;
    self.emptyView.hidden = !empty;
    self.tableView.hidden = empty;

    if (empty) {
        if (albumMode) {
            [self configureEmptyStateForAlbums];
        } else {
            [self configureEmptyStateForVideos];
        }
    }
}

- (void)modeChanged:(UISegmentedControl *)sender {
    self.mode = sender.selectedSegmentIndex == VPLibraryModeAlbums ? VPLibraryModeAlbums : VPLibraryModeVideos;
    [self.tableView reloadData];
    [self updateEmptyState];

    CGFloat top = -self.tableView.adjustedContentInset.top;
    [self.tableView setContentOffset:CGPointMake(0, top) animated:NO];
    VPLogLine(@"LibraryUI", @"主页切换到%@", self.mode == VPLibraryModeAlbums ? @"相册" : @"全部视频");
}

- (void)albumsChanged:(NSNotification *)note {
    if (self.mode != VPLibraryModeAlbums) { return; }
    [self.tableView reloadData];
    [self updateEmptyState];
}

#pragma mark - 新建相册

- (void)createAlbumTapped {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"新建相册"
                                                                   message:@"给相册起个名字，相册只保存在本机。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.placeholder = @"例如：旅行、家人";
        textField.clearButtonMode = UITextFieldViewModeWhileEditing;
        textField.autocapitalizationType = UITextAutocapitalizationTypeNone;
        textField.autocorrectionType = UITextAutocorrectionTypeNo;
        textField.returnKeyType = UIReturnKeyDone;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];

    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"新建" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) { return; }

        NSString *text = alert.textFields.firstObject.text ?: @"";
        NSString *errorText = nil;
        VPAlbum *album = [[VPAlbumStore shared] createAlbumNamed:text errorText:&errorText];
        if (!album) {
            [self presentCreateError:errorText ?: @"相册创建失败，请稍后再试。"];
            return;
        }

        if (self.mode == VPLibraryModeAlbums) {
            NSInteger index = [[VPAlbumStore shared].albums indexOfObjectIdenticalTo:album];
            if (index != NSNotFound) {
                NSIndexPath *path = [NSIndexPath indexPathForRow:index inSection:0];
                [self.tableView scrollToRowAtIndexPath:path
                                      atScrollPosition:UITableViewScrollPositionMiddle
                                              animated:YES];
            }
        }

        UIImpactFeedbackGenerator *feedback = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
        [feedback impactOccurred];
        VPLogLine(@"Albums", @"主页新建相册成功：%@", album.name);
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)presentCreateError:(NSString *)message {
    // 等新建输入框收完再弹，避免两个 alert 的 present 撞在一起。
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"没法新建相册"
                                                                       message:message
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    });
}

#pragma mark - 播放

- (void)playItem:(VPVideoItem *)item {
    NSArray<VPVideoItem *> *sequence = [VPLibrary shared].items;
    VPPlayerViewController *player = [[VPPlayerViewController alloc] initWithItem:item sequence:sequence];
    player.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:player animated:YES completion:nil];
}

#pragma mark - 导入

- (UIMenu *)importMenu {
    __weak typeof(self) weakSelf = self;
    UIAction *photos = [UIAction actionWithTitle:@"从相册导入"
                                          image:[UIImage systemImageNamed:@"photo.on.rectangle"]
                                     identifier:nil
                                        handler:^(UIAction *action) {
        VPLogLine(@"LibraryUI", @"选择从相册导入");
        [weakSelf importFromPhotos];
    }];
    UIAction *files = [UIAction actionWithTitle:@"从文件导入"
                                         image:[UIImage systemImageNamed:@"folder"]
                                    identifier:nil
                                       handler:^(UIAction *action) {
        VPLogLine(@"LibraryUI", @"选择从文件导入");
        [weakSelf importFromFiles];
    }];
    return [UIMenu menuWithTitle:@"" children:@[photos, files]];
}

- (void)importFromFiles {
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
                                              initForOpeningContentTypes:@[UTTypeMovie, UTTypeVideo, UTTypeData]
                                              asCopy:YES];
    picker.delegate = self;
    picker.allowsMultipleSelection = YES;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)importFromPhotos {
    if (self.photoImporter) { return; }

    VPPhotoImporter *importer = [[VPPhotoImporter alloc] init];
    self.photoImporter = importer;

    __weak typeof(self) weakSelf = self;
    importer.progressHandler = ^(VPPhotoImportStage stage, NSInteger index, NSInteger total, double fraction, NSString *name) {
        [weakSelf updatePhotoImportStage:stage index:index total:total fraction:fraction name:name];
    };
    importer.completionHandler = ^(NSArray<VPVideoItem *> *added, NSInteger failedCount, BOOL cancelled) {
        [weakSelf finishPhotoImportWithItems:added failedCount:failedCount cancelled:cancelled];
    };
    [importer presentPickerFrom:self];
}

- (void)updatePhotoImportStage:(VPPhotoImportStage)stage
                         index:(NSInteger)index
                         total:(NSInteger)total
                      fraction:(double)fraction
                          name:(NSString *)name {
    if (self.importCancelling) { return; }
    self.importLoadingToken += 1;
    NSInteger token = self.importLoadingToken;
    if (self.importOverlay.hidden) {
        [self showImportPanelTitle:@"正在导入" detail:@"" determinate:YES cancellable:YES];
    }

    self.importProgressView.hidden = NO;
    self.importSpinner.hidden = YES;
    [self.importSpinner stopAnimating];

    NSInteger safeTotal = MAX(total, 1);
    NSInteger position = MIN(index + 1, safeTotal);
    NSString *counter = [NSString stringWithFormat:@"第 %ld/%ld 个", (long)position, (long)safeTotal];

    if (stage == VPPhotoImportStageLoading) {
        self.importDetailLabel.text = [NSString stringWithFormat:@"%@ · 正在读取原片", counter];
        [self.importProgressView setProgress:(double)index / (double)safeTotal animated:YES];

        // 读原片超过 2.5 秒还没动静，多半是在从 iCloud 下载，给个明确说法。
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            if (!self || self.importCancelling || self.importOverlay.hidden) { return; }
            if (self.importLoadingToken != token) { return; }
            self.importDetailLabel.text = [NSString stringWithFormat:@"%@ · 正在从 iCloud 下载，请稍候", counter];
        });
    } else {
        NSString *displayName = name.length > 0 ? name : @"视频";
        self.importDetailLabel.text = [NSString stringWithFormat:@"%@ · %@", counter, displayName];
        [self.importProgressView setProgress:MIN(MAX(fraction, 0), 1) animated:YES];
    }
}

- (void)finishPhotoImportWithItems:(NSArray<VPVideoItem *> *)added
                       failedCount:(NSInteger)failedCount
                         cancelled:(BOOL)cancelled {
    self.photoImporter = nil;
    self.importCancelling = NO;
    self.importLoadingToken += 1;
    [self endImport];
    [self.tableView reloadData];
    [self updateEmptyState];

    if (added.count > 0) {
        [self.tableView scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]
                              atScrollPosition:UITableViewScrollPositionTop
                                      animated:YES];
    }

    if (failedCount > 0) {
        NSString *message = [NSString stringWithFormat:
                             @"%ld 个视频没能取到原片。\niCloud 里还没下载到本机的视频需要网络；相册里个别特殊格式也可能读不出来。",
                             (long)failedCount];
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"有视频没导入成功"
                                                                       message:message
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"复制日志" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [UIPasteboard generalPasteboard].string = VPLogFullText();
            VPLogLine(@"Log", @"导入失败弹窗里复制了日志");
        }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    } else if (added.count == 1) {
        [self playItem:added.firstObject];
    }
}

- (void)cancelImportTapped {
    if (!self.photoImporter || self.importCancelling) { return; }
    self.importCancelling = YES;
    self.importCancelButton.enabled = NO;
    self.importTitleLabel.text = @"正在取消";
    self.importDetailLabel.text = @"已经导入完成的视频会保留";
    [self.photoImporter cancel];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (urls.count == 0) { return; }
    [self beginImport];
    __weak typeof(self) weakSelf = self;
    [[VPLibrary shared] importURLs:urls moveFile:NO completion:^(NSArray<VPVideoItem *> *added) {
        __strong typeof(weakSelf) self = weakSelf;
        [self endImport];
        [self.tableView reloadData];
        [self updateEmptyState];
        if (added.count == 1) {
            [self playItem:added.firstObject];
        } else if (added.count > 1) {
            [self playItem:added.firstObject];
        }
    }];
}

- (void)setNavButtonsEnabled:(BOOL)enabled {
    for (UIBarButtonItem *item in self.navigationItem.rightBarButtonItems) {
        item.enabled = enabled;
    }
}

- (void)showImportPanelTitle:(NSString *)title
                      detail:(NSString *)detail
                 determinate:(BOOL)determinate
                 cancellable:(BOOL)cancellable {
    self.importOverlay.hidden = NO;
    self.importTitleLabel.text = title;
    self.importDetailLabel.text = detail;
    self.importProgressView.hidden = !determinate;
    if (determinate) {
        [self.importProgressView setProgress:0 animated:NO];
        [self.importSpinner stopAnimating];
        self.importSpinner.hidden = YES;
    } else {
        self.importSpinner.hidden = NO;
        [self.importSpinner startAnimating];
    }
    self.importCancelButton.hidden = !cancellable;
    self.importCancelButton.enabled = YES;
    self.importCancelHeight.constant = cancellable ? 44 : 0;
    self.importCancelSpacing.constant = cancellable ? 20 : 4;
    [self setNavButtonsEnabled:NO];
}

- (void)beginImport {
    [self showImportPanelTitle:@"正在导入"
                        detail:@"正在把文件复制进 App…"
                   determinate:NO
                   cancellable:NO];
}

- (void)endImport {
    self.importOverlay.hidden = YES;
    [self.importSpinner stopAnimating];
    self.importCancelling = NO;
    [self setNavButtonsEnabled:YES];
}

- (void)handleImportNotification:(NSNotification *)note {
    NSArray<NSURL *> *urls = note.object;
    if (urls.count == 0) { return; }
    [[VPAppDelegate pendingOpenURLs] removeObjectsInArray:urls];
    [self handleImportURLs:urls move:YES];
}

- (void)handleImportURLs:(NSArray<NSURL *> *)urls move:(BOOL)move {
    [self beginImport];
    __weak typeof(self) weakSelf = self;
    [[VPLibrary shared] importURLs:urls moveFile:move completion:^(NSArray<VPVideoItem *> *added) {
        __strong typeof(weakSelf) self = weakSelf;
        [self endImport];
        [self.tableView reloadData];
        [self updateEmptyState];
        if (added.count > 0) {
            [self playItem:added.firstObject];
        }
    }];
}

#pragma mark - 排序 / 设置

- (void)diagnosticsTapped {
    VPDiagnosticsViewController *diagnostics = [[VPDiagnosticsViewController alloc] initWithNibName:nil bundle:nil];
    [self.navigationController pushViewController:diagnostics animated:YES];
}

- (void)sortTapped {
    VPSortMode current = [VPLibrary shared].sortMode;
    NSArray<NSString *> *titles = @[@"最近添加", @"名称", @"时长", @"大小"];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"排序方式" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSInteger i = 0; i < titles.count; i++) {
        NSString *title = (i == current) ? [@"✓ " stringByAppendingString:titles[i]] : titles[i];
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [VPLibrary shared].sortMode = (VPSortMode)i;
            VPLogLine(@"LibraryUI", @"排序 = %@", titles[i]);
            [self.tableView reloadData];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)openSettings {
    VPSettingsViewController *settings = [[VPSettingsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:settings];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    nav.navigationBar.barStyle = UIBarStyleBlack;
    [self presentViewController:nav animated:YES completion:nil];
}

@end
