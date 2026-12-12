#import "VPAlbumGridCell.h"
#import "VPAlbum.h"
#import "VPLibrary.h"
#import "VPTheme.h"

@interface VPAlbumGridCell ()
@property (nonatomic, copy, nullable) NSString *albumID;
@property (nonatomic, copy, nullable) NSString *coverKey;
@property (nonatomic, strong) UIView *coverView;
@property (nonatomic, strong) UIImageView *thumbnail;
@property (nonatomic, strong) UIImageView *placeholderIcon;
@property (nonatomic, strong) UIView *scrimView;
@property (nonatomic, strong) CAGradientLayer *scrimLayer;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UIImageView *videoIcon;
@property (nonatomic, strong) UILabel *countLabel;
@property (nonatomic, strong) UIStackView *metaStack;
@property (nonatomic, strong) UIButton *moreButton;
@property (nonatomic, strong) UIView *moreBubble;
@property (nonatomic, strong) UIStackView *moreDots;
@property (nonatomic, strong) NSLayoutConstraint *nameTrailingToMore;
@property (nonatomic, strong) NSLayoutConstraint *nameTrailingToEdge;
@property (nonatomic, strong) NSLayoutConstraint *metaTrailingToMore;
@property (nonatomic, strong) NSLayoutConstraint *metaTrailingToEdge;
@property (nonatomic) BOOL moreTouchActive;
@end

@implementation VPAlbumGridCell

