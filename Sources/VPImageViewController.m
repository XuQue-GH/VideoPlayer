#import "VPImageViewController.h"
#import "VPLibrary.h"
#import "VPAlbumStore.h"
#import "VPTheme.h"
#import "VPLog.h"
#import <ImageIO/ImageIO.h>

static UIImage *VPImageForViewing(NSURL *url) {
    CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL);
    if (!source) { return nil; }
    NSDictionary *options = @{
        (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
        (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform: @YES,
        (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize: @(3000)
    };
    CGImageRef cg = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
    CFRelease(source);
    if (!cg) { return nil; }
    UIImage *image = [UIImage imageWithCGImage:cg];
    CGImageRelease(cg);
    return image;
}

#pragma mark - 单页

@interface VPImagePageViewController : UIViewController <UIScrollViewDelegate>
@property (nonatomic, strong) VPVideoItem *item;
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIImageView *imageView;
@property (nonatomic) BOOL imageLoaded;
@property (nonatomic) BOOL immersive;
@property (nonatomic, copy, nullable) void (^singleTapHandler)(void);

- (void)updatePanGesture;
@end

@implementation VPImagePageViewController

- (instancetype)initWithItem:(VPVideoItem *)item {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _item = item;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor blackColor];

    self.scrollView = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    self.scrollView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.scrollView.backgroundColor = [UIColor blackColor];
    self.scrollView.delegate = self;
    self.scrollView.minimumZoomScale = 1.0;
    self.scrollView.maximumZoomScale = 3.0;
    self.scrollView.showsHorizontalScrollIndicator = NO;
    self.scrollView.showsVerticalScrollIndicator = NO;
    self.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    // 图片还没加载完或仍在 1 倍时，把水平滑动留给外层翻页。
    self.scrollView.panGestureRecognizer.enabled = NO;
    [self.view addSubview:self.scrollView];

    self.imageView = [[UIImageView alloc] initWithFrame:CGRectZero];
    self.imageView.contentMode = UIViewContentModeScaleAspectFit;
    self.imageView.backgroundColor = [UIColor blackColor];
    self.imageView.userInteractionEnabled = YES;
    [self.scrollView addSubview:self.imageView];

    UITapGestureRecognizer *doubleTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(doubleTap:)];
    doubleTap.numberOfTapsRequired = 2;
    [self.view addGestureRecognizer:doubleTap];

    UITapGestureRecognizer *singleTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(singleTap:)];
    singleTap.numberOfTapsRequired = 1;
    [singleTap requireGestureRecognizerToFail:doubleTap];
    [self.view addGestureRecognizer:singleTap];

    [self loadImage];
}

- (void)loadImage {
    __weak typeof(self) weakSelf = self;
    NSURL *url = self.item.url;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        UIImage *image = VPImageForViewing(url);
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            if (!self || ![self.item.url.path isEqualToString:url.path]) { return; }
            self.imageView.image = image;
            self.imageLoaded = (image != nil);
            [self layoutImage];
        });
    });
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self updateScrollFrame];
    [self layoutImage];
}

- (void)viewSafeAreaInsetsDidChange {
    [super viewSafeAreaInsetsDidChange];
    [self updateScrollFrame];
    [self layoutImage];
}

/// 默认把整张图完整放进行李舱（导航栏下方、Home 条上方）；
/// 单击进入全屏后改用整屏，让画面铺满。
- (void)updateScrollFrame {
    CGRect frame = self.immersive
        ? self.view.bounds
        : UIEdgeInsetsInsetRect(self.view.bounds, self.view.safeAreaInsets);
    if (CGRectEqualToRect(self.scrollView.frame, frame)) { return; }
    self.scrollView.frame = frame;
}

- (void)setImmersive:(BOOL)immersive {
    if (_immersive == immersive) { return; }
    _immersive = immersive;
    [self updateScrollFrame];
    [self layoutImage];
}

