#import <UIKit/UIKit.h>

@class VPVideoItem;

NS_ASSUME_NONNULL_BEGIN

/// 全屏图片查看器：只接收图片，视频不进入左右翻页序列。
@interface VPImageViewController : UIViewController

- (instancetype)initWithItems:(NSArray<VPVideoItem *> *)items
                   startIndex:(NSUInteger)startIndex;

@end

NS_ASSUME_NONNULL_END
