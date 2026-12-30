//
//  RCImageMessageCell.m
//  RongIMKit
//
//  Created by xugang on 15/2/2.
//  Copyright (c) 2015年 RongCloud. All rights reserved.
//

#import "RCImageV2Display.h"
#import "RCImageMessageCell.h"
#import "RCIM.h"
#import "RCKitCommonDefine.h"
#import "RCMessageCellTool.h"
#import "RCKitConfig.h"
#import "RCKitUtility.h"
#import "RCResendManager.h"
#import "RCReferencedContentView.h"
#import "RCMessageCell+Internal.h"
#import "RCMessageModel+MessageReaction.h"

#define QUOTE_CARD_HORIZONTAL_INSET 12
#define QUOTE_DIVIDER_HORIZONTAL_INSET 12
#define QUOTE_DIVIDER_TOP_OFFSET 8
#define QUOTE_DIVIDER_HEIGHT 1
#define QUOTE_BODY_TOP_SPACING 10
#define QUOTE_MEDIA_INSET QUOTE_DIVIDER_HORIZONTAL_INSET

static CGFloat RCImageMessageQuoteContentOffset(RCMessageModel *model, CGFloat bubbleWidth) {
    CGFloat cardWidth = MAX(bubbleWidth - QUOTE_CARD_HORIZONTAL_INSET * 2, 0);
    CGFloat cardHeight = [RCReferencedContentView quoteCardHeightForMessageModel:model maxWidth:cardWidth];
    return RCQuoteCardTopMargin + cardHeight;
}

static CGFloat RCImageMessageQuoteBubbleWidth(RCMessageModel *model, CGSize imageSize) {
    CGFloat maxBubbleWidth = [RCMessageCellTool getMessageContentViewMaxWidth];
    CGFloat maxCardWidth = MAX(maxBubbleWidth - QUOTE_CARD_HORIZONTAL_INSET * 2, 0);
    CGSize quoteCardSize = [RCReferencedContentView quoteCardContentSizeForMessageModel:model maxWidth:maxCardWidth];
    CGFloat contentWidth = MAX(imageSize.width, quoteCardSize.width);
    return MIN(contentWidth + QUOTE_MEDIA_INSET * 2, maxBubbleWidth);
}

@interface RCImageMessageCell () <RCImageV2ThumbnailAutoDownloadDelegate>
@property (nonatomic, strong) RCBaseImageView *destructPicture;
@property (nonatomic, strong) UILabel *destructLabel;
@property (nonatomic, strong) RCBaseImageView *destructBackgroundView;
@property (nonatomic, strong) UIView *quoteDividerView;
@property (nonatomic, strong) UIImageView *thumbnailRetryView;
@property (nonatomic, assign) BOOL thumbnailDownloadAttempted;
@end

@implementation RCImageMessageCell
#pragma mark - Life Cycle
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        [self initialize];
    }
    return self;
}

- (id)initWithCoder:(NSCoder *)aDecoder {
    self = [super initWithCoder:aDecoder];
    if (self) {
        [self initialize];
    }
    return self;
}

#pragma mark - Super Methods

+ (CGSize)sizeForMessageModel:(RCMessageModel *)model
      withCollectionViewWidth:(CGFloat)collectionViewWidth
         referenceExtraHeight:(CGFloat)extraHeight {
    CGFloat messagecontentview_height = [self getMessageContentHeight:model];
    messagecontentview_height += extraHeight;
    if (model.content.destructDuration <= 0) {
        BOOL showsQuoteCard = [RCReferencedContentView shouldShowQuoteCardForMessageModel:model];
        if (showsQuoteCard) {
            messagecontentview_height += QUOTE_DIVIDER_TOP_OFFSET + QUOTE_DIVIDER_HEIGHT + QUOTE_BODY_TOP_SPACING + QUOTE_MEDIA_INSET;
        } else if ([model rc_hasVisibleReactions]) {
            messagecontentview_height += QUOTE_BODY_TOP_SPACING + QUOTE_MEDIA_INSET;
        }
    }
    return CGSizeMake(collectionViewWidth, messagecontentview_height);
}

