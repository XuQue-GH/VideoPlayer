#import "VPAlbumDetailViewController.h"
#import "VPAlbum.h"
#import "VPAlbumStore.h"
#import "VPLibrary.h"
#import "VPVideoCell.h"
#import "VPPlayerViewController.h"
#import "VPDetailViewController.h"
#import "VPImageViewController.h"
#import "VPPhotoImporter.h"
#import "VPAlbumPickerViewController.h"
#import "VPTheme.h"
#import "VPLog.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface VPAlbumDetailViewController () <UITableViewDataSource, UITableViewDelegate, UIDocumentPickerDelegate>
@property (nonatomic, strong) VPAlbum *album;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIView *emptyView;
@property (nonatomic, strong) UIImageView *emptyIcon;
@property (nonatomic, strong) UILabel *emptyTitle;
@property (nonatomic, strong) UILabel *emptyDetail;
@property (nonatomic, strong) UIButton *emptyAction;
@property (nonatomic, strong) NSLayoutConstraint *emptyActionHeight;
@property (nonatomic, strong) NSArray<VPVideoItem *> *items;

@property (nonatomic, strong) UIView *importOverlay;
@property (nonatomic, strong) UIView *importCard;
@property (nonatomic, strong) UILabel *importTitleLabel;
@property (nonatomic, strong) UILabel *importDetailLabel;
@property (nonatomic, strong) UIProgressView *importProgressView;
@property (nonatomic, strong) UIActivityIndicatorView *importSpinner;
@property (nonatomic, strong) UIButton *importCancelButton;
@property (nonatomic, strong) NSLayoutConstraint *importCancelHeight;
@property (nonatomic, strong, nullable) VPPhotoImporter *photoImporter;
@property (nonatomic) BOOL importBusy;
@property (nonatomic) BOOL importCancelling;
@property (nonatomic) NSInteger importLoadingToken;
@property (nonatomic) NSInteger importOverlayToken;
@end

@implementation VPAlbumDetailViewController

- (instancetype)initWithAlbum:(VPAlbum *)album {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _album = album;
        _items = @[];
    }
    return self;
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return UIInterfaceOrientationMaskPortrait;
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [VPTheme background];
    self.title = self.album.name;
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;

    [self applyNavBarAppearance];
    [self configureNavigationBar];
    [self buildTableView];
    [self buildEmptyView];
    [self buildImportOverlay];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(albumStoreChanged:)
                                                 name:VPAlbumStoreDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(libraryItemUpdated:)
                                                 name:@"VPLibraryItemUpdated"
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(libraryDidReload:)
                                                 name:VPLibraryDidReloadNotification
                                               object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self.photoImporter cancel];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    VPLogSetContext(@"相册详情");
    [self.navigationController setNavigationBarHidden:NO animated:animated];
    [self applyNavBarAppearance];
    [[VPLibrary shared] reload];
    [self reloadAlbumItems];
}

- (void)applyNavBarAppearance {
    UINavigationBarAppearance *appearance = [[UINavigationBarAppearance alloc] init];
    [appearance configureWithTransparentBackground];
    appearance.backgroundColor = [VPTheme background];
    appearance.titleTextAttributes = @{NSForegroundColorAttributeName: [UIColor whiteColor]};
    appearance.shadowColor = [UIColor clearColor];
    self.navigationItem.scrollEdgeAppearance = appearance;
    self.navigationItem.standardAppearance = appearance;
    self.navigationController.navigationBar.tintColor = [VPTheme accent];
    self.navigationController.navigationBar.prefersLargeTitles = NO;
}

- (void)configureNavigationBar {
    UIBarButtonItem *add = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"plus"]
                                                            style:UIBarButtonItemStylePlain
                                                           target:nil
                                                           action:nil];
    add.menu = [self importMenu];
    add.accessibilityLabel = @"导入图片或视频";
    UIBarButtonItem *more = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"ellipsis.circle"]
                                                             style:UIBarButtonItemStylePlain
                                                            target:nil
                                                            action:nil];
    more.accessibilityLabel = @"相册操作";
    __weak typeof(self) weakSelf = self;
    UIAction *rename = [UIAction actionWithTitle:@"重命名相册"
                                           image:[UIImage systemImageNamed:@"pencil"]
                                      identifier:nil
                                         handler:^(UIAction *action) {
        [weakSelf renameAlbumTapped];
    }];
    UIAction *delete = [UIAction actionWithTitle:@"删除相册"
                                           image:[UIImage systemImageNamed:@"trash"]
                                      identifier:nil
                                         handler:^(UIAction *action) {
        [weakSelf deleteAlbumTapped];
    }];
    delete.attributes = UIMenuElementAttributesDestructive;
    more.menu = [UIMenu menuWithTitle:@"" children:@[rename, delete]];
    self.navigationItem.rightBarButtonItems = @[add, more];
}

