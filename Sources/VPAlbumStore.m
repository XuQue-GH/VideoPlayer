#import "VPAlbumStore.h"
#import "VPLog.h"

NSNotificationName const VPAlbumStoreDidChangeNotification = @"VPAlbumStoreDidChangeNotification";
NSString * const VPUnclassifiedAlbumID = @"__vp_unclassified__";

static NSString * const VPAlbumStoreFileName = @"albums.plist";
static NSString * const VPAlbumStoreFolderName = @"VideoPlayer";
static const NSInteger VPAlbumNameMaxLength = 40;

@interface VPAlbumStore ()
@property (nonatomic, strong) NSURL *folderURL;
@property (nonatomic, strong) NSURL *fileURL;
@property (nonatomic, strong) NSMutableArray<VPAlbum *> *mutableAlbums;
@property (nonatomic) BOOL loaded;
@property (nonatomic, readwrite) BOOL didRecoverFromCorruptData;
@property (nonatomic, strong, readwrite, nullable) NSURL *corruptBackupURL;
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
        self.didRecoverFromCorruptData = YES;
        self.corruptBackupURL = [self backupCorruptFile];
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

- (nullable NSURL *)backupCorruptFile {
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:self.fileURL.path]) { return nil; }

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
        return nil;
    }
    VPLogLine(@"Albums", @"损坏文件已备份到 %@", backupURL.lastPathComponent);
    return backupURL;
}

#pragma mark - 新建相册

- (nullable NSString *)validatedAlbumName:(NSString *)name
                         excludingAlbumID:(nullable NSString *)albumID
                                errorText:(NSString * _Nullable * _Nullable)errorText {
    NSString *trimmed = [(name ?: @"") stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) {
        if (errorText) { *errorText = @"请输入相册名称。"; }
        return nil;
    }
    if ([trimmed caseInsensitiveCompare:@"未分类"] == NSOrderedSame) {
        if (errorText) { *errorText = @"「未分类」是系统保留名称，换一个名字吧。"; }
        return nil;
    }
    if (trimmed.length > VPAlbumNameMaxLength) {
        if (errorText) {
            *errorText = [NSString stringWithFormat:@"相册名称最多 %ld 个字符。", (long)VPAlbumNameMaxLength];
        }
        return nil;
    }

    for (VPAlbum *album in self.mutableAlbums) {
        if (albumID && [album.albumID isEqualToString:albumID]) { continue; }
        if ([album.name compare:trimmed options:NSCaseInsensitiveSearch] == NSOrderedSame) {
            if (errorText) { *errorText = @"已经有同名相册了，换一个名字吧。"; }
            return nil;
        }
    }
    return trimmed;
}