- (void)setDataModel:(RCMessageModel *)model {
    if (self.model.messageId != model.messageId || (model.messageId <= 0 && self.model.content != model.content)) {
        _thumbnailLoading = NO;
        self.thumbnailDownloadAttempted = NO;
    }
    if (self.model && self.model.messageId != model.messageId) {
        [self showProgressView];
        [self.progressView updateProgress:model.uploadProgress];
    }
    [super setDataModel:model];

    [self setAutoLayout];
    [self updateStatusContentView:self.model];
    [self updateProgressView];
    if ([model.content isKindOfClass:RCImageV2Message.class]) {
        [[RCCoreClient sharedCoreClient] addImageV2ThumbnailAutoDownloadDelegate:self];
    }
}

- (void)messageContentViewFrameDidChange {
    [super messageContentViewFrameDidChange];
    [self updateImageMediaFrameIfNeeded];
    [self updateQuoteDividerLayoutIfNeeded];
}

- (void)didTapMessageContentView {
    if (self.isThumbnailLoading) {
        return;
    }
    [super didTapMessageContentView];
}

- (void)updateStatusContentView:(RCMessageModel *)model{
    [super updateStatusContentView:model];
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (model.content.destructDuration <= 0) {
            weakSelf.messageActivityIndicatorView.hidden = YES;
        }
    });
}
#pragma mark - 阅后即焚
- (void)setDestructViewLayout {
    [super setDestructViewLayout];
    if (self.model.content.destructDuration > 0) {
        [self setDestructUI];
    }
}

- (void)setDestructUI{
    self.destructBackgroundView.hidden = NO;
    self.pictureView.frame = CGRectZero;
    self.messageContentView.contentSize = CGSizeMake(DestructBackGroundWidth, DestructBackGroundHeight);
    self.destructBackgroundView.image = [self getDefaultMessageCellBackgroundImage];
    self.destructBackgroundView.frame = CGRectMake(0, 0, DestructBackGroundWidth, DestructBackGroundHeight);
    self.destructPicture.frame = CGRectMake(50, 43, 31, 25);
    self.destructLabel.frame = CGRectMake(0,CGRectGetMaxY(self.destructPicture.frame)+4, self.destructBackgroundView.frame.size.width, 17);
    if (self.model.messageDirection == MessageDirection_SEND) {
        [self.destructLabel setTextColor:RCDynamicColor(@"text_primary_color", @"0x111f2c", @"0x040A0F")];
        self.destructPicture.image = RCDynamicImage(@"conversation_msg_cell_destruct_pic_img",@"burnPicture");
    }else{
        [self.destructLabel setTextColor:RCDynamicColor(@"text_primary_color", @"0x111f2c", @"0xffffffcc")];
        self.destructPicture.image = RCDynamicImage(@"conversation_msg_cell_receive_destruct_pic_img", @"from_burn_picture");
    }
}

#pragma mark - Private Methods

+ (CGFloat)getMessageContentHeight:(RCMessageModel *)model{
    CGFloat messagecontentview_height = 0.0f;
    if (model.content.destructDuration > 0) {
        messagecontentview_height = DestructBackGroundHeight;
    } else {
        messagecontentview_height = [self displayImageSizeForModel:model].height;
    }
    if (messagecontentview_height < RCKitConfigCenter.ui.globalMessagePortraitSize.height) {
        messagecontentview_height = RCKitConfigCenter.ui.globalMessagePortraitSize.height;
    }
    return messagecontentview_height;
}

+ (CGSize)displayImageSizeForModel:(RCMessageModel *)model {
    if ([model.content isKindOfClass:RCImageV2Message.class]) {
        RCImageInfo *small = [RCImageV2Display imageOfType:RCImageTypeSmall
                                                content:(RCImageV2Message *)model.content];
        CGSize size = small.width > 0 && small.height > 0 ?
            CGSizeMake(small.width, small.height) : CGSizeZero;
        return [RCMessageCellTool getThumbnailImageSizeForOriginalSize:size];
    }
    return [RCMessageCellTool getThumbnailImageSize:[self getDisplayImage:model]];
}

