#import "VPLibraryViewController.h"
#import "VPLibrary.h"
#import "VPTheme.h"
#import "VPPlayerViewController.h"
#import "VPImageViewController.h"
#import "VPSettingsViewController.h"
#import "VPLog.h"
#import "VPDiagnosticsViewController.h"
#import "VPAlbumStore.h"
#import "VPAlbum.h"
#import "VPAlbumGridCell.h"
#import "VPAlbumDetailViewController.h"
#import "VPAlbumPickerViewController.h"
#import "VPPhotoImporter.h"
#import "VPAppDelegate.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface VPLibraryViewController () <UICollectionViewDataSource, UICollectionViewDelegate, UIDocumentPickerDelegate>
@property (nonatomic, strong) UICollectionView *collectionView;
@property (nonatomic, strong) UICollectionViewFlowLayout *collectionLayout;
@property (nonatomic) CGFloat lastCollectionWidth;
@property (nonatomic, strong) NSArray<VPAlbum *> *displayAlbums;
@property (nonatomic, strong) UIView *emptyView;
@property (nonatomic, strong) UIButton *emptyActionButton;
@property (nonatomic, strong) UIView *importOverlay;
@property (nonatomic, strong) UIView *importCard;
@property (nonatomic, strong) UILabel *importTitleLabel;
@property (nonatomic, strong) UILabel *importDetailLabel;
@property (nonatomic, strong) UIProgressView *importProgressView;
@property (nonatomic, strong) UIActivityIndicatorView *importSpinner;
@property (nonatomic, strong) UIButton *importCancelButton;
@property (nonatomic, strong) NSLayoutConstraint *importCancelHeight;
@property (nonatomic, strong, nullable) VPPhotoImporter *photoImporter;
@property (nonatomic) BOOL importCancelling;
@property (nonatomic) NSInteger importLoadingToken;
@property (nonatomic) NSInteger importOverlayToken;
@property (nonatomic) BOOL filePickerPresented;
@property (nonatomic) BOOL didShowAlbumRecoveryAlert;
@property (nonatomic) BOOL importInProgress;
@property (nonatomic) BOOL pendingImportRetryScheduled;
@property (nonatomic) NSInteger lastUnassignedPromptCount;
@property (nonatomic, strong) UIButton *emptyImportButton;
@end

@implementation VPLibraryViewController

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return UIInterfaceOrientationMaskPortrait;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [VPTheme background];
    self.title = @"相册";

    [self configureNavigationBar];
    [self buildCollectionView];
    [self buildEmptyView];
    [self buildImportOverlay];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(albumsChanged:)
                                                 name:VPAlbumStoreDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(handleImportNotification:)
                                                 name:@"VPImportExternalFiles"
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(libraryDidReload:)
                                                 name:VPLibraryDidReloadNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(appDidEnterBackground:)
                                                 name:UIApplicationDidEnterBackgroundNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(appDidBecomeActive:)
                                                 name:UIApplicationDidBecomeActiveNotification
                                               object:nil];
}

- (void)appDidBecomeActive:(NSNotification *)note {
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        [weakSelf presentUnassignedPromptIfNeeded];
    });
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self processPendingOpenURLsIfNeeded];
    [self presentAlbumRecoveryIfNeeded];
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        [weakSelf presentUnassignedPromptIfNeeded];
    });
}

- (void)appDidEnterBackground:(NSNotification *)note {
    // 每次回到前台最多提醒一次，不在前后台切换间反复弹。
    self.lastUnassignedPromptCount = 0;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    VPLogSetContext(@"相册首页");
    [self.navigationController setNavigationBarHidden:NO animated:animated];
    [[VPLibrary shared] reload];
    [self reloadAlbums];
    [self applyNavBarAppearance];
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat width = self.collectionView.bounds.size.width;
    if (width <= 0 || fabs(width - self.lastCollectionWidth) < 0.5) { return; }
    self.lastCollectionWidth = width;

    CGFloat side = 16;
    CGFloat gap = 12;
    CGFloat itemWidth = floor((width - side * 2 - gap) / 2.0);
    self.collectionLayout.itemSize = CGSizeMake(itemWidth, itemWidth);
    [self.collectionLayout invalidateLayout];
}

