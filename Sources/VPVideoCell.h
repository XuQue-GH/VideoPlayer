#import <UIKit/UIKit.h>

@class VPVideoItem;

NS_ASSUME_NONNULL_BEGIN

@interface VPVideoCell : UITableViewCell

- (void)configureWithItem:(VPVideoItem *)item;

@end

NS_ASSUME_NONNULL_END
