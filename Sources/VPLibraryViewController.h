#import <UIKit/UIKit.h>
#import "VPLibrary.h"

NS_ASSUME_NONNULL_BEGIN

/// 视频库：导航栏大标题、列表、导入、排序、设置入口。
@interface VPLibraryViewController : UIViewController

- (void)playItem:(VPVideoItem *)item;

@end

NS_ASSUME_NONNULL_END
