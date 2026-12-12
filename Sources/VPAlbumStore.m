#import "VPAlbumStore.h"
#import "VPLog.h"

NSNotificationName const VPAlbumStoreDidChangeNotification = @"VPAlbumStoreDidChangeNotification";

static NSString * const VPAlbumStoreFileName = @"albums.plist";
static NSString * const VPAlbumStoreFolderName = @"VideoPlayer";
static const NSInteger VPAlbumNameMaxLength = 40;

@interface VPAlbumStore ()
@property (nonatomic, strong) NSURL *folderURL;
@property (nonatomic, strong) NSURL *fileURL;
@property (nonatomic, strong) NSMutableArray<VPAlbum *> *mutableAlbums;
@property (nonatomic) BOOL loaded;
@end

@implementation VPAlbumStore

+ (VPAlbumStore *)shared {
    static VPAlbumStore *shared = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shared = [[VPAlbumStore alloc] init];
    });
    return shared;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _mutableAlbums = [NSMutableArray array];
        NSFileManager *fm = [NSFileManager defaultManager];
        NSURL *applicationSupport = [fm URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
        _folderURL = [applicationSupport URLByAppendingPathComponent:VPAlbumStoreFolderName isDirectory:YES];
        _fileURL = [_folderURL URLByAppendingPathComponent:VPAlbumStoreFileName isDirectory:NO];
        [self migrateLegacyFileIfNeeded];
        [self ensureFolderExists];
        [self loadAlbums];
    }
    return self;
}

- (NSArray<VPAlbum *> *)albums {
    if (!self.loaded) {
        [self loadAlbums];
    }
    return [self.mutableAlbums copy];
}

#pragma mark - 目录与读写

/// 1.1.0 曾把相册放在 Documents/Library，1.1.1 起移到 Application Support，
/// 这里做一次无损迁移，避免升级后相册凭空消失。
- (void)migrateLegacyFileIfNeeded {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSURL *documents = [fm URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *legacyFolder = [documents URLByAppendingPathComponent:@"Library" isDirectory:YES];
    NSURL *legacyFile = [legacyFolder URLByAppendingPathComponent:VPAlbumStoreFileName isDirectory:NO];

    if (![fm fileExistsAtPath:legacyFile.path]) { return; }
    if ([fm fileExistsAtPath:self.fileURL.path]) { return; }

    [self ensureFolderExists];
    NSError *error = nil;
    BOOL moved = [fm moveItemAtURL:legacyFile toURL:self.fileURL error:&error];
    if (moved) {
        VPLogLine(@"Albums", @"已迁移旧相册数据到 Application Support");
        [fm removeItemAtURL:legacyFolder error:NULL];
        return;
    }

    VPLogLine(@"Albums", @"移动旧相册数据失败，尝试复制：%@", error.localizedDescription ?: @"未知错误");
    NSError *copyError = nil;
    BOOL copied = [fm copyItemAtURL:legacyFile toURL:self.fileURL error:&copyError];
    if (!copied) {
        VPLogLine(@"Albums", @"复制旧相册数据失败：%@", copyError.localizedDescription ?: @"未知错误");
    }
}

- (BOOL)ensureFolderExists {
    if (!self.folderURL) { return NO; }
    NSError *error = nil;
    BOOL ok = [[NSFileManager defaultManager] createDirectoryAtURL:self.folderURL
                                       withIntermediateDirectories:YES
                                                        attributes:nil
                                                             error:&error];
    if (!ok) {
        VPLogLine(@"Albums", @"创建相册目录失败：%@", error.localizedDescription ?: @"未知错误");
    }
    return ok;
}

- (void)loadAlbums {
    self.loaded = YES;
    [self.mutableAlbums removeAllObjects];

    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:self.fileURL.path]) {
        VPLogLine(@"Albums", @"没有相册数据，从空列表开始");
        return;
    }

    NSDictionary *root = [NSDictionary dictionaryWithContentsOfURL:self.fileURL];
    NSArray *rawAlbums = [root isKindOfClass:[NSDictionary class]] ? root[@"albums"] : nil;
    if (![root isKindOfClass:[NSDictionary class]] || ![rawAlbums isKindOfClass:[NSArray class]]) {
        VPLogLine(@"Albums", @"相册数据格式损坏，备份后从空列表开始");
        [self backupCorruptFile];
        return;
    }

    for (id object in rawAlbums) {
        if (![object isKindOfClass:[NSDictionary class]]) { continue; }
        VPAlbum *album = [[VPAlbum alloc] initWithDictionary:object];
        if (!album) {
            VPLogLine(@"Albums", @"跳过一条无效相册记录");
            continue;
        }
        [self.mutableAlbums addObject:album];
    }
    VPLogLine(@"Albums", @"读取到 %lu 个相册", (unsigned long)self.mutableAlbums.count);
}