#pragma mark - 导航栏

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

    UIBarButtonItem *settings = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"gearshape"]
                                                                style:UIBarButtonItemStylePlain
                                                               target:self
                                                               action:@selector(openSettings)];
    UIBarButtonItem *add = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"rectangle.stack.badge.plus"]
                                                           style:UIBarButtonItemStylePlain
                                                          target:self
                                                          action:@selector(createAlbumTapped)];
    add.accessibilityLabel = @"新建相册";
    UIBarButtonItem *diagnostics = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"doc.text.magnifyingglass"]
                                                                    style:UIBarButtonItemStylePlain
                                                                   target:self
                                                                   action:@selector(diagnosticsTapped)];
    diagnostics.accessibilityLabel = @"诊断日志";
    UIBarButtonItem *import = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"square.and.arrow.down"]
                                                               style:UIBarButtonItemStylePlain
                                                              target:nil
                                                              action:nil];
    import.menu = [self importMenu];
    import.accessibilityLabel = @"导入图片或视频";
    // 数组顺序是从右往左排：诊断最左，导入、新建相册、设置依次靠右。
    self.navigationItem.rightBarButtonItems = @[settings, add, import, diagnostics];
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
    self.navigationController.navigationBar.prefersLargeTitles = YES;
}

#pragma mark - 界面

- (void)buildCollectionView {
    self.collectionLayout = [[UICollectionViewFlowLayout alloc] init];
    self.collectionLayout.minimumInteritemSpacing = 12;
    self.collectionLayout.minimumLineSpacing = 12;
    self.collectionLayout.sectionInset = UIEdgeInsetsMake(4, 16, 24, 16);

    self.collectionView = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:self.collectionLayout];
    self.collectionView.translatesAutoresizingMaskIntoConstraints = NO;
    self.collectionView.backgroundColor = [VPTheme background];
    self.collectionView.dataSource = self;
    self.collectionView.delegate = self;
    self.collectionView.alwaysBounceVertical = YES;
    [self.collectionView registerClass:[VPAlbumGridCell class] forCellWithReuseIdentifier:@"album"];
    [self.view addSubview:self.collectionView];

    [NSLayoutConstraint activateConstraints:@[
        [self.collectionView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.collectionView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.collectionView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.collectionView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];
}

- (void)buildEmptyView {
    self.emptyView = [[UIView alloc] init];
    self.emptyView.translatesAutoresizingMaskIntoConstraints = NO;
    self.emptyView.hidden = YES;

    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"rectangle.stack.badge.plus"]];
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    icon.tintColor = [UIColor colorWithWhite:1 alpha:0.28];
    icon.contentMode = UIViewContentModeScaleAspectFit;

    UILabel *title = [[UILabel alloc] init];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    title.text = @"还没有相册";
    title.font = [UIFont systemFontOfSize:20 weight:UIFontWeightSemibold];
    title.textColor = [UIColor whiteColor];
    title.textAlignment = NSTextAlignmentCenter;

    UILabel *detail = [[UILabel alloc] init];
    detail.translatesAutoresizingMaskIntoConstraints = NO;
    detail.text = @"先新建一个相册；也可以直接导入，\n导入时再选放进哪个相册。";
    detail.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    detail.textColor = [VPTheme secondaryLabel];
    detail.numberOfLines = 0;
    detail.textAlignment = NSTextAlignmentCenter;

    self.emptyActionButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.emptyActionButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.emptyActionButton setTitle:@"新建相册" forState:UIControlStateNormal];
    self.emptyActionButton.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    [self.emptyActionButton setTitleColor:[UIColor blackColor] forState:UIControlStateNormal];
    self.emptyActionButton.backgroundColor = [UIColor whiteColor];
    self.emptyActionButton.layer.cornerRadius = 22;
    self.emptyActionButton.contentEdgeInsets = UIEdgeInsetsMake(11, 26, 11, 26);
    [self.emptyActionButton addTarget:self action:@selector(createAlbumTapped) forControlEvents:UIControlEventTouchUpInside];

    self.emptyImportButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.emptyImportButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.emptyImportButton setTitle:@"导入图片或视频" forState:UIControlStateNormal];
    self.emptyImportButton.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    [self.emptyImportButton setTitleColor:[VPTheme accent] forState:UIControlStateNormal];
    self.emptyImportButton.menu = [self importMenu];
    self.emptyImportButton.showsMenuAsPrimaryAction = YES;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[icon, title, detail, self.emptyActionButton, self.emptyImportButton]];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.spacing = 14;
    [stack setCustomSpacing:6 afterView:icon];
    [stack setCustomSpacing:22 afterView:detail];
    [stack setCustomSpacing:6 afterView:self.emptyActionButton];
    [self.emptyView addSubview:stack];
    [self.view addSubview:self.emptyView];

    [NSLayoutConstraint activateConstraints:@[
        [self.emptyView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:32],
        [self.emptyView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-32],
        [self.emptyView.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor constant:-20],

        [icon.widthAnchor constraintEqualToConstant:64],
        [icon.heightAnchor constraintEqualToConstant:64],
        [stack.leadingAnchor constraintEqualToAnchor:self.emptyView.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:self.emptyView.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:self.emptyView.topAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:self.emptyView.bottomAnchor],
        [self.emptyActionButton.heightAnchor constraintGreaterThanOrEqualToConstant:44],
        [self.emptyImportButton.heightAnchor constraintGreaterThanOrEqualToConstant:44]
    ]];
}

