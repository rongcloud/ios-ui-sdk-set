//
//  RCDestructImageBrowseController.m
//  RongIMKit
//
//  Created by Zhaoqianyu on 2018/5/14.
//  Copyright © 2018年 RongCloud. All rights reserved.
//

#import "RCDestructImageBrowseController.h"
#import "RCIM.h"
#import "RCImageMessageProgressView.h"
#import "RCKitCommonDefine.h"
#import "RCKitUtility.h"
#import "RCMessageModel.h"
#import "RCloudImageLoader.h"
#import "RCloudImageView.h"
#import "RCDestructCountDownButton.h"
#import "RCCoreClient+Destructing.h"
#import "RCBaseScrollView.h"
#import "RCImageV2Display.h"

@interface RCDestructImageBrowseController () <UIScrollViewDelegate, RCloudImageViewDelegate>

// scrollView
@property (nonatomic, strong) RCBaseScrollView *scrollView;
//背景黑色
@property (nonatomic, strong) UIView *backView;
// timeButton
@property (nonatomic, strong) RCDestructCountDownButton *rightTopButton;
//当前图片消息的数据模型
@property (nonatomic, strong) NSMutableArray<RCMessageModel *> *imageArray;
//当前图片消息的index
@property (nonatomic, assign) NSInteger currentIndex;
//图片列表
@property (nonatomic, strong) NSMutableArray<RCloudImageView *> *imageViewList;
@property (nonatomic, strong) NSMutableArray<RCMessageContent *> *imagemessageList;
@property (nonatomic, strong) NSMutableDictionary *imageProgressList;
@property (nonatomic, assign) BOOL previewDismissed;

@end

@implementation RCDestructImageBrowseController {
    BOOL _statusBarHidden;
}

#pragma mark - Life Cycle

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
    [super viewDidLoad];

    self.imageProgressList = [NSMutableDictionary new];
    //取当前界面中一定数量的图片
    [self getMessageFromModel:self.messageModel];
    self.imageViewList = [NSMutableArray new];
    self.imagemessageList = [NSMutableArray new];
    //添加图片到scroll子视图
    [self refreshimage:self.imageArray];
    [self refreshScrollView:self.imageViewList];

    self.backView.frame = self.view.bounds;
    [self.view addSubview:self.backView];

    self.scrollView.contentOffset = CGPointMake(self.currentIndex * self.view.frame.size.width, 0);
    self.automaticallyAdjustsScrollViewInsets = NO;
    [self.view addSubview:self.scrollView];

    [self.view addSubview:self.rightTopButton];
    NSNumber *duration = [[RCCoreClient sharedCoreClient] getDestructMessageRemainDuration:self.messageModel.messageUId];
    if (duration != nil && [duration integerValue] < 30) {
        [self.rightTopButton setDestructCountDownButtonHighlighted];
    }
    [self.rightTopButton messageDestructing:[duration integerValue]];

    [self performSelector:@selector(setStatusBarHidden:) withObject:@(YES) afterDelay:0.4];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onMessageDestructing:)
                                                 name:RCKitMessageDestructingNotification
                                               object:nil];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.previewDismissed = NO;
    [self.navigationController setNavigationBarHidden:YES];
    [[UIApplication sharedApplication] setStatusBarHidden:YES];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    self.previewDismissed = YES;
    [[UIApplication sharedApplication] setStatusBarHidden:NO];
}

- (void)setStatusBarHidden:(NSNumber *)hidden {
    _statusBarHidden = [hidden boolValue];
    [UIView animateWithDuration:0.25
                     animations:^{
                         [self setNeedsStatusBarAppearanceUpdate];
                     }];
    [[UIApplication sharedApplication] setStatusBarHidden:YES withAnimation:UIStatusBarAnimationNone];
}

- (BOOL)prefersStatusBarHidden {
    return _statusBarHidden;
}

#pragma mark - UIScrollViewDelegate

