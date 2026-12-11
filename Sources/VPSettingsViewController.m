#import "VPSettingsViewController.h"
#import "VPTheme.h"
#import "VPLibrary.h"
#import "VPLog.h"
#import "VPDiagnosticsViewController.h"

typedef NS_ENUM(NSInteger, VPSettingsSwitch) {
    VPSettingsSwitchResume = 100,
    VPSettingsSwitchAutoNext,
    VPSettingsSwitchDoubleTap,
    VPSettingsSwitchLongPress,
    VPSettingsSwitchVerticalDrag
};

@interface VPSettingsViewController ()
@property (nonatomic, strong) UISegmentedControl *fitControl;
@property (nonatomic, copy) NSString *storageText;
@property (nonatomic, copy) NSString *diagnosticsSummary;
@end

@implementation VPSettingsViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    VPLogSetContext(@"设置");
    self.title = @"设置";
    self.view.backgroundColor = [VPTheme background];
    self.tableView.backgroundColor = [VPTheme background];
    self.tableView.separatorColor = [VPTheme separator];
    self.tableView.rowHeight = 48;
    self.tableView.indicatorStyle = UIScrollViewIndicatorStyleWhite;

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    [close setTitle:@"完成" forState:UIControlStateNormal];
    close.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    [close addTarget:self action:@selector(doneTapped) forControlEvents:UIControlEventTouchUpInside];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:close];

    [self loadStorageText];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.diagnosticsSummary = VPLogSummaryText();
    [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:4] withRowAnimation:UITableViewRowAnimationNone];
}

- (void)doneTapped {
    [self.navigationController dismissViewControllerAnimated:YES completion:nil];
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

#pragma mark - 默认值

- (BOOL)boolValueForKey:(NSString *)key defaultValue:(BOOL)defaultValue {
    NSNumber *value = [[NSUserDefaults standardUserDefaults] objectForKey:key];
    return value ? value.boolValue : defaultValue;
}

- (void)setBoolValue:(BOOL)value forKey:(NSString *)key {
    [[NSUserDefaults standardUserDefaults] setBool:value forKey:key];
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 6;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case 0: return 2;
        case 1: return 1;
        case 2: return 3;
        case 3: return 2;
        case 4: return 1;
        default: return 3;
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    switch (section) {
        case 0: return @"播放";
        case 1: return @"画面";
        case 2: return @"手势";
        case 3: return @"存储";
        case 4: return @"诊断";
        default: return @"关于";
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    switch (section) {
        case 2:
            return @"单击画面显示或隐藏控件，双击左右两侧后退/前进 5 秒，长按 2 倍速，上下滑动调亮度或音量，横向拖动找进度。每个手势都有对应的屏幕按钮。";
        case 3:
            return @"视频保存在本机的「文件 › 我的 iPhone › 视频播放器 › Videos」里，卸载 App 会一起删掉。";
        case 4:
            return @"日志只写在本机，不上传，不接统计 SDK。出问题时进去复制一份发给我即可。";
        case 5:
            return @"除「从相册导入」时由系统从 iCloud 下载原片外，App 不发起任何网络请求，不上传任何内容，不申请本地网络权限，不接统计或崩溃上报。";
        default:
            return nil;
    }
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    cell.backgroundColor = [VPTheme card];
    cell.textLabel.textColor = [UIColor whiteColor];
    cell.textLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightRegular];
    cell.detailTextLabel.textColor = [VPTheme secondaryLabel];
    cell.detailTextLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightRegular];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;

    if (indexPath.section == 0) {
        if (indexPath.row == 0) {
            [self configureSwitchCell:cell title:@"继续播放" tag:VPSettingsSwitchResume
                              key:@"vp.resumeEnabled" defaultValue:YES];
        } else {
            [self configureSwitchCell:cell title:@"自动播放下一集" tag:VPSettingsSwitchAutoNext
                              key:@"vp.autoNext" defaultValue:YES];
        }
    } else if (indexPath.section == 1) {
        cell.textLabel.text = @"默认画面";
        self.fitControl = [[UISegmentedControl alloc] initWithItems:@[@"自动", @"适应", @"填充"]];
        self.fitControl.selectedSegmentIndex = [[NSUserDefaults standardUserDefaults] integerForKey:@"vp.fitMode"];
        [self.fitControl addTarget:self action:@selector(fitChanged) forControlEvents:UIControlEventValueChanged];
        self.fitControl.selectedSegmentTintColor = [VPTheme cardRaised];
        cell.accessoryView = self.fitControl;
    } else if (indexPath.section == 2) {
        if (indexPath.row == 0) {
            [self configureSwitchCell:cell title:@"双击左右跳 5 秒" tag:VPSettingsSwitchDoubleTap
                              key:@"vp.doubleTapEnabled" defaultValue:YES];
        } else if (indexPath.row == 1) {
            [self configureSwitchCell:cell title:@"长按 2 倍速" tag:VPSettingsSwitchLongPress
                              key:@"vp.longPressEnabled" defaultValue:YES];
        } else {
            [self configureSwitchCell:cell title:@"上下滑动调亮度/音量" tag:VPSettingsSwitchVerticalDrag
                              key:@"vp.verticalDragEnabled" defaultValue:YES];
        }
    } else if (indexPath.section == 3) {
        if (indexPath.row == 0) {
            cell.textLabel.text = @"视频占用";
            cell.detailTextLabel.text = self.storageText ?: @"统计中…";
        } else {
            cell.textLabel.text = @"清空播放记录";
            cell.textLabel.textColor = [VPTheme accent];
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.detailTextLabel.text = @"";
        }
    } else if (indexPath.section == 4) {
        cell.textLabel.text = @"诊断日志";
        cell.detailTextLabel.text = self.diagnosticsSummary ?: @"读取中…";
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else {
        if (indexPath.row == 0) {
            cell.textLabel.text = @"版本";
            cell.detailTextLabel.text = [self versionText];
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"播放引擎";
            cell.detailTextLabel.text = @"MobileVLCKit 3.3.16.3";
        } else {
            cell.textLabel.text = @"网络";
            cell.detailTextLabel.text = @"仅导入时联网";
            cell.detailTextLabel.textColor = [UIColor colorWithRed:0.19 green:0.82 blue:0.35 alpha:1.0];
        }
    }
    return cell;
}

- (void)configureSwitchCell:(UITableViewCell *)cell title:(NSString *)title tag:(VPSettingsSwitch)tag key:(NSString *)key defaultValue:(BOOL)defaultValue {
    cell.textLabel.text = title;
    UISwitch *toggle = [[UISwitch alloc] init];
    toggle.onTintColor = [VPTheme accent];
    toggle.on = [self boolValueForKey:key defaultValue:defaultValue];
    toggle.tag = tag;
    [toggle addTarget:self action:@selector(switchChanged:) forControlEvents:UIControlEventValueChanged];
    cell.accessoryView = toggle;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 4) {
        VPDiagnosticsViewController *diagnostics = [[VPDiagnosticsViewController alloc] initWithNibName:nil bundle:nil];
        [self.navigationController pushViewController:diagnostics animated:YES];
        return;
    }
    if (indexPath.section == 3 && indexPath.row == 1) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"清空播放记录？"
                                                                       message:@"所有视频会回到从头开始，视频文件本身不会被删除。"
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"清空" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"vp.progress"];
            VPLogLine(@"Settings", @"清空播放记录");
            [self.tableView reloadData];
        }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    }
}

