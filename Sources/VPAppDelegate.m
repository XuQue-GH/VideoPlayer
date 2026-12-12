#import "VPAppDelegate.h"
#import "VPLibraryViewController.h"
#import "VPLibrary.h"
#import "VPTheme.h"
#import "VPLog.h"

/// 视频库只支持竖屏；播放页是独立的模态控制器，自己按横竖屏按钮切换方向。
/// 导航控制器默认可能把方向询问吞成 All，这里显式转发给当前页面。
@interface VPNavigationController : UINavigationController
@end

@implementation VPNavigationController

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    UIViewController *top = self.topViewController;
    return top ? [top supportedInterfaceOrientations] : UIInterfaceOrientationMaskPortrait;
}

@end

@implementation VPAppDelegate

+ (NSMutableArray<NSURL *> *)pendingOpenURLs {
    static NSMutableArray<NSURL *> *urls = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        urls = [NSMutableArray array];
    });
    return urls;
}

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    VPLogSetup();
    VPLogLine(@"App", @"启动完成，进入视频库");
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.window.tintColor = [VPTheme accent];
    self.window.backgroundColor = [UIColor blackColor];

    VPLibraryViewController *library = [[VPLibraryViewController alloc] initWithNibName:nil bundle:nil];
    UINavigationController *nav = [[VPNavigationController alloc] initWithRootViewController:library];
    nav.navigationBar.prefersLargeTitles = YES;
    nav.navigationBar.tintColor = [VPTheme accent];
    nav.view.backgroundColor = [VPTheme background];
    nav.navigationBar.barStyle = UIBarStyleBlack;
    self.window.rootViewController = nav;

    [self.window makeKeyAndVisible];
    return YES;
}

- (void)applicationDidEnterBackground:(UIApplication *)application {
    VPLogLine(@"App", @"进入后台");
    VPLogMarkCleanExit();
    VPLogFlush();
}

- (void)applicationWillTerminate:(UIApplication *)application {
    VPLogLine(@"App", @"正常退出");
    VPLogMarkCleanExit();
    VPLogFlush();
}

- (void)applicationDidReceiveMemoryWarning:(UIApplication *)application {
    VPLogLine(@"App", @"收到内存警告，占用 %.0f MB", VPLogMemoryMB());
}

- (UIInterfaceOrientationMask)application:(UIApplication *)application supportedInterfaceOrientationsForWindow:(UIWindow *)window {
    return UIInterfaceOrientationMaskAllButUpsideDown;
}

#pragma mark - 从「文件」/ 隔空投送 打开

- (BOOL)application:(UIApplication *)app openURL:(NSURL *)url options:(NSDictionary<UIApplicationOpenURLOptionsKey, id> *)options {
    if (url.isFileURL) {
        VPLogLine(@"App", @"外部文件打开：%@", url.lastPathComponent);
        [[VPAppDelegate pendingOpenURLs] addObject:url];
        [[NSNotificationCenter defaultCenter] postNotificationName:@"VPImportExternalFiles" object:@[url]];
        return YES;
    }
    return NO;
}

- (BOOL)application:(UIApplication *)application openURL:(NSURL *)url sourceApplication:(NSString *)sourceApplication annotation:(id)annotation {
    return [self application:application openURL:url options:@{}];
}

@end