- (UIView *)viewForZoomingInScrollView:(UIScrollView *)scrollView {
    if ([scrollView.subviews count] > 0) {
        return scrollView.subviews[0];
    } else {
        return nil;
    }
}

- (void)scrollViewDidZoom:(UIScrollView *)scrollView {
    [self setImageCenter:scrollView];
}

#pragma mark - RCloudImageViewDelegate

- (void)imageViewLoadedImage:(RCloudImageView *)imageView {
    //图片加载成功后，去掉加载中的标识
    RCImageMessageProgressView *imageProressView = self.imageProgressList[imageView.imageURL.absoluteString];
    if (imageProressView) {
        [imageProressView stopAnimating];
        [imageProressView setHidden:YES];
    }
    [self beginDestructing];
    [self resizeSubviews:imageView];
}

- (void)imageViewFailedToLoadImage:(RCloudImageView *)imageView error:(NSError *)error {
    [NSTimer scheduledTimerWithTimeInterval:60.0 target:self selector:@selector(action:) userInfo:imageView repeats:NO];
}

#pragma mark - Private Methods
- (void)beginDestructing {
    RCMessageContent *imageMessage = self.messageModel.content;
    if (self.messageModel.messageDirection == MessageDirection_RECEIVE && imageMessage.destructDuration > 0) {
        [[RCCoreClient sharedCoreClient]
            messageBeginDestruct:[[RCCoreClient sharedCoreClient] getMessage:self.messageModel.messageId]];
    }
}

#pragma make - NSNotifacation

- (void)onMessageDestructing:(NSNotification *)notification {
    NSDictionary *dataDict = notification.userInfo;
    RCMessage *message = dataDict[@"message"];
    NSInteger duration = [dataDict[@"remainDuration"] integerValue];
    if (![message.messageUId isEqualToString:self.messageModel.messageUId]) {
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (duration >= 0 && duration <= 30) {
            if (self.rightTopButton.isDestructCountDownButtonHighlighted == NO) {
                [self.rightTopButton setDestructCountDownButtonHighlighted];
            }
            [self.rightTopButton messageDestructing:duration];
            if (duration == 0) {
                [self onMessageDestructDestory:message];
            }
        }
    });
}

- (void)onMessageDestructDestory:(RCMessage *)message {
    if (![message.messageUId isEqualToString:self.messageModel.messageUId]) {
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self dismissViewControllerAnimated:YES completion:nil];
    });
}

#pragma mark - target Action

- (void)singleTap:(UITapGestureRecognizer *)sender {
    [self.navigationController dismissViewControllerAnimated:YES completion:nil];
}

- (void)doubleTap:(UITapGestureRecognizer *)sender {
    if (self.scrollView.subviews.count > self.currentIndex) {
        UIScrollView *subview = self.scrollView.subviews[self.currentIndex];
        if (subview.contentSize.width > self.view.frame.size.width) {
            [subview setZoomScale:1.0 animated:YES];
        } else {
            CGPoint touchPoint = [sender locationInView:subview];
            CGFloat newZoomScale = subview.maximumZoomScale;
            CGFloat xsize = self.view.frame.size.width / newZoomScale;
            CGFloat ysize = self.view.frame.size.height / newZoomScale;
            [subview zoomToRect:CGRectMake(touchPoint.x - xsize / 2, touchPoint.y - ysize / 2, xsize, ysize)
                       animated:YES];
        }
    }
}

#pragma mark - refresh scrollView

- (void)getMessageFromModel:(RCMessageModel *)model {
    if (!model) {
        NSLog(@"Parameters are not allowed to be nil");
        return;
    }
    self.imageArray = [[NSMutableArray alloc] initWithObjects:model, nil];
    self.currentIndex = [self.imageArray indexOfObject:model];
}

