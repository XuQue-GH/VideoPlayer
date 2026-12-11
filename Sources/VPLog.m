#import "VPLog.h"
#import <UIKit/UIKit.h>
#import <stdlib.h>
#import <sys/time.h>
#import <sys/stat.h>
#import <sys/sysctl.h>
#import <fcntl.h>
#import <unistd.h>
#import <signal.h>
#import <string.h>
#import <pthread.h>
#import <mach/mach.h>
#import <stdatomic.h>

static int gLogFD = -1;
static unsigned long long gLogSize = 0;
static NSString *gLogPath = nil;
static NSString *gLogPreviousPath = nil;
static const unsigned long long kVPLogRotateSize = 1024 * 1024;      // 启动时超过 1 MB 就轮转
static const unsigned long long kVPLogHardLimit = 4 * 1024 * 1024;    // 单次运行硬上限
static pthread_mutex_t gLogLock = PTHREAD_MUTEX_INITIALIZER;
static NSString *gContext = nil;
static pthread_mutex_t gContextLock = PTHREAD_MUTEX_INITIALIZER;
static _Atomic(int64_t) gLastMainTick = 0;

#pragma mark - 底层

static void VPWriteBytes(const char *bytes, size_t length) {
    if (gLogFD < 0 || !bytes || length == 0) { return; }
    if (gLogSize + length > kVPLogHardLimit) { return; }
    ssize_t written = write(gLogFD, bytes, length);
    if (written > 0) {
        gLogSize += (unsigned long long)written;
    }
}

static void VPWriteLine(const char *text) {
    if (!text) { return; }
    VPWriteBytes(text, strlen(text));
}

static NSString *VPHardwareModel(void) {
    size_t size = 0;
    sysctlbyname("hw.machine", NULL, &size, NULL, 0);
    if (size == 0) { return @"unknown"; }
    char *machine = malloc(size);
    if (!machine) { return @"unknown"; }
    sysctlbyname("hw.machine", machine, &size, NULL, 0);
    NSString *result = [NSString stringWithUTF8String:machine] ?: @"unknown";
    free(machine);
    return result;
}

static NSString *VPFreeDisk(void) {
    NSURL *home = [NSURL fileURLWithPath:NSHomeDirectory() isDirectory:YES];
    NSNumber *free = nil;
    [home getResourceValue:&free forKey:NSURLVolumeAvailableCapacityForImportantUsageKey error:NULL];
    unsigned long long bytes = free.unsignedLongLongValue;
    if (bytes == 0) { return @"未知"; }
    return [NSString stringWithFormat:@"%.1f GB", bytes / 1024.0 / 1024.0 / 1024.0];
}

static double VPMemoryMB(void);

double VPLogMemoryMB(void) {
    return VPMemoryMB();
}

static double VPMemoryMB(void) {
    struct mach_task_basic_info info;
    mach_msg_type_number_t count = MACH_TASK_BASIC_INFO_COUNT;
    if (task_info(mach_task_self(), MACH_TASK_BASIC_INFO, (task_info_t)&info, &count) != KERN_SUCCESS) {
        return 0;
    }
    return info.resident_size / 1024.0 / 1024.0;
}

static int64_t VPNowMilliseconds(void) {
    struct timeval now;
    gettimeofday(&now, NULL);
    return (int64_t)now.tv_sec * 1000 + now.tv_usec / 1000;
}

static NSString *VPContextSnapshot(void) {
    pthread_mutex_lock(&gContextLock);
    NSString *copy = [gContext copy];
    pthread_mutex_unlock(&gContextLock);
    return copy;
}

void VPLogSetContext(NSString *text) {
    pthread_mutex_lock(&gContextLock);
    gContext = [text copy];
    pthread_mutex_unlock(&gContextLock);
}

