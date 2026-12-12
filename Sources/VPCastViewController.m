#import "VPCastViewController.h"
#import <AVKit/AVKit.h>

@implementation VPCastViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"投屏";
    self.view.backgroundColor = [UIColor systemBackgroundColor];

    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                      target:self
                                                      action:@selector(doneTapped)];

    UIView *card = [[UIView alloc] init];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = [UIColor secondarySystemBackgroundColor];
    card.layer.cornerRadius = 14;
    card.layer.cornerCurve = kCACornerCurveContinuous;

    AVRoutePickerView *picker = [[AVRoutePickerView alloc] init];
    picker.translatesAutoresizingMaskIntoConstraints = NO;
    picker.tintColor = [UIColor labelColor];
    picker.activeTintColor = [UIColor systemBlueColor];
    picker.prioritizesVideoDevices = YES;
    [card addSubview:picker];

    UILabel *titleLabel = [[UILabel alloc] init];
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    titleLabel.textColor = [UIColor labelColor];
    titleLabel.text = @"选择 AirPlay 设备";
    titleLabel.numberOfLines = 0;
    [card addSubview:titleLabel];

    [NSLayoutConstraint activateConstraints:@[
        [picker.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        [picker.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
        [picker.widthAnchor constraintEqualToConstant:48],
        [picker.heightAnchor constraintEqualToConstant:48],

        [titleLabel.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:18],
        [titleLabel.trailingAnchor constraintEqualToAnchor:picker.leadingAnchor constant:-14],
        [titleLabel.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
        [card.heightAnchor constraintGreaterThanOrEqualToConstant:64]
    ]];

    // 只用公开 API：AVRoutePickerView 自己就是系统 AirPlay 按钮（48×48，满足 44pt 最小点击区）。
    // Apple 没有公开的 programmatic present 接口，因此不再用透明按钮转发点击，
    // 避免依赖 AVRoutePickerView 的私有子视图结构。
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[card]];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 12;
    [self.view addSubview:stack];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:24],
        [stack.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-24],
        [stack.topAnchor constraintEqualToAnchor:safe.topAnchor constant:24]
    ]];
}

- (void)doneTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end
