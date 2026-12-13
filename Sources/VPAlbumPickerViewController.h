#import <UIKit/UIKit.h>

@class VPAlbum;

NS_ASSUME_NONNULL_BEGIN

/// 导入或归类媒体时用来选相册。列表里带「新建相册」，没有相册时也能直接建。
/// 单选：点一个相册就结束；取消或下滑关闭时回调 nil。
@interface VPAlbumPickerViewController : UITableViewController

- (instancetype)initWithPrompt:(nullable NSString *)prompt
                defaultAlbumID:(nullable NSString *)defaultAlbumID
                     completion:(void (^)(VPAlbum * _Nullable album))completion;

/// footerText 说明「取消会发生什么」，避免用户不知道取消的后果。
- (instancetype)initWithPrompt:(nullable NSString *)prompt
                defaultAlbumID:(nullable NSString *)defaultAlbumID
                    footerText:(nullable NSString *)footerText
                     completion:(void (^)(VPAlbum * _Nullable album))completion;

/// 以系统底部卡片的形式从 host 弹出。iOS 16 上默认中号高度，可拉到全屏。
- (void)presentFromViewController:(UIViewController *)host;

@end

NS_ASSUME_NONNULL_END
