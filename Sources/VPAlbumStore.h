#import <Foundation/Foundation.h>
#import "VPAlbum.h"

NS_ASSUME_NONNULL_BEGIN

extern NSNotificationName const VPAlbumStoreDidChangeNotification;

/// 相册数据的本地存储。当前只负责相册本身的创建和持久化；
/// 视频归属、重命名/删除同步留到后续功能接入。
@interface VPAlbumStore : NSObject

@property (class, nonatomic, readonly) VPAlbumStore *shared;

@property (nonatomic, copy, readonly) NSArray<VPAlbum *> *albums;

- (nullable VPAlbum *)createAlbumNamed:(NSString *)name
                             errorText:(NSString * _Nullable * _Nullable)errorText;

@end

NS_ASSUME_NONNULL_END