- (void)buildTableView {
    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    self.tableView.backgroundColor = [VPTheme background];
    self.tableView.separatorColor = [VPTheme separator];
    self.tableView.separatorInset = UIEdgeInsetsMake(0, 16, 0, 16);
    self.tableView.rowHeight = 104;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.contentInset = UIEdgeInsetsMake(0, 0, 24, 0);
    [self.tableView registerClass:[VPVideoCell class] forCellReuseIdentifier:@"video"];
    [self.view addSubview:self.tableView];
    [NSLayoutConstraint activateConstraints:@[
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];
}

- (void)buildEmptyView {
    self.emptyView = [[UIView alloc] init];
    self.emptyView.translatesAutoresizingMaskIntoConstraints = NO;
    self.emptyView.hidden = YES;

    self.emptyIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"film"]];
    self.emptyIcon.translatesAutoresizingMaskIntoConstraints = NO;
    self.emptyIcon.tintColor = [UIColor colorWithWhite:1 alpha:0.28];
    self.emptyIcon.contentMode = UIViewContentModeScaleAspectFit;

    self.emptyTitle = [[UILabel alloc] init];
    self.emptyTitle.translatesAutoresizingMaskIntoConstraints = NO;
    self.emptyTitle.font = [UIFont systemFontOfSize:20 weight:UIFontWeightSemibold];
    self.emptyTitle.textColor = [UIColor whiteColor];
    self.emptyTitle.textAlignment = NSTextAlignmentCenter;

    self.emptyDetail = [[UILabel alloc] init];
    self.emptyDetail.translatesAutoresizingMaskIntoConstraints = NO;
    self.emptyDetail.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    self.emptyDetail.textColor = [VPTheme secondaryLabel];
    self.emptyDetail.numberOfLines = 0;
    self.emptyDetail.textAlignment = NSTextAlignmentCenter;

    self.emptyAction = [UIButton buttonWithType:UIButtonTypeSystem];
    self.emptyAction.translatesAutoresizingMaskIntoConstraints = NO;
    [self.emptyAction setTitle:@"导入图片或视频" forState:UIControlStateNormal];
    self.emptyAction.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    [self.emptyAction setTitleColor:[UIColor blackColor] forState:UIControlStateNormal];
    self.emptyAction.backgroundColor = [UIColor whiteColor];
    self.emptyAction.layer.cornerRadius = 22;
    self.emptyAction.contentEdgeInsets = UIEdgeInsetsMake(11, 26, 11, 26);
    self.emptyAction.menu = [self importMenu];
    self.emptyAction.showsMenuAsPrimaryAction = YES;

    self.emptyActionHeight = [self.emptyAction.heightAnchor constraintEqualToConstant:44];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[
        self.emptyIcon, self.emptyTitle, self.emptyDetail, self.emptyAction
    ]];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.spacing = 14;
    [stack setCustomSpacing:6 afterView:self.emptyIcon];
    [stack setCustomSpacing:22 afterView:self.emptyDetail];
    [self.emptyView addSubview:stack];
    [self.view addSubview:self.emptyView];

    [NSLayoutConstraint activateConstraints:@[
        [self.emptyView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:32],
        [self.emptyView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-32],
        [self.emptyView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.emptyView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [self.emptyIcon.widthAnchor constraintEqualToConstant:60],
        [self.emptyIcon.heightAnchor constraintEqualToConstant:60],
        [stack.leadingAnchor constraintEqualToAnchor:self.emptyView.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:self.emptyView.trailingAnchor],
        [stack.centerYAnchor constraintEqualToAnchor:self.emptyView.centerYAnchor],
        self.emptyActionHeight
    ]];
}

