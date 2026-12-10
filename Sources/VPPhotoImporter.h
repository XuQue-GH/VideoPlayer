#import <UIKit/UIKit.h>
#import "VPLibrary.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, VPPhotoImportStage) {
    VPPhotoImportStageLoading = 0,  // 从相册/iCloud 取原片，还没有字节进度
    VPPhotoImportStageCopying = 1   // 正在写入 App 内
};

/// 用系统相册选择器（PHPicker）把视频导入 App。
/// 不需要「访问所有照片」权限，用户选中哪几条才拿哪几条；
/// iCloud 里没下载到本机的视频会由系统先下载，再拷贝进来。
@interface VPPhotoImporter : NSObject

/// 进度回调，主线程。fraction < 0 表示这一项还没有字节进度。
@property (nonatomic, copy, nullable) void (^progressHandler)(VPPhotoImportStage stage,
                                                              NSInteger index,
                                                              NSInteger total,
                                                              double fraction,
                                                              NSString *name);
/// 结束回调，主线程。added 已经写进视频库；cancelled 表示用户中途取消。
@property (nonatomic, copy, nullable) void (^completionHandler)(NSArray<VPVideoItem *> *added,
                                                                NSInteger failedCount,
                                                                BOOL cancelled);

- (void)presentPickerFrom:(UIViewController *)host;
- (void)cancel;

@end

NS_ASSUME_NONNULL_END
