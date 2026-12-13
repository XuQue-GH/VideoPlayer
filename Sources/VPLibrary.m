#import "VPLibrary.h"
#import "VPTheme.h"
#import "VPLog.h"
#import <AVFoundation/AVFoundation.h>
#import <CommonCrypto/CommonDigest.h>
#import <MobileVLCKit/MobileVLCKit.h>
#import <ImageIO/ImageIO.h>

NSNotificationName const VPLibraryDidReloadNotification = @"VPLibraryDidReloadNotification";

static NSSet<NSString *> *VPSupportedVideoExtensions(void) {
    static NSSet<NSString *> *extensions = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        extensions = [NSSet setWithArray:@[
            @"mp4", @"m4v", @"mov", @"qt",
            @"mkv", @"webm", @"avi", @"flv", @"wmv", @"asf",
            @"ts", @"m2ts", @"mts", @"mpg", @"mpeg", @"mpe",
            @"3gp", @"3g2", @"ogv", @"rm", @"rmvb", @"vob", @"divx", @"mxf"
        ]];
    });
    return extensions;
}

static NSSet<NSString *> *VPSupportedImageExtensions(void) {
    static NSSet<NSString *> *extensions = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        extensions = [NSSet setWithArray:@[@"jpg", @"jpeg", @"png", @"heic", @"heif"]];
    });
    return extensions;
}

static BOOL VPIsSupportedFileURL(NSURL *url, NSSet<NSString *> *extensions) {
    if (!url.isFileURL) { return NO; }
    NSString *extension = url.pathExtension.lowercaseString;
    if (extension.length == 0 || ![extensions containsObject:extension]) {
        return NO;
    }

    NSNumber *isRegular = nil;
    [url getResourceValue:&isRegular forKey:NSURLIsRegularFileKey error:NULL];
    if (isRegular && !isRegular.boolValue) { return NO; }

    NSNumber *size = nil;
    [url getResourceValue:&size forKey:NSURLFileSizeKey error:NULL];
    if (size && size.longLongValue <= 0) { return NO; }
    return YES;
}

static BOOL VPIsSupportedVideoURL(NSURL *url) {
    return VPIsSupportedFileURL(url, VPSupportedVideoExtensions());
}

static BOOL VPIsSupportedImageURL(NSURL *url) {
    return VPIsSupportedFileURL(url, VPSupportedImageExtensions());
}


static UIImage *VPImageThumbnailForURL(NSURL *url, CGFloat maxPixel) {
    CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL);
    if (!source) { return nil; }
    NSDictionary *options = @{
        (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
        (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform: @YES,
        (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize: @(MAX(64.0, maxPixel))
    };
    CGImageRef cg = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
    CFRelease(source);
    if (!cg) { return nil; }
    UIImage *image = [UIImage imageWithCGImage:cg];
    CGImageRelease(cg);
    return image;
}

@implementation VPVideoItem

- (BOOL)isImage {
    return self.kind == VPMediaKindImage;
}

- (NSString *)subtitleText {
    NSMutableArray<NSString *> *pieces = [NSMutableArray array];
    if (!self.isImage && self.duration > 0) {
        [pieces addObject:VPClock(self.duration)];
    }
    NSString *size = VPFileSize(self.byteCount);
    if (size.length > 0) {
        [pieces addObject:size];
    }
    if (self.fileExtension.length > 0) {
        [pieces addObject:[self.fileExtension uppercaseString]];
    }
    return [pieces componentsJoinedByString:@" · "];
}

@end

#pragma mark - VLC 缩略图（AVFoundation 打不开的封装，比如 MKV）

@interface VPVLCThumbnailRequest : NSObject <VLCMediaThumbnailerDelegate>
@property (nonatomic, strong) VLCMediaThumbnailer *thumbnailer;
@property (nonatomic, copy) void (^completion)(UIImage *);
@property (nonatomic) BOOL finished;
@end

@implementation VPVLCThumbnailRequest

- (void)finishWithImage:(nullable UIImage *)image {
    if (self.finished) { return; }
    self.finished = YES;
    self.thumbnailer = nil;
    void (^completion)(UIImage *) = self.completion;
    self.completion = nil;
    if (completion) { completion(image); }
}

- (void)mediaThumbnailer:(VLCMediaThumbnailer *)mediaThumbnailer didFinishThumbnail:(CGImageRef)thumbnail {
    UIImage *image = thumbnail ? [UIImage imageWithCGImage:thumbnail] : nil;
    dispatch_async(dispatch_get_main_queue(), ^{ [self finishWithImage:image]; });
}

- (void)mediaThumbnailerDidTimeOut:(VLCMediaThumbnailer *)mediaThumbnailer {
    dispatch_async(dispatch_get_main_queue(), ^{ [self finishWithImage:nil]; });
}

@end

@interface VPLibrary ()
@property (nonatomic, readwrite) NSURL *folderURL;
@property (nonatomic, readwrite) NSURL *imageFolderURL;
@property (nonatomic, readwrite) NSArray<VPVideoItem *> *items;
@property (nonatomic, strong) NSCache<NSString *, UIImage *> *thumbCache;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *durationCache;
@property (nonatomic, strong) NSMutableSet<NSString *> *activeDurationProbes;
@property (nonatomic, strong) NSURL *thumbFolderURL;
@property (nonatomic, strong) dispatch_queue_t workQueue;
@property (nonatomic, strong) NSMutableSet<VPVLCThumbnailRequest *> *activeThumbRequests;
@property (nonatomic) NSInteger reloadGeneration;
@property (nonatomic, strong) NSMutableArray<void (^)(void)> *pendingReloadCompletions;

- (void)finishDurationProbeForKey:(NSString *)key url:(NSURL *)url seconds:(double)seconds;
- (NSArray<VPVideoItem *> *)scanItemsWithDurationSnapshot:(NSDictionary<NSString *, NSNumber *> *)durations;
@end

@implementation VPLibrary

+ (VPLibrary *)shared {
    static VPLibrary *shared = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shared = [[VPLibrary alloc] init];
    });
    return shared;
}

