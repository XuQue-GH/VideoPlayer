#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 一个相册分组。只保存项目文件名，不移动、不复制视频或图片文件。
@interface VPAlbum : NSObject

@property (nonatomic, copy, readonly) NSString *albumID;
@property (nonatomic, copy, readonly) NSString *name;
@property (nonatomic, copy) NSArray<NSString *> *videoKeys;
@property (nonatomic, strong, readonly) NSDate *createdAt;

- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;

- (nullable instancetype)initWithDictionary:(NSDictionary *)dictionary NS_DESIGNATED_INITIALIZER;

/// 仅供 VPAlbumStore 在重命名校验通过后调用。
- (void)updateName:(NSString *)name;

- (NSDictionary *)dictionaryRepresentation;

@end

NS_ASSUME_NONNULL_END
