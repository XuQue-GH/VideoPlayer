#import "VPDetailViewController.h"
#import "VPLibrary.h"
#import "VPTheme.h"
#import "VPLog.h"
#import <AVFoundation/AVFoundation.h>
#import <MobileVLCKit/MobileVLCKit.h>

@interface VPDetailViewController ()
@property (nonatomic, strong) VPVideoItem *item;
@property (nonatomic, strong) NSArray<NSArray<NSDictionary *> *> *sections;
@property (nonatomic, copy) NSString *resolutionText;
@property (nonatomic, strong) UIImageView *thumbView;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *metaLabel;
@end

@implementation VPDetailViewController

- (instancetype)initWithItem:(VPVideoItem *)item {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) {
        _item = item;
        _resolutionText = @"读取中…";
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    VPLogSetContext([NSString stringWithFormat:@"详情 %@", self.item.name]);
    self.title = @"详情";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.view.backgroundColor = [VPTheme background];
    self.tableView.backgroundColor = [VPTheme background];
    self.tableView.separatorColor = [VPTheme separator];
    self.tableView.rowHeight = 48;
    self.tableView.indicatorStyle = UIScrollViewIndicatorStyleWhite;

    [self buildRows];
    [self buildHeader];
    [self loadThumbnail];
    [self loadResolution];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UIView *header = self.tableView.tableHeaderView;
    if (!header) { return; }
    CGFloat width = self.tableView.bounds.size.width;
    if (width <= 0) { return; }

    BOOL widthChanged = fabs(header.frame.size.width - width) >= 0.5;
    if (widthChanged || fabs(header.frame.size.height - 138) >= 0.5) {
        header.frame = CGRectMake(0, 0, width, 138);
    }

    // 每次都重排子视图：UITableView 会自己把 tableHeaderView 撑到表宽，
    // 如果只在宽度变化时进这里，viewDidLoad 里用 0 宽度算出的负宽度会一直留着。
    self.thumbView.frame = CGRectMake(20, 20, 116, 66);
    CGFloat textX = CGRectGetMaxX(self.thumbView.frame) + 16;
    CGFloat textW = MAX(0, width - textX - 20);
    self.nameLabel.frame = CGRectMake(textX, 22, textW, 48);
    self.metaLabel.frame = CGRectMake(textX, 74, textW, 20);

    if (widthChanged) {
        self.tableView.tableHeaderView = header;
    }
}

#pragma mark - 数据

- (void)buildRows {
    NSString *fullName = self.item.url.lastPathComponent ?: self.item.name;
    NSString *format = self.item.fileExtension.length > 0 ? self.item.fileExtension.uppercaseString : @"未知";
    NSString *duration = self.item.duration > 0 ? VPClock(self.item.duration) : @"解析中…";
    NSString *modified = [self dateText:self.item.modifiedAt];
    NSDate *created = nil;
    [self.item.url getResourceValue:&created forKey:NSURLCreationDateKey error:NULL];

    double progress = [[VPLibrary shared] progressForItem:self.item];
    NSString *watched = @"未开始";
    NSString *left = @"—";
    if (progress > 0.5) {
        NSInteger percent = 0;
        if (self.item.duration > 0) {
            percent = (NSInteger)round(MIN(MAX(progress / self.item.duration, 0), 1) * 100);
            left = VPClock(MAX(0, self.item.duration - progress));
        }
        watched = percent > 0 ? [NSString stringWithFormat:@"%@（%ld%%）", VPClock(progress), (long)percent]
                              : VPClock(progress);
    } else if (self.item.duration > 0) {
        left = VPClock(self.item.duration);
    }

    self.sections = @[
        @[
            @{@"t": @"文件名", @"v": fullName},
            @{@"t": @"格式", @"v": format},
            @{@"t": @"大小", @"v": VPFileSize(self.item.byteCount)},
            @{@"t": @"时长", @"v": duration},
            @{@"t": @"分辨率", @"v": self.resolutionText ?: @"读取中…"},
        ],
        @[
            @{@"t": @"修改时间", @"v": modified},
            @{@"t": @"添加时间", @"v": [self dateText:created]},
        ],
        @[
            @{@"t": @"上次看到", @"v": watched},
            @{@"t": @"剩余", @"v": left},
        ],
        @[
            @{@"t": @"存储位置", @"v": @"Videos 文件夹"},
        ],
    ];
}

- (NSString *)dateText:(NSDate *)date {
    if (!date) { return @"—"; }
    return [NSDateFormatter localizedStringFromDate:date
                                          dateStyle:NSDateFormatterMediumStyle
                                          timeStyle:NSDateFormatterShortStyle];
}

#pragma mark - 头部

