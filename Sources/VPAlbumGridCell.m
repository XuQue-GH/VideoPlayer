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
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *countLabel;
@end

@implementation VPAlbumGridCell

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.contentView.backgroundColor = [UIColor clearColor];

        _coverView = [[UIView alloc] init];
        _coverView.translatesAutoresizingMaskIntoConstraints = NO;
        _coverView.backgroundColor = [VPTheme cardRaised];
        _coverView.clipsToBounds = YES;
        _coverView.layer.cornerRadius = 10;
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

        _nameLabel = [[UILabel alloc] init];
        _nameLabel.translatesAutoresizingMaskIntoConstraints = NO;
        _nameLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        _nameLabel.textColor = [UIColor whiteColor];
        _nameLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
        [self.contentView addSubview:_nameLabel];

        _countLabel = [[UILabel alloc] init];
        _countLabel.translatesAutoresizingMaskIntoConstraints = NO;
        _countLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightRegular];
        _countLabel.textColor = [VPTheme secondaryLabel];
        [self.contentView addSubview:_countLabel];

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

            [_nameLabel.topAnchor constraintEqualToAnchor:_coverView.bottomAnchor constant:8],
            [_nameLabel.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:2],
            [_nameLabel.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-2],

            [_countLabel.topAnchor constraintEqualToAnchor:_nameLabel.bottomAnchor constant:2],
            [_countLabel.leadingAnchor constraintEqualToAnchor:_nameLabel.leadingAnchor],
            [_countLabel.trailingAnchor constraintEqualToAnchor:_nameLabel.trailingAnchor],
            [_countLabel.bottomAnchor constraintLessThanOrEqualToAnchor:self.contentView.bottomAnchor]
        ]];
    }
    return self;
}

- (void)configureWithAlbum:(VPAlbum *)album coverItem:(nullable VPVideoItem *)coverItem videoCount:(NSUInteger)videoCount {
    self.albumID = album.albumID;
    self.nameLabel.text = album.name;
    self.countLabel.text = videoCount == 0
        ? @"空相册"
        : [NSString stringWithFormat:@"%lu 个视频", (unsigned long)videoCount];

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
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.contentView.alpha = highlighted ? 0.72 : 1.0;
}

@end