- (void)refreshimage:(NSMutableArray *)imagearray {
    [self.imageViewList removeAllObjects];
    [self.imagemessageList removeAllObjects];

    for (int i = 0; i < imagearray.count; i++) {
        RCMessageModel *model = imagearray[i];
        if ([model.content isKindOfClass:RCImageV2Message.class]) {
            [self.imagemessageList addObject:model.content];
            [self.imageViewList addObject:[[RCloudImageView alloc] init]];
            continue;
        }
        RCImageMessage *imageMessage = (RCImageMessage *)model.content;
        if (imageMessage) {
            [self.imagemessageList addObject:imageMessage];
            RCloudImageView *imageView = [[RCloudImageView alloc] init];
            imageView.delegate = self;
            //判断图片路径
            if (imageMessage.localPath.length > 0 &&
                [[NSFileManager defaultManager] fileExistsAtPath:imageMessage.localPath]) {
                imageView.PlaceholderImage = imageMessage.thumbnailImage;
                [imageView setImageURL:[NSURL URLWithString:imageMessage.localPath]];
            } else {

                if ([imageMessage.imageUrl hasPrefix:@"http"]) {
                    RCImageMessageProgressView *imageProressView =
                        [[RCImageMessageProgressView alloc] initWithFrame:CGRectMake(0, 0, 135, 135)];
                    imageProressView.label.hidden = YES;
                    imageProressView.indicatorView.color = RCDynamicColor(@"conversation_msg_progress_bg_color", @"0x000000", @"0x000000");
                    imageProressView.backgroundColor = [UIColor clearColor];
                    [imageProressView
                        setCenter:CGPointMake(self.view.bounds.size.width / 2, self.view.bounds.size.height / 2)];
                    [imageView addSubview:imageProressView];
                    if (imageMessage.imageUrl) {
                        [self.imageProgressList setObject:imageProressView forKey:imageMessage.imageUrl];
                    }
                    //判断是否已加载
                    if ([[RCloudImageLoader sharedImageLoader]
                            hasLoadedImageURL:[NSURL URLWithString:imageMessage.imageUrl]]) {
                        [imageView setImageURL:[NSURL URLWithString:imageMessage.imageUrl]];
                    } else {
                        imageView.delegate = self;
                        imageView.PlaceholderImage = imageMessage.thumbnailImage;
                        [imageProressView startAnimating];
                    }
                } else {
                    imageView.PlaceholderImage = imageMessage.thumbnailImage;
                    [imageView setImageURL:[NSURL URLWithString:imageMessage.imageUrl]];
                }
            }

            imageView.tag = i + 1;
            [self resizeSubviews:imageView];

            [self.imageViewList addObject:imageView];
        }
    }
}

