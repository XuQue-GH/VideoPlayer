#import "VPAlbumVideoPickerViewController.h"
#import "VPLibrary.h"
#import "VPAlbumStore.h"
#import "VPVideoCell.h"
#import "VPTheme.h"
#import "VPLog.h"

@interface VPAlbumVideoPickerViewController () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, copy) NSString *albumID;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) NSArray<VPVideoItem *> *availableItems;
@property (nonatomic, strong) NSMutableSet<NSString *> *selectedKeys;
@property (nonatomic, strong) UIBarButtonItem *addButton;
@end

@implementation VPAlbumVideoPickerViewController

- (instancetype)initWithAlbumID:(NSString *)albumID {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _albumID = [albumID copy];
        _selectedKeys = [NSMutableSet set];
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
    self.title = @"添加项目";

    UIBarButtonItem *cancel = [[UIBarButtonItem alloc] initWithTitle:@"取消"
                                                               style:UIBarButtonItemStylePlain
                                                              target:self
                                                              action:@selector(cancelTapped)];
    self.navigationItem.leftBarButtonItem = cancel;

    self.addButton = [[UIBarButtonItem alloc] initWithTitle:@"添加"
                                                      style:UIBarButtonItemStyleDone
                                                     target:self
                                                     action:@selector(addTapped)];
    self.navigationItem.rightBarButtonItem = self.addButton;
    self.addButton.enabled = NO;

    [self buildTableView];
    [self buildEmptyLabel];
    [self applyNavBarAppearance];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(libraryDidReload:)
                                                 name:VPLibraryDidReloadNotification
                                               object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)libraryDidReload:(NSNotification *)note {
    [self reloadAvailableItems];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    VPLogSetContext(@"相册选视频");
    [[VPLibrary shared] reload];
    [self reloadAvailableItems];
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
    self.navigationController.navigationBar.barStyle = UIBarStyleBlack;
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

- (void)buildEmptyLabel {
    self.emptyLabel = [[UILabel alloc] init];
    self.emptyLabel.text = @"没有可添加的项目\n先去导入一些视频或图片吧";
    self.emptyLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightRegular];
    self.emptyLabel.textColor = [VPTheme secondaryLabel];
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.numberOfLines = 0;
    self.emptyLabel.hidden = YES;
    self.emptyLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.emptyLabel];
    [NSLayoutConstraint activateConstraints:@[
        [self.emptyLabel.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.emptyLabel.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [self.emptyLabel.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.view.leadingAnchor constant:32],
        [self.emptyLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.view.trailingAnchor constant:-32]
    ]];
}

- (void)reloadAvailableItems {
    VPAlbum *album = [[VPAlbumStore shared] albumWithID:self.albumID];
    NSSet<NSString *> *existing = [NSSet setWithArray:album.videoKeys ?: @[]];

    NSMutableArray<VPVideoItem *> *available = [NSMutableArray array];
    NSMutableSet<NSString *> *availableKeys = [NSMutableSet set];
    for (VPVideoItem *item in [VPLibrary shared].items) {
        if (![existing containsObject:item.url.lastPathComponent]) {
            [available addObject:item];
            [availableKeys addObject:item.url.lastPathComponent];
        }
    }

    // 只在刷新时清掉已经不可选的条目，避免 App 切后台再回来把用户勾选全丢掉。
    [self.selectedKeys intersectSet:availableKeys];
    self.availableItems = available;
    [self.tableView reloadData];
    [self updateEmptyState];
    [self updateAddButton];
}

- (void)updateEmptyState {
    BOOL empty = self.availableItems.count == 0;
    self.tableView.hidden = empty;
    self.emptyLabel.hidden = !empty;
}

- (void)updateAddButton {
    self.addButton.enabled = self.selectedKeys.count > 0;
}

- (void)cancelTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)addTapped {
    if (self.selectedKeys.count == 0) { return; }
    NSMutableSet<NSString *> *currentKeys = [NSMutableSet set];
    for (VPVideoItem *item in [VPLibrary shared].items) {
        [currentKeys addObject:item.url.lastPathComponent];
    }

    NSMutableArray<NSString *> *validKeys = [NSMutableArray array];
    BOOL hasMissing = NO;
    for (NSString *key in self.selectedKeys) {
        if ([currentKeys containsObject:key]) {
            [validKeys addObject:key];
        } else {
            hasMissing = YES;
        }
    }
    if (validKeys.count == 0) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"有些项目没添加成功"
                                                                       message:@"选中的项目已经不在媒体库里，请重新选择。"
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }

    NSString *errorText = nil;
    BOOL ok = [[VPAlbumStore shared] addVideoKeys:validKeys
                                        toAlbumID:self.albumID
                                        errorText:&errorText];
    if (!ok) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"有些项目没添加成功"
                                                                       message:errorText ?: @"请稍后再试。"
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }

    VPLogLine(@"Albums", @"从选择器添加 %lu 个项目%@",
              (unsigned long)validKeys.count, hasMissing ? @"（部分项目已不在库中）" : @"");
    void (^completion)(void) = self.completion;
    [self dismissViewControllerAnimated:YES completion:^{
        if (completion) { completion(); }
    }];
}

#pragma mark - UITableView

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.availableItems.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    VPVideoCell *cell = [tableView dequeueReusableCellWithIdentifier:@"video" forIndexPath:indexPath];
    VPVideoItem *item = self.availableItems[indexPath.row];
    [cell configureWithItem:item];
    cell.accessoryType = [self.selectedKeys containsObject:item.url.lastPathComponent]
        ? UITableViewCellAccessoryCheckmark
        : UITableViewCellAccessoryNone;
    cell.tintColor = [VPTheme accent];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    VPVideoItem *item = self.availableItems[indexPath.row];
    NSString *key = item.url.lastPathComponent;
    if ([self.selectedKeys containsObject:key]) {
        [self.selectedKeys removeObject:key];
    } else {
        [self.selectedKeys addObject:key];
    }
    [tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
    [self updateAddButton];
}

@end
