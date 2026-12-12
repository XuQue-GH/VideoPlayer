#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// AirPlay / 蓝牙路由选择面板。设备列表完全交给系统的 AVRoutePickerView，
/// 不自行扫描或绘制设备，避免和系统路由状态不同步。
@interface VPCastViewController : UIViewController

@end

NS_ASSUME_NONNULL_END