- (NSURL *)folderURLForItemKind:(VPMediaKind)kind {
    return kind == VPMediaKindImage ? self.imageFolderURL : self.folderURL;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _items = @[];
        _thumbCache = [[NSCache alloc] init];
        _thumbCache.countLimit = 120;
        _durationCache = [NSMutableDictionary dictionary];
        _activeDurationProbes = [NSMutableSet set];
        _workQueue = dispatch_queue_create("com.personal.videoplayer.library", DISPATCH_QUEUE_SERIAL);
        _activeThumbRequests = [NSMutableSet set];
        _reloadGeneration = 0;
        _pendingReloadCompletions = [NSMutableArray array];

        NSFileManager *fm = [NSFileManager defaultManager];
        NSURL *documents = [fm URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
        _folderURL = [documents URLByAppendingPathComponent:@"Videos" isDirectory:YES];
        _imageFolderURL = [documents URLByAppendingPathComponent:@"Images" isDirectory:YES];
        [fm createDirectoryAtURL:_folderURL withIntermediateDirectories:YES attributes:nil error:NULL];
        [fm createDirectoryAtURL:_imageFolderURL withIntermediateDirectories:YES attributes:nil error:NULL];

        NSURL *caches = [fm URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
        _thumbFolderURL = [caches URLByAppendingPathComponent:@"VPLibrary/thumbs" isDirectory:YES];
        [fm createDirectoryAtURL:_thumbFolderURL withIntermediateDirectories:YES attributes:nil error:NULL];

        // 列表固定按修改时间倒序，早期版本的排序开关已全部下线，顺手清掉旧偏好。
        [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"vp.sortMode"];

        [self loadDurationCache];
        [self reload];
    }
    return self;
}

#pragma mark - 列表

- (void)reload {
    [self reloadWithCompletion:nil];
}

- (void)reloadWithCompletion:(void (^)(void))completion {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self reloadWithCompletion:completion];
        });
        return;
    }

    if (completion) {
        [self.pendingReloadCompletions addObject:[completion copy]];
    }
    self.reloadGeneration += 1;
    NSInteger generation = self.reloadGeneration;
    NSDictionary<NSString *, NSNumber *> *durationSnapshot = [self.durationCache copy];

    dispatch_async(self.workQueue, ^{
        NSArray<VPVideoItem *> *found = [self scanItemsWithDurationSnapshot:durationSnapshot];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != self.reloadGeneration) {
                // 后面还有一次更新的扫描；这次结果直接丢掉，别让旧列表覆盖新列表。
                // 所有等待中的 completion 都由最新一轮统一回调。
                return;
            }
            self.items = found;
            NSUInteger videoCount = 0;
            NSUInteger imageCount = 0;
            for (VPVideoItem *item in found) {
                if (item.isImage) {
                    imageCount += 1;
                } else {
                    videoCount += 1;
                    if (item.duration <= 0) { [self probeDurationForItem:item]; }
                }
            }
            VPLogLine(@"Library", @"扫描完成 %lu 个视频 / %lu 张图片", (unsigned long)videoCount, (unsigned long)imageCount);
            [[NSNotificationCenter defaultCenter] postNotificationName:VPLibraryDidReloadNotification object:self];

            NSArray<void (^)(void)> *callbacks = [self.pendingReloadCompletions copy];
            [self.pendingReloadCompletions removeAllObjects];
            for (void (^callback)(void) in callbacks) {
                callback();
            }
        });
    });
}

