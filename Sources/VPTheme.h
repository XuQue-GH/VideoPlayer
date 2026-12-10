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

NSString *VPClock(double seconds);
NSString *VPShortClock(double seconds);
NSString *VPSignedClock(double seconds);
NSString *VPFileSize(long long bytes);

NS_ASSUME_NONNULL_END