static NSString *VPHumanSize(unsigned long long bytes) {
    if (bytes >= 1024ULL * 1024ULL) {
        return [NSString stringWithFormat:@"%.1f MB", bytes / 1024.0 / 1024.0];
    }
    if (bytes >= 1024ULL) {
        return [NSString stringWithFormat:@"%.0f KB", bytes / 1024.0];
    }
    return [NSString stringWithFormat:@"%llu B", bytes];
}

#pragma mark - 崩溃

static void VPHandleException(NSException *exception) {
    NSString *stack = [[exception callStackSymbols] componentsJoinedByString:@" <- "];
    if (stack.length > 2400) { stack = [stack substringToIndex:2400]; }
    VPLogLine(@"Crash", @"未捕获异常 %@: %@ | 线程 %@ | %@",
              exception.name ?: @"?", exception.reason ?: @"?",
              [NSThread currentThread].name ?: @"main", stack);
    VPLogFlush();
}

static void VPSignalHandler(int sig) {
    switch (sig) {
        case SIGABRT: VPWriteLine("---- [Crash] SIGABRT 进程终止 ----\n"); break;
        case SIGSEGV: VPWriteLine("---- [Crash] SIGSEGV 段错误 ----\n"); break;
        case SIGBUS:  VPWriteLine("---- [Crash] SIGBUS 总线错误 ----\n"); break;
        case SIGILL:  VPWriteLine("---- [Crash] SIGILL 非法指令 ----\n"); break;
        case SIGFPE:  VPWriteLine("---- [Crash] SIGFPE 算术异常 ----\n"); break;
        case SIGTRAP: VPWriteLine("---- [Crash] SIGTRAP ----\n"); break;
        default:      VPWriteLine("---- [Crash] 未知信号 ----\n"); break;
    }
    if (gLogFD >= 0) { fsync(gLogFD); }
    signal(sig, SIG_DFL);
    raise(sig);
}

static void VPInstallCrashHandlers(void) {
    NSSetUncaughtExceptionHandler(&VPHandleException);
    int signals[] = { SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGFPE, SIGTRAP };
    for (size_t i = 0; i < sizeof(signals) / sizeof(signals[0]); i++) {
        signal(signals[i], VPSignalHandler);
    }
}

#pragma mark - 看门狗

void VPLogStartWatchdog(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        atomic_store(&gLastMainTick, VPNowMilliseconds());

        static dispatch_source_t timer = nil;
        dispatch_queue_t queue = dispatch_queue_create("com.personal.videoplayer.watchdog", DISPATCH_QUEUE_SERIAL);
        timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, queue);
        dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, 0), NSEC_PER_SEC, 100 * NSEC_PER_MSEC);
        dispatch_source_set_event_handler(timer, ^{
            // App 在后台时主线程本来就被系统挂起，不能算成卡死，否则日志里全是几十秒的误报
            if ([UIApplication sharedApplication].applicationState != UIApplicationStateActive) {
                atomic_store(&gLastMainTick, VPNowMilliseconds());
                return;
            }
            int64_t now = VPNowMilliseconds();
            dispatch_async(dispatch_get_main_queue(), ^{
                atomic_store(&gLastMainTick, VPNowMilliseconds());
            });

            double silent = (now - atomic_load(&gLastMainTick)) / 1000.0;
            static double reported = 0;
            if (silent < 3.0) {
                reported = 0;
                return;
            }
            if (reported > 0 && silent - reported < 3.0) { return; }
            reported = silent;

            VPLogLine(@"Hang", @"主线程无响应 %.0f 秒 | %@ | 内存 %.0f MB",
                      silent, VPContextSnapshot() ?: @"-", VPMemoryMB());

            NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
            if (silent > [defaults doubleForKey:@"vp.lastHangSeconds"]) {
                [defaults setDouble:silent forKey:@"vp.lastHangSeconds"];
                [defaults setObject:[NSDate date] forKey:@"vp.lastHangDate"];
                [defaults synchronize];
            }
        });
        dispatch_resume(timer);
    });
}