- (nullable VPAlbum *)createAlbumNamed:(NSString *)name
                             errorText:(NSString * _Nullable * _Nullable)errorText {
    if (!self.loaded) {
        [self loadAlbums];
    }

    NSString *trimmed = [self validatedAlbumName:name excludingAlbumID:nil errorText:errorText];
    if (!trimmed) { return nil; }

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

- (BOOL)renameAlbumWithID:(NSString *)albumID
                   toName:(NSString *)name
                errorText:(NSString * _Nullable * _Nullable)errorText {
    if ([albumID isEqualToString:VPUnclassifiedAlbumID]) {
        if (errorText) { *errorText = @"「未分类」是系统相册，不能重命名。"; }
        return NO;
    }
    VPAlbum *album = [self albumWithID:albumID];
    if (!album) {
        if (errorText) { *errorText = @"相册不存在。"; }
        return NO;
    }

    NSString *trimmed = [self validatedAlbumName:name excludingAlbumID:albumID errorText:errorText];
    if (!trimmed) { return NO; }
    if ([album.name isEqualToString:trimmed]) { return YES; }

    NSString *oldName = album.name;
    [album updateName:trimmed];
    NSString *saveError = nil;
    if (![self saveAlbumsWithErrorText:&saveError]) {
        [album updateName:oldName];
        if (errorText) { *errorText = saveError ?: @"相册保存失败，请稍后再试。"; }
        return NO;
    }

    VPLogLine(@"Albums", @"相册重命名「%@」→「%@」", oldName, album.name);
    [[NSNotificationCenter defaultCenter] postNotificationName:VPAlbumStoreDidChangeNotification
                                                        object:self];
    return YES;
}

- (BOOL)deleteAlbumWithID:(NSString *)albumID
                errorText:(NSString * _Nullable * _Nullable)errorText {
    if ([albumID isEqualToString:VPUnclassifiedAlbumID]) {
        if (errorText) { *errorText = @"「未分类」是系统相册，不能删除。"; }
        return NO;
    }
    if (!self.loaded) { [self loadAlbums]; }

    NSUInteger index = [self.mutableAlbums indexOfObjectPassingTest:^BOOL(VPAlbum *album, NSUInteger idx, BOOL *stop) {
        return [album.albumID isEqualToString:albumID];
    }];
    if (index == NSNotFound) {
        if (errorText) { *errorText = @"相册不存在。"; }
        return NO;
    }

    VPAlbum *album = self.mutableAlbums[index];
    [self.mutableAlbums removeObjectAtIndex:index];
    NSString *saveError = nil;
    if (![self saveAlbumsWithErrorText:&saveError]) {
        [self.mutableAlbums insertObject:album atIndex:index];
        if (errorText) { *errorText = saveError ?: @"相册保存失败，请稍后再试。"; }
        return NO;
    }

    VPLogLine(@"Albums", @"删除相册「%@」，解除 %lu 个视频的归属",
              album.name, (unsigned long)album.videoKeys.count);
    [[NSNotificationCenter defaultCenter] postNotificationName:VPAlbumStoreDidChangeNotification
                                                        object:self];
    return YES;
}

#pragma mark - 视频归属

- (nullable VPAlbum *)albumWithID:(NSString *)albumID {
    if (!self.loaded) { [self loadAlbums]; }
    if (albumID.length == 0) { return nil; }
    for (VPAlbum *album in self.mutableAlbums) {
        if ([album.albumID isEqualToString:albumID]) { return album; }
    }
    return nil;
}

- (BOOL)addVideoKeys:(NSArray<NSString *> *)videoKeys
           toAlbumID:(NSString *)albumID
           errorText:(NSString * _Nullable * _Nullable)errorText {
    if ([albumID isEqualToString:VPUnclassifiedAlbumID]) {
        if (errorText) { *errorText = @"「未分类」由系统自动维护，不能手动添加。"; }
        return NO;
    }

    VPAlbum *album = [self albumWithID:albumID];
    if (!album) {
        if (errorText) { *errorText = @"相册不存在。"; }
        return NO;
    }

    NSMutableArray<NSString *> *keys = [album.videoKeys mutableCopy];
    NSMutableSet<NSString *> *existing = [NSMutableSet setWithArray:keys];
    NSUInteger added = 0;
    for (id object in (videoKeys ?: @[])) {
        if (![object isKindOfClass:[NSString class]]) { continue; }
        NSString *key = (NSString *)object;
        if (key.length == 0 || [existing containsObject:key]) { continue; }
        [keys addObject:key];
        [existing addObject:key];
        added += 1;
    }
    if (added == 0) { return YES; }

    NSArray<NSString *> *oldKeys = album.videoKeys;
    album.videoKeys = [keys copy];
    NSString *saveError = nil;
    if (![self saveAlbumsWithErrorText:&saveError]) {
        album.videoKeys = oldKeys;
        if (errorText) { *errorText = saveError ?: @"相册保存失败，请稍后再试。"; }
        return NO;
    }

    VPLogLine(@"Albums", @"把 %lu 个视频加入相册「%@」", (unsigned long)added, album.name);
    [[NSNotificationCenter defaultCenter] postNotificationName:VPAlbumStoreDidChangeNotification object:self];
    return YES;
}

- (BOOL)addVideoKey:(NSString *)videoKey
          toAlbumID:(NSString *)albumID
          errorText:(NSString * _Nullable * _Nullable)errorText {
    if (videoKey.length == 0) {
        if (errorText) { *errorText = @"视频文件名为空。"; }
        return NO;
    }
    return [self addVideoKeys:@[videoKey] toAlbumID:albumID errorText:errorText];
}

- (BOOL)removeVideoKey:(NSString *)videoKey
           fromAlbumID:(NSString *)albumID
             errorText:(NSString * _Nullable * _Nullable)errorText {
    if ([albumID isEqualToString:VPUnclassifiedAlbumID]) {
        if (errorText) { *errorText = @"「未分类」由系统自动维护，不能手动移出。"; }
        return NO;
    }

    VPAlbum *album = [self albumWithID:albumID];
    if (!album) {
        if (errorText) { *errorText = @"相册不存在。"; }
        return NO;
    }
    if (![album.videoKeys containsObject:videoKey]) { return YES; }

    NSArray<NSString *> *oldKeys = album.videoKeys;
    NSMutableArray<NSString *> *keys = [oldKeys mutableCopy];
    [keys removeObject:videoKey];
    album.videoKeys = [keys copy];

    NSString *saveError = nil;
    if (![self saveAlbumsWithErrorText:&saveError]) {
        album.videoKeys = oldKeys;
        if (errorText) { *errorText = saveError ?: @"相册保存失败，请稍后再试。"; }
        return NO;
    }

    VPLogLine(@"Albums", @"从相册「%@」移出 %@", album.name, videoKey);
    [[NSNotificationCenter defaultCenter] postNotificationName:VPAlbumStoreDidChangeNotification object:self];
    return YES;
}

- (NSArray<NSString *> *)unclassifiedVideoKeysForAllKeys:(NSArray<NSString *> *)allKeys {
    if (!self.loaded) { [self loadAlbums]; }
    NSMutableSet<NSString *> *classified = [NSMutableSet set];
    for (VPAlbum *album in self.mutableAlbums) {
        [classified addObjectsFromArray:album.videoKeys];
    }

    NSMutableArray<NSString *> *result = [NSMutableArray array];
    for (NSString *key in allKeys) {
        if (key.length > 0 && ![classified containsObject:key]) {
            [result addObject:key];
        }
    }
    return result;
}

- (BOOL)videoDidRenameFromKey:(NSString *)oldKey
                        toKey:(NSString *)newKey
                    errorText:(NSString * _Nullable * _Nullable)errorText {
    if (oldKey.length == 0 || newKey.length == 0 || [oldKey isEqualToString:newKey]) { return YES; }
    if (!self.loaded) { [self loadAlbums]; }

    NSMutableArray<VPAlbum *> *changedAlbums = [NSMutableArray array];
    NSMutableArray<NSArray<NSString *> *> *oldKeysList = [NSMutableArray array];
    for (VPAlbum *album in self.mutableAlbums) {
        NSUInteger index = [album.videoKeys indexOfObject:oldKey];
        if (index == NSNotFound) { continue; }
        [changedAlbums addObject:album];
        [oldKeysList addObject:album.videoKeys];
        NSMutableArray<NSString *> *keys = [album.videoKeys mutableCopy];
        keys[index] = newKey;
        album.videoKeys = [keys copy];
    }
    if (changedAlbums.count == 0) { return YES; }

    NSString *saveError = nil;
    if (![self saveAlbumsWithErrorText:&saveError]) {
        for (NSUInteger i = 0; i < changedAlbums.count; i++) {
            changedAlbums[i].videoKeys = oldKeysList[i];
        }
        VPLogLine(@"Albums", @"视频改名后同步相册失败，已回滚：%@", saveError ?: @"未知错误");
        if (errorText) { *errorText = saveError ?: @"相册保存失败，请稍后再试。"; }
        return NO;
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:VPAlbumStoreDidChangeNotification object:self];
    return YES;
}

- (BOOL)videoDidDeleteKey:(NSString *)videoKey
                errorText:(NSString * _Nullable * _Nullable)errorText {
    if (videoKey.length == 0) { return YES; }
    if (!self.loaded) { [self loadAlbums]; }

    NSMutableArray<VPAlbum *> *changedAlbums = [NSMutableArray array];
    NSMutableArray<NSArray<NSString *> *> *oldKeysList = [NSMutableArray array];
    for (VPAlbum *album in self.mutableAlbums) {
        if (![album.videoKeys containsObject:videoKey]) { continue; }
        [changedAlbums addObject:album];
        [oldKeysList addObject:album.videoKeys];
        NSMutableArray<NSString *> *keys = [album.videoKeys mutableCopy];
        [keys removeObject:videoKey];
        album.videoKeys = [keys copy];
    }
    if (changedAlbums.count == 0) { return YES; }

    NSString *saveError = nil;
    if (![self saveAlbumsWithErrorText:&saveError]) {
        for (NSUInteger i = 0; i < changedAlbums.count; i++) {
            changedAlbums[i].videoKeys = oldKeysList[i];
        }
        VPLogLine(@"Albums", @"视频删除后同步相册失败，已回滚：%@", saveError ?: @"未知错误");
        if (errorText) { *errorText = saveError ?: @"相册保存失败，请稍后再试。"; }
        return NO;
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:VPAlbumStoreDidChangeNotification object:self];
    return YES;
}

@end