+ (UIImage *)getDisplayImage:(RCMessageModel *)model {
    if ([model.content isKindOfClass:RCImageV2Message.class]) {
        RCImageV2Message *content = (RCImageV2Message *)model.content;
        RCImageInfo *small = [RCImageV2Display imageOfType:RCImageTypeSmall content:content];
        return [RCImageV2Display localImage:small] ?: [RCImageV2Display placeholderForContent:content];
    }
    RCImageMessage *imageMessage = (RCImageMessage *)model.content;
    if (imageMessage.thumbnailImage) {
        return imageMessage.thumbnailImage;
    }
    return [self missingThumbnailForModel:model];
}

+ (UIImage *)missingThumbnailForModel:(RCMessageModel *)model {
    if (model.messageDirection == MessageDirection_SEND) {
        return RCDynamicImage(@"conversation_msg_cell_to_thumb_broken_img", @"to_thumb_image_broken");
    } else {
        return RCDynamicImage(@"conversation_msg_cell_from_thumb_broken_img",@"from_thumb_image_broken");
    }
}

- (void)initialize {
    [[RCCoreClient sharedCoreClient] addImageV2ThumbnailAutoDownloadDelegate:self];
    [self showBubbleBackgroundView:YES];
    [self.messageContentView addSubview:self.pictureView];
    [self.pictureView addSubview:self.thumbnailRetryView];
    [self.messageContentView addSubview:self.quoteDividerView];
    [self.messageContentView addSubview:self.destructBackgroundView];
    [self.destructBackgroundView addSubview:self.destructPicture];
    [self.destructBackgroundView addSubview:self.destructLabel];
}

- (void)setAutoLayout {
    self.thumbnailRetryView.hidden = YES;
    [self.thumbnailRetryView.layer removeAnimationForKey:@"rotationAnimation"];
    self.pictureView.backgroundColor = UIColor.clearColor;
    self.pictureView.contentMode = [self.model.content isKindOfClass:RCImageV2Message.class] ?
        UIViewContentModeScaleAspectFill :
        UIViewContentModeScaleToFill;
    self.pictureView.image = nil;
    RCImageMessage *imageMessage = (RCImageMessage *)self.model.content;
    if (imageMessage) {
        if (imageMessage.destructDuration <= 0) {
            self.destructBackgroundView.frame = CGRectZero;
            self.destructBackgroundView.hidden = YES;
            UIImage *displayImage = [[self class] getDisplayImage:self.model];
            CGSize imageSize = [[self class] displayImageSizeForModel:self.model];
            BOOL showsQuoteCard = [RCReferencedContentView shouldShowQuoteCardForMessageModel:self.model];
            BOOL usesBubbleContainer = showsQuoteCard || [self.model rc_hasVisibleReactions];
            CGFloat contentWidth = imageSize.width;
            CGFloat mediaInset = 0;
            if (usesBubbleContainer) {
                contentWidth = RCImageMessageQuoteBubbleWidth(self.model, imageSize);
                mediaInset = QUOTE_MEDIA_INSET;
            }
            CGFloat quoteOffset = showsQuoteCard ? RCImageMessageQuoteContentOffset(self.model, contentWidth) : 0;
            CGFloat bodyOffset = [self bodyTopOffsetWithQuoteCardVisible:showsQuoteCard
                                                      bubbleContainerUsed:usesBubbleContainer];
            self.pictureView.image = displayImage;
            [self updateThumbnailRetryView];
            self.messageContentView.contentSize = CGSizeMake(contentWidth, imageSize.height + quoteOffset + bodyOffset + mediaInset);
            [self updateImageMediaFrameWithImageSize:imageSize
                                        contentWidth:contentWidth
                                         quoteOffset:quoteOffset
                                          bodyOffset:bodyOffset
                                          mediaInset:mediaInset
                                    showsQuoteCard:showsQuoteCard];
            self.quoteDividerView.hidden = !showsQuoteCard;
            self.bubbleBackgroundView.hidden = !usesBubbleContainer;
            if (showsQuoteCard) {
                CGFloat dividerWidth = MAX(contentWidth - QUOTE_DIVIDER_HORIZONTAL_INSET * 2, 0);
                self.quoteDividerView.frame = CGRectMake(QUOTE_DIVIDER_HORIZONTAL_INSET,
                                                         quoteOffset + QUOTE_DIVIDER_TOP_OFFSET,
                                                         dividerWidth,
                                                         QUOTE_DIVIDER_HEIGHT);
                [self.messageContentView bringSubviewToFront:self.quoteDividerView];
            } else {
                self.quoteDividerView.frame = CGRectZero;
            }
            [self updateQuoteDividerLayoutIfNeeded];
        }
    } else {
        DebugLog(@"[RongIMKit]: RCMessageModel.content is NOT RCImageMessage object");
    }
}

