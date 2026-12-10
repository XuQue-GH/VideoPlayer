#import "VPAppDelegate.h"
#import "VPLibraryViewController.h"
#import "VPLibrary.h"
#import "VPTheme.h"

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
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.window.tintColor = [VPTheme accent];
    self.window.backgroundColor = [UIColor blackColor];

    VPLibraryViewController *library = [[VPLibraryViewController alloc] initWithNibName:nil bundle:nil];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:library];
    nav.navigationBar.prefersLargeTitles = YES;
    nav.navigationBar.tintColor = [VPTheme accent];
    nav.view.backgroundColor = [VPTheme background];
    nav.navigationBar.barStyle = UIBarStyleBlack;
    self.window.rootViewController = nav;

    [self.window makeKeyAndVisible];
    return YES;
}

- (UIInterfaceOrientationMask)application:(UIApplication *)application supportedInterfaceOrientationsForWindow:(UIWindow *)window {
    return UIInterfaceOrientationMaskAllButUpsideDown;
}

#pragma mark - 从「文件」/ 隔空投送 打开

- (BOOL)application:(UIApplication *)app openURL:(NSURL *)url options:(NSDictionary<UIApplicationOpenURLOptionsKey, id> *)options {
    if (url.isFileURL) {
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
