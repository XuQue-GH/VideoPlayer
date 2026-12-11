#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// 全 App 统一的视觉参数。所有颜色都按 iOS 深色模式的可读性挑过，
/// 文字对比度均在 4.5:1 以上，控件点击区域不小于 44pt。
@interface VPTheme : NSObject

+ (UIColor *)accent;          // 主操作蓝 #0A84FF
+ (UIColor *)background;      // 页面底色 纯黑
+ (UIColor *)card;            // 卡片底色 #1C1C1E
+ (UIColor *)cardRaised;      // 更高一层 #2C2C2E
+ (UIColor *)separator;       // 分隔线
+ (UIColor *)primaryLabel;    // 主文字
+ (UIColor *)secondaryLabel;  // 次文字
+ (UIColor *)tertiaryLabel;   // 三级文字
+ (UIColor *)danger;          // 删除红 #FF453A

/// 视频画面上的蒙层渐变，保证白字在亮画面上也看得清。
+ (CAGradientLayer *)topScrim;
+ (CAGradientLayer *)bottomScrim;

@end

/// 总时长显示：四舍五入到整秒，用于详情页、列表和总时长。
NSString *VPClock(double seconds);
/// 播放位置显示：向下取整，避免 0.5 秒就提前跳到 0:01。
NSString *VPElapsedClock(double seconds);
/// 剩余时间显示：按“总时长 - 已播放秒数”计算，到 0 显示 0:00；
/// 总时长未知时返回 --:--，避免加载中显示 -0:00。
NSString *VPRemainingClock(double current, double duration);
/// 拖动 HUD 的带符号增量；不足 1 秒时保留一位小数，避免显示 +0:00。
NSString *VPSignedClock(double seconds);
NSString *VPFileSize(long long bytes);

NS_ASSUME_NONNULL_END