/// 纯后台扫描：只读文件系统和传入的时长快照，不碰 self.items / 主线程 UI。
- (NSArray<VPVideoItem *> *)scanItemsWithDurationSnapshot:(NSDictionary<NSString *, NSNumber *> *)durations {
    NSMutableArray<VPVideoItem *> *found = [NSMutableArray array];
    [found addObjectsFromArray:[self scanFolder:self.folderURL kind:VPMediaKindVideo durations:durations]];
    [found addObjectsFromArray:[self scanFolder:self.imageFolderURL kind:VPMediaKindImage durations:durations]];

    [found sortUsingComparator:^NSComparisonResult(VPVideoItem *a, VPVideoItem *b) {
        NSDate *da = a.modifiedAt ?: [NSDate distantPast];
        NSDate *db = b.modifiedAt ?: [NSDate distantPast];
        return [db compare:da];
    }];
    return found;
}

- (NSArray<VPVideoItem *> *)scanFolder:(NSURL *)folder
                                  kind:(VPMediaKind)kind
                             durations:(NSDictionary<NSString *, NSNumber *> *)durations {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray<NSURLResourceKey> *keys = @[NSURLIsRegularFileKey, NSURLFileSizeKey, NSURLContentModificationDateKey];
    NSArray<NSURL *> *urls = [fm contentsOfDirectoryAtURL:folder
                               includingPropertiesForKeys:keys
                                                  options:NSDirectoryEnumerationSkipsHiddenFiles
                                                    error:NULL];
    NSMutableArray<VPVideoItem *> *found = [NSMutableArray array];
    for (NSURL *url in urls) {
        NSNumber *isRegular = nil;
        [url getResourceValue:&isRegular forKey:NSURLIsRegularFileKey error:NULL];
        if (!isRegular.boolValue) { continue; }
        BOOL supported = kind == VPMediaKindImage ? VPIsSupportedImageURL(url) : VPIsSupportedVideoURL(url);
        if (!supported) { continue; }

        VPVideoItem *item = [VPVideoItem new];
        item.url = url;
        item.name = url.lastPathComponent.stringByDeletingPathExtension;
        item.fileExtension = url.pathExtension;
        item.kind = kind;
        NSNumber *size = nil;
        [url getResourceValue:&size forKey:NSURLFileSizeKey error:NULL];
        item.byteCount = size.longLongValue;
        NSDate *modified = nil;
        [url getResourceValue:&modified forKey:NSURLContentModificationDateKey error:NULL];
        item.modifiedAt = modified;

        if (kind == VPMediaKindVideo) {
            NSNumber *cached = durations[[self cacheKeyForURL:url]];
            if (cached.doubleValue > 0) { item.duration = cached.doubleValue; }
        }
        [found addObject:item];
    }
    return found;
}

- (VPVideoItem *)itemWithURL:(NSURL *)url {
    NSURL *target = url.URLByStandardizingPath;
    for (VPVideoItem *item in self.items) {
        if ([item.url.URLByStandardizingPath.path isEqualToString:target.path]) {
            return item;
        }
    }
    return nil;
}

#pragma mark - 时长

