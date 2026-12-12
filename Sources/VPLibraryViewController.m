#import "VPLibraryViewController.h"
#import "VPLibrary.h"
#import "VPTheme.h"
#import "VPPlayerViewController.h"
#import "VPImageViewController.h"
#import "VPSettingsViewController.h"
#import "VPPhotoImporter.h"
#import "VPLog.h"
#import "VPDiagnosticsViewController.h"
#import "VPAlbumStore.h"
#import "VPAlbum.h"
#import "VPAlbumGridCell.h"
#import "VPAlbumDetailViewController.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "VPAppDelegate.h"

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
@property (nonatomic, strong) NSLayoutConstraint *importCancelSpacing;
@property (nonatomic, strong, nullable) VPPhotoImporter *photoImporter;
@property (nonatomic) BOOL importCancelling;
@property (nonatomic) NSInteger importLoadingToken;
@property (nonatomic) BOOL didShowAlbumRecoveryAlert;
@property (nonatomic) BOOL importInProgress;
@property (nonatomic) BOOL filePickerPresented;
@property (nonatomic) BOOL pendingImportRetryScheduled;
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
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self processPendingOpenURLsIfNeeded];
    [self presentAlbumRecoveryIfNeeded];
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
    UIBarButtonItem *add = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"plus"]
                                                           style:UIBarButtonItemStylePlain
                                                          target:nil
                                                          action:nil];
    add.menu = [self importMenu];
    add.accessibilityLabel = @"添加内容";
    UIBarButtonItem *diagnostics = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"doc.text.magnifyingglass"]
                                                                    style:UIBarButtonItemStylePlain
                                                                   target:self
                                                                   action:@selector(diagnosticsTapped)];
    diagnostics.accessibilityLabel = @"诊断日志";
    // 数组顺序是从右往左排：诊断放在最左，单一「＋」靠右。
    // 新建相册与两个导入动作都收进这一个菜单，顶部只保留 3 个动作。
    self.navigationItem.rightBarButtonItems = @[settings, add, diagnostics];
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
    detail.text = @"点右上角 + 新建相册，或从相册 / 文件导入。\n导入的视频和图片会自动进入「未分类」相册。";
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

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[icon, title, detail, self.emptyActionButton]];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.spacing = 14;
    [stack setCustomSpacing:6 afterView:icon];
    [stack setCustomSpacing:22 afterView:detail];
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
        [self.emptyActionButton.heightAnchor constraintGreaterThanOrEqualToConstant:44]
    ]];
}

#pragma mark - 数据

- (void)reloadAlbums {
    NSMutableArray<NSString *> *allKeys = [NSMutableArray array];
    for (VPVideoItem *item in [VPLibrary shared].items) {
        [allKeys addObject:item.url.lastPathComponent];
    }

    NSArray<NSString *> *unclassifiedKeys = [[VPAlbumStore shared] unclassifiedVideoKeysForAllKeys:allKeys];
    NSMutableArray<VPAlbum *> *display = [NSMutableArray array];

    if (unclassifiedKeys.count > 0) {
        NSDictionary *dictionary = @{
            @"id": VPUnclassifiedAlbumID,
            @"name": @"未分类",
            @"videoKeys": unclassifiedKeys,
            @"createdAt": [NSDate distantPast]
        };
        VPAlbum *unclassified = [[VPAlbum alloc] initWithDictionary:dictionary];
        if (unclassified) { [display addObject:unclassified]; }
    }
    [display addObjectsFromArray:[VPAlbumStore shared].albums];

    self.displayAlbums = display;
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
        message = @"原来的相册索引无法读取，App 已把损坏文件备份，并以空相册启动。\n\n视频和图片文件还在 Videos / Images 文件夹，不会被删除；你可以重新建相册并把项目加回去。";
    } else {
        message = @"原来的相册索引无法读取，也没能完成备份，App 已从空相册启动。\n\n视频和图片文件还在 Videos / Images 文件夹，不会被删除；你可以重新建相册并把项目加回去。";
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
    if ([album.albumID isEqualToString:VPUnclassifiedAlbumID]) { return nil; }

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
                                                                            @"「%@」会被删除，里面的视频或图片不会被删除；没有归入其他相册的项目会回到「未分类」。",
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
        self.importCancelSpacing,

        [self.importCancelButton.topAnchor constraintEqualToAnchor:rule.bottomAnchor],
        [self.importCancelButton.leadingAnchor constraintEqualToAnchor:self.importCard.leadingAnchor constant:8],
        [self.importCancelButton.trailingAnchor constraintEqualToAnchor:self.importCard.trailingAnchor constant:-8],
        self.importCancelHeight,
        [self.importCard.bottomAnchor constraintEqualToAnchor:self.importCancelButton.bottomAnchor constant:6]
    ]];
}

#pragma mark - 播放 / 导入

