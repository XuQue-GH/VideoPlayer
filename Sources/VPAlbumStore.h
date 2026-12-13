#import <Foundation/Foundation.h>
#import "VPAlbum.h"

NS_ASSUME_NONNULL_BEGIN

extern NSNotificationName const VPAlbumStoreDidChangeNotification;

/// 相册数据的本地存储：创建相册、持久化、项目归属增删，
/// 以及视频重命名/删除后的归属同步。
@interface VPAlbumStore : NSObject

@property (class, nonatomic, readonly) VPAlbumStore *shared;

@property (nonatomic, copy, readonly) NSArray<VPAlbum *> *albums;

/// 相册索引损坏时，loadAlbums 会备份原文件并从空列表启动。
@property (nonatomic, readonly) BOOL didRecoverFromCorruptData;
@property (nonatomic, strong, readonly, nullable) NSURL *corruptBackupURL;

- (nullable VPAlbum *)createAlbumNamed:(NSString *)name
                             errorText:(NSString * _Nullable * _Nullable)errorText;

- (BOOL)renameAlbumWithID:(NSString *)albumID
                   toName:(NSString *)name
                errorText:(NSString * _Nullable * _Nullable)errorText;

- (BOOL)deleteAlbumWithID:(NSString *)albumID
                errorText:(NSString * _Nullable * _Nullable)errorText;

- (nullable VPAlbum *)albumWithID:(NSString *)albumID;

- (BOOL)addVideoKeys:(NSArray<NSString *> *)videoKeys
           toAlbumID:(NSString *)albumID
           errorText:(NSString * _Nullable * _Nullable)errorText;

- (BOOL)addVideoKey:(NSString *)videoKey
          toAlbumID:(NSString *)albumID
          errorText:(NSString * _Nullable * _Nullable)errorText;

- (BOOL)removeVideoKey:(NSString *)videoKey
           fromAlbumID:(NSString *)albumID
             errorText:(NSString * _Nullable * _Nullable)errorText;

/// 给定媒体库里全部的文件名，返回不属于任何相册的那些。
- (NSArray<NSString *> *)keysWithoutAlbumForAllKeys:(NSArray<NSString *> *)allKeys;

/// 返回包含这个文件名的所有相册；用于判断移出后是否还有别处可去。
- (NSArray<VPAlbum *> *)albumsContainingVideoKey:(NSString *)videoKey;

- (BOOL)videoDidRenameFromKey:(NSString *)oldKey
                        toKey:(NSString *)newKey
                    errorText:(NSString * _Nullable * _Nullable)errorText;

- (BOOL)videoDidDeleteKey:(NSString *)videoKey
                errorText:(NSString * _Nullable * _Nullable)errorText;

@end

NS_ASSUME_NONNULL_END