- (void)refreshScrollView:(NSMutableArray *)imageViewList {

    while (self.scrollView.subviews.count > 0) {
        [self.scrollView.subviews[0] removeFromSuperview];
    }

    for (int i = 0; i < imageViewList.count; i++) {
        // scrollView
        RCBaseScrollView *imagesrcoll =
            [[RCBaseScrollView alloc] initWithFrame:CGRectMake(i * self.view.frame.size.width, 0,
                                                           self.view.frame.size.width, self.view.frame.size.height)];
        [imagesrcoll setContentSize:CGSizeMake(self.view.bounds.size.width, 0)];
        imagesrcoll.delegate = self;

        UIImageView *imageView = imageViewList[i];
        RCloudImageView *newImageView = [[RCloudImageView alloc]
            initWithFrame:CGRectMake(0, 0, self.view.frame.size.width, self.view.frame.size.height)];
        newImageView.contentMode = UIViewContentModeScaleAspectFit;
        if ([self.imagemessageList[i] isKindOfClass:RCImageV2Message.class]) {
            imageViewList[i] = newImageView;
            [self loadImageV2ForModel:self.imageArray[i] imageView:newImageView];
        } else {
            RCImageMessage *imageMessage = (RCImageMessage *)self.imagemessageList[i];
            newImageView.PlaceholderImage = imageMessage.thumbnailImage;
            newImageView.delegate = self;
            if (imageMessage.localPath.length > 0) {
                newImageView.PlaceholderImage = imageMessage.thumbnailImage;
                [newImageView setImageURL:[NSURL URLWithString:imageMessage.localPath]];
                [self beginDestructing];
            } else {

                if ([imageMessage.imageUrl hasPrefix:@"http"]) {
                    RCImageMessageProgressView *imageProressView =
                        [[RCImageMessageProgressView alloc] initWithFrame:CGRectMake(0, 0, 135, 135)];
                    imageProressView.label.hidden = YES;
                    imageProressView.indicatorView.color = RCDynamicColor(@"conversation_msg_progress_bg_color", @"0x000000", @"0x000000");
                    imageProressView.backgroundColor = [UIColor clearColor];
                    [imageProressView
                        setCenter:CGPointMake(self.view.bounds.size.width / 2, self.view.bounds.size.height / 2)];
                    if (imageMessage.imageUrl) {
                        [self.imageProgressList setObject:imageProressView forKey:imageMessage.imageUrl];
                    }

                    [newImageView addSubview:imageProressView];
                    //判断是否已加载
                    if ([[RCloudImageLoader sharedImageLoader]
                            hasLoadedImageURL:[NSURL URLWithString:imageMessage.imageUrl]]) {
                        [newImageView setImageURL:[NSURL URLWithString:imageMessage.imageUrl]];
                        [self beginDestructing];
                    } else {
                        newImageView.PlaceholderImage = imageMessage.thumbnailImage;
                        [imageProressView startAnimating];
                        [newImageView setImageURL:[NSURL URLWithString:imageMessage.imageUrl]];
                    }
                } else {

                    newImageView.image = imageView.image;
                }
            }
        }
        [self resizeSubviews:newImageView];
        [imagesrcoll addSubview:newImageView];
        UITapGestureRecognizer *singleTap =
            [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(singleTap:)];
        [imagesrcoll addGestureRecognizer:singleTap];

        //双击放大或缩小
        UITapGestureRecognizer *doubleTap =
            [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(doubleTap:)];
        [singleTap requireGestureRecognizerToFail:doubleTap];
        doubleTap.numberOfTapsRequired = 2;
        imagesrcoll.userInteractionEnabled = YES;
        [imagesrcoll addGestureRecognizer:doubleTap];

        [self.scrollView addSubview:imagesrcoll];

        imagesrcoll.minimumZoomScale = 1.0;
        imagesrcoll.maximumZoomScale = 4.0;
        [imagesrcoll setZoomScale:1.0];
    }
}