#pragma mark - 数据

- (void)reloadAlbums {
    self.displayAlbums = [VPAlbumStore shared].albums;
    [self.collectionView reloadData];
    [self updateEmptyState];
}

- (void)updateEmptyState {
    BOOL empty = self.displayAlbums.count == 0;
    self.emptyView.hidden = !empty;
    self.collectionView.hidden = empty;
}

- (void)presentAlbumRecoveryIfNeeded {
    if (self.didShowAlbumRecoveryAlert) { return; }
    VPAlbumStore *store = [VPAlbumStore shared];
    if (!store.didRecoverFromCorruptData) { return; }
    if (self.presentedViewController || !self.importOverlay.hidden) { return; }

    self.didShowAlbumRecoveryAlert = YES;
    NSURL *backupURL = store.corruptBackupURL;
    BOOL hasBackup = backupURL && [[NSFileManager defaultManager] fileExistsAtPath:backupURL.path];

    NSString *message;
    if (hasBackup) {
        message = @"原来的相册索引无法读取，App 已把损坏文件备份，并以空相册启动。\n\n视频和图片文件还在 Videos / Images 文件夹，不会被删除；你可以重新建相册，再进入相册用右上角 + 从系统相册或文件重新导入。";
    } else {
        message = @"原来的相册索引无法读取，也没能完成备份，App 已从空相册启动。\n\n视频和图片文件还在 Videos / Images 文件夹，不会被删除；你可以重新建相册，再进入相册用右上角 + 从系统相册或文件重新导入。";
    }

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"相册索引损坏"
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    if (hasBackup) {
        __weak typeof(self) weakSelf = self;
        [alert addAction:[UIAlertAction actionWithTitle:@"导出损坏备份" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) self = weakSelf;
                if (!self) { return; }
                UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[backupURL]
                                                                                  applicationActivities:nil];
                [self presentViewController:share animated:YES completion:nil];
            });
        }]];
    }
    [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
    VPLogLine(@"Albums", @"已提示相册索引损坏，备份=%@", hasBackup ? backupURL.lastPathComponent : @"无");
}

- (nullable VPVideoItem *)coverItemForAlbum:(VPAlbum *)album
                                  videoCount:(NSUInteger *)videoCount
                                  imageCount:(NSUInteger *)imageCount {
    NSSet<NSString *> *keys = [NSSet setWithArray:album.videoKeys];
    VPVideoItem *best = nil;
    NSUInteger videos = 0;
    NSUInteger images = 0;
    for (VPVideoItem *item in [VPLibrary shared].items) {
        if (![keys containsObject:item.url.lastPathComponent]) { continue; }
        if (item.isImage) { images += 1; } else { videos += 1; }
        if (!best) {
            best = item;
            continue;
        }
        NSDate *date = item.modifiedAt;
        NSDate *bestDate = best.modifiedAt;
        if (date && (!bestDate || [date compare:bestDate] == NSOrderedDescending)) {
            best = item;
        }
    }
    if (videoCount) { *videoCount = videos; }
    if (imageCount) { *imageCount = images; }
    return best;
}

