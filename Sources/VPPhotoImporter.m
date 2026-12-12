#import "VPPhotoImporter.h"
#import "VPTheme.h"
#import "VPLog.h"
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <fcntl.h>
#import <unistd.h>
#import <sys/stat.h>
#import <stdlib.h>

/// 分块拷贝的块大小。4 MB 在闪存上足够快，也让进度条每 0.1 秒左右动一次。
static const size_t kVPChunkSize = 4 * 1024 * 1024;

static NSString *VPImportTimestamp(void);

@interface VPPhotoImporter () <PHPickerViewControllerDelegate>

@property (nonatomic, weak, nullable) UIViewController *host;
@property (nonatomic, strong) dispatch_queue_t workQueue;
@property (atomic) BOOL cancelled;
@property (nonatomic, strong, nullable) NSProgress *currentLoad;
@property (nonatomic) NSInteger total;

@end

@implementation VPPhotoImporter

- (instancetype)init {
    self = [super init];
    if (self) {
        _workQueue = dispatch_queue_create("com.personal.videoplayer.photoimport", DISPATCH_QUEUE_SERIAL);
    }
    return self;
}

#pragma mark - 选择器

- (void)presentPickerFrom:(UIViewController *)host {
    self.host = host;
    VPLogLine(@"PhotoImport", @"打开相册选择器");

    PHPickerConfiguration *configuration = [[PHPickerConfiguration alloc] init];
    configuration.filter = [PHPickerFilter anyFilterMatchingSubfilters:@[
        [PHPickerFilter videosFilter],
        [PHPickerFilter imagesFilter]
    ]];
    configuration.selectionLimit = 0;   // 0 = 不限制，可多选
    // 保持原片，不为了「兼容」去转码：转码慢，而且可能损失画质。
    configuration.preferredAssetRepresentationMode = PHPickerConfigurationAssetRepresentationModeCurrent;

    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:configuration];
    picker.delegate = self;
    [host presentViewController:picker animated:YES completion:nil];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    __weak typeof(self) weakSelf = self;
    [picker dismissViewControllerAnimated:YES completion:^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) { return; }
        VPLogLine(@"PhotoImport", @"相册选中 %lu 个", (unsigned long)results.count);
        if (results.count == 0) {
            if (self.completionHandler) { self.completionHandler(@[], 0, YES); }
            return;
        }
        self.total = results.count;
        dispatch_async(self.workQueue, ^{
            [self processResults:results];
        });
    }];
}

- (void)cancel {
    VPLogLine(@"PhotoImport", @"用户取消导入");
    self.cancelled = YES;
    [self.currentLoad cancel];
}

#pragma mark - 处理

- (void)processResults:(NSArray<PHPickerResult *> *)results {
    NSMutableArray<NSURL *> *written = [NSMutableArray array];
    NSInteger failed = 0;

    for (NSInteger index = 0; index < (NSInteger)results.count; index++) {
        if (self.cancelled) { break; }
        @autoreleasepool {
            NSURL *destination = [self importResult:results[index] index:index total:results.count];
            if (destination) {
                [written addObject:destination];
            } else if (!self.cancelled) {
                failed += 1;
            }
        }
    }

    BOOL cancelled = self.cancelled;
    VPLogLine(@"PhotoImport", @"导入结束 成功=%lu 失败=%ld 取消=%@",
              (unsigned long)written.count, (long)failed, cancelled ? @"是" : @"否");
    dispatch_async(dispatch_get_main_queue(), ^{
        [[VPLibrary shared] reloadWithCompletion:^{
            NSMutableArray<VPVideoItem *> *added = [NSMutableArray array];
            for (NSURL *url in written) {
                VPVideoItem *item = [[VPLibrary shared] itemWithURL:url];
                if (item) { [added addObject:item]; }
            }
            if (self.completionHandler) {
                self.completionHandler(added, failed, cancelled);
            }
        }];
    });
}