- (void)singleTap:(UITapGestureRecognizer *)gesture {
    if (self.singleTapHandler) { self.singleTapHandler(); }
}

- (void)layoutImage {
    if (!self.imageLoaded || !self.imageView.image) { return; }
    CGSize bounds = self.scrollView.bounds.size;
    if (bounds.width <= 0 || bounds.height <= 0) { return; }
    CGSize imageSize = self.imageView.image.size;
    if (imageSize.width <= 0 || imageSize.height <= 0) { return; }
    CGFloat scale = MIN(bounds.width / imageSize.width, bounds.height / imageSize.height);
    CGSize fitted = CGSizeMake(floor(imageSize.width * scale), floor(imageSize.height * scale));
    self.imageView.frame = CGRectMake(0, 0, MAX(fitted.width, 1), MAX(fitted.height, 1));
    self.scrollView.contentSize = self.imageView.frame.size;
    self.scrollView.minimumZoomScale = 1.0;
    self.scrollView.maximumZoomScale = 3.0;
    self.scrollView.zoomScale = 1.0;
    [self centerImage];
    [self updatePanGesture];
}

- (void)centerImage {
    CGFloat offsetX = MAX((self.scrollView.bounds.size.width - self.scrollView.contentSize.width) * 0.5, 0);
    CGFloat offsetY = MAX((self.scrollView.bounds.size.height - self.scrollView.contentSize.height) * 0.5, 0);
    self.scrollView.contentInset = UIEdgeInsetsMake(offsetY, offsetX, offsetY, offsetX);
}

- (UIView *)viewForZoomingInScrollView:(UIScrollView *)scrollView {
    return self.imageView;
}

- (void)scrollViewDidZoom:(UIScrollView *)scrollView {
    [self centerImage];
    [self updatePanGesture];
}

/// 缩放到 1 倍时把 ScrollView 的平移手势让给 UIPageViewController，
/// 否则左右滑会被内层 ScrollView 吃掉；放大后才由 ScrollView 平移画面。
- (void)updatePanGesture {
    BOOL zoomed = self.scrollView.zoomScale > 1.01;
    self.scrollView.panGestureRecognizer.enabled = zoomed;
}

- (void)doubleTap:(UITapGestureRecognizer *)gesture {
    if (!self.imageLoaded) { return; }
    if (self.scrollView.zoomScale > 1.05) {
        [self.scrollView setZoomScale:1.0 animated:YES];
        return;
    }
    CGPoint point = [gesture locationInView:self.imageView];
    CGFloat zoom = 2.4;
    CGFloat width = self.scrollView.bounds.size.width / zoom;
    CGFloat height = self.scrollView.bounds.size.height / zoom;
    CGRect rect = CGRectMake(point.x - width * 0.5, point.y - height * 0.5, width, height);
    [self.scrollView zoomToRect:rect animated:YES];
}

@end

#pragma mark - 容器

@interface VPImageViewController () <UIPageViewControllerDataSource, UIPageViewControllerDelegate>
@property (nonatomic, strong) NSMutableArray<VPVideoItem *> *images;
@property (nonatomic) NSUInteger currentIndex;
@property (nonatomic, strong) UIPageViewController *pager;
@property (nonatomic, strong) UIBarButtonItem *shareButton;
@property (nonatomic, strong) UIBarButtonItem *deleteButton;
@property (nonatomic) BOOL chromeHidden;
@end

@implementation VPImageViewController

