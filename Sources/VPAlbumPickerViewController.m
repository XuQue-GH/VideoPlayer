#import "VPAlbumPickerViewController.h"
#import "VPAlbum.h"
#import "VPAlbumStore.h"
#import "VPLibrary.h"
#import "VPTheme.h"
#import "VPLog.h"

@interface VPAlbumPickerViewController () <UIAdaptivePresentationControllerDelegate>
@property (nonatomic, copy, nullable) NSString *prompt;
@property (nonatomic, copy, nullable) NSString *defaultAlbumID;
@property (nonatomic, copy, nullable) NSString *footerText;
@property (nonatomic, copy, nullable) void (^completion)(VPAlbum * _Nullable album);
@property (nonatomic, strong) NSArray<VPAlbum *> *albums;
@property (nonatomic, strong) NSDictionary<NSString *, NSNumber *> *counts;
@property (nonatomic, weak, nullable) UIViewController *host;
@property (nonatomic) BOOL finished;
@end

@implementation VPAlbumPickerViewController

- (instancetype)initWithPrompt:(NSString *)prompt
                defaultAlbumID:(NSString *)defaultAlbumID
                     completion:(void (^)(VPAlbum * _Nullable))completion {
    return [self initWithPrompt:prompt defaultAlbumID:defaultAlbumID footerText:nil completion:completion];
}

- (instancetype)initWithPrompt:(NSString *)prompt
                defaultAlbumID:(NSString *)defaultAlbumID
                    footerText:(NSString *)footerText
                     completion:(void (^)(VPAlbum * _Nullable))completion {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) {
        _prompt = [prompt copy];
        _defaultAlbumID = [defaultAlbumID copy];
        _footerText = [footerText copy];
        _completion = [completion copy];
        _albums = @[];
        _counts = @{};
    }
    return self;
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"选择相册";
    self.view.backgroundColor = [VPTheme background];
    self.tableView.backgroundColor = [VPTheme background];
    self.tableView.separatorColor = [VPTheme separator];
    self.tableView.rowHeight = 56;
    self.tableView.sectionHeaderTopPadding = 8;

    // 只在导入/归类流程里用，取消总是可以点的。
    UIBarButtonItem *cancel = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel
                                                                          target:self
                                                                          action:@selector(cancelTapped)];
    self.navigationItem.leftBarButtonItem = cancel;

    UINavigationBarAppearance *appearance = [[UINavigationBarAppearance alloc] init];
    [appearance configureWithOpaqueBackground];
    appearance.backgroundColor = [VPTheme background];
    appearance.shadowColor = [VPTheme separator];
    appearance.titleTextAttributes = @{NSForegroundColorAttributeName: [UIColor whiteColor]};
    self.navigationItem.standardAppearance = appearance;
    self.navigationItem.scrollEdgeAppearance = appearance;

    [self reloadData];
}

- (void)reloadData {
    self.albums = [[VPAlbumStore shared].albums copy];

    NSMutableSet<NSString *> *libraryKeys = [NSMutableSet set];
    for (VPVideoItem *item in [VPLibrary shared].items) {
        [libraryKeys addObject:item.url.lastPathComponent];
    }
    NSMutableDictionary<NSString *, NSNumber *> *counts = [NSMutableDictionary dictionary];
    for (VPAlbum *album in self.albums) {
        NSMutableSet<NSString *> *keys = [NSMutableSet setWithArray:album.videoKeys];
        [keys intersectSet:libraryKeys];
        counts[album.albumID] = @(keys.count);
    }
    self.counts = counts;
    [self.tableView reloadData];
}

#pragma mark - 呈现

- (void)presentFromViewController:(UIViewController *)host {
    self.host = host;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:self];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    if (@available(iOS 15.0, *)) {
        UISheetPresentationController *sheet = nav.sheetPresentationController;
        if (sheet) {
            sheet.detents = @[[UISheetPresentationControllerDetent mediumDetent],
                              [UISheetPresentationControllerDetent largeDetent]];
            sheet.prefersGrabberVisible = YES;
            sheet.preferredCornerRadius = 20;
        }
    }
    __weak typeof(self) weakSelf = self;
    [host presentViewController:nav animated:YES completion:^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) { return; }
        nav.presentationController.delegate = self;
    }];
}