@synthesize moreMenu = _moreMenu;

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.contentView.backgroundColor = [UIColor clearColor];
        self.contentView.clipsToBounds = YES;

        _coverView = [[UIView alloc] init];
        _coverView.translatesAutoresizingMaskIntoConstraints = NO;
        _coverView.backgroundColor = [VPTheme cardRaised];
        _coverView.clipsToBounds = YES;
        _coverView.layer.cornerRadius = 16;
        _coverView.layer.cornerCurve = kCACornerCurveContinuous;
        _coverView.layer.borderWidth = 0.5;
        _coverView.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.10].CGColor;
        [self.contentView addSubview:_coverView];

        _thumbnail = [[UIImageView alloc] init];
        _thumbnail.translatesAutoresizingMaskIntoConstraints = NO;
        _thumbnail.contentMode = UIViewContentModeScaleAspectFill;
        _thumbnail.clipsToBounds = YES;
        _thumbnail.backgroundColor = [VPTheme cardRaised];
        [_coverView addSubview:_thumbnail];

        _placeholderIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"rectangle.stack"]];
        _placeholderIcon.translatesAutoresizingMaskIntoConstraints = NO;
        _placeholderIcon.tintColor = [UIColor colorWithWhite:1 alpha:0.34];
        _placeholderIcon.contentMode = UIViewContentModeScaleAspectFit;
        [_coverView addSubview:_placeholderIcon];

        _scrimView = [[UIView alloc] init];
        _scrimView.translatesAutoresizingMaskIntoConstraints = NO;
        _scrimView.userInteractionEnabled = NO;
        [_coverView addSubview:_scrimView];

        _scrimLayer = [CAGradientLayer layer];
        _scrimLayer.colors = @[
            (__bridge id)[UIColor colorWithWhite:0 alpha:0].CGColor,
            (__bridge id)[UIColor colorWithWhite:0 alpha:0.52].CGColor,
            (__bridge id)[UIColor colorWithWhite:0 alpha:0.88].CGColor
        ];
        _scrimLayer.locations = @[@0.36, @0.70, @1.0];
        _scrimLayer.startPoint = CGPointMake(0.5, 0.0);
        _scrimLayer.endPoint = CGPointMake(0.5, 1.0);
        [_scrimView.layer addSublayer:_scrimLayer];

        _nameLabel = [[UILabel alloc] init];
        _nameLabel.translatesAutoresizingMaskIntoConstraints = NO;
        _nameLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
        _nameLabel.textColor = [UIColor whiteColor];
        _nameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _nameLabel.numberOfLines = 1;
        _nameLabel.layer.shadowColor = [UIColor blackColor].CGColor;
        _nameLabel.layer.shadowOffset = CGSizeMake(0, 1);
        _nameLabel.layer.shadowRadius = 4;
        _nameLabel.layer.shadowOpacity = 0.42;
        _nameLabel.layer.masksToBounds = NO;
        [self.contentView addSubview:_nameLabel];

        _videoIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"play.rectangle"]];
        _videoIcon.translatesAutoresizingMaskIntoConstraints = NO;
        _videoIcon.tintColor = [UIColor colorWithWhite:1 alpha:0.68];
        _videoIcon.contentMode = UIViewContentModeScaleAspectFit;
        [_videoIcon.widthAnchor constraintEqualToConstant:12].active = YES;
        [_videoIcon.heightAnchor constraintEqualToConstant:12].active = YES;

        _countLabel = [[UILabel alloc] init];
        _countLabel.translatesAutoresizingMaskIntoConstraints = NO;
        _countLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightRegular];
        _countLabel.textColor = [UIColor colorWithWhite:1 alpha:0.70];
        _countLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _countLabel.adjustsFontSizeToFitWidth = YES;
        _countLabel.minimumScaleFactor = 0.82;
        _countLabel.numberOfLines = 1;
        _countLabel.layer.shadowColor = [UIColor blackColor].CGColor;
        _countLabel.layer.shadowOffset = CGSizeMake(0, 1);
        _countLabel.layer.shadowRadius = 3;
        _countLabel.layer.shadowOpacity = 0.34;
        _countLabel.layer.masksToBounds = NO;

        _metaStack = [[UIStackView alloc] initWithArrangedSubviews:@[_videoIcon, _countLabel]];
        _metaStack.translatesAutoresizingMaskIntoConstraints = NO;
        _metaStack.axis = UILayoutConstraintAxisHorizontal;
        _metaStack.alignment = UIStackViewAlignmentCenter;
        _metaStack.spacing = 4;
        _metaStack.userInteractionEnabled = NO;
        [self.contentView addSubview:_metaStack];

        _moreButton = [UIButton buttonWithType:UIButtonTypeCustom];
        _moreButton.translatesAutoresizingMaskIntoConstraints = NO;
        _moreButton.backgroundColor = [UIColor clearColor];
        _moreButton.showsMenuAsPrimaryAction = NO;
        _moreButton.hidden = YES;
        [_moreButton addTarget:self action:@selector(moreTouchDown) forControlEvents:UIControlEventTouchDown];
        [self.contentView addSubview:_moreButton];

        _moreBubble = [[UIView alloc] init];
        _moreBubble.translatesAutoresizingMaskIntoConstraints = NO;
        _moreBubble.userInteractionEnabled = NO;
        _moreBubble.backgroundColor = [UIColor colorWithWhite:0 alpha:0.30];
        _moreBubble.layer.cornerRadius = 15;
        _moreBubble.layer.cornerCurve = kCACornerCurveContinuous;
        _moreBubble.layer.borderWidth = 0.5;
        _moreBubble.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.16].CGColor;
        [_moreButton addSubview:_moreBubble];

        _moreDots = [[UIStackView alloc] init];
        _moreDots.translatesAutoresizingMaskIntoConstraints = NO;
        _moreDots.axis = UILayoutConstraintAxisVertical;
        _moreDots.alignment = UIStackViewAlignmentCenter;
        _moreDots.spacing = 3;
        _moreDots.userInteractionEnabled = NO;
        for (NSInteger i = 0; i < 3; i++) {
            UIView *dot = [[UIView alloc] init];
            dot.translatesAutoresizingMaskIntoConstraints = NO;
            dot.backgroundColor = [UIColor colorWithWhite:1 alpha:0.86];
            dot.layer.cornerRadius = 1.5;
            [dot.widthAnchor constraintEqualToConstant:3].active = YES;
            [dot.heightAnchor constraintEqualToConstant:3].active = YES;
            [_moreDots addArrangedSubview:dot];
        }
        [_moreBubble addSubview:_moreDots];

        _nameTrailingToMore = [_nameLabel.trailingAnchor constraintEqualToAnchor:_moreButton.leadingAnchor constant:-6];
        _nameTrailingToEdge = [_nameLabel.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-10];
        _metaTrailingToMore = [_metaStack.trailingAnchor constraintEqualToAnchor:_moreButton.leadingAnchor constant:-6];
        _metaTrailingToEdge = [_metaStack.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-10];
        _nameTrailingToEdge.active = YES;
        _metaTrailingToEdge.active = YES;

        [NSLayoutConstraint activateConstraints:@[
            [_coverView.topAnchor constraintEqualToAnchor:self.contentView.topAnchor],
            [_coverView.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor],
            [_coverView.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor],
            [_coverView.heightAnchor constraintEqualToAnchor:_coverView.widthAnchor],

            [_thumbnail.topAnchor constraintEqualToAnchor:_coverView.topAnchor],
            [_thumbnail.leadingAnchor constraintEqualToAnchor:_coverView.leadingAnchor],
            [_thumbnail.trailingAnchor constraintEqualToAnchor:_coverView.trailingAnchor],
            [_thumbnail.bottomAnchor constraintEqualToAnchor:_coverView.bottomAnchor],

            [_placeholderIcon.centerXAnchor constraintEqualToAnchor:_coverView.centerXAnchor],
            [_placeholderIcon.centerYAnchor constraintEqualToAnchor:_coverView.centerYAnchor],
            [_placeholderIcon.widthAnchor constraintEqualToConstant:30],
            [_placeholderIcon.heightAnchor constraintEqualToConstant:30],

            [_scrimView.topAnchor constraintEqualToAnchor:_coverView.topAnchor],
            [_scrimView.leadingAnchor constraintEqualToAnchor:_coverView.leadingAnchor],
            [_scrimView.trailingAnchor constraintEqualToAnchor:_coverView.trailingAnchor],
            [_scrimView.bottomAnchor constraintEqualToAnchor:_coverView.bottomAnchor],

            [_nameLabel.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:10],
            [_nameLabel.bottomAnchor constraintEqualToAnchor:_metaStack.topAnchor constant:-4],

            [_metaStack.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:10],
            [_metaStack.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-9],

            [_moreButton.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-3],
            [_moreButton.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-3],
            [_moreButton.widthAnchor constraintEqualToConstant:44],
            [_moreButton.heightAnchor constraintEqualToConstant:44],

            [_moreBubble.centerXAnchor constraintEqualToAnchor:_moreButton.centerXAnchor],
            [_moreBubble.centerYAnchor constraintEqualToAnchor:_moreButton.centerYAnchor],
            [_moreBubble.widthAnchor constraintEqualToConstant:30],
            [_moreBubble.heightAnchor constraintEqualToConstant:30],

            [_moreDots.centerXAnchor constraintEqualToAnchor:_moreBubble.centerXAnchor],
            [_moreDots.centerYAnchor constraintEqualToAnchor:_moreBubble.centerYAnchor]
        ]];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.scrimLayer.frame = self.scrimView.bounds;
    [CATransaction commit];
}