- (instancetype)initWithItems:(NSArray<VPVideoItem *> *)items startIndex:(NSUInteger)startIndex {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _images = [NSMutableArray array];
        for (VPVideoItem *item in items) {
            if (item.isImage) { [_images addObject:item]; }
        }
        _currentIndex = MIN(startIndex, (_images.count > 0 ? _images.count - 1 : 0));
    }
    return self;
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor blackColor];

    UINavigationBarAppearance *appearance = [[UINavigationBarAppearance alloc] init];
    [appearance configureWithTransparentBackground];
    appearance.backgroundColor = [UIColor blackColor];
    appearance.titleTextAttributes = @{NSForegroundColorAttributeName: [UIColor whiteColor]};
    appearance.shadowColor = [UIColor clearColor];
    self.navigationItem.scrollEdgeAppearance = appearance;
    self.navigationItem.standardAppearance = appearance;
    self.navigationController.navigationBar.tintColor = [VPTheme accent];
    self.navigationController.navigationBar.barStyle = UIBarStyleBlack;

    UIBarButtonItem *close = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"xmark"]
                                                              style:UIBarButtonItemStylePlain
                                                             target:self
                                                             action:@selector(closeTapped)];
    close.accessibilityLabel = @"关闭";
    self.navigationItem.leftBarButtonItem = close;

    self.shareButton = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"square.and.arrow.up"]
                                                        style:UIBarButtonItemStylePlain
                                                       target:self
                                                       action:@selector(shareTapped)];
    self.shareButton.accessibilityLabel = @"分享图片";
    self.deleteButton = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"trash"]
                                                         style:UIBarButtonItemStylePlain
                                                        target:self
                                                        action:@selector(deleteTapped)];
    self.deleteButton.accessibilityLabel = @"删除图片";
    self.navigationItem.rightBarButtonItems = @[self.deleteButton, self.shareButton];

    self.pager = [[UIPageViewController alloc] initWithTransitionStyle:UIPageViewControllerTransitionStyleScroll
                                                 navigationOrientation:UIPageViewControllerNavigationOrientationHorizontal
                                                               options:nil];
    self.pager.dataSource = self;
    self.pager.delegate = self;
    self.pager.view.backgroundColor = [UIColor blackColor];
    self.pager.view.frame = self.view.bounds;
    self.pager.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addChildViewController:self.pager];
    [self.view addSubview:self.pager.view];
    [self.pager didMoveToParentViewController:self];

    if (self.images.count > 0) {
        VPImagePageViewController *page = [self pageForIndex:self.currentIndex];
        [self.pager setViewControllers:@[page] direction:UIPageViewControllerNavigationDirectionForward animated:NO completion:nil];
    }
    [self updateChrome];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:self.chromeHidden animated:animated];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    self.pager.view.frame = self.view.bounds;
}

- (VPImagePageViewController *)pageForIndex:(NSUInteger)index {
    if (index >= self.images.count) { return nil; }
    VPImagePageViewController *page = [[VPImagePageViewController alloc] initWithItem:self.images[index]];
    page.immersive = self.chromeHidden;
    __weak typeof(self) weakSelf = self;
    page.singleTapHandler = ^{ [weakSelf toggleChrome]; };
    return page;
}

- (BOOL)prefersHomeIndicatorAutoHidden {
    return self.chromeHidden;
}

- (void)toggleChrome {
    if (self.images.count == 0) { return; }
    self.chromeHidden = !self.chromeHidden;
    [self.navigationController setNavigationBarHidden:self.chromeHidden animated:YES];
    [self setNeedsUpdateOfHomeIndicatorAutoHidden];
    VPImagePageViewController *page = (VPImagePageViewController *)self.pager.viewControllers.firstObject;
    page.immersive = self.chromeHidden;
}

- (void)updateChrome {
    NSUInteger count = self.images.count;
    if (count == 0) {
        self.navigationItem.title = @"图片";
        self.shareButton.enabled = NO;
        self.deleteButton.enabled = NO;
        return;
    }
    self.navigationItem.title = [NSString stringWithFormat:@"%lu / %lu",
                                 (unsigned long)(self.currentIndex + 1), (unsigned long)count];
    self.shareButton.enabled = YES;
    self.deleteButton.enabled = YES;
}

