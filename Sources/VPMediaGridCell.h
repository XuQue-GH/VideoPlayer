#import <UIKit/UIKit.h>

@class VPVideoItem;

NS_ASSUME_NONNULL_BEGIN

/// 相册内部的 1:1 媒体方块：缩略图铺满，视频右下角显示时长。
@interface VPMediaGridCell : UICollectionViewCell

- (void)configureWithItem:(VPVideoItem *)item;

@end

NS_ASSUME_NONNULL_END