/// 下滑关闭也要算作取消，否则导入的文件会既不在相册里、也没人处理。
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    // 兜底：极快地下滑关闭时，presentationController 的 delegate 可能还没来得及挂上。
    if (self.finished) { return; }
    if (self.isBeingDismissed || self.navigationController.isBeingDismissed) {
        [self finishWithAlbum:nil dismiss:NO];
    }
}

- (void)presentationControllerDidDismiss:(UIPresentationController *)presentationController {
    if (self.finished) { return; }
    self.finished = YES;
    void (^completion)(VPAlbum *) = self.completion;
    self.completion = nil;
    if (completion) { completion(nil); }
}

#pragma mark - 选择

- (void)cancelTapped {
    [self finishWithAlbum:nil];
}

- (void)finishWithAlbum:(VPAlbum *)album {
    [self finishWithAlbum:album dismiss:YES];
}

- (void)finishWithAlbum:(VPAlbum *)album dismiss:(BOOL)dismiss {
    if (self.finished) { return; }
    self.finished = YES;
    void (^completion)(VPAlbum *) = self.completion;
    self.completion = nil;
    if (!dismiss) {
        if (completion) { completion(album); }
        return;
    }
    UIViewController *host = self.host ?: self.presentingViewController;
    [host dismissViewControllerAnimated:YES completion:^{
        if (completion) { completion(album); }
    }];
}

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
        VPLogLine(@"Albums", @"选相册页新建相册：%@", album.name);
        // 等取名 alert 自己收完再关本页，避免两个 dismiss 撞在一起。
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self finishWithAlbum:album];
        });
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)presentCreateError:(NSString *)message {
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) { return; }
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"没法新建相册"
                                                                       message:message
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    });
}

#pragma mark - UITableView

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 2;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? self.albums.count : 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) { return self.albums.count > 0 ? @"相册" : nil; }
    return nil;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 1) { return self.footerText.length > 0 ? self.footerText : @"取消就保持原样。"; }
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    if (self.prompt.length > 0) { [lines addObject:self.prompt]; }
    if (self.albums.count == 0) { [lines addObject:@"还没有相册。先新建一个，导入的内容才有地方放。"]; }
    return lines.count > 0 ? [lines componentsJoinedByString:@"\n"] : nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle
                                                  reuseIdentifier:nil];
    cell.backgroundColor = [VPTheme card];
    cell.textLabel.textColor = [UIColor whiteColor];
    cell.detailTextLabel.textColor = [VPTheme secondaryLabel];
    cell.tintColor = [VPTheme accent];

    if (indexPath.section == 0) {
        VPAlbum *album = self.albums[indexPath.row];
        cell.textLabel.text = album.name;
        NSNumber *count = self.counts[album.albumID] ?: @0;
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%ld 项", (long)count.integerValue];
        cell.accessoryType = [album.albumID isEqualToString:self.defaultAlbumID]
            ? UITableViewCellAccessoryCheckmark
            : UITableViewCellAccessoryNone;
        cell.accessibilityLabel = [NSString stringWithFormat:@"%@，%ld 项", album.name, (long)count.integerValue];
    } else {
        cell.textLabel.text = @"新建相册";
        cell.textLabel.textColor = [VPTheme accent];
        cell.detailTextLabel.text = self.albums.count > 0 ? @"建一个新相册放这些项目" : @"先建一个相册";
        cell.imageView.image = [UIImage systemImageNamed:@"rectangle.stack.badge.plus"];
        cell.imageView.contentMode = UIViewContentModeScaleAspectFit;
        cell.imageView.preferredSymbolConfiguration = [UIImageSymbolConfiguration configurationWithPointSize:17
                                                                                                    weight:UIImageSymbolWeightSemibold];
        cell.imageView.tintColor = [VPTheme accent];
        cell.accessibilityLabel = @"新建相册";
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0) {
        [self finishWithAlbum:self.albums[indexPath.row]];
    } else {
        [self createAlbumTapped];
    }
}

@end