#pragma mark - 导入浮层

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
    self.importTitleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    self.importTitleLabel.textColor = [UIColor whiteColor];
    self.importTitleLabel.textAlignment = NSTextAlignmentCenter;

    self.importDetailLabel = [[UILabel alloc] init];
    self.importDetailLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    self.importDetailLabel.textColor = [VPTheme secondaryLabel];
    self.importDetailLabel.textAlignment = NSTextAlignmentCenter;
    self.importDetailLabel.numberOfLines = 2;
    self.importDetailLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;

    UIView *progressBox = [[UIView alloc] init];
    progressBox.translatesAutoresizingMaskIntoConstraints = NO;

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
    self.importCancelButton.hidden = YES;
    self.importCancelHeight = [self.importCancelButton.heightAnchor constraintEqualToConstant:0];

    [progressBox addSubview:self.importProgressView];
    [progressBox addSubview:self.importSpinner];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[
        self.importTitleLabel, self.importDetailLabel, progressBox, self.importCancelButton
    ]];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentFill;
    stack.spacing = 8;
    [stack setCustomSpacing:12 afterView:self.importDetailLabel];
    [stack setCustomSpacing:4 afterView:progressBox];

    [self.importCard addSubview:stack];
    [self.importOverlay addSubview:self.importCard];
    [self.view addSubview:self.importOverlay];

    [NSLayoutConstraint activateConstraints:@[
        [self.importOverlay.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.importOverlay.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.importOverlay.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.importOverlay.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [self.importCard.centerXAnchor constraintEqualToAnchor:self.importOverlay.centerXAnchor],
        [self.importCard.centerYAnchor constraintEqualToAnchor:self.importOverlay.centerYAnchor],
        [self.importCard.widthAnchor constraintEqualToConstant:300],
        [self.importCard.widthAnchor constraintLessThanOrEqualToAnchor:self.view.widthAnchor constant:-48],

        [stack.topAnchor constraintEqualToAnchor:self.importCard.topAnchor constant:22],
        [stack.leadingAnchor constraintEqualToAnchor:self.importCard.leadingAnchor constant:20],
        [stack.trailingAnchor constraintEqualToAnchor:self.importCard.trailingAnchor constant:-20],
        [stack.bottomAnchor constraintEqualToAnchor:self.importCard.bottomAnchor constant:-22],

        [progressBox.heightAnchor constraintEqualToConstant:20],
        [self.importProgressView.leadingAnchor constraintEqualToAnchor:progressBox.leadingAnchor],
        [self.importProgressView.trailingAnchor constraintEqualToAnchor:progressBox.trailingAnchor],
        [self.importProgressView.centerYAnchor constraintEqualToAnchor:progressBox.centerYAnchor],
        [self.importProgressView.heightAnchor constraintEqualToConstant:4],

        [self.importSpinner.centerXAnchor constraintEqualToAnchor:progressBox.centerXAnchor],
        [self.importSpinner.centerYAnchor constraintEqualToAnchor:progressBox.centerYAnchor],
        [self.importSpinner.widthAnchor constraintEqualToConstant:20],
        [self.importSpinner.heightAnchor constraintEqualToConstant:20],

        self.importCancelHeight
    ]];
}

- (void)showImportOverlayWithTitle:(NSString *)title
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
    for (UIBarButtonItem *item in self.navigationItem.rightBarButtonItems) {
        item.enabled = NO;
    }
}

- (void)hideImportOverlay {
    self.importOverlayToken += 1;
    self.importOverlay.hidden = YES;
    [self.importSpinner stopAnimating];
    for (UIBarButtonItem *item in self.navigationItem.rightBarButtonItems) {
        item.enabled = YES;
    }
}

- (void)updateImportProgressWithStage:(VPPhotoImportStage)stage
                                index:(NSInteger)index
                                total:(NSInteger)total
                             fraction:(double)fraction
                                 name:(NSString *)name {
    if (self.importCancelling) { return; }
    self.importLoadingToken += 1;
    NSInteger token = self.importLoadingToken;
    if (self.importOverlay.hidden) {
        [self showImportOverlayWithTitle:@"正在导入" detail:@"" determinate:YES cancellable:YES];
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
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            if (!self || self.importCancelling || self.importOverlay.hidden) { return; }
            if (self.importLoadingToken != token) { return; }
            self.importDetailLabel.text = [NSString stringWithFormat:@"%@ · 正在从 iCloud 下载，请稍候", counter];
        });
    } else {
        NSString *displayName = name.length > 0 ? name : @"项目";
        self.importDetailLabel.text = [NSString stringWithFormat:@"%@ · %@", counter, displayName];
        [self.importProgressView setProgress:MIN(MAX(fraction, 0), 1) animated:YES];
    }
}

