#import "VPVideoCell.h"
#import "VPLibrary.h"
#import "VPTheme.h"

@interface VPVideoCell ()
@property (nonatomic, strong) UIImageView *thumbnail;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *detailLabel;
@property (nonatomic, strong) UIImageView *placeholderIcon;
@property (nonatomic, copy, nullable) NSString *itemKey;
@end

@implementation VPVideoCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.contentView.backgroundColor = [UIColor clearColor];
        self.selectionStyle = UITableViewCellSelectionStyleDefault;
        UIView *selected = [[UIView alloc] init];
        selected.backgroundColor = [UIColor colorWithWhite:1 alpha:0.06];
        self.selectedBackgroundView = selected;

        _thumbnail = [[UIImageView alloc] init];
        _thumbnail.translatesAutoresizingMaskIntoConstraints = NO;
        _thumbnail.contentMode = UIViewContentModeScaleAspectFill;
        _thumbnail.clipsToBounds = YES;
        _thumbnail.backgroundColor = [VPTheme cardRaised];
        _thumbnail.layer.cornerRadius = 10;
        _thumbnail.layer.cornerCurve = kCACornerCurveContinuous;
        _thumbnail.layer.borderWidth = 0.5;
        _thumbnail.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.10].CGColor;
        [self.contentView addSubview:_thumbnail];

        _placeholderIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"film"]];
        _placeholderIcon.translatesAutoresizingMaskIntoConstraints = NO;
        _placeholderIcon.tintColor = [UIColor colorWithWhite:1 alpha:0.30];
        _placeholderIcon.contentMode = UIViewContentModeScaleAspectFit;
        [_thumbnail addSubview:_placeholderIcon];

        _nameLabel = [[UILabel alloc] init];
        _nameLabel.translatesAutoresizingMaskIntoConstraints = NO;
        _nameLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
        _nameLabel.textColor = [UIColor whiteColor];
        _nameLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
        [self.contentView addSubview:_nameLabel];

        _detailLabel = [[UILabel alloc] init];
        _detailLabel.translatesAutoresizingMaskIntoConstraints = NO;
        _detailLabel.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightRegular];
        _detailLabel.textColor = [VPTheme secondaryLabel];
        [self.contentView addSubview:_detailLabel];

        [NSLayoutConstraint activateConstraints:@[
            [_thumbnail.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
            [_thumbnail.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
            [_thumbnail.widthAnchor constraintEqualToConstant:72],
            [_thumbnail.heightAnchor constraintEqualToAnchor:_thumbnail.widthAnchor],

            [_placeholderIcon.centerXAnchor constraintEqualToAnchor:_thumbnail.centerXAnchor],
            [_placeholderIcon.centerYAnchor constraintEqualToAnchor:_thumbnail.centerYAnchor],
            [_placeholderIcon.widthAnchor constraintEqualToConstant:24],
            [_placeholderIcon.heightAnchor constraintEqualToConstant:24],

            [_nameLabel.leadingAnchor constraintEqualToAnchor:_thumbnail.trailingAnchor constant:14],
            [_nameLabel.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],
            [_nameLabel.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:16],

            [_detailLabel.leadingAnchor constraintEqualToAnchor:_nameLabel.leadingAnchor],
            [_detailLabel.trailingAnchor constraintEqualToAnchor:_nameLabel.trailingAnchor],
            [_detailLabel.topAnchor constraintEqualToAnchor:_nameLabel.bottomAnchor constant:3]
        ]];
    }
    return self;
}

- (void)configureWithItem:(VPVideoItem *)item {
    self.itemKey = item.url.lastPathComponent;
    self.nameLabel.text = item.name;
    self.detailLabel.text = item.subtitleText;
    self.placeholderIcon.image = [UIImage systemImageNamed:(item.isImage ? @"photo" : @"film")];
    self.thumbnail.image = nil;
    self.placeholderIcon.hidden = NO;
    self.thumbnail.backgroundColor = [VPTheme cardRaised];

    __weak typeof(self) weakSelf = self;
    NSString *key = self.itemKey;
    [[VPLibrary shared] thumbnailForItem:item completion:^(UIImage *image) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || ![self.itemKey isEqualToString:key]) { return; }
        if (image) {
            self.thumbnail.image = image;
            self.placeholderIcon.hidden = YES;
        }
    }];
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.itemKey = nil;
    self.thumbnail.image = nil;
    self.placeholderIcon.hidden = NO;
}

@end
