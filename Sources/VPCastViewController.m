#import "VPCastViewController.h"
#import <AVKit/AVKit.h>

@implementation VPCastViewController {
    AVRoutePickerView *_routePicker;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"投屏";
    self.view.backgroundColor = [UIColor systemBackgroundColor];

    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                      target:self
                                                      action:@selector(doneTapped)];

    UILabel *sectionLabel = [[UILabel alloc] init];
    sectionLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    sectionLabel.textColor = [UIColor secondaryLabelColor];
    sectionLabel.text = @"选择 AirPlay 设备";

    UIView *card = [[UIView alloc] init];
    card.backgroundColor = [UIColor secondarySystemBackgroundColor];
    card.layer.cornerRadius = 14;
    card.layer.cornerCurve = kCACornerCurveContinuous;

    AVRoutePickerView *picker = [[AVRoutePickerView alloc] init];
    picker.translatesAutoresizingMaskIntoConstraints = NO;
    picker.tintColor = [UIColor labelColor];
    picker.activeTintColor = [UIColor systemBlueColor];
    picker.prioritizesVideoDevices = YES;
    [card addSubview:picker];
    _routePicker = picker;

    UILabel *titleLabel = [[UILabel alloc] init];
    titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    titleLabel.textColor = [UIColor labelColor];
    titleLabel.text = @"选择投屏设备";
    titleLabel.numberOfLines = 0;

    UILabel *detailLabel = [[UILabel alloc] init];
    detailLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    detailLabel.textColor = [UIColor secondaryLabelColor];
    detailLabel.text = @"点右侧 AirPlay 图标，选择电视或音箱";
    detailLabel.numberOfLines = 0;

    UIStackView *textStack = [[UIStackView alloc] initWithArrangedSubviews:@[titleLabel, detailLabel]];
    textStack.translatesAutoresizingMaskIntoConstraints = NO;
    textStack.axis = UILayoutConstraintAxisVertical;
    textStack.spacing = 3;
    [card addSubview:textStack];

    [NSLayoutConstraint activateConstraints:@[
        [picker.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        [picker.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
        [picker.widthAnchor constraintEqualToConstant:48],
        [picker.heightAnchor constraintEqualToConstant:48],

        [textStack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16],
        [textStack.trailingAnchor constraintEqualToAnchor:picker.leadingAnchor constant:-14],
        [textStack.topAnchor constraintEqualToAnchor:card.topAnchor constant:14],
        [textStack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-14]
    ]];

    // 整张卡片都可点，但弹出的仍然是系统 AirPlay 设备面板。
    // AVRoutePickerView 没有公开的 present 方法，所以由覆盖层把点击转给它的内部按钮；
    // 这样不用自绘设备列表，也不会只剩右侧 48pt 图标能点。
    UIButton *tapArea = [UIButton buttonWithType:UIButtonTypeCustom];
    tapArea.translatesAutoresizingMaskIntoConstraints = NO;
    tapArea.backgroundColor = [UIColor clearColor];
    [tapArea addTarget:self action:@selector(cardTapped) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:tapArea];
    [NSLayoutConstraint activateConstraints:@[
        [tapArea.leadingAnchor constraintEqualToAnchor:card.leadingAnchor],
        [tapArea.trailingAnchor constraintEqualToAnchor:card.trailingAnchor],
        [tapArea.topAnchor constraintEqualToAnchor:card.topAnchor],
        [tapArea.bottomAnchor constraintEqualToAnchor:card.bottomAnchor]
    ]];

    UILabel *hintLabel = [[UILabel alloc] init];
    hintLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    hintLabel.textColor = [UIColor tertiaryLabelColor];
    hintLabel.text = @"找不到设备？也可以在控制中心使用「屏幕镜像」或蓝牙。";
    hintLabel.numberOfLines = 0;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[sectionLabel, card, hintLabel]];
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

- (void)cardTapped {
    UIControl *routeControl = [self routeControlInView:_routePicker];
    if (routeControl) {
        [routeControl sendActionsForControlEvents:UIControlEventTouchUpInside];
    }
}

- (UIControl *)routeControlInView:(UIView *)view {
    for (UIView *subview in view.subviews) {
        if ([subview isKindOfClass:[UIControl class]]) {
            return (UIControl *)subview;
        }
        UIControl *nested = [self routeControlInView:subview];
        if (nested) { return nested; }
    }
    return nil;
}

- (void)doneTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end