- (BOOL)saveAlbumsWithErrorText:(NSString * _Nullable * _Nullable)errorText {
    if (![self ensureFolderExists]) {
        if (errorText) { *errorText = @"无法创建相册存储目录。"; }
        return NO;
    }

    NSMutableArray *rawAlbums = [NSMutableArray arrayWithCapacity:self.mutableAlbums.count];
    for (VPAlbum *album in self.mutableAlbums) {
        [rawAlbums addObject:[album dictionaryRepresentation]];
    }
    NSDictionary *root = @{@"version": @1, @"albums": rawAlbums};

    NSError *error = nil;
    BOOL ok = [root writeToURL:self.fileURL atomically:YES];
    if (!ok) {
        VPLogLine(@"Albums", @"保存相册失败：%@", error.localizedDescription ?: @"写入失败");
        if (errorText) { *errorText = @"相册保存失败，请稍后再试。"; }
        return NO;
    }
    return YES;
}

- (void)backupCorruptFile {
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:self.fileURL.path]) { return; }

    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.dateFormat = @"yyyyMMdd-HHmmss";
    NSString *stamp = [formatter stringFromDate:[NSDate date]];
    NSString *backupName = [NSString stringWithFormat:@"albums-corrupt-%@.plist", stamp];
    NSURL *backupURL = [self.folderURL URLByAppendingPathComponent:backupName isDirectory:NO];

    NSError *error = nil;
    BOOL ok = [fm moveItemAtURL:self.fileURL toURL:backupURL error:&error];
    if (!ok) {
        VPLogLine(@"Albums", @"备份损坏文件失败：%@", error.localizedDescription ?: @"未知错误");
    }
}

#pragma mark - 新建相册

- (nullable VPAlbum *)createAlbumNamed:(NSString *)name
                             errorText:(NSString * _Nullable * _Nullable)errorText {
    if (!self.loaded) {
        [self loadAlbums];
    }

    NSString *trimmed = [(name ?: @"") stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) {
        if (errorText) { *errorText = @"请输入相册名称。"; }
        return nil;
    }
    if (trimmed.length > VPAlbumNameMaxLength) {
        if (errorText) {
            *errorText = [NSString stringWithFormat:@"相册名称最多 %ld 个字符。", (long)VPAlbumNameMaxLength];
        }
        return nil;
    }

    for (VPAlbum *album in self.mutableAlbums) {
        if ([album.name compare:trimmed options:NSCaseInsensitiveSearch] == NSOrderedSame) {
            if (errorText) { *errorText = @"已经有同名相册了，换一个名字吧。"; }
            return nil;
        }
    }

    NSDictionary *dictionary = @{
        @"id": [[NSUUID UUID] UUIDString],
        @"name": trimmed,
        @"videoKeys": @[],
        @"createdAt": [NSDate date]
    };
    VPAlbum *album = [[VPAlbum alloc] initWithDictionary:dictionary];
    if (!album) {
        if (errorText) { *errorText = @"相册创建失败，请稍后再试。"; }
        return nil;
    }

    [self.mutableAlbums addObject:album];
    NSString *saveError = nil;
    if (![self saveAlbumsWithErrorText:&saveError]) {
        [self.mutableAlbums removeObjectIdenticalTo:album];
        if (errorText) { *errorText = saveError ?: @"相册保存失败，请稍后再试。"; }
        return nil;
    }

    VPLogLine(@"Albums", @"新建相册「%@」，目前共 %lu 个",
              album.name, (unsigned long)self.mutableAlbums.count);
    [[NSNotificationCenter defaultCenter] postNotificationName:VPAlbumStoreDidChangeNotification
                                                        object:self];
    return album;
}

@end