- (VPVideoItem *)currentItem {
    if (self.currentIndex >= self.images.count) { return nil; }
    return self.images[self.currentIndex];
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)shareTapped {
    VPVideoItem *item = [self currentItem];
    if (!item) { return; }
    UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[item.url]
                                                                          applicationActivities:nil];
    share.popoverPresentationController.sourceView = self.view;
    share.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), 40, 1, 1);
    [self presentViewController:share animated:YES completion:nil];
}

- (void)deleteTapped {
    VPVideoItem *item = [self currentItem];
    if (!item) { return; }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"删除这张图片？"
                                                                   message:[NSString stringWithFormat:@"「%@」会从本机彻底删除，不能恢复。", item.name]
                                                            preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"删除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        [weakSelf deleteCurrentItem:item];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)deleteCurrentItem:(VPVideoItem *)item {
    NSString *key = item.url.lastPathComponent;
    BOOL ok = [[VPLibrary shared] deleteItem:item];
    if (!ok) {
        [self showDeleteError:@"文件可能正在被占用，或存储空间出了点问题。"];
        return;
    }

    NSString *syncError = nil;
    BOOL synced = [[VPAlbumStore shared] videoDidDeleteKey:key errorText:&syncError];
    NSUInteger index = [self.images indexOfObjectIdenticalTo:item];
    if (index == NSNotFound) { index = self.currentIndex; }
    [self.images removeObjectAtIndex:MIN(index, self.images.count - 1)];
    if (self.images.count == 0) {
        [self dismissViewControllerAnimated:YES completion:nil];
        return;
    }
    if (self.currentIndex >= self.images.count) {
        self.currentIndex = self.images.count - 1;
    }
    VPImagePageViewController *page = [self pageForIndex:self.currentIndex];
    [self.pager setViewControllers:@[page] direction:UIPageViewControllerNavigationDirectionForward animated:NO completion:nil];
    [self updateChrome];
    if (!synced) {
        [self showDeleteError:[NSString stringWithFormat:
                              @"图片文件已经删除，但相册索引没能保存。%@\n重新打开 App 即可校准。",
                              syncError ?: @"可能是存储空间不足。"]];
    }
}

- (void)showDeleteError:(NSString *)message {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIAlertController *failed = [UIAlertController alertControllerWithTitle:@"删除没有完全完成"
                                                                        message:message
                                                                 preferredStyle:UIAlertControllerStyleAlert];
        [failed addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:failed animated:YES completion:nil];
    });
}

#pragma mark - Page

- (UIViewController *)pageViewController:(UIPageViewController *)pageViewController
      viewControllerBeforeViewController:(UIViewController *)viewController {
    VPImagePageViewController *page = (VPImagePageViewController *)viewController;
    NSUInteger index = [self.images indexOfObjectIdenticalTo:page.item];
    if (index == NSNotFound || index == 0) { return nil; }
    return [self pageForIndex:index - 1];
}

- (UIViewController *)pageViewController:(UIPageViewController *)pageViewController
       viewControllerAfterViewController:(UIViewController *)viewController {
    VPImagePageViewController *page = (VPImagePageViewController *)viewController;
    NSUInteger index = [self.images indexOfObjectIdenticalTo:page.item];
    if (index == NSNotFound || index + 1 >= self.images.count) { return nil; }
    return [self pageForIndex:index + 1];
}

- (void)pageViewController:(UIPageViewController *)pageViewController
        didFinishAnimating:(BOOL)finished
   previousViewControllers:(NSArray<UIViewController *> *)previousViewControllers
       transitionCompleted:(BOOL)completed {
    if (!completed) { return; }
    VPImagePageViewController *page = (VPImagePageViewController *)pageViewController.viewControllers.firstObject;
    NSUInteger index = [self.images indexOfObjectIdenticalTo:page.item];
    if (index != NSNotFound) {
        self.currentIndex = index;
        [self updateChrome];
    }
}

@end