- (void)libraryDidReload:(NSNotification *)note {
    [self reloadAlbums];
}

- (void)albumsChanged:(NSNotification *)note {
    [self reloadAlbums];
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

        NSUInteger index = [self.displayAlbums indexOfObjectIdenticalTo:album];
        if (index != NSNotFound) {
            NSIndexPath *path = [NSIndexPath indexPathForItem:index inSection:0];
            [self.collectionView scrollToItemAtIndexPath:path
                                        atScrollPosition:UICollectionViewScrollPositionCenteredVertically
                                                animated:YES];
        }

        UIImpactFeedbackGenerator *feedback = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
        [feedback impactOccurred];
        VPLogLine(@"Albums", @"首页新建相册：%@", album.name);
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)presentCreateError:(NSString *)message {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"没法新建相册"
                                                                       message:message
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    });
}

#pragma mark - UICollectionView

- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section {
    return self.displayAlbums.count;
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)collectionView cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    VPAlbumGridCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:@"album" forIndexPath:indexPath];
    VPAlbum *album = self.displayAlbums[indexPath.item];
    NSUInteger videoCount = 0;
    NSUInteger imageCount = 0;
    VPVideoItem *coverItem = [self coverItemForAlbum:album videoCount:&videoCount imageCount:&imageCount];
    cell.moreMenu = [self albumActionMenuForAlbum:album];
    [cell configureWithAlbum:album coverItem:coverItem videoCount:videoCount imageCount:imageCount];
    return cell;
}

- (BOOL)collectionView:(UICollectionView *)collectionView shouldSelectItemAtIndexPath:(NSIndexPath *)indexPath {
    VPAlbumGridCell *cell = (VPAlbumGridCell *)[collectionView cellForItemAtIndexPath:indexPath];
    return !(cell && [cell isMoreTouchActive]);
}

- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
    VPAlbum *album = self.displayAlbums[indexPath.item];
    VPAlbumDetailViewController *detail = [[VPAlbumDetailViewController alloc] initWithAlbum:album];
    [self.navigationController pushViewController:detail animated:YES];
}

- (nullable NSArray<UIMenuElement *> *)albumMenuActionsForAlbum:(VPAlbum *)album {
    __weak typeof(self) weakSelf = self;
    UIAction *rename = [UIAction actionWithTitle:@"重命名相册"
                                           image:[UIImage systemImageNamed:@"pencil"]
                                      identifier:nil
                                         handler:^(UIAction *action) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) { return; }
        [self presentRenameAlbum:album];
    }];
    UIAction *delete = [UIAction actionWithTitle:@"删除相册"
                                           image:[UIImage systemImageNamed:@"trash"]
                                      identifier:nil
                                         handler:^(UIAction *action) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) { return; }
        [self confirmDeleteAlbum:album];
    }];
    delete.attributes = UIMenuElementAttributesDestructive;
    return @[rename, delete];
}

- (nullable UIMenu *)albumActionMenuForAlbum:(VPAlbum *)album {
    NSArray<UIMenuElement *> *actions = [self albumMenuActionsForAlbum:album];
    if (actions.count == 0) { return nil; }
    return [UIMenu menuWithTitle:@"" children:actions];
}

- (UIContextMenuConfiguration *)collectionView:(UICollectionView *)collectionView contextMenuConfigurationForItemAtIndexPath:(NSIndexPath *)indexPath point:(CGPoint)point {
    if (indexPath.item >= self.displayAlbums.count) { return nil; }
    VPAlbum *album = self.displayAlbums[indexPath.item];
    NSArray<UIMenuElement *> *actions = [self albumMenuActionsForAlbum:album];
    if (actions.count == 0) { return nil; }

    return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil actionProvider:^UIMenu *(NSArray<UIMenuElement *> *suggestedActions) {
        return [UIMenu menuWithTitle:album.name children:actions];
    }];
}

