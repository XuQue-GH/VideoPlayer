#import "VPAlbumCell.h"
#import "VPAlbum.h"
#import "VPTheme.h"

@interface VPAlbumCell ()
@property (nonatomic, strong) UIView *coverView;
@property (nonatomic, strong) UIImageView *coverIcon;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *detailLabel;
@end

@implementation VPAlbumCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.contentView.backgroundColor = [UIColor clearColor];
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        self.accessoryType = UITableViewCellAccessoryNone;

        _coverView = [[UIView alloc] init];
        _coverView.translatesAutoresizingMaskIntoConstraints = NO;
        _coverView.backgroundColor = [VPTheme cardRaised];
        _coverView.layer.cornerRadius = 8;
        _coverView.layer.cornerCurve = kCACornerCurveContinuous;
        _coverView.layer.borderWidth = 0.5;
        _coverView.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.10].CGColor;
        [self.contentView addSubview:_coverView];

        _coverIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"rectangle.stack"]];
        _coverIcon.translatesAutoresizingMaskIntoConstraints = NO;
        _coverIcon.tintColor = [UIColor colorWithWhite:1 alpha:0.42];
        _coverIcon.contentMode = UIViewContentModeScaleAspectFit;
        [_coverView addSubview:_coverIcon];

        _nameLabel = [[UILabel alloc] init];
        _nameLabel.translatesAutoresizingMaskIntoConstraints = NO;
        _nameLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
        _nameLabel.textColor = [UIColor whiteColor];
        _nameLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
        [self.contentView addSubview:_nameLabel];

        _detailLabel = [[UILabel alloc] init];
        _detailLabel.translatesAutoresizingMaskIntoConstraints = NO;
        _detailLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
        _detailLabel.textColor = [VPTheme secondaryLabel];
        [self.contentView addSubview:_detailLabel];

        [NSLayoutConstraint activateConstraints:@[
            [_coverView.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
            [_coverView.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
            [_coverView.widthAnchor constraintEqualToConstant:72],
            [_coverView.heightAnchor constraintEqualToConstant:72],

            [_coverIcon.centerXAnchor constraintEqualToAnchor:_coverView.centerXAnchor],
            [_coverIcon.centerYAnchor constraintEqualToAnchor:_coverView.centerYAnchor],
            [_coverIcon.widthAnchor constraintEqualToConstant:24],
            [_coverIcon.heightAnchor constraintEqualToConstant:24],

            [_nameLabel.leadingAnchor constraintEqualToAnchor:_coverView.trailingAnchor constant:14],
            [_nameLabel.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],
            [_nameLabel.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:16],

            [_detailLabel.leadingAnchor constraintEqualToAnchor:_nameLabel.leadingAnchor],
            [_detailLabel.trailingAnchor constraintEqualToAnchor:_nameLabel.trailingAnchor],
            [_detailLabel.topAnchor constraintEqualToAnchor:_nameLabel.bottomAnchor constant:4]
        ]];
    }
    return self;
}

- (void)configureWithAlbum:(VPAlbum *)album {
    self.nameLabel.text = album.name;
    if (album.videoKeys.count == 0) {
        self.detailLabel.text = @"空相册";
    } else {
        self.detailLabel.text = [NSString stringWithFormat:@"%lu 个视频", (unsigned long)album.videoKeys.count];
    }
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.nameLabel.text = nil;
    self.detailLabel.text = nil;
}

@end