- (void)cancelImportTapped {
    if (!self.photoImporter || self.importCancelling) { return; }
    self.importCancelling = YES;
    self.importCancelButton.enabled = NO;
    self.importTitleLabel.text = @"正在取消";
    self.importDetailLabel.text = @"已经导入完成的项目会保留";
    [self.photoImporter cancel];
}

#pragma mark - 数据



- (void)reloadAlbumItems {
    NSArray<NSString *> *keys = @[];
    VPAlbum *current = [[VPAlbumStore shared] albumWithID:self.album.albumID];
    if (current) {
        self.album = current;
        keys = current.videoKeys ?: @[];
    }

    NSSet<NSString *> *keySet = [NSSet setWithArray:keys ?: @[]];
    NSMutableArray<VPVideoItem *> *items = [NSMutableArray array];
    for (VPVideoItem *item in [VPLibrary shared].items) {
        if ([keySet containsObject:item.url.lastPathComponent]) {
            [items addObject:item];
        }
    }
    self.items = items;
    self.title = self.album.name;
    [self.tableView reloadData];
    [self updateEmptyState];
}

- (void)updateEmptyState {
    BOOL empty = self.items.count == 0;
    self.emptyView.hidden = !empty;
    self.tableView.hidden = empty;

    if (!empty) { return; }
    self.emptyIcon.image = [UIImage systemImageNamed:@"rectangle.stack"];
    self.emptyTitle.text = @"这个相册还是空的";
    self.emptyDetail.text = @"点右上角 + 或下方按钮，从系统相册或文件导入视频和图片；导入时选放进哪个相册。";
    self.emptyActionHeight.constant = 44;
    self.emptyAction.hidden = NO;
}

- (void)albumStoreChanged:(NSNotification *)note {
    [self reloadAlbumItems];
}

- (void)libraryDidReload:(NSNotification *)note {
    [self reloadAlbumItems];
}

- (void)libraryItemUpdated:(NSNotification *)note {
    VPVideoItem *item = [note.object isKindOfClass:[VPVideoItem class]] ? note.object : nil;
    if (!item) { return; }
    NSUInteger row = [self.items indexOfObjectIdenticalTo:item];
    if (row == NSNotFound) { return; }
    NSIndexPath *indexPath = [NSIndexPath indexPathForRow:(NSInteger)row inSection:0];
    if (![[self.tableView indexPathsForVisibleRows] containsObject:indexPath]) { return; }
    [self.tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
}

#pragma mark - 操作

- (UIMenu *)importMenu {
    __weak typeof(self) weakSelf = self;
    UIAction *photos = [UIAction actionWithTitle:@"导入相册"
                                          image:[UIImage systemImageNamed:@"photo.on.rectangle"]
                                     identifier:nil
                                        handler:^(UIAction *action) {
        [weakSelf importFromPhotos];
    }];
    UIAction *files = [UIAction actionWithTitle:@"导入文件"
                                         image:[UIImage systemImageNamed:@"folder"]
                                    identifier:nil
                                       handler:^(UIAction *action) {
        [weakSelf importFromFiles];
    }];
    return [UIMenu menuWithTitle:@"" children:@[photos, files]];
}

- (void)importFromPhotos {
    if (self.importBusy) { return; }
    self.importBusy = YES;
    VPPhotoImporter *importer = [[VPPhotoImporter alloc] init];
    self.photoImporter = importer;

    __weak typeof(self) weakSelf = self;
    importer.progressHandler = ^(VPPhotoImportStage stage, NSInteger index, NSInteger total, double fraction, NSString *name) {
        [weakSelf updateImportProgressWithStage:stage index:index total:total fraction:fraction name:name];
    };
    importer.completionHandler = ^(NSArray<VPVideoItem *> *added, NSInteger failedCount, BOOL cancelled) {
        [weakSelf finishPhotoImportWithItems:added failedCount:failedCount cancelled:cancelled];
    };
    [importer presentPickerFrom:self];
}

- (void)importFromFiles {
    if (self.importBusy) { return; }
    self.importBusy = YES;

    NSMutableArray<UTType *> *types = [NSMutableArray arrayWithObjects:UTTypeMovie, UTTypeVideo, UTTypeJPEG, UTTypePNG, UTTypeHEIC, nil];
    for (NSString *identifier in @[@"com.videolan.mkv", @"org.webmproject.webm",
                                   @"public.avi", @"public.mpeg", @"public.mpeg-2-transport-stream"]) {
        UTType *type = [UTType typeWithIdentifier:identifier];
        if (type && ![types containsObject:type]) { [types addObject:type]; }
    }
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
                                              initForOpeningContentTypes:types
                                              asCopy:YES];
    picker.delegate = self;
    picker.allowsMultipleSelection = YES;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (urls.count == 0) {
        self.importBusy = NO;
        return;
    }
    self.importOverlayToken += 1;
    NSInteger overlayToken = self.importOverlayToken;
    __weak typeof(self) weakSelf = self;
    // 小文件几十毫秒就结束，浮层晚点出现，避免闪一下又消失。
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || !self.importBusy || self.importOverlayToken != overlayToken) { return; }
        [self showImportOverlayWithTitle:@"正在导入"
                                  detail:@"正在把文件复制进相册…"
                             determinate:NO
                             cancellable:NO];
    });
    [[VPLibrary shared] importURLs:urls moveFile:NO completion:^(NSArray<VPVideoItem *> *added) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) { return; }
        [self hideImportOverlay];
        self.importBusy = NO;
        if (added.count == 0) {
            [self presentImportRejectedAlert];
            return;
        }
        NSUInteger failedCount = urls.count > added.count ? urls.count - added.count : 0;
        [self promptAlbumForImportedItems:added failedCount:(NSInteger)failedCount cancelled:NO];
    }];
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    self.importBusy = NO;
}

