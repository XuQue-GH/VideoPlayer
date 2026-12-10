#import <UIKit/UIKit.h>
#import "VPLibrary.h"

NS_ASSUME_NONNULL_BEGIN

/// 全屏播放页。单击显隐控件、双击左右 ±10 秒、长按 2 倍速、上下滑调亮度/音量、
/// 横向拖动找进度。所有手势都有对应的屏幕按钮，不依赖手势才能完成操作。
@interface VPPlayerViewController : UIViewController

- (instancetype)initWithItem:(VPVideoItem *)item playlist:(NSArray<VPVideoItem *> *)playlist;

@end

NS_ASSUME_NONNULL_END