- (void)probeDurationForItem:(VPVideoItem *)item {
    if (item.isImage) { return; }
    NSString *key = [self cacheKeyForURL:item.url];
    NSNumber *cached = self.durationCache[key];
    if (cached.doubleValue > 0) {
        item.duration = cached.doubleValue;
        return;
    }
    // 页面每次出现都会 reload；同一个文件已有在途解析时不要再开一份。
    if ([self.activeDurationProbes containsObject:key]) { return; }
    [self.activeDurationProbes addObject:key];

    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:item.url options:nil];
    __weak typeof(self) weakSelf = self;
    [asset loadValuesAsynchronouslyForKeys:@[@"duration"] completionHandler:^{
        __strong typeof(weakSelf) self2 = weakSelf;
        if (!self2) { return; }
        NSError *error = nil;
        AVKeyValueStatus status = [asset statusOfValueForKey:@"duration" error:&error];
        if (status != AVKeyValueStatusLoaded) {
            VPLogLine(@"Library", @"读时长失败 %@：%@，改用 VLC 解析", item.url.lastPathComponent,
                      error.localizedDescription ?: @"未知错误");
            dispatch_async(self2.workQueue, ^{
                double seconds = [self2 vlcDurationForURL:item.url];
                dispatch_async(dispatch_get_main_queue(), ^{
                    __strong typeof(weakSelf) self3 = weakSelf;
                    if (!self3) { return; }
                    [self3 finishDurationProbeForKey:key url:item.url seconds:seconds];
                });
            });
            return;
        }
        double seconds = CMTimeGetSeconds(asset.duration);
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self3 = weakSelf;
            if (!self3) { return; }
            [self3 finishDurationProbeForKey:key url:item.url seconds:seconds];
        });
    }];
}

/// 解析完成统一回主线程收尾：更新当前列表里同 URL 的对象，避免 reload 换了新对象后通知落到旧对象上。
- (void)finishDurationProbeForKey:(NSString *)key url:(NSURL *)url seconds:(double)seconds {
    [self.activeDurationProbes removeObject:key];
    if (!isfinite(seconds) || seconds <= 0) { return; }
    VPVideoItem *current = [self itemWithURL:url];
    if (!current) { return; }
    current.duration = seconds;
    self.durationCache[key] = @(seconds);
    [self saveDurationCache];
    [[NSNotificationCenter defaultCenter] postNotificationName:@"VPLibraryItemUpdated" object:current];
}

- (NSString *)cacheKeyForURL:(NSURL *)url {
    NSNumber *size = nil;
    NSDate *date = nil;
    [url getResourceValue:&size forKey:NSURLFileSizeKey error:NULL];
    [url getResourceValue:&date forKey:NSURLContentModificationDateKey error:NULL];
    return [NSString stringWithFormat:@"%@|%lld|%.0f", url.lastPathComponent, size.longLongValue, date.timeIntervalSince1970];
}