- (void)finishPhotoImportWithItems:(NSArray<VPVideoItem *> *)added
                       failedCount:(NSInteger)failedCount
                         cancelled:(BOOL)cancelled {
    self.photoImporter = nil;
    self.importBusy = NO;
    self.importCancelling = NO;
    [self hideImportOverlay];
    [self promptAlbumForImportedItems:added failedCount:failedCount cancelled:cancelled];
}

- (void)promptAlbumForImportedItems:(NSArray<VPVideoItem *> *)added
                        failedCount:(NSInteger)failedCount
                          cancelled:(BOOL)cancelled {
    if (added.count == 0) {
        if (failedCount > 0 && !cancelled) {
            [self presentImportFailureCount:failedCount];
        }
        return;
    }

    NSString *prompt = added.count == 1
        ? @"把这个项目放进哪个相册？"
        : [NSString stringWithFormat:@"把这 %ld 个项目放进哪个相册？", (long)added.count];
    __weak typeof(self) weakSelf = self;
    VPAlbumPickerViewController *picker =
        [[VPAlbumPickerViewController alloc] initWithPrompt:prompt
                                             defaultAlbumID:self.album.albumID
                                                 footerText:@"取消就放弃这次导入，刚导入的文件会被删除。"
                                                  completion:^(VPAlbum * _Nullable album) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) { return; }
        if (!album) {
            NSUInteger removed = [[VPLibrary shared] deleteItemsAtURLs:[self URLsForItems:added]];
            [self reloadAlbumItems];
            VPLogLine(@"AlbumImport", @"取消选相册，回滚删除 %lu 个文件", (unsigned long)removed);
            return;
        }

        NSMutableArray<NSString *> *keys = [NSMutableArray array];
        for (VPVideoItem *item in added) { [keys addObject:item.url.lastPathComponent]; }
        NSString *errorText = nil;
        BOOL ok = [[VPAlbumStore shared] addVideoKeys:keys toAlbumID:album.albumID errorText:&errorText];
        [self reloadAlbumItems];
        if (!ok) {
            [self presentAlbumOperationError:@"导入完成，但加入相册失败"
                                       message:errorText ?: @"文件已经导入媒体库，请重新选一次相册。"];
            return;
        }
        if (failedCount > 0) { [self presentImportFailureCount:failedCount]; }
    }];
    [self presentAlbumPickerWhenReady:picker attempt:0];
}

/// 文件和相册选择器关闭动画没走完时，稍后再弹，避免 present 被拒绝。
- (void)presentAlbumPickerWhenReady:(VPAlbumPickerViewController *)picker attempt:(NSInteger)attempt {
    if (self.view.window == nil || !self.navigationController) { return; }
    if (self.navigationController.visibleViewController != self) { return; }
    if (self.presentedViewController) {
        if (attempt >= 40) { return; }
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf presentAlbumPickerWhenReady:picker attempt:attempt + 1];
        });
        return;
    }
    [picker presentFromViewController:self];
}

- (NSArray<NSURL *> *)URLsForItems:(NSArray<VPVideoItem *> *)items {
    NSMutableArray<NSURL *> *urls = [NSMutableArray array];
    for (VPVideoItem *item in items) { [urls addObject:item.url]; }
    return urls;
}