- (BOOL)matchesThumbnailMessage:(RCMessage *)message {
    return [self.model.content isKindOfClass:RCImageV2Message.class] &&
        [message.content isKindOfClass:RCImageV2Message.class] &&
        self.model.messageId == message.messageId &&
        (message.messageId > 0 || self.model.content == message.content);
}

- (void)onImageV2ThumbnailAutoDownloadStart:(RCMessage *)message {
    if ([self matchesThumbnailMessage:message]) {
        self.thumbnailLoading = YES;
    }
}

- (void)onImageV2ThumbnailAutoDownloadComplete:(RCMessage *)message
                                      imageType:(RCImageType)type
                                     localPath:(NSString *)path
                                    errorCode:(RCErrorCode)errorCode {
    if (type != RCImageTypeSmall || ![self matchesThumbnailMessage:message]) {
        return;
    }
    _thumbnailLoading = NO;
    self.thumbnailDownloadAttempted = YES;
    self.model.content = message.content;
    [self setAutoLayout];
}

- (void)updateThumbnailRetryView {
    BOOL showsRetry = NO;
    if ([self.model.content isKindOfClass:RCImageV2Message.class] &&
        self.model.content.destructDuration <= 0) {
        RCImageInfo *small = [RCImageV2Display imageOfType:RCImageTypeSmall
                                                content:(RCImageV2Message *)self.model.content];
        showsRetry = small && ![RCImageV2Display localImage:small];
    }
    self.thumbnailRetryView.hidden = !showsRetry;
    [self.thumbnailRetryView.layer removeAnimationForKey:@"rotationAnimation"];
    if (showsRetry) {
        self.pictureView.image = nil;
        self.pictureView.backgroundColor = RCDynamicColor(@"text_secondary_color", @"0xd8d8d8", @"0xd8d8d8");
        if (self.isThumbnailLoading) {
            self.thumbnailRetryView.image = RCDynamicImage(@"conversation_msg_cell_gif_loading_img", @"gif_loading");
            CABasicAnimation *rotation = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
            rotation.toValue = @(M_PI * 2);
            rotation.duration = 1.5;
            rotation.cumulative = YES;
            rotation.repeatCount = MAXFLOAT;
            [self.thumbnailRetryView.layer addAnimation:rotation forKey:@"rotationAnimation"];
        } else if (self.thumbnailDownloadAttempted) {
            self.thumbnailRetryView.image = RCDynamicImage(@"conversation_msg_cell_gif_loadfailed_img", @"gif_loadfailed");
        } else {
            self.thumbnailRetryView.image = [[self class] missingThumbnailForModel:self.model];
        }
    }
}

- (void)setThumbnailLoading:(BOOL)thumbnailLoading {
    if (thumbnailLoading) {
        self.thumbnailDownloadAttempted = YES;
    }
    _thumbnailLoading = thumbnailLoading;
    [self updateThumbnailRetryView];
}

- (void)updateQuoteDividerLayoutIfNeeded {
    if (![RCReferencedContentView shouldShowQuoteCardForMessageModel:self.model]) {
        return;
    }
    if (self.quoteDividerView.hidden || CGRectGetWidth(self.quoteDividerView.frame) <= 0) {
        return;
    }
    CGFloat bubbleWidth = CGRectGetWidth(self.messageContentView.bounds);
    if (bubbleWidth <= 0) {
        return;
    }
    CGRect frame = self.quoteDividerView.frame;
    frame.size.width = MAX(bubbleWidth - QUOTE_DIVIDER_HORIZONTAL_INSET * 2, 0);
    self.quoteDividerView.frame = frame;
}

