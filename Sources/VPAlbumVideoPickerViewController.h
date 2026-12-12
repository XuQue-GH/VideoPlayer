#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// 从全部视频里多选，把视频加入指定相册。
@interface VPAlbumVideoPickerViewController : UIViewController

@property (nonatomic, copy, nullable) void (^completion)(void);

- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;
- (instancetype)initWithAlbumID:(NSString *)albumID;

@end

NS_ASSUME_NONNULL_END