- (void)presentImportFailureCount:(NSInteger)failedCount {
    NSString *message = [NSString stringWithFormat:
                         @"%ld 个项目没能导入。iCloud 里还没下载到本机的项目需要网络；个别特殊格式也可能读不出来。",
                         (long)failedCount];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"有项目没导入成功"
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)presentImportRejectedAlert {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"没有可导入的项目"
                                                                   message:@"所选文件不是支持的格式，或文件读取失败。支持视频（MP4、MOV、MKV、WebM、AVI 等）和图片（JPG、PNG、HEIC）。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)renameAlbumTapped {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"重命名相册"
                                                                   message:@"只改相册名称，视频或图片文件不会移动。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.text = self.album.name;
        textField.clearButtonMode = UITextFieldViewModeWhileEditing;
        textField.autocapitalizationType = UITextAutocapitalizationTypeNone;
        textField.autocorrectionType = UITextAutocorrectionTypeNo;
        textField.returnKeyType = UIReturnKeyDone;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) { return; }
        NSString *text = alert.textFields.firstObject.text ?: @"";
        NSString *errorText = nil;
        BOOL ok = [[VPAlbumStore shared] renameAlbumWithID:self.album.albumID
                                                    toName:text
                                                 errorText:&errorText];
        if (!ok) {
            [self presentAlbumOperationError:@"没法重命名相册" message:errorText ?: @"请稍后再试。"];
            return;
        }
        self.title = self.album.name;
        [self reloadAlbumItems];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)deleteAlbumTapped {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"删除相册？"
                                                                   message:[NSString stringWithFormat:
                                                                            @"「%@」会被删除，里面的视频或图片不会被删除；没有归入其他相册的项目会先隐藏，随后会请你给它选一个新相册。",
                                                                            self.album.name]
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"删除相册" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) { return; }
        NSString *errorText = nil;
        BOOL ok = [[VPAlbumStore shared] deleteAlbumWithID:self.album.albumID errorText:&errorText];
        if (!ok) {
            [self presentAlbumOperationError:@"没法删除相册" message:errorText ?: @"请稍后再试。"];
            return;
        }
        [self.navigationController popViewControllerAnimated:YES];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)presentAlbumOperationError:(NSString *)title message:(NSString *)message {
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) { return; }
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                       message:message
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    });
}

- (void)playItem:(VPVideoItem *)item {
    if (item.isImage) {
        NSMutableArray<VPVideoItem *> *images = [NSMutableArray array];
        NSUInteger start = 0;
        for (VPVideoItem *candidate in self.items) {
            if (!candidate.isImage) { continue; }
            if ([candidate.url.path isEqualToString:item.url.path]) { start = images.count; }
            [images addObject:candidate];
        }
        VPImageViewController *viewer = [[VPImageViewController alloc] initWithItems:images startIndex:start];
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:viewer];
        nav.modalPresentationStyle = UIModalPresentationFullScreen;
        nav.navigationBar.barStyle = UIBarStyleBlack;
        [self presentViewController:nav animated:YES completion:nil];
        return;
    }
    NSMutableArray<VPVideoItem *> *videos = [NSMutableArray array];
    for (VPVideoItem *candidate in self.items) {
        if (!candidate.isImage) { [videos addObject:candidate]; }
    }
    VPPlayerViewController *player = [[VPPlayerViewController alloc] initWithItem:item sequence:videos];
    player.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:player animated:YES completion:nil];
}

