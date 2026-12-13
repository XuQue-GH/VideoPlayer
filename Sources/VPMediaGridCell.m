#import "VPMediaGridCell.h"
#import "VPLibrary.h"
#import "VPTheme.h"

@interface VPMediaGridCell ()
@property (nonatomic, strong) UIImageView *thumbnailView;
@property (nonatomic, strong) UIImageView *placeholderView;
@property (nonatomic, strong) UIView *durationBox;
@property (nonatomic, strong) UILabel *durationLabel;
@property (nonatomic, copy, nullable) NSString *currentKey;
@end

@implementation VPMediaGridCell

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) { return nil; }

    self.contentView.backgroundColor = [VPTheme cardRaised];
    self.contentView.layer.cornerRadius = 12;
    self.contentView.layer.cornerCurve = kCACornerCurveContinuous;
    self.contentView.layer.masksToBounds = YES;
    self.contentView.layer.borderWidth = 0.5;
    self.contentView.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.08].CGColor;

    self.thumbnailView = [[UIImageView alloc] init];
    self.thumbnailView.translatesAutoresizingMaskIntoConstraints = NO;
    self.thumbnailView.contentMode = UIViewContentModeScaleAspectFill;
    self.thumbnailView.clipsToBounds = YES;
    [self.contentView addSubview:self.thumbnailView];

    self.placeholderView = [[UIImageView alloc] init];
    self.placeholderView.translatesAutoresizingMaskIntoConstraints = NO;
    self.placeholderView.contentMode = UIViewContentModeScaleAspectFit;
    self.placeholderView.tintColor = [UIColor colorWithWhite:1 alpha:0.28];
    [self.contentView addSubview:self.placeholderView];

    self.durationBox = [[UIView alloc] init];
    self.durationBox.translatesAutoresizingMaskIntoConstraints = NO;
    self.durationBox.backgroundColor = [UIColor colorWithWhite:0 alpha:0.62];
    self.durationBox.layer.cornerRadius = 9;
    self.durationBox.layer.cornerCurve = kCACornerCurveContinuous;
    self.durationBox.userInteractionEnabled = NO;
    [self.contentView addSubview:self.durationBox];

    self.durationLabel = [[UILabel alloc] init];
    self.durationLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.durationLabel.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightSemibold];
    self.durationLabel.textColor = [UIColor whiteColor];
    self.durationLabel.textAlignment = NSTextAlignmentCenter;
    [self.durationBox addSubview:self.durationLabel];

    [NSLayoutConstraint activateConstraints:@[
        [self.thumbnailView.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor],
        [self.thumbnailView.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor],
        [self.thumbnailView.topAnchor constraintEqualToAnchor:self.contentView.topAnchor],
        [self.thumbnailView.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor],

        [self.placeholderView.centerXAnchor constraintEqualToAnchor:self.contentView.centerXAnchor],
        [self.placeholderView.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
        [self.placeholderView.widthAnchor constraintEqualToConstant:26],
        [self.placeholderView.heightAnchor constraintEqualToConstant:26],

        [self.durationBox.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-6],
        [self.durationBox.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-6],
        [self.durationBox.heightAnchor constraintEqualToConstant:18],
        [self.durationLabel.leadingAnchor constraintEqualToAnchor:self.durationBox.leadingAnchor constant:6],
        [self.durationLabel.trailingAnchor constraintEqualToAnchor:self.durationBox.trailingAnchor constant:-6],
        [self.durationLabel.centerYAnchor constraintEqualToAnchor:self.durationBox.centerYAnchor]
    ]];
    return self;
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.currentKey = nil;
    self.thumbnailView.image = nil;
    self.placeholderView.hidden = NO;
    self.durationBox.hidden = YES;
    self.durationLabel.text = nil;
    self.contentView.backgroundColor = [VPTheme cardRaised];
}

- (void)configureWithItem:(VPVideoItem *)item {
    NSString *key = item.url.lastPathComponent;
    self.currentKey = key;
    self.thumbnailView.image = nil;
    self.contentView.backgroundColor = [VPTheme cardRaised];
    self.placeholderView.image = [UIImage systemImageNamed:(item.isImage ? @"photo" : @"film")];
    self.placeholderView.hidden = NO;

    BOOL showDuration = !item.isImage && item.duration > 0;
    self.durationBox.hidden = !showDuration;
    self.durationLabel.text = showDuration ? VPClock(item.duration) : nil;

    __weak typeof(self) weakSelf = self;
    [[VPLibrary shared] thumbnailForItem:item completion:^(UIImage *image) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || ![self.currentKey isEqualToString:key]) { return; }
        if (!image) { return; }
        self.thumbnailView.image = image;
        self.placeholderView.hidden = YES;
    }];
}

@end