- (void)playItem:(VPVideoItem *)item {
    if (!item || item.isImage) { return; }
    NSMutableArray<VPVideoItem *> *sequence = [NSMutableArray array];
    for (VPVideoItem *candidate in [VPLibrary shared].items) {
        if (!candidate.isImage) { [sequence addObject:candidate]; }
    }
    VPPlayerViewController *player = [[VPPlayerViewController alloc] initWithItem:item sequence:sequence];
    player.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:player animated:YES completion:nil];
}

- (UIMenu *)importMenu {
    __weak typeof(self) weakSelf = self;
    UIAction *album = [UIAction actionWithTitle:@"新建相册"
                                         image:[UIImage systemImageNamed:@"rectangle.stack.badge.plus"]
                                    identifier:nil
                                       handler:^(UIAction *action) {
        [weakSelf createAlbumTapped];
    }];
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
    // 单一「＋」菜单：先新建，再导入；三项都从这里进入。
    return [UIMenu menuWithTitle:@"" children:@[album, photos, files]];
}

- (BOOL)importIsBusy {
    return self.importInProgress || self.photoImporter != nil || self.filePickerPresented;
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
    [self handleImportURLs:urls move:YES];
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

- (void)importFromFiles {
    if ([self importIsBusy]) {
        [self showImportBusyAlertIfNeeded];
        return;
    }
    NSMutableArray<UTType *> *types = [NSMutableArray arrayWithObjects:UTTypeMovie, UTTypeVideo, UTTypeJPEG, UTTypePNG, UTTypeHEIC, nil];
    // Info.plist 里声明了 MKV/WebM 的导入类型；这里显式补上，避免不同系统的
    // UTType 数据库对自定义扩展名识别不一致。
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

- (void)importFromPhotos {
    if ([self importIsBusy]) {
        [self showImportBusyAlertIfNeeded];
        return;
    }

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

- (void)showImportBusyAlertIfNeeded {
    if (self.presentedViewController || self.importInProgress) { return; }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"正在导入"
                                                                   message:@"等这次导入完成后再试。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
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

- (void)finishPhotoImportWithItems:(NSArray<VPVideoItem *> *)added
                       failedCount:(NSInteger)failedCount
                         cancelled:(BOOL)cancelled {
    self.photoImporter = nil;
    self.importCancelling = NO;
    self.importLoadingToken += 1;
    [self endImport];
    [self reloadAlbums];

    if (added.count > 0) {
        [self.collectionView setContentOffset:CGPointMake(0, -self.collectionView.adjustedContentInset.top) animated:YES];
    }

    // 用户主动取消时只保留已经导入完成的项目，不再自动播放或弹失败提示。
    if (cancelled) { return; }

    if (failedCount > 0) {
        NSString *message = [NSString stringWithFormat:
                             @"%ld 个项目没能取到原片。\niCloud 里还没下载到本机的项目需要网络；相册里个别特殊格式也可能读不出来。",
                             (long)failedCount];
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"有项目没导入成功"
                                                                       message:message
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"复制日志" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [UIPasteboard generalPasteboard].string = VPLogFullText();
            VPLogLine(@"Log", @"导入失败弹窗里复制了日志");
        }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [self processPendingOpenURLsIfNeeded];
        }]];
        [self presentViewController:alert animated:YES completion:nil];
    } else if (added.count == 1) {
        [self openItemAfterImport:added.firstObject];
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

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    self.filePickerPresented = NO;
    if (urls.count == 0) { return; }
    [self handleImportURLs:urls move:NO];
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    self.filePickerPresented = NO;
    [self processPendingOpenURLsIfNeeded];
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

- (BOOL)beginImport {
    if (self.importInProgress) { return NO; }
    self.importInProgress = YES;
    [self showImportPanelTitle:@"正在导入"
                        detail:@"正在把文件复制进 App…"
                   determinate:NO
                   cancellable:NO];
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
    self.importOverlay.hidden = YES;
    [self.importSpinner stopAnimating];
    self.importCancelling = NO;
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
    [self handleImportURLs:urls move:YES];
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
        if (added.count > 0) {
            [self openItemAfterImport:added.firstObject];
        } else {
            [self presentImportRejectedAlert];
        }
    }];
}

#pragma mark - 设置 / 诊断

- (void)openItemAfterImport:(VPVideoItem *)item {
    if (!item) { return; }
    if (!item.isImage) {
        [self playItem:item];
        return;
    }
    NSMutableArray<VPVideoItem *> *images = [NSMutableArray array];
    NSUInteger start = 0;
    for (VPVideoItem *candidate in [VPLibrary shared].items) {
        if (!candidate.isImage) { continue; }
        if ([candidate.url.path isEqualToString:item.url.path]) { start = images.count; }
        [images addObject:candidate];
    }
    VPImageViewController *viewer = [[VPImageViewController alloc] initWithItems:images startIndex:start];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:viewer];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    nav.navigationBar.barStyle = UIBarStyleBlack;
    [self presentViewController:nav animated:YES completion:nil];
}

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