- (void)confirmDeleteItem:(VPVideoItem *)item {
    NSString *key = item.url.lastPathComponent;
    NSString *kindName = item.isImage ? @"图片" : @"视频";
    NSString *deleteTitle = item.isImage ? @"删除这张图片？" : @"删除这个视频？";
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:deleteTitle
                                                                   message:[NSString stringWithFormat:@"「%@」会从本机彻底删除，不能恢复。", item.name]
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"删除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        BOOL ok = [[VPLibrary shared] deleteItem:item];
        if (ok) {
            NSString *syncError = nil;
            BOOL synced = [[VPAlbumStore shared] videoDidDeleteKey:key errorText:&syncError];
            [self reloadAlbumItems];
            if (!synced) {
                [self presentAlbumSyncErrorWithTitle:@"相册索引没保存"
                                             message:[NSString stringWithFormat:
                                                      @"%@文件已经删除，但相册索引没能保存。%@\n下次启动会自动忽略这个已不存在的项目；如果它仍出现在相册里，重新打开 App 即可。",
                                                      kindName, syncError ?: @"可能是存储空间不足。"]];
            }
            return;
        }

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIAlertController *failed = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"没法删除%@", kindName]
                                                                            message:@"文件可能正在被占用，或存储空间出了点问题。请稍后再试。"
                                                                     preferredStyle:UIAlertControllerStyleAlert];
            [failed addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
            [self presentViewController:failed animated:YES completion:nil];
        });
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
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
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) { return; }

        NSString *oldKey = item.url.lastPathComponent;
        NSString *oldBaseName = item.name;
        NSString *ext = item.fileExtension ?: @"";
        NSString *text = alert.textFields.firstObject.text ?: @"";
        NSString *reason = nil;
        BOOL ok = [[VPLibrary shared] renameItem:item toBaseName:text error:&reason];
        if (!ok) {
            [self presentRenameError:reason ?: @"改名失败"];
            return;
        }

        NSString *clean = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (ext.length > 0 && clean.pathExtension.length > 0 &&
            [clean.pathExtension caseInsensitiveCompare:ext] == NSOrderedSame) {
            clean = clean.stringByDeletingPathExtension;
        }
        NSString *newKey = ext.length > 0 ? [clean stringByAppendingPathExtension:ext] : clean;
        if (newKey.length > 0 && ![newKey isEqualToString:oldKey]) {
            NSString *syncError = nil;
            BOOL synced = [[VPAlbumStore shared] videoDidRenameFromKey:oldKey
                                                                   toKey:newKey
                                                               errorText:&syncError];
            if (!synced) {
                NSURL *newURL = [item.url.URLByDeletingLastPathComponent URLByAppendingPathComponent:newKey isDirectory:NO];
                VPVideoItem *renamed = [[VPLibrary shared] itemWithURL:newURL];
                BOOL rolledBack = renamed && [[VPLibrary shared] renameItem:renamed
                                                                 toBaseName:oldBaseName
                                                                      error:NULL];
                [self reloadAlbumItems];
                NSString *message = rolledBack
                    ? [NSString stringWithFormat:@"相册索引没能保存，%@已恢复原名。%@", item.isImage ? @"图片" : @"视频", syncError ?: @"可能是存储空间不足。"]
                    : [NSString stringWithFormat:@"%@已改名为「%@」，但相册索引没能保存。它可能会暂时从相册里消失，请重新把它加入相册。%@", item.isImage ? @"图片" : @"视频", newKey, syncError ?: @""];
                [self presentAlbumSyncErrorWithTitle:@"相册同步失败" message:message];
                return;
            }
        }
        [self reloadAlbumItems];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)presentRenameError:(NSString *)message {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"没法重命名"
                                                                       message:message
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    });
}

- (void)presentAlbumSyncErrorWithTitle:(NSString *)title message:(NSString *)message {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                       message:message
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    });
}

- (void)openDetailForItem:(VPVideoItem *)item {
    if (!item || item.isImage) { return; }
    VPDetailViewController *detail = [[VPDetailViewController alloc] initWithItem:item];
    [self.navigationController pushViewController:detail animated:YES];
}

- (void)removeItemFromAlbum:(VPVideoItem *)item {
    NSString *errorText = nil;
    BOOL ok = [[VPAlbumStore shared] removeVideoKey:item.url.lastPathComponent
                                       fromAlbumID:self.album.albumID
                                         errorText:&errorText];
    if (!ok) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"没法移出相册"
                                                                       message:errorText ?: @"请稍后再试。"
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    [self reloadAlbumItems];

    // 移出后如果已经不属于任何相册，就当场让它挑一个新相册；不然它会直接消失。
    NSString *key = item.url.lastPathComponent;
    if ([[VPAlbumStore shared] albumsContainingVideoKey:key].count > 0) { return; }
    if (self.presentedViewController) { return; }

    NSString *prompt = [NSString stringWithFormat:@"「%@」已移出，放进哪个相册？", item.name];
    NSString *originAlbumID = self.album.albumID;
    __weak typeof(self) weakSelf = self;
    VPAlbumPickerViewController *picker =
        [[VPAlbumPickerViewController alloc] initWithPrompt:prompt
                                             defaultAlbumID:nil
                                                 footerText:@"取消就把这个项目放回原来的相册。"
                                                  completion:^(VPAlbum * _Nullable album) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) { return; }
        if (!album) {
            // 取消移出 = 撤销这次操作，放回原相册，项目不会凭空消失。
            NSString *restoreError = nil;
            if (![[VPAlbumStore shared] addVideoKey:key toAlbumID:originAlbumID errorText:&restoreError]) {
                VPLogLine(@"Albums", @"移出取消后放回失败：%@", restoreError ?: @"未知原因");
            }
            [self reloadAlbumItems];
            return;
        }
        NSString *addError = nil;
        BOOL added = [[VPAlbumStore shared] addVideoKey:key toAlbumID:album.albumID errorText:&addError];
        [self reloadAlbumItems];
        if (!added) {
            [self presentAlbumOperationError:@"没能放进相册" message:addError ?: @"请稍后再试。"];
        }
    }];
    // 等右滑/长按菜单收完再弹，避免 present 被系统拒绝。
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self presentAlbumPickerWhenReady:picker attempt:0];
    });
}

