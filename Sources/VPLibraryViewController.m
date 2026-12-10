#import "VPLibraryViewController.h"
#import "VPLibrary.h"
#import "VPTheme.h"
#import "VPPlayerViewController.h"
#import "VPSettingsViewController.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "VPAppDelegate.h"

#pragma mark - 单元格

@interface VPVideoCell : UITableViewCell
@property (nonatomic, strong) UIImageView *thumbnail;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *detailLabel;
@property (nonatomic, strong) UIView *progressTrack;
@property (nonatomic, strong) UIView *progressFill;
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

        _progressTrack = [[UIView alloc] init];
        _progressTrack.translatesAutoresizingMaskIntoConstraints = NO;
        _progressTrack.backgroundColor = [UIColor colorWithWhite:1 alpha:0.14];
        _progressTrack.layer.cornerRadius = 1.5;
        _progressTrack.hidden = YES;
        [self.contentView addSubview:_progressTrack];

        _progressFill = [[UIView alloc] init];
        _progressFill.translatesAutoresizingMaskIntoConstraints = NO;
        _progressFill.backgroundColor = [VPTheme accent];
        _progressFill.layer.cornerRadius = 1.5;
        [_progressTrack addSubview:_progressFill];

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
            [_detailLabel.topAnchor constraintEqualToAnchor:_nameLabel.bottomAnchor constant:3],

            [_progressTrack.leadingAnchor constraintEqualToAnchor:_nameLabel.leadingAnchor],
            [_progressTrack.widthAnchor constraintEqualToConstant:120],
            [_progressTrack.heightAnchor constraintEqualToConstant:3],
            [_progressTrack.topAnchor constraintEqualToAnchor:_detailLabel.bottomAnchor constant:6]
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

    double progress = [[VPLibrary shared] progressForItem:item];
    double duration = item.duration;
    if (progress > 1 && duration > 0) {
        double ratio = MIN(MAX(progress / duration, 0), 1);
        self.progressTrack.hidden = NO;
        for (NSLayoutConstraint *constraint in self.progressFill.constraints) {
            constraint.active = NO;
        }
        NSLayoutConstraint *fill = [self.progressFill.widthAnchor constraintEqualToAnchor:self.progressTrack.widthAnchor
                                                                              multiplier:MAX(ratio, 0.02)];
        fill.active = YES;
    } else {
        self.progressTrack.hidden = YES;
    }
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.thumbnail.image = nil;
    self.placeholderIcon.hidden = NO;
    self.progressTrack.hidden = YES;
}

@end

#pragma mark - 视频库

@interface VPLibraryViewController () <UITableViewDataSource, UITableViewDelegate, UIDocumentPickerDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIView *emptyView;
@property (nonatomic, strong) UIView *importOverlay;
@property (nonatomic, strong) UIActivityIndicatorView *importSpinner;
@property (nonatomic, strong) UILabel *importLabel;
@end

@implementation VPLibraryViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [VPTheme background];
    self.title = @"视频";

    [self configureNavigationBar];
    [self buildTableView];
    [self buildEmptyView];
    [self buildImportOverlay];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(libraryItemUpdated:)
                                                 name:@"VPLibraryItemUpdated"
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

    UIBarButtonItem *settings = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"gearshape"]
                                                                style:UIBarButtonItemStylePlain
                                                               target:self
                                                               action:@selector(openSettings)];
    UIBarButtonItem *add = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"plus"]
                                                           style:UIBarButtonItemStylePlain
                                                          target:self
                                                          action:@selector(importTapped)];
    UIBarButtonItem *sort = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"arrow.up.arrow.down"]
                                                             style:UIBarButtonItemStylePlain
                                                            target:self
                                                            action:@selector(sortTapped)];
    self.navigationItem.rightBarButtonItems = @[settings, add, sort];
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

    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"play.rectangle.on.rectangle"]];
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    icon.tintColor = [UIColor colorWithWhite:1 alpha:0.28];
    icon.contentMode = UIViewContentModeScaleAspectFit;

    UILabel *title = [[UILabel alloc] init];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    title.text = @"还没有视频";
    title.font = [UIFont systemFontOfSize:20 weight:UIFontWeightSemibold];
    title.textColor = [UIColor whiteColor];
    title.textAlignment = NSTextAlignmentCenter;

    UILabel *detail = [[UILabel alloc] init];
    detail.translatesAutoresizingMaskIntoConstraints = NO;
    detail.text = @"点右上角 + 从「文件」导入。\n也可以在「文件」App 里把视频拖进「视频播放器」文件夹，\n或者用数据线在电脑的 Finder 里直接拖进来。";
    detail.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    detail.textColor = [VPTheme secondaryLabel];
    detail.numberOfLines = 0;
    detail.textAlignment = NSTextAlignmentCenter;

    UIButton *importButton = [UIButton buttonWithType:UIButtonTypeSystem];
    importButton.translatesAutoresizingMaskIntoConstraints = NO;
    [importButton setTitle:@"导入视频" forState:UIControlStateNormal];
    importButton.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    [importButton setTitleColor:[UIColor blackColor] forState:UIControlStateNormal];
    importButton.backgroundColor = [UIColor whiteColor];
    importButton.layer.cornerRadius = 22;
    importButton.contentEdgeInsets = UIEdgeInsetsMake(11, 26, 11, 26);
    [importButton addTarget:self action:@selector(importTapped) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[icon, title, detail, importButton]];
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
        [self.emptyView.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor constant:-40],
        [icon.widthAnchor constraintEqualToConstant:64],
        [icon.heightAnchor constraintEqualToConstant:64],
        [stack.leadingAnchor constraintEqualToAnchor:self.emptyView.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:self.emptyView.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:self.emptyView.topAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:self.emptyView.bottomAnchor]
    ]];
}

