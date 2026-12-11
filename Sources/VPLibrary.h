#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, VPSortMode) {
    VPSortModeRecent = 0,   // 最近添加
    VPSortModeName,         // 名称
    VPSortModeDuration,     // 时长
    VPSortModeSize          // 大小
};

@interface VPVideoItem : NSObject

@property (nonatomic, strong) NSURL *url;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *fileExtension;
@property (nonatomic) long long byteCount;
@property (nonatomic) double duration;      // 0 表示还没解析出来
@property (nonatomic, strong, nullable) NSDate *modifiedAt;

@property (nonatomic, readonly) NSString *subtitleText;   // "12:34 · 1.2 GB · MKV"

@end

/// 负责 Documents/Videos 目录的增删查、缩略图缓存、播放进度读写。
/// 全部本地，不发任何网络请求。
@interface VPLibrary : NSObject

@property (class, nonatomic, readonly) VPLibrary *shared;

@property (nonatomic, readonly) NSURL *folderURL;
@property (nonatomic, readonly) NSArray<VPVideoItem *> *items;
@property (nonatomic) VPSortMode sortMode;

- (void)reload;

/// 导入外部文件（会复制到沙盒，自动处理重名）。completion 回到主线程。
- (void)importURLs:(NSArray<NSURL *> *)urls
          moveFile:(BOOL)move
        completion:(void (^)(NSArray<VPVideoItem *> *added))completion;

- (BOOL)deleteItem:(VPVideoItem *)item;

/// 重命名（只改主文件名，扩展名固定不变）。缩略图与续播进度会一起迁移。
/// 失败时 errorText 返回给用户看的原因。
- (BOOL)renameItem:(VPVideoItem *)item toBaseName:(NSString *)baseName error:(NSString * _Nullable * _Nullable)errorText;

/// 缩略图：命中缓存立刻回调，否则后台生成一次并写盘。
- (void)thumbnailForItem:(VPVideoItem *)item completion:(void (^)(UIImage * _Nullable image))completion;

- (nullable VPVideoItem *)itemWithURL:(NSURL *)url;
- (nullable VPVideoItem *)itemAfter:(VPVideoItem *)item;

/// 播放进度（秒）。没有记录返回 0。
- (double)progressForItem:(VPVideoItem *)item;
- (void)setProgress:(double)seconds forItem:(VPVideoItem *)item;
- (void)clearProgressForItem:(VPVideoItem *)item;

@end

NS_ASSUME_NONNULL_END