#pragma mark - UITableView

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.items.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    VPVideoCell *cell = [tableView dequeueReusableCellWithIdentifier:@"video" forIndexPath:indexPath];
    [cell configureWithItem:self.items[indexPath.row]];
    cell.accessoryType = UITableViewCellAccessoryDetailButton;
    cell.tintColor = [VPTheme accent];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [self playItem:self.items[indexPath.row]];
}

- (void)tableView:(UITableView *)tableView accessoryButtonTappedForRowWithIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.row >= self.items.count) { return; }
    VPVideoItem *item = self.items[indexPath.row];

    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:item.name
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    if (item.isImage) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"查看图片" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf playItem:item]; });
        }]];
    } else {
        [sheet addAction:[UIAlertAction actionWithTitle:@"详情" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf openDetailForItem:item]; });
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"重命名" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf presentRenameForItem:item]; });
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"移出相册" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf removeItemFromAlbum:item]; });
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:(item.isImage ? @"删除图片" : @"删除视频") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf confirmDeleteItem:item]; });
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];

    UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
    if (cell) {
        sheet.popoverPresentationController.sourceView = cell;
        sheet.popoverPresentationController.sourceRect = cell.bounds;
    }
    [self presentViewController:sheet animated:YES completion:nil];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    VPVideoItem *item = self.items[indexPath.row];
    UIContextualAction *remove = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal
                                                                         title:@"移出相册"
                                                                       handler:^(UIContextualAction *action, UIView *sourceView, void (^completionHandler)(BOOL)) {
        completionHandler(YES);
        [self removeItemFromAlbum:item];
    }];
    remove.backgroundColor = [VPTheme accent];
    return [UISwipeActionsConfiguration configurationWithActions:@[remove]];
}

- (UIContextMenuConfiguration *)tableView:(UITableView *)tableView contextMenuConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath point:(CGPoint)point {
    VPVideoItem *item = self.items[indexPath.row];
    __weak typeof(self) weakSelf = self;
    return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil actionProvider:^UIMenu *(NSArray<UIMenuElement *> *suggestedActions) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) { return nil; }

        UIAction *detail = [UIAction actionWithTitle:(item.isImage ? @"查看图片" : @"详情")
                                              image:[UIImage systemImageNamed:(item.isImage ? @"photo" : @"info.circle")]
                                         identifier:nil
                                            handler:^(UIAction *action) {
            [self playItem:item];
        }];

        UIAction *rename = [UIAction actionWithTitle:@"重命名" image:[UIImage systemImageNamed:@"pencil"] identifier:nil handler:^(UIAction *action) {
            [self presentRenameForItem:item];
        }];

        NSMutableArray<UIMenuElement *> *children = [NSMutableArray arrayWithObjects:detail, rename, nil];
        UIAction *remove = [UIAction actionWithTitle:@"移出相册" image:[UIImage systemImageNamed:@"minus.circle"] identifier:nil handler:^(UIAction *action) {
            [self removeItemFromAlbum:item];
        }];
        [children addObject:remove];

        UIAction *delete = [UIAction actionWithTitle:(item.isImage ? @"删除图片" : @"删除视频") image:[UIImage systemImageNamed:@"trash"] identifier:nil handler:^(UIAction *action) {
            [self confirmDeleteItem:item];
        }];
        delete.attributes = UIMenuElementAttributesDestructive;
        [children addObject:delete];
        return [UIMenu menuWithTitle:item.name children:children];
    }];
}

@end