- (BOOL)isMoreTouchActive {
    return self.moreTouchActive;
}

- (void)moreTouchDown {
    self.moreTouchActive = YES;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        weakSelf.moreTouchActive = NO;
    });
}

- (void)setMoreMenu:(UIMenu *)moreMenu {
    _moreMenu = moreMenu;
    self.moreButton.menu = moreMenu;
    self.moreButton.showsMenuAsPrimaryAction = (moreMenu != nil);
    self.moreButton.hidden = (moreMenu == nil);
    self.nameTrailingToMore.active = (moreMenu != nil);
    self.nameTrailingToEdge.active = (moreMenu == nil);
    self.metaTrailingToMore.active = (moreMenu != nil);
    self.metaTrailingToEdge.active = (moreMenu == nil);
}

- (void)configureWithAlbum:(VPAlbum *)album
                 coverItem:(nullable VPVideoItem *)coverItem
                videoCount:(NSUInteger)videoCount
                imageCount:(NSUInteger)imageCount {
    self.albumID = album.albumID;
    self.nameLabel.text = album.name;
    NSUInteger total = videoCount + imageCount;
    if (total == 0) {
        self.countLabel.text = @"空相册";
    } else if (imageCount == 0) {
        self.countLabel.text = [NSString stringWithFormat:@"%lu 个视频", (unsigned long)videoCount];
    } else if (videoCount == 0) {
        self.countLabel.text = [NSString stringWithFormat:@"%lu 张图片", (unsigned long)imageCount];
    } else {
        self.countLabel.text = [NSString stringWithFormat:@"%lu 个视频 · %lu 张图片",
                                (unsigned long)videoCount, (unsigned long)imageCount];
    }
    self.videoIcon.image = [UIImage systemImageNamed:
                            (imageCount == 0 ? @"play.rectangle" : (videoCount == 0 ? @"photo" : @"square.stack"))];
    self.videoIcon.hidden = (total == 0);

    self.thumbnail.image = nil;
    self.placeholderIcon.hidden = NO;
    self.coverKey = coverItem.url.lastPathComponent;
    if (!coverItem) { return; }

    __weak typeof(self) weakSelf = self;
    NSString *albumID = album.albumID;
    NSString *coverKey = self.coverKey;
    [[VPLibrary shared] thumbnailForItem:coverItem completion:^(UIImage *image) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || ![self.albumID isEqualToString:albumID] || ![self.coverKey isEqualToString:coverKey]) { return; }
        if (image) {
            self.thumbnail.image = image;
            self.placeholderIcon.hidden = YES;
        }
    }];
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.albumID = nil;
    self.coverKey = nil;
    self.thumbnail.image = nil;
    self.placeholderIcon.hidden = NO;
    self.nameLabel.text = nil;
    self.countLabel.text = nil;
    self.videoIcon.hidden = NO;
    self.moreMenu = nil;
    self.moreButton.menu = nil;
    self.moreButton.accessibilityLabel = nil;
    self.moreTouchActive = NO;
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.contentView.alpha = highlighted ? 0.78 : 1.0;
}

@end