- (BOOL)usesTopQuoteCardLayout {
    return YES;
}

- (void)updateImageMediaFrameIfNeeded {
    if (self.model.content.destructDuration > 0 || CGRectIsEmpty(self.pictureView.frame)) {
        return;
    }
    BOOL showsQuoteCard = [RCReferencedContentView shouldShowQuoteCardForMessageModel:self.model];
    BOOL usesBubbleContainer = showsQuoteCard || [self.model rc_hasVisibleReactions];
    self.bubbleBackgroundView.hidden = !usesBubbleContainer;
    if (!usesBubbleContainer) {
        return;
    }
    CGSize imageSize = self.pictureView.frame.size;
    CGFloat contentWidth = CGRectGetWidth(self.messageContentView.bounds);
    CGFloat quoteOffset = showsQuoteCard ? RCImageMessageQuoteContentOffset(self.model, contentWidth) : 0;
    CGFloat bodyOffset = [self bodyTopOffsetWithQuoteCardVisible:showsQuoteCard
                                             bubbleContainerUsed:usesBubbleContainer];
    [self updateImageMediaFrameWithImageSize:imageSize
                                contentWidth:contentWidth
                                 quoteOffset:quoteOffset
                                  bodyOffset:bodyOffset
                                  mediaInset:QUOTE_MEDIA_INSET
                            showsQuoteCard:showsQuoteCard];
}

- (CGFloat)bodyTopOffsetWithQuoteCardVisible:(BOOL)showsQuoteCard
                         bubbleContainerUsed:(BOOL)usesBubbleContainer {
    if (showsQuoteCard) {
        return QUOTE_DIVIDER_TOP_OFFSET + QUOTE_DIVIDER_HEIGHT + QUOTE_BODY_TOP_SPACING;
    }
    return usesBubbleContainer ? QUOTE_BODY_TOP_SPACING : 0;
}

- (void)updateImageMediaFrameWithImageSize:(CGSize)imageSize
                              contentWidth:(CGFloat)contentWidth
                               quoteOffset:(CGFloat)quoteOffset
                                bodyOffset:(CGFloat)bodyOffset
                                mediaInset:(CGFloat)mediaInset
                             showsQuoteCard:(BOOL)showsQuoteCard {
    CGFloat contentX = mediaInset;
    if (mediaInset > 0) {
        BOOL hasVisibleReactions = [self.model rc_hasVisibleReactions];
        BOOL alignsTrailing = (hasVisibleReactions || showsQuoteCard)
            ? [RCKitUtility isRTL]
            : ([RCKitUtility isRTL]
               ? self.model.messageDirection == MessageDirection_RECEIVE
               : self.model.messageDirection == MessageDirection_SEND);
        if (alignsTrailing) {
            contentX = MAX(contentWidth - imageSize.width - mediaInset, mediaInset);
        }
    }
    self.pictureView.frame = CGRectMake(contentX, quoteOffset + bodyOffset, imageSize.width, imageSize.height);
    self.thumbnailRetryView.center = CGPointMake(CGRectGetMidX(self.pictureView.bounds),
                                                 CGRectGetMidY(self.pictureView.bounds));
    self.progressView.frame = self.pictureView.bounds;
}

- (void)updateProgressView{
    if (self.model.sentStatus == SentStatus_SENDING || [[RCResendManager sharedManager] needResend:self.model.messageId]) {
        [self showProgressView];
    } else {
        [self hiddenProgressView];
    }
}

- (void)prepareForReuse {
    [super prepareForReuse];
    _thumbnailLoading = NO;
    self.thumbnailDownloadAttempted = NO;
    self.thumbnailRetryView.hidden = YES;
    [self.thumbnailRetryView.layer removeAnimationForKey:@"rotationAnimation"];
}