/// 取一条视频或图片的原片并写进 App。成功返回写入后的路径。
- (nullable NSURL *)importResult:(PHPickerResult *)result index:(NSInteger)index total:(NSInteger)total {
    NSItemProvider *provider = result.itemProvider;
    VPMediaKind kind = VPMediaKindVideo;
    NSString *typeIdentifier = [self typeIdentifierForProvider:provider kind:&kind];
    VPLogLine(@"PhotoImport", @"第 %ld/%ld 个 开始 类型=%@ 名称=%@ 媒体=%@",
              (long)(index + 1), (long)total, typeIdentifier ?: @"无", provider.suggestedName ?: @"无",
              kind == VPMediaKindImage ? @"图片" : @"视频");
    if (typeIdentifier.length == 0) {
        VPLogLine(@"PhotoImport", @"第 %ld 个 没有可用的图片或视频类型", (long)(index + 1));
        return nil;
    }

    [self reportStage:VPPhotoImportStageLoading
                index:index
                total:total
             fraction:-1
                 name:provider.suggestedName ?: @""];

    CFAbsoluteTime started = CFAbsoluteTimeGetCurrent();
    __block NSURL *destination = nil;
    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    __weak typeof(self) weakSelf = self;

    NSProgress *load = [provider loadFileRepresentationForTypeIdentifier:typeIdentifier
                                                       completionHandler:^(NSURL * _Nullable url, NSError * _Nullable error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (error) {
            VPLogLine(@"PhotoImport", @"第 %ld 个 取原片失败：%@(%ld) %@",
                      (long)(index + 1), error.domain, (long)error.code, error.localizedDescription ?: @"");
        }
        if (self && url && !self.cancelled) {
            destination = [self copyIntoLibraryFromURL:url
                                         suggestedName:provider.suggestedName
                                                  kind:kind
                                                 index:index
                                                 total:total];
        }
        VPLogLine(@"PhotoImport", @"第 %ld 个 取原片耗时 %.0f ms",
                  (long)(index + 1), (CFAbsoluteTimeGetCurrent() - started) * 1000.0);
        dispatch_semaphore_signal(semaphore);
    }];

    self.currentLoad = load;
    // 取消时不能一直等 provider 回调：iCloud 原片或系统相册服务有时不会在
    // NSProgress cancel 后立刻回调。这里每 0.1 秒检查一次取消标记，确保
    // 用户点「取消」后导入面板能结束，而不是永远停在「正在取消」。
    while (dispatch_semaphore_wait(semaphore,
                                   dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC))) != 0) {
        if (self.cancelled) { break; }
    }
    self.currentLoad = nil;
    return destination;
}

- (nullable NSString *)typeIdentifierForProvider:(NSItemProvider *)provider kind:(VPMediaKind *)kind {
    // Live Photo 同时带图片和视频；先取图片，避免把用户选的照片导成一段短视频。
    NSArray<NSString *> *imageCandidates = @[
        UTTypeHEIC.identifier,
        UTTypeJPEG.identifier,
        UTTypePNG.identifier
    ];
    for (NSString *identifier in imageCandidates) {
        if ([provider hasItemConformingToTypeIdentifier:identifier]) {
            if (kind) { *kind = VPMediaKindImage; }
            return identifier;
        }
    }

    NSArray<NSString *> *videoCandidates = @[
        UTTypeMovie.identifier,
        UTTypeVideo.identifier,
        UTTypeQuickTimeMovie.identifier,
        UTTypeMPEG4Movie.identifier
    ];
    for (NSString *identifier in videoCandidates) {
        if ([provider hasItemConformingToTypeIdentifier:identifier]) {
            if (kind) { *kind = VPMediaKindVideo; }
            return identifier;
        }
    }
    return nil;
}

#pragma mark - 写入视频库

- (nullable NSURL *)copyIntoLibraryFromURL:(NSURL *)source
                             suggestedName:(nullable NSString *)suggestedName
                                      kind:(VPMediaKind)kind
                                     index:(NSInteger)index
                                     total:(NSInteger)total {
    NSFileManager *fileManager = [NSFileManager defaultManager];
    NSURL *folder = [[VPLibrary shared] folderURLForItemKind:kind];
    BOOL isImage = (kind == VPMediaKindImage);

    NSString *extension = source.pathExtension;
    NSString *base = [self sanitizedBaseName:suggestedName ?: source.lastPathComponent];
    if (base.length == 0) {
        base = [NSString stringWithFormat:@"相册%@ %@", isImage ? @"图片" : @"视频", VPImportTimestamp()];
    }
    if (extension.length == 0) { extension = isImage ? @"jpg" : @"mov"; }

    NSString *finalName = [self uniqueNameWithBase:base extension:extension inFolder:folder];
    NSURL *finalURL = [folder URLByAppendingPathComponent:finalName];
    // 以点开头的隐藏文件，视频库扫描时会跳过，中途失败也不会留下半个视频。
    NSURL *tempURL = [folder URLByAppendingPathComponent:
                      [NSString stringWithFormat:@".vpimport-%@.part", NSUUID.UUID.UUIDString]];

    NSDictionary *attributes = [fileManager attributesOfItemAtPath:source.path error:NULL];
    unsigned long long expected = [attributes[NSFileSize] unsignedLongLongValue];

    BOOL ok = [self copyFileAtPath:source.path
                            toPath:tempURL.path
                          expected:expected
                             index:index
                             total:total
                              name:finalName];
    if (!ok || self.cancelled) {
        VPLogLine(@"PhotoImport", @"第 %ld 个 拷贝中断 ok=%d cancelled=%d",
                  (long)(index + 1), ok, self.cancelled);
        [fileManager removeItemAtURL:tempURL error:NULL];
        return nil;
    }

    NSError *moveError = nil;
    if (![fileManager moveItemAtURL:tempURL toURL:finalURL error:&moveError]) {
        VPLogLine(@"PhotoImport", @"第 %ld 个 落盘失败：%@", (long)(index + 1), moveError.localizedDescription ?: @"?");
        [fileManager removeItemAtURL:tempURL error:NULL];
        return nil;
    }

    VPLogLine(@"PhotoImport", @"第 %ld 个 %@写入成功 %@ %.1f MB",
              (long)(index + 1), isImage ? @"图片" : @"视频", finalName, (double)expected / 1024.0 / 1024.0);
    [self reportStage:VPPhotoImportStageCopying
                index:index
                total:total
             fraction:(total > 0 ? (double)(index + 1) / (double)total : 1.0)
                 name:finalName];
    return finalURL;
}

