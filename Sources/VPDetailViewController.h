#import <UIKit/UIKit.h>

@class VPVideoItem;

NS_ASSUME_NONNULL_BEGIN

/// 视频详情：文件名、格式、大小、时长、分辨率、时间和存储位置。
@interface VPDetailViewController : UITableViewController

- (instancetype)initWithItem:(VPVideoItem *)item;

@end

NS_ASSUME_NONNULL_END
