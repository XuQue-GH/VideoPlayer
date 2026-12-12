#import <UIKit/UIKit.h>

@class VPAlbum;
@class VPVideoItem;

NS_ASSUME_NONNULL_BEGIN

@interface VPAlbumGridCell : UICollectionViewCell

/// 右上角「更多」按钮使用的菜单；传 nil 时隐藏该按钮（例如「未分类」）。
@property (nonatomic, strong, nullable) UIMenu *moreMenu;

- (BOOL)isMoreTouchActive;

- (void)configureWithAlbum:(VPAlbum *)album
             coverItem:(nullable VPVideoItem *)coverItem
            videoCount:(NSUInteger)videoCount
            imageCount:(NSUInteger)imageCount;

@end

NS_ASSUME_NONNULL_END
