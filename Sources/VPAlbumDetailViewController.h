#import <UIKit/UIKit.h>

@class VPAlbum;

NS_ASSUME_NONNULL_BEGIN

@interface VPAlbumDetailViewController : UIViewController

- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;
- (instancetype)initWithAlbum:(VPAlbum *)album;

@end

NS_ASSUME_NONNULL_END