- (void)buildHeader {
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.tableView.bounds.size.width, 138)];
    header.backgroundColor = [UIColor clearColor];

    self.thumbView = [[UIImageView alloc] initWithFrame:CGRectMake(20, 20, 116, 66)];
    self.thumbView.backgroundColor = [VPTheme card];
    self.thumbView.contentMode = UIViewContentModeScaleAspectFill;
    self.thumbView.clipsToBounds = YES;
    self.thumbView.layer.cornerRadius = 10;
    self.thumbView.layer.cornerCurve = kCACornerCurveContinuous;
    self.thumbView.image = [UIImage systemImageNamed:@"film"];
    self.thumbView.tintColor = [VPTheme tertiaryLabel];
    [header addSubview:self.thumbView];

    self.nameLabel = [[UILabel alloc] initWithFrame:CGRectMake(152, 22, MAX(0, header.bounds.size.width - 172), 48)];
    self.nameLabel.textColor = [VPTheme primaryLabel];
    self.nameLabel.font = [UIFont systemFontOfSize:19 weight:UIFontWeightSemibold];
    self.nameLabel.numberOfLines = 2;
    self.nameLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [header addSubview:self.nameLabel];

    self.metaLabel = [[UILabel alloc] initWithFrame:CGRectMake(152, 74, MAX(0, header.bounds.size.width - 172), 20)];
    self.metaLabel.textColor = [VPTheme secondaryLabel];
    self.metaLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    [header addSubview:self.metaLabel];

    NSString *format = self.item.fileExtension.length > 0 ? self.item.fileExtension.uppercaseString : @"未知";
    NSString *duration = self.item.duration > 0 ? VPClock(self.item.duration) : @"--:--";
    self.nameLabel.text = self.item.url.lastPathComponent ?: self.item.name;
    self.metaLabel.text = [NSString stringWithFormat:@"%@ · %@ · %@", format, VPFileSize(self.item.byteCount), duration];

    self.tableView.tableHeaderView = header;
}

- (void)loadThumbnail {
    __weak typeof(self) weakSelf = self;
    [[VPLibrary shared] thumbnailForItem:self.item completion:^(UIImage *image) {
        if (!image) { return; }
        dispatch_async(dispatch_get_main_queue(), ^{
            weakSelf.thumbView.image = image;
            weakSelf.thumbView.tintColor = nil;
        });
    }];
}

#pragma mark - 分辨率

- (void)loadResolution {
    NSURL *url = self.item.url;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *text = nil;
        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
        NSArray<AVAssetTrack *> *tracks = [asset tracksWithMediaType:AVMediaTypeVideo];
        AVAssetTrack *track = tracks.firstObject;
        if (track) {
            CGSize natural = track.naturalSize;
            CGRect rect = CGRectApplyAffineTransform(CGRectMake(0, 0, natural.width, natural.height), track.preferredTransform);
            CGFloat w = fabs(rect.size.width);
            CGFloat h = fabs(rect.size.height);
            if (w > 1 && h > 1) {
                text = [NSString stringWithFormat:@"%.0f×%.0f", w, h];
            }
        }
        if (!text) {
            VLCMedia *media = [VLCMedia mediaWithURL:url];
            for (NSDictionary *info in media.tracksInformation) {
                if (![info[VLCMediaTracksInformationType] isEqualToString:VLCMediaTracksInformationTypeVideo]) { continue; }
                NSNumber *width = info[VLCMediaTracksInformationVideoWidth];
                NSNumber *height = info[VLCMediaTracksInformationVideoHeight];
                if (width.intValue > 1 && height.intValue > 1) {
                    text = [NSString stringWithFormat:@"%d×%d", width.intValue, height.intValue];
                }
                break;
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            self.resolutionText = text ?: @"未知";
            [self buildRows];
            [self.tableView reloadData];
            VPLogLine(@"Detail", @"分辨率 %@", self.resolutionText);
        });
    });
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return self.sections.count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.sections[section].count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    switch (section) {
        case 0: return @"文件";
        case 1: return @"时间";
        case 2: return @"播放";
        default: return @"位置";
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 2) {
        return @"进度只记在本机；清空播放记录不会删除视频文件。";
    }
    if (section == 3) {
        return @"文件 App › 我的 iPhone › 视频播放器 › Videos";
    }
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"detail"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:@"detail"];
    }
    NSDictionary *row = self.sections[indexPath.section][indexPath.row];
    cell.backgroundColor = [VPTheme card];
    cell.textLabel.text = row[@"t"];
    cell.textLabel.textColor = [VPTheme primaryLabel];
    cell.textLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightRegular];
    cell.detailTextLabel.text = row[@"v"];
    cell.detailTextLabel.textColor = [VPTheme secondaryLabel];
    cell.detailTextLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightRegular];
    cell.detailTextLabel.adjustsFontSizeToFitWidth = YES;
    cell.detailTextLabel.minimumScaleFactor = 0.75;
    cell.detailTextLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    return cell;
}

@end