- (void)presentRenameAlbum:(VPAlbum *)album {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"重命名相册"
                                                                   message:@"只改相册名称，视频或图片文件不会移动。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.text = album.name;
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
        BOOL ok = [[VPAlbumStore shared] renameAlbumWithID:album.albumID
                                                    toName:text
                                                 errorText:&errorText];
        if (!ok) {
            [self presentAlbumOperationError:@"没法重命名相册" message:errorText ?: @"请稍后再试。"];
            return;
        }
        [self reloadAlbums];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)confirmDeleteAlbum:(VPAlbum *)album {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"删除相册？"
                                                                   message:[NSString stringWithFormat:
                                                                            @"「%@」会被删除，里面的视频或图片不会被删除；没有归入其他相册的项目会先隐藏，随后会请你给它选一个新相册。",
                                                                            album.name]
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"删除相册" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) { return; }
        NSString *errorText = nil;
        BOOL ok = [[VPAlbumStore shared] deleteAlbumWithID:album.albumID errorText:&errorText];
        if (!ok) {
            [self presentAlbumOperationError:@"没法删除相册" message:errorText ?: @"请稍后再试。"];
            return;
        }
        [self reloadAlbums];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self presentUnassignedPromptIfNeeded];
        });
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

#pragma mark - 导入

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

- (BOOL)importIsBusy {
    return self.importInProgress || self.photoImporter != nil || self.filePickerPresented;
}

- (void)importFromPhotos {
    if ([self importIsBusy] || self.presentedViewController) { return; }
    VPPhotoImporter *importer = [[VPPhotoImporter alloc] init];
    self.photoImporter = importer;
    self.importInProgress = YES;
    self.importCancelling = NO;
    self.importLoadingToken += 1;
    self.importOverlayToken += 1;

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

- (void)finishPhotoImportWithItems:(NSArray<VPVideoItem *> *)added
                       failedCount:(NSInteger)failedCount
                         cancelled:(BOOL)cancelled {
    self.photoImporter = nil;
    self.importCancelling = NO;
    self.importLoadingToken += 1;
    [self endImport];

    if (added.count == 0) {
        if (failedCount > 0 && !cancelled) { [self presentImportFailureCount:failedCount]; }
        return;
    }
    [self promptAlbumForImportedItems:added failedCount:failedCount];
}

/// 导入完成后必须先选一个相册；取消就把这次刚拷进来的文件删掉，不留半截数据。
- (void)promptAlbumForImportedItems:(NSArray<VPVideoItem *> *)items failedCount:(NSInteger)failedCount {
    if (items.count == 0) { return; }
    NSString *prompt = items.count == 1
        ? @"把这个项目放进哪个相册？"
        : [NSString stringWithFormat:@"把这 %ld 个项目放进哪个相册？", (long)items.count];
    __weak typeof(self) weakSelf = self;
    VPAlbumPickerViewController *picker =
        [[VPAlbumPickerViewController alloc] initWithPrompt:prompt
                                             defaultAlbumID:nil
                                                 footerText:@"取消就放弃这次导入，刚导入的文件会被删除。"
                                                  completion:^(VPAlbum * _Nullable album) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) { return; }
        if (!album) {
            NSUInteger removed = [[VPLibrary shared] deleteItemsAtURLs:[self URLsForItems:items]];
            [self reloadAlbums];
            VPLogLine(@"Import", @"取消选相册，回滚删除 %lu 个文件", (unsigned long)removed);
            return;
        }

        NSMutableArray<NSString *> *keys = [NSMutableArray array];
        for (VPVideoItem *item in items) { [keys addObject:item.url.lastPathComponent]; }
        NSString *errorText = nil;
        BOOL ok = [[VPAlbumStore shared] addVideoKeys:keys toAlbumID:album.albumID errorText:&errorText];
        [self reloadAlbums];
        if (!ok) {
            [self presentAlbumOperationError:@"导入完成，但加入相册失败"
                                       message:errorText ?: @"文件已经导入媒体库，请重新选一次相册。"];
            return;
        }
        VPLogLine(@"Import", @"%lu 个导入项目加入相册「%@」", (unsigned long)items.count, album.name);
        if (failedCount > 0) { [self presentImportFailureCount:failedCount]; }
    }];
    [self presentAlbumPickerWhenReady:picker attempt:0];
}

