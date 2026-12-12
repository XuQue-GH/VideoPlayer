#import "VPAlbumsViewController.h"
#import "VPAlbumStore.h"
#import "VPAlbumCell.h"
#import "VPTheme.h"
#import "VPLog.h"

@interface VPAlbumsViewController () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIView *emptyView;
@end

@implementation VPAlbumsViewController

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return UIInterfaceOrientationMaskPortrait;
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [VPTheme background];
    self.title = @"相册";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;

    [self configureNavigationBar];
    [self buildTableView];
    [self buildEmptyView];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(albumsChanged:)
                                                 name:VPAlbumStoreDidChangeNotification
                                               object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    VPLogSetContext(@"相册");
    [self.navigationController setNavigationBarHidden:NO animated:animated];
    [self applyNavBarAppearance];
    [self reloadAlbums];
}

- (void)configureNavigationBar {
    UIBarButtonItem *add = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"plus"]
                                                            style:UIBarButtonItemStylePlain
                                                           target:self
                                                           action:@selector(createAlbumTapped)];
    add.accessibilityLabel = @"新建相册";
    self.navigationItem.rightBarButtonItem = add;
}

- (void)applyNavBarAppearance {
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
}

#pragma mark - 界面

- (void)buildTableView {
    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    self.tableView.backgroundColor = [VPTheme background];
    self.tableView.separatorColor = [VPTheme separator];
    self.tableView.separatorInset = UIEdgeInsetsMake(0, 16, 0, 16);
    self.tableView.rowHeight = 76;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.contentInset = UIEdgeInsetsMake(0, 0, 24, 0);
    [self.tableView registerClass:[VPAlbumCell class] forCellReuseIdentifier:@"album"];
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
    detail.text = @"点右上角 + 新建一个相册。\n相册会保存在本机。";
    detail.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    detail.textColor = [VPTheme secondaryLabel];
    detail.numberOfLines = 0;
    detail.textAlignment = NSTextAlignmentCenter;

    UIButton *createButton = [UIButton buttonWithType:UIButtonTypeSystem];
    createButton.translatesAutoresizingMaskIntoConstraints = NO;
    [createButton setTitle:@"新建相册" forState:UIControlStateNormal];
    createButton.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    [createButton setTitleColor:[UIColor blackColor] forState:UIControlStateNormal];
    createButton.backgroundColor = [UIColor whiteColor];
    createButton.layer.cornerRadius = 22;
    createButton.contentEdgeInsets = UIEdgeInsetsMake(11, 26, 11, 26);
    [createButton addTarget:self action:@selector(createAlbumTapped) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[icon, title, detail, createButton]];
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
        [stack.bottomAnchor constraintEqualToAnchor:self.emptyView.bottomAnchor],

        [createButton.heightAnchor constraintGreaterThanOrEqualToConstant:44]
    ]];
}

#pragma mark - 数据

- (void)reloadAlbums {
    [self.tableView reloadData];
    [self updateEmptyState];
}

- (void)albumsChanged:(NSNotification *)note {
    [self reloadAlbums];
}

- (void)updateEmptyState {
    BOOL empty = [VPAlbumStore shared].albums.count == 0;
    self.emptyView.hidden = !empty;
    self.tableView.hidden = empty;
}

#pragma mark - 新建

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

        NSInteger index = [[VPAlbumStore shared].albums indexOfObjectIdenticalTo:album];
        if (index != NSNotFound) {
            NSIndexPath *path = [NSIndexPath indexPathForRow:index inSection:0];
            [self.tableView scrollToRowAtIndexPath:path
                                  atScrollPosition:UITableViewScrollPositionMiddle
                                          animated:YES];
        }

        UIImpactFeedbackGenerator *feedback = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
        [feedback impactOccurred];
        VPLogLine(@"Albums", @"界面提示新建成功：%@", album.name);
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

#pragma mark - UITableView

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return [VPAlbumStore shared].albums.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    VPAlbumCell *cell = [tableView dequeueReusableCellWithIdentifier:@"album" forIndexPath:indexPath];
    [cell configureWithAlbum:[VPAlbumStore shared].albums[indexPath.row]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    // 相册内容页、加视频、重命名和删除在后续阶段接入。
    [tableView deselectRowAtIndexPath:indexPath animated:NO];
}

@end
