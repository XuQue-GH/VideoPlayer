#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 极简本地日志：只写本机文件，不上传，不接入任何统计 SDK。
/// 目的是真机出问题时，用户把日志发给开发者定位，不需要用户自己看懂。
void VPLogSetup(void);
/// 后台看门狗：主线程超过 3 秒没响应就往日志里写一条，被系统杀掉也留得下
void VPLogStartWatchdog(void);
/// 当前上下文（页面、播放状态），供看门狗报卡死时带上
void VPLogSetContext(NSString * _Nullable text);
/// 「12 秒 · 12-11 07:32」或「无」
NSString *VPLogLastHangText(void);
/// 当前进程占用（MB）
double VPLogMemoryMB(void);
void VPLogLine(NSString *category, NSString *format, ...) NS_FORMAT_FUNCTION(2, 3);
void VPLogFlush(void);
void VPLogMarkCleanExit(void);

/// 当前日志 + 上一次轮转的日志，合并成一段可复制的文本。
NSString *VPLogFullText(void);
/// "1234 条 · 86 KB"
NSString *VPLogSummaryText(void);
/// 导出成临时 .txt，供分享面板发送。
NSURL * _Nullable VPLogExportURL(void);
void VPLogClear(void);

NS_ASSUME_NONNULL_END