/// 文件选择器/其它浮层还没收完时 present 会被系统拒绝，这里小步重试到窗口干净为止。
- (void)presentAlbumPickerWhenReady:(VPAlbumPickerViewController *)picker attempt:(NSInteger)attempt {
    if (self.view.window == nil) { return; }
    if (self.navigationController && self.navigationController.visibleViewController != self) { return; }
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

- (void)importFromFiles {
    if ([self importIsBusy] || self.presentedViewController) { return; }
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
    self.filePickerPresented = YES;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    self.filePickerPresented = NO;
    if (urls.count == 0) {
        [self processPendingOpenURLsIfNeeded];
        return;
    }
    [self beginFileImportWithURLs:urls];
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    self.filePickerPresented = NO;
    [self processPendingOpenURLsIfNeeded];
}

- (void)beginFileImportWithURLs:(NSArray<NSURL *> *)urls {
    if (urls.count == 0) { return; }
    if (![self beginImport]) { return; }
    __weak typeof(self) weakSelf = self;
    [[VPLibrary shared] importURLs:urls moveFile:NO completion:^(NSArray<VPVideoItem *> *added) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) { return; }
        [self endImport];
        [self reloadAlbums];
        if (added.count == 0) {
            [self presentImportRejectedAlert];
            return;
        }
        NSInteger failed = MAX(0, (NSInteger)urls.count - (NSInteger)added.count);
        [self promptAlbumForImportedItems:added failedCount:failed];
    }];
}

/// 外部文件可能在任意页面被打开；等当前导入/播放/选择器结束后再消费，
/// 不丢掉用户刚用「文件」或隔空投送发进来的媒体文件。
- (void)processPendingOpenURLsIfNeeded {
    NSMutableArray<NSURL *> *pending = [VPAppDelegate pendingOpenURLs];
    if ([self importIsBusy] || self.presentedViewController) {
        if (pending.count > 0) { [self schedulePendingOpenURLsRetry]; }
        return;
    }
    if (pending.count == 0) { return; }
    NSArray<NSURL *> *urls = [pending copy];
    [pending removeAllObjects];
    [self handleImportURLs:urls move:NO];
}

- (void)schedulePendingOpenURLsRetry {
    if (self.pendingImportRetryScheduled) { return; }
    if ([VPAppDelegate pendingOpenURLs].count == 0) { return; }
    self.pendingImportRetryScheduled = YES;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) { return; }
        self.pendingImportRetryScheduled = NO;
        [self processPendingOpenURLsIfNeeded];
    });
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
    [self setNavButtonsEnabled:NO];
}

- (BOOL)beginImport {
    if (self.importInProgress) { return NO; }
    self.importInProgress = YES;
    self.importOverlayToken += 1;
    NSInteger token = self.importOverlayToken;
    [self setNavButtonsEnabled:NO];
    // 小文件往往几十毫秒就复制完，晚一点再显示浮层，避免界面闪一下。
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || !self.importInProgress || self.importOverlayToken != token) { return; }
        [self showImportPanelTitle:@"正在导入"
                            detail:@"正在把文件复制进 App…"
                       determinate:NO
                       cancellable:NO];
    });
    return YES;
}

- (void)presentImportRejectedAlert {
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) { return; }
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"没有可导入的项目"
                                                                       message:@"所选文件不是支持的格式，或文件读取失败。支持视频（MP4、MOV、MKV、WebM、AVI 等）和图片（JPG、PNG、HEIC）。"
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [self processPendingOpenURLsIfNeeded];
        }]];
        [self presentViewController:alert animated:YES completion:nil];
    });
}

- (void)endImport {
    self.importInProgress = NO;
    self.importOverlayToken += 1;
    self.importOverlay.hidden = YES;
    self.importCancelHeight.constant = 0;
    [self.importSpinner stopAnimating];
    [self setNavButtonsEnabled:YES];

    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf processPendingOpenURLsIfNeeded];
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf presentAlbumRecoveryIfNeeded];
    });
}