- (void)loadImageV2ForModel:(RCMessageModel *)model imageView:(RCloudImageView *)imageView {
    RCImageV2Message *content = (RCImageV2Message *)model.content;
    UIImage *image = [RCImageV2Display localImage:[RCImageV2Display imageOfType:RCImageTypeLarge content:content]];
    if (image) {
        imageView.image = image;
        [self beginDestructing];
        return;
    }
    imageView.image = [RCImageV2Display localImage:[RCImageV2Display imageOfType:RCImageTypeSmall content:content]];
    RCImageMessageProgressView *progressView =
        [[RCImageMessageProgressView alloc] initWithFrame:CGRectMake(0, 0, 135, 135)];
    progressView.label.hidden = YES;
    progressView.label.frame = CGRectMake(0, 75, 135, 30);
    progressView.center = CGPointMake(CGRectGetMidX(imageView.bounds), CGRectGetMidY(imageView.bounds));
    progressView.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin |
                                    UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    [imageView addSubview:progressView];
    [progressView startAnimating];
    RCImageV2DownloadOption *option = [RCImageV2DownloadOption defaultOption];
    option.imageType = RCImageTypeLarge;
    __weak typeof(self) weakSelf = self;
    [[RCCoreClient sharedCoreClient] downloadMediaMessage:[RCImageV2Display messageForModel:model]
        option:option
        progressBlock:nil
        successBlock:^(RCMessage *message) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [progressView stopAnimating];
                if (!weakSelf || weakSelf.previewDismissed || weakSelf.messageModel != model) {
                    return;
                }
                model.content = message.content;
                RCImageV2Message *downloadedContent = (RCImageV2Message *)message.content;
                UIImage *image = [RCImageV2Display localImage:
                    [RCImageV2Display imageOfType:RCImageTypeLarge content:downloadedContent]];
                if (image) {
                    [progressView removeFromSuperview];
                    imageView.image = image;
                    [weakSelf resizeSubviews:imageView];
                    [weakSelf beginDestructing];
                } else {
                    progressView.label.hidden = NO;
                    progressView.label.text = RCLocalizedString(@"ImageLoadFailed");
                }
            });
        }
        errorBlock:^(RCErrorCode code) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [progressView stopAnimating];
                progressView.label.hidden = NO;
                progressView.label.text = RCLocalizedString(@"ImageLoadFailed");
            });
        }
        cancelBlock:nil];
}

//调整图片大小
- (void)resizeSubviews:(RCloudImageView *)ImageView {
    CGFloat width = self.scrollView.frame.size.width;
    CGFloat height = self.scrollView.frame.size.height;
    UIImage *image = ImageView.image;
    CGFloat imageWidth = image.size.width;
    CGFloat imageHeight = image.size.height;
    if(imageWidth <= 0){
        imageWidth = 1;
    }
    if(imageHeight <= 0) {
        imageHeight = 1;
    }
    CGPoint viewCenter = CGPointMake(width/2, height/2);
        if (imageWidth < width) {
            /*
             图宽＜屏幕宽，高＜屏幕高 宽适配屏幕宽，高不变，水平垂直居中屏幕展示
             图宽＜屏幕宽，高≥屏幕高 宽不变，高不变，水平居中，垂直方向从图片顶端开始展示
             */
            if (imageHeight < height) {
                CGFloat scale = imageHeight / imageWidth;
                imageWidth = width;
                imageHeight = width * scale;
                [ImageView setFrame:CGRectMake(0, 0, imageWidth, imageHeight)];
                ImageView.center = viewCenter;
            } else {
                [ImageView setFrame:CGRectMake(0, 0, imageWidth, imageHeight)];
                ImageView.center = CGPointMake(width / 2, imageHeight / 2);
            }
        } else {
            /*
             图宽大于等于屏幕宽 宽适配屏幕宽，高等比放大或缩小  放大或缩小后的高＜屏幕高，垂直居中屏幕显示
             放大或缩小后的高≥屏幕高，垂直方向从图片顶端开始展示
             */
            CGFloat scale = imageHeight / imageWidth;
            imageWidth = width;
            imageHeight = width * scale;
            [ImageView setFrame:CGRectMake(0, 0, imageWidth, imageHeight)];
            if (imageHeight < height) {
                ImageView.center = viewCenter;
            }
        }
    UIScrollView *scrollView = (UIScrollView *)ImageView.superview;
    scrollView.contentSize = ImageView.frame.size;
}

