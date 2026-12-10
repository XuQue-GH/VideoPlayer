#import "VPTheme.h"

@implementation VPTheme

+ (UIColor *)accent {
    return [UIColor colorWithRed:0.039 green:0.518 blue:1.0 alpha:1.0]; // #0A84FF
}

+ (UIColor *)background {
    return [UIColor blackColor];
}

+ (UIColor *)card {
    return [UIColor colorWithRed:0.110 green:0.110 blue:0.118 alpha:1.0]; // #1C1C1E
}

+ (UIColor *)cardRaised {
    return [UIColor colorWithRed:0.173 green:0.173 blue:0.180 alpha:1.0]; // #2C2C2E
}

+ (UIColor *)separator {
    return [UIColor colorWithWhite:1.0 alpha:0.12];
}

+ (UIColor *)primaryLabel {
    return [UIColor whiteColor];
}

+ (UIColor *)secondaryLabel {
    return [UIColor colorWithRed:0.557 green:0.557 blue:0.576 alpha:1.0]; // #8E8E93
}

+ (UIColor *)tertiaryLabel {
    return [UIColor colorWithRed:0.388 green:0.388 blue:0.400 alpha:1.0]; // #636366
}

+ (UIColor *)danger {
    return [UIColor colorWithRed:1.0 green:0.271 blue:0.227 alpha:1.0]; // #FF453A
}

+ (CAGradientLayer *)topScrim {
    CAGradientLayer *layer = [CAGradientLayer layer];
    layer.colors = @[(__bridge id)[UIColor colorWithWhite:0 alpha:0.78].CGColor,
                     (__bridge id)[UIColor colorWithWhite:0 alpha:0.32].CGColor,
                     (__bridge id)[UIColor colorWithWhite:0 alpha:0].CGColor];
    layer.locations = @[@0.0, @0.55, @1.0];
    layer.startPoint = CGPointMake(0.5, 0.0);
    layer.endPoint = CGPointMake(0.5, 1.0);
    return layer;
}

+ (CAGradientLayer *)bottomScrim {
    CAGradientLayer *layer = [CAGradientLayer layer];
    layer.colors = @[(__bridge id)[UIColor colorWithWhite:0 alpha:0].CGColor,
                     (__bridge id)[UIColor colorWithWhite:0 alpha:0.55].CGColor,
                     (__bridge id)[UIColor colorWithWhite:0 alpha:0.92].CGColor];
    layer.locations = @[@0.0, @0.45, @1.0];
    layer.startPoint = CGPointMake(0.5, 0.0);
    layer.endPoint = CGPointMake(0.5, 1.0);
    return layer;
}

@end

NSString *VPClock(double seconds) {
    if (!isfinite(seconds) || seconds < 0) { seconds = 0; }
    NSInteger total = (NSInteger)llround(seconds);
    NSInteger h = total / 3600;
    NSInteger m = (total % 3600) / 60;
    NSInteger s = total % 60;
    if (h > 0) {
        return [NSString stringWithFormat:@"%ld:%02ld:%02ld", (long)h, (long)m, (long)s];
    }
    return [NSString stringWithFormat:@"%ld:%02ld", (long)m, (long)s];
}

/// 列表里用的短时间：不足 1 小时不带小时位，超过则带上。
NSString *VPShortClock(double seconds) {
    return VPClock(seconds);
}

NSString *VPSignedClock(double seconds) {
    NSString *sign = seconds >= 0 ? @"+" : @"−";
    return [sign stringByAppendingString:VPClock(fabs(seconds))];
}

NSString *VPFileSize(long long bytes) {
    if (bytes <= 0) { return @""; }
    NSByteCountFormatter *formatter = [[NSByteCountFormatter alloc] init];
    formatter.countStyle = NSByteCountFormatterCountStyleFile;
    formatter.allowedUnits = NSByteCountFormatterUseMB | NSByteCountFormatterUseGB;
    return [formatter stringFromByteCount:bytes];
}