- (void)handleImportNotification:(NSNotification *)note {
    NSArray<NSURL *> *urls = note.object;
    if (urls.count == 0) { return; }
    // 导入、播放或选择器进行中：URL 继续留在 pendingOpenURLs，等当前界面收尾。
    if ([self importIsBusy] || self.presentedViewController) {
        [self schedulePendingOpenURLsRetry];
        return;
    }
    [[VPAppDelegate pendingOpenURLs] removeObjectsInArray:urls];
    // 外部文件一律复制，不移动原件：取消选相册时会删掉这次导入的副本，
    // 若用移动就会把「文件」或隔空投送里的原件一起删掉。
    [self handleImportURLs:urls move:NO];
}

- (void)handleImportURLs:(NSArray<NSURL *> *)urls move:(BOOL)move {
    if (urls.count == 0) { return; }
    if (![self beginImport]) {
        if (move) { [[VPAppDelegate pendingOpenURLs] addObjectsFromArray:urls]; }
        return;
    }
    __weak typeof(self) weakSelf = self;
    [[VPLibrary shared] importURLs:urls moveFile:move completion:^(NSArray<VPVideoItem *> *added) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) { return; }
        [self endImport];
        [self reloadAlbums];
        if (added.count == 0) {
            [self presentImportRejectedAlert];
            return;
        }
        NSInteger failed = MAX(0, (NSInteger)urls.count - (NSInteger)added.count);
        [self promptAlbumForImportedItems:added failedCount:failed];
    }];
}

/// 库里存在不属于任何相册的文件（旧「未分类」、移出相册、外部文件）时，
/// 回到前台就让他们挑一个相册；不选就继续藏着，不自动归类。
- (void)presentUnassignedPromptIfNeeded {
    if (self.view.window == nil) { return; }
    if (self.navigationController && self.navigationController.visibleViewController != self) { return; }
    if ([self importIsBusy] || self.presentedViewController) { return; }

    NSMutableArray<NSString *> *allKeys = [NSMutableArray array];
    for (VPVideoItem *item in [VPLibrary shared].items) {
        [allKeys addObject:item.url.lastPathComponent];
    }
    NSArray<NSString *> *keys = [[VPAlbumStore shared] keysWithoutAlbumForAllKeys:allKeys];
    if (keys.count == 0) {
        self.lastUnassignedPromptCount = 0;
        return;
    }
    // 同一批未归类项目只提醒一次：用户点过取消就不再纠缠；新增或减少时再问。
    if ((NSInteger)keys.count == self.lastUnassignedPromptCount) { return; }
    self.lastUnassignedPromptCount = (NSInteger)keys.count;
    NSString *prompt = keys.count == 1
        ? @"有 1 个项目还没有相册"
        : [NSString stringWithFormat:@"有 %ld 个项目还没有相册", (long)keys.count];
    __weak typeof(self) weakSelf = self;
    VPAlbumPickerViewController *picker =
        [[VPAlbumPickerViewController alloc] initWithPrompt:prompt
                                             defaultAlbumID:nil
                                                 footerText:@"取消就暂时不归类，下次打开 App 再提醒你。"
                                                  completion:^(VPAlbum * _Nullable album) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || !album) { return; }
        NSString *errorText = nil;
        BOOL ok = [[VPAlbumStore shared] addVideoKeys:keys toAlbumID:album.albumID errorText:&errorText];
        [self reloadAlbums];
        if (!ok) {
            [self presentAlbumOperationError:@"没能加入相册" message:errorText ?: @"请稍后再试。"];
        }
    }];
    [picker presentFromViewController:self];
}

#pragma mark - 设置 / 诊断


- (void)diagnosticsTapped {
    VPDiagnosticsViewController *diagnostics = [[VPDiagnosticsViewController alloc] initWithNibName:nil bundle:nil];
    [self.navigationController pushViewController:diagnostics animated:YES];
}

- (void)openSettings {
    VPSettingsViewController *settings = [[VPSettingsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:settings];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    nav.navigationBar.barStyle = UIBarStyleBlack;
    [self presentViewController:nav animated:YES completion:nil];
}

@end
