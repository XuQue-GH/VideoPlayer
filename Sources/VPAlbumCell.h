#import <UIKit/UIKit.h>

@class VPAlbum;

NS_ASSUME_NONNULL_BEGIN

@interface VPAlbumCell : UITableViewCell

- (void)configureWithAlbum:(VPAlbum *)album;

@end

NS_ASSUME_NONNULL_END