- (void)action:(NSTimer *)scheduledTimer {
    RCloudImageView *imageView = (RCloudImageView *)(scheduledTimer.userInfo);
    NSString *imageUrl = [imageView.imageURL absoluteString];
    RCImageMessageProgressView *imageProressView = self.imageProgressList[imageUrl];
    if (imageProressView) {
        [imageProressView stopAnimating];
        [imageProressView setHidden:YES];
    }

    if ([imageUrl hasPrefix:@"http"]) {
        UIImage *image = RCDynamicImage(@"conversation_msg_cell_image_broken_img", @"broken");
        imageView.image = nil;
        RCBaseImageView *imageViewTip = [[RCBaseImageView alloc] initWithImage:image];
        [imageViewTip setFrame:CGRectMake(0, 0, 81, 60)];
        [imageViewTip setCenter:CGPointMake(self.view.frame.size.width / 2, self.view.frame.size.height / 2)];
        [imageView addSubview:imageViewTip];
        UILabel *failLabel = [[UILabel alloc] initWithFrame:CGRectMake(self.view.frame.size.width / 2 - 75,
                                                                       self.view.frame.size.height / 2 + 44, 150, 30)];
        failLabel.text = RCLocalizedString(@"ImageLoadFailed");
        failLabel.textAlignment = NSTextAlignmentCenter;
        failLabel.textColor = RCDynamicColor(@"text_secondary_color", @"0x999999", @"0x999999");
        [imageView addSubview:failLabel];
    } else {
        UIImage *image = RCDynamicImage(@"image_preview_exclamation_img", @"exclamation");
        imageView.image = nil;
        RCBaseImageView *imageViewTip = [[RCBaseImageView alloc] initWithImage:image];
        [imageViewTip setFrame:CGRectMake(0, 0, 71, 71)];
        [imageViewTip setCenter:CGPointMake(self.view.frame.size.width / 2, self.view.frame.size.height / 2)];
        [imageView addSubview:imageViewTip];
        UILabel *failLabel =
            [[UILabel alloc] initWithFrame:CGRectMake(self.view.frame.size.width / 2 - 75,
                                                      self.view.frame.size.height / 2 + 49.5, 150, 30)];
        failLabel.text = RCLocalizedString(@"ImageHasBeenDeleted");
        failLabel.textAlignment = NSTextAlignmentCenter;
        failLabel.textColor = RCDynamicColor(@"text_secondary_color", @"0x999999", @"0x999999");
        [imageView addSubview:failLabel];
    }
}

- (void)setImageCenter:(UIScrollView *)scrollView {
    UIScrollView *subview = self.scrollView.subviews[self.currentIndex];
    CGFloat offsetX = (subview.frame.size.width > subview.contentSize.width)
                          ? (subview.frame.size.width - subview.contentSize.width) * 0.5
                          : 0.0;
    CGFloat offsetY = (subview.frame.size.height > subview.contentSize.height)
                          ? (subview.frame.size.height - subview.contentSize.height) * 0.5
                          : 0.0;
    self.imageViewList[self.currentIndex].center =
        CGPointMake(subview.contentSize.width * 0.5 + offsetX, subview.contentSize.height * 0.5 + offsetY);
}

#pragma mark - Getters and Setters

- (RCBaseScrollView *)scrollView {
    if (_scrollView == nil) {
        _scrollView = [[RCBaseScrollView alloc] initWithFrame:self.view.bounds];
        [_scrollView setBackgroundColor:RCDynamicColor(@"pop_layer_background_color", @"0x000000", @"0x000000")];
        [_scrollView setDelegate:self];
        [_scrollView setPagingEnabled:YES];
        [_scrollView setShowsHorizontalScrollIndicator:NO];
        [_scrollView setShowsVerticalScrollIndicator:NO];
        [_scrollView setContentSize:CGSizeMake([self.imageArray count] * self.view.bounds.size.width, 0)];
    }
    return _scrollView;
}

- (UIButton *)rightTopButton {
    if (!_rightTopButton) {
        _rightTopButton = [[RCDestructCountDownButton alloc] initWithFrame:CGRectMake(12, [RCKitUtility getWindowSafeAreaInsets].top + 12, 20, 20)];
    }
    return _rightTopButton;
}

- (UIView *)backView {
    if (_backView == nil) {
        _backView = [[UIView alloc] init];
        _backView.backgroundColor = RCDynamicColor(@"pop_layer_background_color", @"0x000000", @"0x000000");
    }
    return _backView;
}

@end