- (NSURL *)durationCacheURL {
    NSURL *caches = [[NSFileManager defaultManager] URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
    return [[caches URLByAppendingPathComponent:@"VPLibrary" isDirectory:YES] URLByAppendingPathComponent:@"durations.plist"];
}

- (void)loadDurationCache {
    NSDictionary *dict = [NSDictionary dictionaryWithContentsOfURL:[self durationCacheURL]];
    if (dict) { [self.durationCache addEntriesFromDictionary:dict]; }
}

- (void)saveDurationCache {
    // 字典只在主线程读写；后台只负责把主线程拍好的快照落盘，避免边写边被改。
    NSDictionary *snapshot = [self.durationCache copy];
    dispatch_async(self.workQueue, ^{
        [snapshot writeToURL:[self durationCacheURL] atomically:YES];
    });
}

#pragma mark - 导入 / 删除

- (void)importURLs:(NSArray<NSURL *> *)urls moveFile:(BOOL)move completion:(void (^)(NSArray<VPVideoItem *> *))completion {
    if (urls.count == 0) {
        if (completion) { completion(@[]); }
        return;
    }
    dispatch_async(self.workQueue, ^{
        NSMutableArray<NSURL *> *copied = [NSMutableArray array];
        NSFileManager *fm = [NSFileManager defaultManager];
        for (NSURL *source in urls) {
            BOOL scoped = [source startAccessingSecurityScopedResource];
            BOOL isImage = VPIsSupportedImageURL(source);
            if (!isImage && !VPIsSupportedVideoURL(source)) {
                if (scoped) { [source stopAccessingSecurityScopedResource]; }
                VPLogLine(@"Import", @"跳过不支持的文件 %@", source.lastPathComponent ?: @"?");
                continue;
            }
            VPMediaKind kind = isImage ? VPMediaKindImage : VPMediaKindVideo;
            NSURL *destination = [self uniqueDestinationForName:source.lastPathComponent kind:kind];
            NSError *error = nil;
            BOOL ok = NO;
            if (move) {
                ok = [fm moveItemAtURL:source toURL:destination error:&error];
            }
            if (!ok) {
                error = nil;
                ok = [fm copyItemAtURL:source toURL:destination error:&error];
            }
            if (scoped) { [source stopAccessingSecurityScopedResource]; }
            if (ok) {
                [copied addObject:destination];
                VPLogLine(@"Import", @"%@导入 %@ 成功 %.1f MB",
                          isImage ? @"图片" : @"视频", destination.lastPathComponent,
                          [[[NSFileManager defaultManager] attributesOfItemAtPath:destination.path error:NULL][NSFileSize] doubleValue] / 1024.0 / 1024.0);
            } else {
                VPLogLine(@"Import", @"%@导入 %@ 失败：%@", isImage ? @"图片" : @"视频", source.lastPathComponent,
                          error.localizedDescription ?: @"未知错误");
            }
        }
        VPLogLine(@"Import", @"文件导入结束，成功 %lu / %lu", (unsigned long)copied.count, (unsigned long)urls.count);
        dispatch_async(dispatch_get_main_queue(), ^{
            [self reloadWithCompletion:^{
                NSMutableArray<VPVideoItem *> *added = [NSMutableArray array];
                for (NSURL *url in copied) {
                    VPVideoItem *item = [self itemWithURL:url];
                    if (item) { [added addObject:item]; }
                }
                if (completion) { completion(added); }
            }];
        });
    });
}

- (NSURL *)uniqueDestinationForName:(NSString *)name kind:(VPMediaKind)kind {
    NSURL *folder = [self folderURLForItemKind:kind];
    NSString *clean = name.length > 0 ? name : (kind == VPMediaKindImage ? @"image" : @"video");
    NSString *base = clean.stringByDeletingPathExtension;
    NSString *ext = clean.pathExtension;
    NSURL *destination = [folder URLByAppendingPathComponent:clean];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSInteger index = 2;
    while ([fm fileExistsAtPath:destination.path]) {
        NSString *next = ext.length > 0
            ? [NSString stringWithFormat:@"%@ %ld.%@", base, (long)index, ext]
            : [NSString stringWithFormat:@"%@ %ld", base, (long)index];
        destination = [folder URLByAppendingPathComponent:next];
        index += 1;
    }
    return destination;
}

- (BOOL)deleteItem:(VPVideoItem *)item {
    NSError *error = nil;
    BOOL ok = [[NSFileManager defaultManager] removeItemAtURL:item.url error:&error];
    VPLogLine(@"Library", @"删除 %@ %@%@", item.name, ok ? @"成功" : @"失败",
              ok ? @"" : [NSString stringWithFormat:@"：%@", error.localizedDescription ?: @"?"]);
    if (ok) {
        [self.thumbCache removeObjectForKey:[self thumbKeyForItem:item]];
        [[NSFileManager defaultManager] removeItemAtURL:[self thumbURLForItem:item] error:NULL];

        // 先从内存列表移除，调用方紧接着刷新 UI 时不会短暂显示已删除的行；完整扫描随后在后台校准。
        // 按路径比对而不是对象指针：后台扫描可能刚换过一轮 VPVideoItem 对象。
        NSMutableArray<VPVideoItem *> *remaining = [NSMutableArray array];
        for (VPVideoItem *candidate in self.items) {
            if (![candidate.url.path isEqualToString:item.url.path]) {
                [remaining addObject:candidate];
            }
        }
        self.items = remaining;
        [[NSNotificationCenter defaultCenter] postNotificationName:VPLibraryDidReloadNotification object:self];
        [self reload];
    }
    return ok;
}

- (NSUInteger)deleteItemsAtURLs:(NSArray<NSURL *> *)urls {
    if (urls.count == 0) { return 0; }
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray<NSString *> *paths = [NSMutableArray array];
    NSMutableDictionary<NSString *, VPVideoItem *> *itemsByPath = [NSMutableDictionary dictionary];
    for (VPVideoItem *candidate in self.items) { itemsByPath[candidate.url.path] = candidate; }

    NSUInteger removed = 0;
    for (NSURL *url in urls) {
        NSError *error = nil;
        if (![fm fileExistsAtPath:url.path]) { continue; }
        if (![fm removeItemAtURL:url error:&error]) {
            VPLogLine(@"Library", @"回滚删除 %@ 失败：%@", url.lastPathComponent,
                      error.localizedDescription ?: @"未知错误");
            continue;
        }
        VPVideoItem *item = itemsByPath[url.path];
        if (item) {
            [self.thumbCache removeObjectForKey:[self thumbKeyForItem:item]];
            [fm removeItemAtURL:[self thumbURLForItem:item] error:NULL];
        }
        removed += 1;
        [paths addObject:url.path];
        VPLogLine(@"Library", @"回滚删除 %@", url.lastPathComponent);
    }
    if (removed == 0) { return 0; }

    NSMutableArray<VPVideoItem *> *remaining = [NSMutableArray array];
    for (VPVideoItem *item in self.items) {
        if (![paths containsObject:item.url.path]) { [remaining addObject:item]; }
    }
    self.items = remaining;
    [[NSNotificationCenter defaultCenter] postNotificationName:VPLibraryDidReloadNotification object:self];
    [self reload];
    return removed;
}

#pragma mark - 重命名

static BOOL VPRenameFail(NSString **errorText, NSString *reason) {
    if (errorText) { *errorText = reason; }
    return NO;
}

- (BOOL)renameItem:(VPVideoItem *)item toBaseName:(NSString *)baseName error:(NSString **)errorText {
    NSString *clean = [baseName stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (clean.length == 0) {
        return VPRenameFail(errorText, @"名称不能为空");
    }
    if ([clean containsString:@"/"] || [clean containsString:@":"]) {
        return VPRenameFail(errorText, @"名称不能包含「/」或「:」");
    }
    if ([clean hasPrefix:@"."]) {
        return VPRenameFail(errorText, @"名称不能以「.」开头");
    }

    NSFileManager *fm = [NSFileManager defaultManager];
    NSURL *oldURL = item.url;
    NSString *ext = item.fileExtension ?: @"";
    // 用户如果把扩展名也打进来了，先去掉，避免出现 xxx.mkv.mkv
    if (ext.length > 0 && clean.pathExtension.length > 0 &&
        [clean.pathExtension caseInsensitiveCompare:ext] == NSOrderedSame) {
        clean = clean.stringByDeletingPathExtension;
        if (clean.length == 0) {
            return VPRenameFail(errorText, @"名称不能为空");
        }
    }
    NSString *newName = ext.length > 0 ? [clean stringByAppendingPathExtension:ext] : clean;
    NSURL *parentFolder = oldURL.URLByDeletingLastPathComponent;
    NSURL *newURL = [parentFolder URLByAppendingPathComponent:newName isDirectory:NO];
    NSString *oldName = oldURL.lastPathComponent;

    if ([newName isEqualToString:oldName]) {
        return YES;
    }

    BOOL sameFileIgnoringCase = ([oldURL.path caseInsensitiveCompare:newURL.path] == NSOrderedSame);
    if (!sameFileIgnoringCase && [fm fileExistsAtPath:newURL.path]) {
        return VPRenameFail(errorText, @"已经有同名文件了");
    }

    // 迁移用的旧缓存信息要在移动前取；图片没有时长缓存。
    NSString *oldDurationKey = nil;
    NSNumber *durationValue = nil;
    if (!item.isImage) {
        oldDurationKey = [self cacheKeyForURL:oldURL];
        durationValue = self.durationCache[oldDurationKey];
        if (durationValue.doubleValue <= 0 && item.duration > 0) {
            durationValue = @(item.duration);
        }
    }
    NSString *oldThumbKey = [self thumbKeyForItem:item];
    NSURL *oldThumbURL = [self thumbURLForItem:item];

    NSError *moveError = nil;
    BOOL moved = NO;
    if (sameFileIgnoringCase) {
        // 大小写改名：先挪到临时名，再落到目标名，避免在大小写不敏感的文件系统上原地打转
        NSURL *tempURL = [parentFolder URLByAppendingPathComponent:
                          [NSString stringWithFormat:@".vprename-%@", [[NSUUID UUID] UUIDString]]];
        if ([fm moveItemAtURL:oldURL toURL:tempURL error:&moveError]) {
            moved = [fm moveItemAtURL:tempURL toURL:newURL error:&moveError];
            if (!moved) {
                // 第二步失败就把文件挪回原名，不能让视频卡在临时名上消失
                [fm moveItemAtURL:tempURL toURL:oldURL error:NULL];
            }
        }
    } else {
        moved = [fm moveItemAtURL:oldURL toURL:newURL error:&moveError];
    }
    if (!moved) {
        VPLogLine(@"LibraryUI", @"重命名失败 %@ -> %@：%@", oldName, newName, moveError.localizedDescription ?: @"未知错误");
        return VPRenameFail(errorText, moveError.localizedDescription ?: @"文件改名失败");
    }

    // 时长缓存：键里带文件名和修改时间，换名后重新算一次键，把旧值搬过去
    if (!item.isImage && durationValue.doubleValue > 0) {
        [self.durationCache removeObjectForKey:oldDurationKey];
        NSString *newDurationKey = [self cacheKeyForURL:newURL];
        self.durationCache[newDurationKey] = durationValue;
        [self saveDurationCache];
    }

    // 缩略图缓存：内存里删掉旧键，磁盘上的 png 改成新键
    [self.thumbCache removeObjectForKey:oldThumbKey];
    VPVideoItem *probe = [VPVideoItem new];
    probe.url = newURL;
    NSString *newThumbKey = [self thumbKeyForItem:probe];
    NSURL *newThumbURL = [self.thumbFolderURL URLByAppendingPathComponent:newThumbKey isDirectory:NO];
    if ([fm fileExistsAtPath:oldThumbURL.path]) {
        [fm removeItemAtURL:newThumbURL error:NULL];
        [fm moveItemAtURL:oldThumbURL toURL:newThumbURL error:NULL];
    }

    NSDate *modified = nil;
    [newURL getResourceValue:&modified forKey:NSURLContentModificationDateKey error:NULL];
    // 后台扫描可能已经换过列表对象；按旧路径把当前列表里的同一文件一起更新，
    // 保证紧接着的 itemWithURL: 和 UI 刷新拿到的都是新名字。
    for (VPVideoItem *candidate in self.items) {
        if (![candidate.url.path isEqualToString:oldURL.path]) { continue; }
        candidate.url = newURL;
        candidate.name = newURL.lastPathComponent.stringByDeletingPathExtension;
        candidate.fileExtension = newURL.pathExtension;
        if (modified) { candidate.modifiedAt = modified; }
    }
    item.url = newURL;
    item.name = newURL.lastPathComponent.stringByDeletingPathExtension;
    item.fileExtension = newURL.pathExtension;
    if (modified) { item.modifiedAt = modified; }

    VPLogLine(@"LibraryUI", @"重命名 %@ -> %@", oldName, newName);
    [[NSNotificationCenter defaultCenter] postNotificationName:VPLibraryDidReloadNotification object:self];
    [self reload];
    return YES;
}

#pragma mark - 缩略图

- (NSString *)thumbKeyForItem:(VPVideoItem *)item {
    NSData *data = [item.url.lastPathComponent dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_MD5_DIGEST_LENGTH];
    CC_MD5(data.bytes, (CC_LONG)data.length, digest);
    NSMutableString *hex = [NSMutableString string];
    for (int i = 0; i < CC_MD5_DIGEST_LENGTH; i++) {
        [hex appendFormat:@"%02x", digest[i]];
    }
    return hex;
}

- (NSURL *)thumbURLForItem:(VPVideoItem *)item {
    return [self.thumbFolderURL URLByAppendingPathComponent:[self thumbKeyForItem:item] isDirectory:NO];
}

- (void)thumbnailForItem:(VPVideoItem *)item completion:(void (^)(UIImage *))completion {
    NSString *key = [self thumbKeyForItem:item];
    UIImage *cached = [self.thumbCache objectForKey:key];
    if (cached) {
        completion(cached);
        return;
    }
    NSURL *thumbURL = [self thumbURLForItem:item];
    dispatch_async(self.workQueue, ^{
        UIImage *image = [UIImage imageWithContentsOfFile:thumbURL.path];
        if (!image) {
            image = [self generateThumbnailForItem:item];
            if (image) {
                [UIImageJPEGRepresentation(image, 0.82) writeToURL:thumbURL atomically:YES];
            }
        }
        if (image) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self.thumbCache setObject:image forKey:key];
                completion(image);
            });
            return;
        }
        // 图片没有视频帧可截，缩略图生成失败就直接结束。
        if (item.isImage) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil); });
            return;
        }
        // AVFoundation 打不开（MKV 等），回主线程用 VLC 取一帧
        dispatch_async(dispatch_get_main_queue(), ^{
            [self vlcThumbnailForItem:item completion:^(UIImage *vlcImage) {
                if (!vlcImage) {
                    completion(nil);
                    return;
                }
                dispatch_async(self.workQueue, ^{
                    [UIImageJPEGRepresentation(vlcImage, 0.82) writeToURL:thumbURL atomically:YES];
                    dispatch_async(dispatch_get_main_queue(), ^{
                        [self.thumbCache setObject:vlcImage forKey:key];
                        completion(vlcImage);
                    });
                });
            }];
        });
    });
}

