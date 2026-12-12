#import <Foundation/Foundation.h>
#import "VPAlbum.h"

NS_ASSUME_NONNULL_BEGIN

extern NSNotificationName const VPAlbumStoreDidChangeNotification;
extern NSString * const VPUnclassifiedAlbumID;

/// 相册数据的本地存储：创建相册、持久化、视频归属增删、未分类计算，
/// 以及视频重命名/删除后的归属同步。
@interface VPAlbumStore : NSObject

@property (class, nonatomic, readonly) VPAlbumStore *shared;

@property (nonatomic, copy, readonly) NSArray<VPAlbum *> *albums;

- (nullable VPAlbum *)createAlbumNamed:(NSString *)name
                             errorText:(NSString * _Nullable * _Nullable)errorText;

- (nullable VPAlbum *)albumWithID:(NSString *)albumID;

- (BOOL)addVideoKey:(NSString *)videoKey
          toAlbumID:(NSString *)albumID
          errorText:(NSString * _Nullable * _Nullable)errorText;

- (BOOL)removeVideoKey:(NSString *)videoKey
           fromAlbumID:(NSString *)albumID
             errorText:(NSString * _Nullable * _Nullable)errorText;

- (NSArray<NSString *> *)unclassifiedVideoKeysForAllKeys:(NSArray<NSString *> *)allKeys;

- (void)videoDidRenameFromKey:(NSString *)oldKey toKey:(NSString *)newKey;

- (void)videoDidDeleteKey:(NSString *)videoKey;

@end

NS_ASSUME_NONNULL_END
