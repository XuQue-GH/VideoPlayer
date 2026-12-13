#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// 目录扫描完成、items 已更新（主线程发出）。
FOUNDATION_EXPORT NSNotificationName const VPLibraryDidReloadNotification;

typedef NS_ENUM(NSInteger, VPMediaKind) {
    VPMediaKindVideo = 0,
    VPMediaKindImage = 1
};

@interface VPVideoItem : NSObject

@property (nonatomic, strong) NSURL *url;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *fileExtension;
@property (nonatomic) long long byteCount;
@property (nonatomic, assign) VPMediaKind kind;
@property (nonatomic) double duration;      // 0 表示还没解析出来；图片恒为 0
@property (nonatomic, strong, nullable) NSDate *modifiedAt;

@property (nonatomic, readonly, getter=isImage) BOOL image;
@property (nonatomic, readonly) NSString *subtitleText;   // "12:34 · 1.2 GB · MKV" / "1.2 MB · HEIC"

@end

/// 负责 Documents/Videos 与 Documents/Images 的增删查和缩略图缓存。
/// 全部本地，不发任何网络请求。
@interface VPLibrary : NSObject

@property (class, nonatomic, readonly) VPLibrary *shared;

@property (nonatomic, readonly) NSURL *folderURL;
@property (nonatomic, readonly) NSURL *imageFolderURL;
@property (nonatomic, readonly) NSArray<VPVideoItem *> *items;

/// 后台扫描视频与图片目录，完成后回主线程更新 items。
- (void)reload;
- (void)reloadWithCompletion:(void (^ _Nullable)(void))completion;

/// 导入外部文件（会复制到沙盒，自动处理重名）。completion 回到主线程。
- (void)importURLs:(NSArray<NSURL *> *)urls
          moveFile:(BOOL)move
        completion:(void (^)(NSArray<VPVideoItem *> *added))completion;

/// 导入器落盘用：图片进入 Images，视频进入 Videos。
- (NSURL *)folderURLForItemKind:(VPMediaKind)kind;

- (BOOL)deleteItem:(VPVideoItem *)item;

/// 批量删除文件并刷新一次列表。给「取消导入」回滚刚拷进来的文件用。
/// 返回实际删掉的数量。
- (NSUInteger)deleteItemsAtURLs:(NSArray<NSURL *> *)urls;

/// 重命名（只改主文件名，扩展名固定不变）。缩略图会一起迁移。
/// 失败时 errorText 返回给用户看的原因。
- (BOOL)renameItem:(VPVideoItem *)item toBaseName:(NSString *)baseName error:(NSString * _Nullable * _Nullable)errorText;

/// 缩略图：命中缓存立刻回调，否则后台生成一次并写盘。
- (void)thumbnailForItem:(VPVideoItem *)item completion:(void (^)(UIImage * _Nullable image))completion;

- (nullable VPVideoItem *)itemWithURL:(NSURL *)url;

@end

NS_ASSUME_NONNULL_END