- (nullable UIImage *)generateThumbnailForItem:(VPVideoItem *)item {
    if (item.isImage) {
        return VPImageThumbnailForURL(item.url, 640.0);
    }
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:item.url options:nil];
    AVAssetImageGenerator *generator = [AVAssetImageGenerator assetImageGeneratorWithAsset:asset];
    generator.appliesPreferredTrackTransform = YES;
    generator.maximumSize = CGSizeMake(640, 360);
    generator.requestedTimeToleranceBefore = CMTimeMakeWithSeconds(1.0, 600);
    generator.requestedTimeToleranceAfter = CMTimeMakeWithSeconds(1.0, 600);

    double duration = item.duration;
    double seconds = duration > 0 ? MIN(3.0, MAX(0.2, duration * 0.1)) : 1.0;
    CMTime time = CMTimeMakeWithSeconds(seconds, 600);
    CGImageRef cg = NULL;
    NSError *error = nil;
    cg = [generator copyCGImageAtTime:time actualTime:NULL error:&error];
    if (!cg) {
        // 有的文件开头没有关键帧，退一步取 0 秒再试一次。
        cg = [generator copyCGImageAtTime:kCMTimeZero actualTime:NULL error:NULL];
    }
    if (!cg) {
        VPLogLine(@"Library", @"缩略图失败 %@：%@ %ld，改用 VLC", item.url.lastPathComponent,
                  error.domain ?: @"-", (long)error.code);
        return nil;
    }
    UIImage *image = [UIImage imageWithCGImage:cg];
    CGImageRelease(cg);
    return image;
}

