#import <UIKit/UIKit.h>

@interface VPAppDelegate : UIResponder <UIApplicationDelegate>

@property (nonatomic, strong) UIWindow *window;

/// 冷启动时通过「文件」或隔空投送传进来的文件会先放在这里，等列表页加载完再取走。
+ (NSMutableArray<NSURL *> *)pendingOpenURLs;

@end
