#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 一个视频分组相册。只保存视频文件名，不移动、不复制视频文件。
@interface VPAlbum : NSObject

@property (nonatomic, copy, readonly) NSString *albumID;
@property (nonatomic, copy, readonly) NSString *name;
@property (nonatomic, copy, readonly) NSArray<NSString *> *videoKeys;
@property (nonatomic, strong, readonly) NSDate *createdAt;

- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;

- (nullable instancetype)initWithDictionary:(NSDictionary *)dictionary NS_DESIGNATED_INITIALIZER;

- (NSDictionary *)dictionaryRepresentation;

@end

NS_ASSUME_NONNULL_END