#pragma mark - 交互

- (void)switchChanged:(UISwitch *)toggle {
    switch (toggle.tag) {
        case VPSettingsSwitchResume:
            [self setBoolValue:toggle.on forKey:@"vp.resumeEnabled"];
            break;
        case VPSettingsSwitchAutoNext:
            [self setBoolValue:toggle.on forKey:@"vp.autoNext"];
            break;
        case VPSettingsSwitchDoubleTap:
            [self setBoolValue:toggle.on forKey:@"vp.doubleTapEnabled"];
            break;
        case VPSettingsSwitchLongPress:
            [self setBoolValue:toggle.on forKey:@"vp.longPressEnabled"];
            break;
        case VPSettingsSwitchVerticalDrag:
            [self setBoolValue:toggle.on forKey:@"vp.verticalDragEnabled"];
            break;
        default:
            break;
    }
    VPLogLine(@"Settings", @"开关 %ld = %@", (long)toggle.tag, toggle.on ? @"开" : @"关");
}

- (void)fitChanged {
    [[NSUserDefaults standardUserDefaults] setInteger:self.fitControl.selectedSegmentIndex forKey:@"vp.fitMode"];
    VPLogLine(@"Settings", @"默认画面 = %ld", (long)self.fitControl.selectedSegmentIndex);
}

#pragma mark - 信息

- (NSString *)versionText {
    NSDictionary *info = [NSBundle mainBundle].infoDictionary;
    NSString *version = info[@"CFBundleShortVersionString"] ?: @"1.0.0";
    NSString *build = info[@"CFBundleVersion"] ?: @"1";
    return [NSString stringWithFormat:@"%@ (%@)", version, build];
}

- (void)loadStorageText {
    self.storageText = @"统计中…";
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        unsigned long long total = 0;
        NSFileManager *fm = [NSFileManager defaultManager];
        NSArray<NSURL *> *files = [fm contentsOfDirectoryAtURL:[VPLibrary shared].folderURL
                                   includingPropertiesForKeys:@[NSURLFileSizeKey]
                                                      options:NSDirectoryEnumerationSkipsHiddenFiles
                                                        error:NULL];
        for (NSURL *url in files) {
            NSNumber *size = nil;
            [url getResourceValue:&size forKey:NSURLFileSizeKey error:NULL];
            total += size.unsignedLongLongValue;
        }
        NSString *text = [NSString stringWithFormat:@"%llu 个视频 · %@", (unsigned long long)files.count, VPFileSize((long long)total)];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.storageText = text;
            [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:3] withRowAnimation:UITableViewRowAnimationNone];
        });
    });
}

@end