- (void)messageCellUpdateSendingStatusEvent:(NSNotification *)notification {
   [super messageCellUpdateSendingStatusEvent:notification];
    RCMessageCellNotificationModel *notifyModel = notification.object;
    NSInteger progress = notifyModel.progress;
    if (self.model.messageId == notifyModel.messageId) {
        DebugLog(@"messageCellUpdateSendingStatusEvent >%@ ", notifyModel.actionName);
        if ([notifyModel.actionName isEqualToString:CONVERSATION_CELL_STATUS_SEND_BEGIN]) {
            [self showProgressView];
        } else if ([notifyModel.actionName isEqualToString:CONVERSATION_CELL_STATUS_SEND_FAILED]) {
            if (self.model.sentStatus == SentStatus_SENDING) {
                [self showProgressView];
            } else {
                [self hiddenProgressView];
            }
        } else if ([notifyModel.actionName isEqualToString:CONVERSATION_CELL_STATUS_SEND_SUCCESS]) {
            if (self.model.sentStatus != SentStatus_READ) {
                [self hiddenProgressView];
            }
        } else if ([notifyModel.actionName isEqualToString:CONVERSATION_CELL_STATUS_SEND_PROGRESS]) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self showProgressView];
                self.model.uploadProgress = progress;
                [self.progressView updateProgress:progress];
            });
        } else if (self.model.sentStatus == SentStatus_READ && self.isDisplayReadStatus) {
            [self hiddenProgressView];
        }
    }
}

- (void)showProgressView{
    if (self.progressView.hidden) {
        self.progressView.hidden = NO;
        [self.progressView startAnimating];
    }
}

- (void)hiddenProgressView{
    if (!self.progressView.hidden) {
        self.progressView.hidden = YES;
        [self.progressView stopAnimating];
    }
}

#pragma mark - Getter

- (UIImageView *)thumbnailRetryView {
    if (!_thumbnailRetryView) {
        _thumbnailRetryView = [[UIImageView alloc] init];
        _thumbnailRetryView.bounds = CGRectMake(0, 0, 36, 36);
        _thumbnailRetryView.contentMode = UIViewContentModeScaleAspectFit;
        _thumbnailRetryView.hidden = YES;
    }
    return _thumbnailRetryView;
}

- (RCBaseImageView *)destructBackgroundView{
    if (!_destructBackgroundView) {
        _destructBackgroundView = [[RCBaseImageView alloc] initWithFrame:CGRectZero];
    }
    return _destructBackgroundView;
}

- (UILabel *)destructLabel{
    if (!_destructLabel) {
        _destructLabel = [[UILabel alloc] init];
        _destructLabel.text = RCLocalizedString(@"ClickToView");
        _destructLabel.font = [[RCKitConfig defaultConfig].font fontOfAnnotationLevel];
        _destructLabel.textAlignment = NSTextAlignmentCenter;
    }
    return _destructLabel;
}

- (RCBaseImageView *)destructPicture{
    if (!_destructPicture) {
        _destructPicture = [[RCBaseImageView alloc] initWithFrame:CGRectMake(0, 0, 31, 26)];
    }
    return _destructPicture;
}

- (RCBaseImageView *)pictureView{
    if (!_pictureView) {
        _pictureView = [[RCBaseImageView alloc] initWithFrame:CGRectZero];
        _pictureView.layer.masksToBounds = YES;
        _pictureView.layer.cornerRadius = 6;
    }
    return _pictureView;
}

- (RCImageMessageProgressView *)progressView {
    if (!_progressView) {
        _progressView = [[RCImageMessageProgressView alloc] init];
        [self.pictureView addSubview:_progressView];
        _progressView.hidden = YES;
    }
    return _progressView;
}

- (UIView *)quoteDividerView {
    if (!_quoteDividerView) {
        _quoteDividerView = [[UIView alloc] initWithFrame:CGRectZero];
        _quoteDividerView.backgroundColor = RCDynamicColor(@"line_background_color", @"0xE2E4E5", @"0xE2E4E5");
        _quoteDividerView.hidden = YES;
    }
    return _quoteDividerView;
}
@end