- (void)buildImportOverlay {
    self.importOverlay = [[UIView alloc] init];
    self.importOverlay.translatesAutoresizingMaskIntoConstraints = NO;
    self.importOverlay.backgroundColor = [UIColor colorWithWhite:0 alpha:0.62];
    self.importOverlay.hidden = YES;

    UIView *card = [[UIView alloc] init];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = [VPTheme card];
    card.layer.cornerRadius = 16;
    card.layer.cornerCurve = kCACornerCurveContinuous;

    self.importSpinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.importSpinner.translatesAutoresizingMaskIntoConstraints = NO;
    self.importSpinner.color = [UIColor whiteColor];

    self.importLabel = [[UILabel alloc] init];
    self.importLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.importLabel.text = @"正在导入…";
    self.importLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    self.importLabel.textColor = [UIColor whiteColor];

    [card addSubview:self.importSpinner];
    [card addSubview:self.importLabel];
    [self.importOverlay addSubview:card];
    [self.view addSubview:self.importOverlay];

    [NSLayoutConstraint activateConstraints:@[
        [self.importOverlay.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.importOverlay.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.importOverlay.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.importOverlay.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [card.centerXAnchor constraintEqualToAnchor:self.importOverlay.centerXAnchor],
        [card.centerYAnchor constraintEqualToAnchor:self.importOverlay.centerYAnchor],
        [self.importSpinner.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:20],
        [self.importSpinner.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
        [self.importLabel.leadingAnchor constraintEqualToAnchor:self.importSpinner.trailingAnchor constant:12],
        [self.importLabel.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-20],
        [self.importLabel.topAnchor constraintEqualToAnchor:card.topAnchor constant:18],
        [self.importLabel.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-18]
    ]];
}

#pragma mark - 数据

- (void)libraryItemUpdated:(NSNotification *)note {
    NSInteger index = [[VPLibrary shared].items indexOfObject:note.object];
    if (index != NSNotFound) {
        NSIndexPath *path = [NSIndexPath indexPathForRow:index inSection:0];
        [self.tableView reloadRowsAtIndexPaths:@[path] withRowAnimation:UITableViewRowAnimationNone];
    }
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return [VPLibrary shared].items.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    VPVideoCell *cell = [tableView dequeueReusableCellWithIdentifier:@"video" forIndexPath:indexPath];
    [cell configureWithItem:[VPLibrary shared].items[indexPath.row]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [self playItem:[VPLibrary shared].items[indexPath.row]];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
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
    VPVideoItem *item = [VPLibrary shared].items[indexPath.row];
    return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil actionProvider:^UIMenu *(NSArray<UIMenuElement *> *suggestedActions) {
        UIAction *play = [UIAction actionWithTitle:@"播放" image:[UIImage systemImageNamed:@"play.fill"] identifier:nil handler:^(UIAction *action) {
            [self playItem:item];
        }];
        UIAction *restart = [UIAction actionWithTitle:@"从头播放" image:[UIImage systemImageNamed:@"arrow.counterclockwise"] identifier:nil handler:^(UIAction *action) {
            [[VPLibrary shared] clearProgressForItem:item];
            [self playItem:item];
        }];
        UIAction *remove = [UIAction actionWithTitle:@"删除" image:[UIImage systemImageNamed:@"trash"] identifier:nil handler:^(UIAction *action) {
            [self confirmDeleteItem:item completion:^(BOOL finished) {}];
        }];
        remove.attributes = UIMenuElementAttributesDestructive;
        return [UIMenu menuWithTitle:item.name children:@[play, restart, remove]];
    }];
}

- (void)confirmDeleteItem:(VPVideoItem *)item completion:(void (^)(BOOL))completion {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"删除这个视频？"
                                                                   message:[NSString stringWithFormat:@"「%@」会从本机彻底删除，不能恢复。", item.name]
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"删除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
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
    BOOL empty = [VPLibrary shared].items.count == 0;
    self.emptyView.hidden = !empty;
    self.tableView.hidden = empty;
}

#pragma mark - 播放

- (void)playItem:(VPVideoItem *)item {
    NSArray<VPVideoItem *> *playlist = [VPLibrary shared].items;
    VPPlayerViewController *player = [[VPPlayerViewController alloc] initWithItem:item playlist:playlist];
    player.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:player animated:YES completion:nil];
}

#pragma mark - 导入

- (void)importTapped {
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
                                              initForOpeningContentTypes:@[UTTypeMovie, UTTypeVideo, UTTypeData]
                                              asCopy:YES];
    picker.delegate = self;
    picker.allowsMultipleSelection = YES;
    [self presentViewController:picker animated:YES completion:nil];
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

- (void)beginImport {
    self.importOverlay.hidden = NO;
    [self.importSpinner startAnimating];
    [self setNavButtonsEnabled:NO];
}

- (void)endImport {
    self.importOverlay.hidden = YES;
    [self.importSpinner stopAnimating];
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

- (void)sortTapped {
    VPSortMode current = [VPLibrary shared].sortMode;
    NSArray<NSString *> *titles = @[@"最近添加", @"名称", @"时长", @"大小"];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"排序方式" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSInteger i = 0; i < titles.count; i++) {
        NSString *title = (i == current) ? [@"✓ " stringByAppendingString:titles[i]] : titles[i];
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [VPLibrary shared].sortMode = (VPSortMode)i;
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