NSString *VPLogLastHangText(void) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    double seconds = [defaults doubleForKey:@"vp.lastHangSeconds"];
    NSDate *date = [defaults objectForKey:@"vp.lastHangDate"];
    if (seconds < 3.0 || !date) { return @"无"; }
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.dateFormat = @"MM-dd HH:mm";
    return [NSString stringWithFormat:@"%.0f 秒 · %@", seconds, [formatter stringFromDate:date]];
}

#pragma mark - 初始化

void VPLogSetup(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSFileManager *fileManager = [NSFileManager defaultManager];
        NSURL *library = [fileManager URLsForDirectory:NSLibraryDirectory inDomains:NSUserDomainMask].firstObject;
        NSURL *folder = [library URLByAppendingPathComponent:@"VPLogs" isDirectory:YES];
        [fileManager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:NULL];
        [folder setResourceValue:@(YES) forKey:NSURLIsExcludedFromBackupKey error:NULL];

        gLogPath = [folder URLByAppendingPathComponent:@"videoplayer.log"].path;
        gLogPreviousPath = [folder URLByAppendingPathComponent:@"videoplayer.1.log"].path;

        // 上次的日志太大就先挪走，保证本次启动从干净文件开始。
        NSDictionary *attributes = [fileManager attributesOfItemAtPath:gLogPath error:NULL];
        unsigned long long existing = [attributes[NSFileSize] unsignedLongLongValue];
        if (existing > kVPLogRotateSize) {
            [fileManager removeItemAtPath:gLogPreviousPath error:NULL];
            [fileManager moveItemAtPath:gLogPath toPath:gLogPreviousPath error:NULL];
        }

        gLogFD = open(gLogPath.fileSystemRepresentation, O_WRONLY | O_CREAT | O_APPEND, 0644);
        attributes = [fileManager attributesOfItemAtPath:gLogPath error:NULL];
        gLogSize = [attributes[NSFileSize] unsignedLongLongValue];

        VPInstallCrashHandlers();

        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        if ([defaults boolForKey:@"vp.dirtyExit"]) {
            VPLogLine(@"App", @"上次运行没有正常结束（崩溃或被强制退出）");
        }
        double lastHang = [defaults doubleForKey:@"vp.lastHangSeconds"];
        NSDate *lastHangDate = [defaults objectForKey:@"vp.lastHangDate"];
        if (lastHang >= 3.0 && lastHangDate) {
            VPLogLine(@"App", @"上次运行记录到主线程卡死 %.0f 秒（%@）", lastHang,
                      [NSDateFormatter localizedStringFromDate:lastHangDate
                                                     dateStyle:NSDateFormatterShortStyle
                                                     timeStyle:NSDateFormatterShortStyle]);
        }
        [defaults setBool:YES forKey:@"vp.dirtyExit"];
        [defaults synchronize];

        NSDictionary *info = [NSBundle mainBundle].infoDictionary;
        UIScreen *screen = [UIScreen mainScreen];
        VPLogLine(@"App", @"===== 启动 %@(%@) | iOS %@ | %@ | %.0fx%.0f@%.0f | %@ | 磁盘可用 %@ =====",
                  info[@"CFBundleShortVersionString"] ?: @"?",
                  info[@"CFBundleVersion"] ?: @"?",
                  [UIDevice currentDevice].systemVersion,
                  VPHardwareModel(),
                  screen.bounds.size.width,
                  screen.bounds.size.height,
                  screen.scale,
                  [[NSLocale preferredLanguages] firstObject] ?: @"?",
                  VPFreeDisk());

        VPLogStartWatchdog();
    });
}

#pragma mark - 写日志