/// 分块拷贝，边写边报进度，每块之间检查取消。
- (BOOL)copyFileAtPath:(NSString *)sourcePath
                 toPath:(NSString *)destinationPath
               expected:(unsigned long long)expected
                  index:(NSInteger)index
                  total:(NSInteger)total
                   name:(NSString *)name {
    int input = open(sourcePath.fileSystemRepresentation, O_RDONLY);
    if (input < 0) { return NO; }

    int output = open(destinationPath.fileSystemRepresentation, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (output < 0) {
        close(input);
        return NO;
    }

    void *buffer = malloc(kVPChunkSize);
    if (!buffer) {
        close(input);
        close(output);
        unlink(destinationPath.fileSystemRepresentation);
        return NO;
    }

    BOOL ok = YES;
    unsigned long long written = 0;
    NSTimeInterval lastReport = 0;

    while (YES) {
        if (self.cancelled) { ok = NO; break; }

        ssize_t count = read(input, buffer, kVPChunkSize);
        if (count < 0) { ok = NO; break; }
        if (count == 0) { break; }

        ssize_t offset = 0;
        while (offset < count) {
            ssize_t wrote = write(output, (uint8_t *)buffer + offset, (size_t)(count - offset));
            if (wrote <= 0) { ok = NO; break; }
            offset += wrote;
        }
        if (!ok) { break; }

        written += (unsigned long long)count;
        NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
        if (now - lastReport > 0.10 || written >= expected) {
            lastReport = now;
            if (expected > 0) {
                double fileFraction = MIN(1.0, (double)written / (double)expected);
                double overall = total > 0 ? ((double)index + fileFraction) / (double)total : fileFraction;
                [self reportStage:VPPhotoImportStageCopying
                            index:index
                            total:total
                         fraction:overall
                             name:name];
            }
        }
    }

    free(buffer);
    close(output);
    close(input);

    if (!ok) {
        unlink(destinationPath.fileSystemRepresentation);
    }
    return ok;
}

#pragma mark - 名字

- (NSString *)sanitizedBaseName:(NSString *)raw {
    NSString *name = raw.lastPathComponent.stringByDeletingPathExtension;
    name = [name stringByReplacingOccurrencesOfString:@"/" withString:@"-"];
    name = [name stringByReplacingOccurrencesOfString:@":" withString:@"-"];
    name = [name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (name.length == 0) { name = @"相册项目"; }
    if (name.length > 60) { name = [name substringToIndex:60]; }
    return name;
}

- (NSString *)uniqueNameWithBase:(NSString *)base extension:(NSString *)extension inFolder:(NSURL *)folder {
    NSFileManager *fileManager = [NSFileManager defaultManager];
    NSString *candidate = [NSString stringWithFormat:@"%@.%@", base, extension];
    NSInteger index = 2;
    while ([fileManager fileExistsAtPath:[[folder URLByAppendingPathComponent:candidate] path]]) {
        candidate = [NSString stringWithFormat:@"%@ %ld.%@", base, (long)index, extension];
        index += 1;
    }
    return candidate;
}

#pragma mark - 进度

- (void)reportStage:(VPPhotoImportStage)stage
              index:(NSInteger)index
              total:(NSInteger)total
           fraction:(double)fraction
               name:(NSString *)name {
    void (^handler)(VPPhotoImportStage, NSInteger, NSInteger, double, NSString *) = self.progressHandler;
    if (!handler) { return; }
    dispatch_async(dispatch_get_main_queue(), ^{
        handler(stage, index, total, fraction, name ?: @"");
    });
}

@end

#pragma mark - 小工具

static NSString *VPImportTimestamp(void) {
    static NSDateFormatter *formatter = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        formatter = [[NSDateFormatter alloc] init];
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"zh_CN"];
        formatter.dateFormat = @"yyyy-MM-dd HH-mm-ss";
    });
    return [formatter stringFromDate:[NSDate date]];
}
