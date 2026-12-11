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

static NSString *VPFormatClockSeconds(NSInteger total) {
    if (total < 0) { total = 0; }
    NSInteger h = total / 3600;
    NSInteger m = (total % 3600) / 60;
    NSInteger s = total % 60;
    if (h > 0) {
        return [NSString stringWithFormat:@"%ld:%02ld:%02ld", (long)h, (long)m, (long)s];
    }
    return [NSString stringWithFormat:@"%ld:%02ld", (long)m, (long)s];
}

NSString *VPClock(double seconds) {
    if (!isfinite(seconds) || seconds < 0) { seconds = 0; }
    return VPFormatClockSeconds((NSInteger)llround(seconds));
}

NSString *VPElapsedClock(double seconds) {
    if (!isfinite(seconds) || seconds < 0) { seconds = 0; }
    return VPFormatClockSeconds((NSInteger)floor(seconds));
}

NSString *VPRemainingClock(double current, double duration) {
    if (!isfinite(duration) || duration <= 0) { return @"--:--"; }
    if (!isfinite(current)) { current = 0; }
    current = MIN(MAX(current, 0), duration);

    // 总时长用和 VPClock 相同的四舍五入，剩余时间用“总秒数 - 已播放整秒”
    // 计算，平时两边相加等于总时长；最后一秒保持 1 秒，真正结束才归零。
    NSInteger total = (NSInteger)llround(duration);
    BOOL atEnd = current >= duration - 0.0001;
    NSInteger elapsed = atEnd ? total : (NSInteger)floor(current);
    NSInteger remaining = MAX(0, total - elapsed);
    double left = duration - current;
    if (!atEnd && left > 0 && left <= 1.0) {
        remaining = MAX(remaining, 1);
    }
    if (remaining == 0) { return @"0:00"; }
    return [@"−" stringByAppendingString:VPFormatClockSeconds(remaining)];
}

NSString *VPSignedClock(double seconds) {
    if (!isfinite(seconds)) { seconds = 0; }
    NSString *sign = seconds >= 0 ? @"+" : @"−";
    double value = fabs(seconds);
    if (value > 0 && value < 1) {
        return [NSString stringWithFormat:@"%@%.1f秒", sign, value];
    }
    return [sign stringByAppendingString:VPClock(value)];
}

NSString *VPFileSize(long long bytes) {
    if (bytes <= 0) { return @""; }
    NSByteCountFormatter *formatter = [[NSByteCountFormatter alloc] init];
    formatter.countStyle = NSByteCountFormatterCountStyleFile;
    formatter.allowedUnits = NSByteCountFormatterUseMB | NSByteCountFormatterUseGB;
    return [formatter stringFromByteCount:bytes];
}