void VPLogLine(NSString *category, NSString *format, ...) {
    va_list arguments;
    va_start(arguments, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:arguments];
    va_end(arguments);

    if (message.length > 2000) {
        message = [[message substringToIndex:2000] stringByAppendingString:@"…"];
    }

    if (gLogFD < 0) {
        NSLog(@"[%@] %@", category, message);
        return;
    }

    struct timeval now;
    gettimeofday(&now, NULL);
    time_t seconds = now.tv_sec;
    struct tm parts;
    localtime_r(&seconds, &parts);

    char stamp[32];
    snprintf(stamp, sizeof(stamp), "%02d-%02d %02d:%02d:%02d.%03d",
             parts.tm_mon + 1, parts.tm_mday,
             parts.tm_hour, parts.tm_min, parts.tm_sec,
             (int)(now.tv_usec / 1000));

    NSString *line = [NSString stringWithFormat:@"%s [%@] %@\n", stamp, category, message];
    const char *utf8 = line.UTF8String;
    pthread_mutex_lock(&gLogLock);
    VPWriteBytes(utf8, strlen(utf8));
    pthread_mutex_unlock(&gLogLock);

    NSLog(@"[%@] %@", category, message);
}

void VPLogFlush(void) {
    if (gLogFD >= 0) {
        fsync(gLogFD);
    }
}

void VPLogMarkCleanExit(void) {
    [[NSUserDefaults standardUserDefaults] setBool:NO forKey:@"vp.dirtyExit"];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

#pragma mark - 读取与导出

static NSString *VPReadLog(NSString *path) {
    if (path.length == 0) { return @""; }
    NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
    return text ?: @"";
}

NSString *VPLogFullText(void) {
    NSMutableString *result = [NSMutableString string];
    [result appendString:@"视频播放器 · 诊断日志\n"];
    [result appendFormat:@"导出时间：%@\n", [NSDateFormatter localizedStringFromDate:[NSDate date]
                                                                      dateStyle:NSDateFormatterMediumStyle
                                                                      timeStyle:NSDateFormatterMediumStyle]];
    [result appendString:@"说明：只记录操作与错误，不包含视频内容；文件只在本机。\n"];
    [result appendString:@"\n===== 上一次 =====\n"];

    NSString *previous = VPReadLog(gLogPreviousPath);
    [result appendString:(previous.length > 0 ? previous : @"（无）\n")];

    [result appendString:@"\n===== 本次 =====\n"];
    NSString *current = VPReadLog(gLogPath);
    [result appendString:(current.length > 0 ? current : @"（无）\n")];
    return result;
}

NSString *VPLogSummaryText(void) {
    NSString *current = VPReadLog(gLogPath);
    NSUInteger lines = 0;
    for (NSUInteger i = 0; i < current.length; i++) {
        if ([current characterAtIndex:i] == '\n') { lines += 1; }
    }
    NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:gLogPath error:NULL];
    unsigned long long size = [attributes[NSFileSize] unsignedLongLongValue];
    return [NSString stringWithFormat:@"%lu 条 · %@", (unsigned long)lines, VPHumanSize(size)];
}

NSURL *VPLogExportURL(void) {
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:@"zh_CN"];
    formatter.dateFormat = @"yyyyMMdd-HHmm";
    NSString *name = [NSString stringWithFormat:@"视频播放器-日志-%@.txt", [formatter stringFromDate:[NSDate date]]];
    NSURL *url = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:name];
    NSError *error = nil;
    NSString *text = VPLogFullText();
    BOOL ok = [text writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:&error];
    if (!ok) {
        VPLogLine(@"Log", @"导出失败：%@", error.localizedDescription ?: @"未知错误");
        return nil;
    }
    return url;
}

void VPLogClear(void) {
    if (gLogFD >= 0) {
        close(gLogFD);
        gLogFD = -1;
    }
    [[NSFileManager defaultManager] removeItemAtPath:gLogPreviousPath error:NULL];
    gLogFD = open(gLogPath.fileSystemRepresentation, O_WRONLY | O_CREAT | O_TRUNC, 0644);

    NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:gLogPath error:NULL];
    gLogSize = [attributes[NSFileSize] unsignedLongLongValue];
    VPLogLine(@"Log", @"日志已清空（用户操作）");
}