#pragma mark - VLC 兜底（MKV 等 AVFoundation 不支持的封装）

- (double)vlcDurationForURL:(NSURL *)url {
    VLCMedia *media = [VLCMedia mediaWithURL:url];
    [media parseWithOptions:VLCMediaParseLocal];
    VLCTime *length = [media lengthWaitUntilDate:[NSDate dateWithTimeIntervalSinceNow:3.0]];
    double seconds = length.intValue / 1000.0;
    if (!isfinite(seconds) || seconds <= 0) {
        VPLogLine(@"Library", @"VLC 读时长失败 %@", url.lastPathComponent);
        return 0;
    }
    VPLogLine(@"Library", @"VLC 读时长成功 %@ %.1f 秒", url.lastPathComponent, seconds);
    return seconds;
}

- (void)vlcThumbnailForItem:(VPVideoItem *)item completion:(void (^)(UIImage *))completion {
    if (item.isImage) {
        if (completion) { completion(nil); }
        return;
    }
    VLCMedia *media = [VLCMedia mediaWithURL:item.url];
    VPVLCThumbnailRequest *request = [VPVLCThumbnailRequest new];

    VLCMediaThumbnailer *thumbnailer = [VLCMediaThumbnailer thumbnailerWithMedia:media andDelegate:request];
    request.thumbnailer = thumbnailer;
    thumbnailer.thumbnailWidth = 640;
    thumbnailer.thumbnailHeight = 360;
    thumbnailer.snapshotPosition = 0.12f;

    __weak typeof(self) weakSelf = self;
    __weak VPVLCThumbnailRequest *weakRequest = request;
    request.completion = ^(UIImage *image) {
        VPLogLine(@"Library", @"VLC 缩略图 %@ %@", item.url.lastPathComponent, image ? @"成功" : @"失败");
        if (completion) { completion(image); }
        [weakSelf.activeThumbRequests removeObject:weakRequest];
    };

    [self.activeThumbRequests addObject:request];
    [thumbnailer fetchThumbnail];

    // 兜底：缩略图器自己的超时不触发时，也别让请求挂着
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [request finishWithImage:nil];
    });
}

@end
