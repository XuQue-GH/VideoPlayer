#import <UIKit/UIKit.h>

@class VPAlbum;
@class VPVideoItem;

NS_ASSUME_NONNULL_BEGIN

@interface VPAlbumGridCell : UICollectionViewCell

- (void)configureWithAlbum:(VPAlbum *)album coverItem:(nullable VPVideoItem *)coverItem videoCount:(NSUInteger)videoCount;

@end

NS_ASSUME_NONNULL_END
