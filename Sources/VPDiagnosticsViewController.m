#import "VPDiagnosticsViewController.h"
#import "VPTheme.h"
#import "VPLog.h"

@interface VPDiagnosticsViewController ()
@property (nonatomic, strong) UITextView *textView;
@property (nonatomic, strong) UILabel *summaryLabel;
@end

@implementation VPDiagnosticsViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"诊断日志";
    self.view.backgroundColor = [VPTheme background];

    UILabel *explain = [[UILabel alloc] init];
    explain.translatesAutoresizingMaskIntoConstraints = NO;
    explain.text = @"真机出问题时，点「复制日志」，把复制到的内容贴到聊天里发给开发者就行。\n日志只写在这台手机上，不会上传，也不包含视频画面。";
    explain.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    explain.textColor = [VPTheme secondaryLabel];
    explain.numberOfLines = 0;

    UILabel *hangLabel = [[UILabel alloc] init];
    hangLabel.translatesAutoresizingMaskIntoConstraints = NO;
    hangLabel.text = [NSString stringWithFormat:@"最近一次主线程卡死：%@", VPLogLastHangText()];
    hangLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular];
    hangLabel.textColor = [VPTheme tertiaryLabel];

    UIButton *copyButton = [self filledButtonWithTitle:@"复制全部日志" color:[VPTheme accent]];
    [copyButton addTarget:self action:@selector(copyTapped) forControlEvents:UIControlEventTouchUpInside];

    UIButton *exportButton = [self filledButtonWithTitle:@"导出日志文件" color:[VPTheme cardRaised]];
    [exportButton addTarget:self action:@selector(exportTapped) forControlEvents:UIControlEventTouchUpInside];

    UIButton *clearButton = [UIButton buttonWithType:UIButtonTypeSystem];
    clearButton.translatesAutoresizingMaskIntoConstraints = NO;
    [clearButton setTitle:@"清空日志" forState:UIControlStateNormal];
    [clearButton setTitleColor:[VPTheme danger] forState:UIControlStateNormal];
    clearButton.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightRegular];
    [clearButton addTarget:self action:@selector(clearTapped) forControlEvents:UIControlEventTouchUpInside];

    self.textView = [[UITextView alloc] init];
    self.textView.translatesAutoresizingMaskIntoConstraints = NO;
    self.textView.editable = NO;
    self.textView.selectable = YES;
    self.textView.backgroundColor = [VPTheme card];
    self.textView.textColor = [VPTheme secondaryLabel];
    self.textView.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
    self.textView.textContainerInset = UIEdgeInsetsMake(10, 10, 10, 10);
    self.textView.layer.cornerRadius = 12;
    self.textView.layer.cornerCurve = kCACornerCurveContinuous;
    self.textView.indicatorStyle = UIScrollViewIndicatorStyleWhite;

    self.summaryLabel = [[UILabel alloc] init];
    self.summaryLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.summaryLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular];
    self.summaryLabel.textColor = [VPTheme tertiaryLabel];
    self.summaryLabel.textAlignment = NSTextAlignmentCenter;

    [self.view addSubview:explain];
    [self.view addSubview:hangLabel];
    [self.view addSubview:copyButton];
    [self.view addSubview:exportButton];
    [self.view addSubview:clearButton];
    [self.view addSubview:self.textView];
    [self.view addSubview:self.summaryLabel];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [explain.topAnchor constraintEqualToAnchor:safe.topAnchor constant:12],
        [explain.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:20],
        [explain.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-20],

        [hangLabel.topAnchor constraintEqualToAnchor:explain.bottomAnchor constant:10],
        [hangLabel.leadingAnchor constraintEqualToAnchor:explain.leadingAnchor],
        [hangLabel.trailingAnchor constraintEqualToAnchor:explain.trailingAnchor],

        [copyButton.topAnchor constraintEqualToAnchor:hangLabel.bottomAnchor constant:16],
        [copyButton.leadingAnchor constraintEqualToAnchor:explain.leadingAnchor],
        [copyButton.trailingAnchor constraintEqualToAnchor:explain.trailingAnchor],
        [copyButton.heightAnchor constraintEqualToConstant:50],

        [exportButton.topAnchor constraintEqualToAnchor:copyButton.bottomAnchor constant:10],
        [exportButton.leadingAnchor constraintEqualToAnchor:explain.leadingAnchor],
        [exportButton.trailingAnchor constraintEqualToAnchor:explain.trailingAnchor],
        [exportButton.heightAnchor constraintEqualToConstant:50],

        [clearButton.topAnchor constraintEqualToAnchor:exportButton.bottomAnchor constant:2],
        [clearButton.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        [clearButton.heightAnchor constraintEqualToConstant:44],

        [self.textView.topAnchor constraintEqualToAnchor:clearButton.bottomAnchor constant:8],
        [self.textView.leadingAnchor constraintEqualToAnchor:explain.leadingAnchor],
        [self.textView.trailingAnchor constraintEqualToAnchor:explain.trailingAnchor],
        [self.textView.heightAnchor constraintGreaterThanOrEqualToConstant:120],

        [self.summaryLabel.topAnchor constraintEqualToAnchor:self.textView.bottomAnchor constant:8],
        [self.summaryLabel.leadingAnchor constraintEqualToAnchor:explain.leadingAnchor],
        [self.summaryLabel.trailingAnchor constraintEqualToAnchor:explain.trailingAnchor],
        [self.summaryLabel.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-8]
    ]];
}

- (UIButton *)filledButtonWithTitle:(NSString *)title color:(UIColor *)color {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [button setTitle:title forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    [button setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    button.backgroundColor = color;
    button.layer.cornerRadius = 12;
    button.layer.cornerCurve = kCACornerCurveContinuous;
    return button;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refresh];
}

- (void)refresh {
    self.summaryLabel.text = VPLogSummaryText();
    NSString *text = VPLogFullText();
    if (text.length > 24000) {
        text = [@"（只显示末尾部分，完整内容请点「复制全部日志」）\n\n"
                stringByAppendingString:[text substringFromIndex:text.length - 24000]];
    }
    self.textView.text = text;
    if (text.length > 0) {
        NSRange tail = NSMakeRange(text.length - 1, 1);
        [self.textView scrollRangeToVisible:tail];
    }
}

- (void)copyTapped {
    UIPasteboard *pasteboard = [UIPasteboard generalPasteboard];
    pasteboard.string = VPLogFullText();
    VPLogLine(@"Log", @"日志已复制到剪贴板");
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"已复制"
                                                                   message:@"去聊天窗口粘贴发送即可。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)exportTapped {
    NSURL *url = VPLogExportURL();
    if (!url) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"导出失败"
                                                                       message:@"日志文件没能写出来，可以改用「复制全部日志」。"
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[url]
                                                                       applicationActivities:nil];
    share.popoverPresentationController.sourceView = self.view;
    share.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds),
                                                                CGRectGetMidY(self.view.bounds), 1, 1);
    [self presentViewController:share animated:YES completion:nil];
}

- (void)clearTapped {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"清空日志？"
                                                                   message:@"会删掉本机上的全部日志记录，不影响媒体文件。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"清空" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        VPLogClear();
        [self refresh];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
