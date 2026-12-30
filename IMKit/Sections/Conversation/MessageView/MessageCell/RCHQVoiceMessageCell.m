//
//  RCHQVoiceMessageCell.m
//  RongIMKit
//
//  Created by Zhaoqianyu on 2019/5/20.
//  Copyright © 2019 RongCloud. All rights reserved.
//

#import "RCHQVoiceMessageCell.h"
#import "RCIM.h"
#import "RCKitCommonDefine.h"
#import "RCKitUtility.h"
#import "RCVoicePlayer.h"
#import "../../Voice/RCVoicePlayer+Internal.h"
#import "RCHQVoiceMsgDownloadManager.h"
#import "RCHQVoiceMsgDownloadInfo.h"
#import "RCMessageCellTool.h"
#import "RCSTTContentView.h"
#import "RCMessageModel+STT.h"
#import "RCReferencedContentView.h"
#import "RCMessageCell+Internal.h"
#import "RCMessageModel+MessageReaction.h"


#define Voice_Height 40
#define voice_Unread_View_Width 8
#define Play_Voice_View_Width 16
#define QUOTE_CARD_HORIZONTAL_INSET 12
#define QUOTE_DIVIDER_HORIZONTAL_INSET 12
#define QUOTE_DIVIDER_TOP_SPACING 6
#define QUOTE_DIVIDER_HEIGHT 1
#define QUOTE_DIVIDER_BOTTOM_SPACING 10
#define QUOTE_BODY_BOTTOM_PADDING 10
#define QUOTE_VOICE_HORIZONTAL_INSET 12
#define QUOTE_VOICE_ICON_TEXT_SPACING 8
#define REACTION_VOICE_BUBBLE_HORIZONTAL_INSET 12
#define REACTION_VOICE_BUBBLE_VERTICAL_INSET 12
#define REACTION_VOICE_UNREAD_TAG_SPACING 8
#define REACTION_VOICE_UNREAD_TAG_EDGE_INSET REACTION_VOICE_BUBBLE_HORIZONTAL_INSET

static CGFloat RCHQVoiceMessageQuoteContentOffset(RCMessageModel *model, CGFloat bubbleWidth) {
    CGFloat cardWidth = MAX(bubbleWidth - QUOTE_CARD_HORIZONTAL_INSET * 2, 0);
    CGFloat cardHeight = [RCReferencedContentView quoteCardHeightForMessageModel:model maxWidth:cardWidth];
    return RCQuoteCardTopMargin + cardHeight;
}

static CGFloat RCHQVoiceMessageQuoteBubbleWidth(RCMessageModel *model, CGFloat audioBubbleWidth) {
    CGFloat maxBubbleWidth = [RCMessageCellTool getMessageContentViewMaxWidth];
    CGFloat maxCardWidth = MAX(maxBubbleWidth - QUOTE_CARD_HORIZONTAL_INSET * 2, 0);
    CGSize quoteCardSize = [RCReferencedContentView quoteCardContentSizeForMessageModel:model maxWidth:maxCardWidth];
    CGFloat quoteWidth = quoteCardSize.width + QUOTE_CARD_HORIZONTAL_INSET * 2;
    return MIN(MAX(audioBubbleWidth, quoteWidth), maxBubbleWidth);
}

static CGFloat RCHQVoiceMessageQuoteBodyTopSpacing(void) {
    return QUOTE_DIVIDER_TOP_SPACING + QUOTE_DIVIDER_HEIGHT + QUOTE_DIVIDER_BOTTOM_SPACING;
}

static CGFloat RCHQVoiceMessageQuoteVoiceRowHeight(void) {
    return Voice_Height;
}

static CGFloat RCHQVoiceMessageQuoteBodyHeight(void) {
    return RCHQVoiceMessageQuoteBodyTopSpacing() + RCHQVoiceMessageQuoteVoiceRowHeight() + QUOTE_BODY_BOTTOM_PADDING;
}

static BOOL RCVoiceMessageUsesThreadStyle(RCMessageModel *model) {
    return model.threadDetailStyle;
}

static RCMessageDirection RCHQVoiceMessageImageDirection(RCMessageModel *model) {
    if (RCVoiceMessageUsesThreadStyle(model)) {
        return [RCKitUtility isRTL] ? MessageDirection_SEND : MessageDirection_RECEIVE;
    }
    return model.messageDirection;
}

static UIColor *RCVoiceMessageBubbleColor(RCMessageModel *model) {
    if (model.threadParentStyle) {
        return RCDynamicColor(@"thread_parent_background_color", @"0xFFFFFF", @"0x2D2D32");
    }
    return RCDynamicColor(@"thread_reply_background_color", @"0xFFFFFF", @"0x2D2D32");
}

static UIImage *RCHQVoiceMessageVoiceImage(BOOL usesThreadReplyColors, RCMessageDirection direction, NSInteger index) {
    BOOL usesReceiveStyleImage = direction == MessageDirection_RECEIVE;
    NSString *imageName = usesReceiveStyleImage ? [NSString stringWithFormat:@"from_voice_%ld", (long)index]
                                                : [NSString stringWithFormat:@"to_voice_%ld", (long)index];
    NSString *imageKey = usesReceiveStyleImage
        ? [NSString stringWithFormat:@"conversation_msg_cell_receive_voice_%ld_img", (long)index]
        : [NSString stringWithFormat:@"conversation_msg_cell_send_voice_%ld_img", (long)index];
    UIImage *image = RCDynamicImage(imageKey, imageName);
    if ([RCKitUtility isRTL]) {
        image = [image imageFlippedForRightToLeftLayoutDirection];
    }
    return usesThreadReplyColors ? [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate] : image;
}

@interface RCHQVoiceMessageCell ()
@property (nonatomic) CGSize voiceViewSize;
@property (nonatomic, strong) NSTimer *animationTimer;
@property (nonatomic) int animationIndex;
@property (nonatomic, strong) RCVoicePlayer *voicePlayer;
@property (nonatomic, strong) RCSTTContentView *sttContentView;
@property (nonatomic, strong) UIView *quoteDividerView;
@property (nonatomic, strong) RCBaseImageView *reactionVoiceBubbleView;


@end

@implementation RCHQVoiceMessageCell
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

- (void)dealloc {
    [self disableCurrentAnimationTimer];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - Super Methods

+ (CGSize)sizeForMessageModel:(RCMessageModel *)model
      withCollectionViewWidth:(CGFloat)collectionViewWidth
         referenceExtraHeight:(CGFloat)extraHeight {
    [RCSTTContentViewModel configureSTTIfNeeded:model];
    BOOL showsQuoteCard = [RCReferencedContentView shouldShowQuoteCardForMessageModel:model];
    CGFloat __messagecontentview_height = showsQuoteCard ? RCHQVoiceMessageQuoteBodyHeight() : Voice_Height;
    if (!showsQuoteCard && [model rc_hasVisibleReactions]) {
        __messagecontentview_height += REACTION_VOICE_BUBBLE_VERTICAL_INSET * 2;
    }

    if (__messagecontentview_height < RCKitConfigCenter.ui.globalMessagePortraitSize.height) {
        __messagecontentview_height = RCKitConfigCenter.ui.globalMessagePortraitSize.height;
    }

    __messagecontentview_height += extraHeight;
    __messagecontentview_height += [self sstInfoHeight:model];
    return CGSizeMake(collectionViewWidth, __messagecontentview_height);
}

- (void)setDataModel:(RCMessageModel *)model {
    RCSTTLog(@" model changed %p to %p  on %p ", self.model, model, self);
    [super setDataModel:model];
    [self resetAnimationTimer];

    RCHQVoiceMessage *voiceMessage = (RCHQVoiceMessage *)model.content;
    
    [self setMessageInfo:voiceMessage];
    [self updateSubViewsLayout:voiceMessage];
    [self updateVoiceDownloadStatusView:voiceMessage];
    [self configureSTTContentViewIfNeed];
}

#pragma mark - Public API
- (void)playVoice {
    id owner = (id)self.delegate ?: self;
    if (self.voicePlayer.isPlaying && self.voicePlayer.owner == owner &&
        self.model.messageId == self.voicePlayer.messageId) {
        [self stopPlayingVoice];
    } else {
        [self.voicePlayer playAudio:self.model owner:owner];
    }
}

- (void)stopPlayingVoice {
    if (self.model.messageId == self.voicePlayer.messageId && self.voicePlayer.owner == ((id)self.delegate ?: self)) {
        [self.voicePlayer stopPlayVoice];
    }
    [self disableCurrentAnimationTimer];
}

#pragma mark - 阅后即焚

- (void)startDestruct {
    RCHQVoiceMessage *voiceMessage = (RCHQVoiceMessage *)self.model.content;
    if (self.model.messageDirection == MessageDirection_RECEIVE && voiceMessage.destructDuration > 0) {
        [[RCCoreClient sharedCoreClient]
            messageBeginDestruct:[[RCCoreClient sharedCoreClient] getMessage:self.model.messageId]];
    }
}

- (void)stopDestruct {
    RCHQVoiceMessage *voiceMessage = (RCHQVoiceMessage *)self.model.content;
    if (self.model.messageDirection == MessageDirection_RECEIVE && voiceMessage.destructDuration > 0) {
        [[RCCoreClient sharedCoreClient]
            messageStopDestruct:[[RCCoreClient sharedCoreClient] getMessage:self.model.messageId]];
        if ([self respondsToSelector:@selector(messageDestructing)]) {
            [self performSelector:@selector(messageDestructing) withObject:nil afterDelay:NO];
        }
    }
}

#pragma mark - Notification

- (void)registerNotification{
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(resetActiveEventInBackgroundMode)
                                                 name:UIApplicationDidEnterBackgroundNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(resetByExtensionModelEvents)
                                                 name:@"RCKitExtensionModelResetVoicePlayingNotification"
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(voiceMessageListened:)
                                                 name:kNotificationVoiceMessageListened
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(voiceDidPlay:)
                                                 name:kNotificationPlayVoice
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(stopPlayingVoiceDataIfNeed:)
                                                 name:kNotificationStopVoicePlayer
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(updateDownloadStatus:)
                                                 name:RCHQDownloadStatusChangeNotify
                                               object:nil];
}

- (void)updateDownloadStatus:(NSNotification *)noti {
    RCHQVoiceMsgDownloadInfo *info = noti.object;
    if (info.hqVoiceMsg.messageId == self.model.messageId) {
        RCHQDownloadStatus status = info.status;
        if (status == RCHQDownloadStatusDownloading || status == RCHQDownloadStatusWaiting) {
            [self.voiceUnreadTagView setHidden:YES];
            [self indicatorAnimating];
            [self hideFailedStatusView];
        } else if (status == RCHQDownloadStatusFailed) {
            [self.voiceUnreadTagView setHidden:YES];
            [self indicatorHiding];
            [self showFailedStatusView];
        } else if (status == RCHQDownloadStatusSuccess) {
            ((RCHQVoiceMessage *)self.model.content).localPath =
                ((RCHQVoiceMessage *)info.hqVoiceMsg.content).localPath;
            [self indicatorHiding];
            [self hideFailedStatusView];
            if (MessageDirection_RECEIVE == self.model.messageDirection &&
                !self.model.receivedStatusInfo.isListened) {
                [self.voiceUnreadTagView setHidden:NO];
            }
        }
    }
}

- (void)voiceDidPlay:(NSNotification *)notification {
    long messageId = [notification.object longValue];
    if (notification.userInfo[@"owner"] == ((id)self.delegate ?: self) && messageId == self.model.messageId) {
        [self disableCurrentAnimationTimer];
        [self enableCurrentAnimationTimer];
        [self stopDestruct];
    } else if (notification.userInfo[@"owner"] == (id)self.delegate) {
        [self disableCurrentAnimationTimer];
    }
}

- (void)voiceMessageListened:(NSNotification *)notification {
    if (self.model.messageDirection != MessageDirection_RECEIVE ||
        !RCVoiceListenedNotificationMatchesMessage(notification, self.model.messageId, self.model.messageUId)) {
        return;
    }
    [self.model.receivedStatusInfo markAsListened];
    [self removeUnreadTagView];
}


#pragma mark - Private Methods

+ (UIImage *)reactionBubbleBackgroundImageForDirection:(RCMessageDirection)direction {
    UIColor *color = direction == MessageDirection_SEND
        ? RCDynamicColor(@"message_reaction_voice_sent_bg_color", @"0xFFFFFF", @"0xFFFFFF")
        : RCDynamicColor(@"message_reaction_voice_received_bg_color", @"0xD2E1FE", @"0xD2E1FE");
    CGSize size = CGSizeMake(20, 20);
    CGRect rect = CGRectMake(0, 0, size.width, size.height);
    UIGraphicsBeginImageContextWithOptions(size, NO, 0);
    UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:10];
    [color setFill];
    [path fill];
    UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return [image resizableImageWithCapInsets:UIEdgeInsetsMake(10, 10, 10, 10)];
}

- (void)initialize {
    [self showBubbleBackgroundView:YES];
    self.messageContentView.accessibilityLabel = @"messageContentView";
    [self.messageContentView addSubview:self.reactionVoiceBubbleView];
    [self.messageContentView addSubview:self.playVoiceView];
    [self.messageContentView addSubview:self.voiceDurationLabel];
    [self.messageContentView addSubview:self.quoteDividerView];
    
    [self registerNotification];
}

- (RCMessage *)converetMsgModelToMsg:(RCMessageModel *)msgModel {
    RCMessage *msg = RCMessage.new;
    msg.targetId = msgModel.targetId;
    msg.messageId = msgModel.messageId;
    msg.messageUId = msgModel.messageUId;
    msg.content = msgModel.content;
    msg.conversationType = msgModel.conversationType;
    msg.messageDirection = msgModel.messageDirection;
    msg.sentTime = msgModel.sentTime;
    msg.sentStatus = msgModel.sentStatus;
    msg.objectName = msgModel.objectName;
    msg.readReceiptInfo = msgModel.readReceiptInfo;
    msg.receivedTime = msgModel.receivedTime;
    msg.extra = msgModel.extra;
    msg.senderUserId = msgModel.senderUserId;
    return msg;
}

- (void)resetAnimationTimer{
    [self disableCurrentAnimationTimer];
    if (self.voicePlayer.isPlaying && self.voicePlayer.owner == ((id)self.delegate ?: self) &&
        self.voicePlayer.messageId == self.model.messageId) {
        [self enableCurrentAnimationTimer];
    }
}

- (void)setMessageInfo:(RCHQVoiceMessage *)voiceMessage{
    if (voiceMessage) {
        self.voiceDurationLabel.text = [NSString stringWithFormat:@"%ld''", voiceMessage.duration];
    } else {
        DebugLog(@"[RongIMKit]: RCMessageModel.content is NOT RCHQVoiceMessage object");
    }
}

- (CGFloat)getBubbleWidth:(long)duration{
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    CGFloat audioBubbleWidth =
        kAudioBubbleMinWidth +
        (kAudioBubbleMaxWidth - kAudioBubbleMinWidth) * duration / RCKitConfigCenter.message.maxVoiceDuration;
#pragma clang diagnostic pop
    audioBubbleWidth = audioBubbleWidth > kAudioBubbleMaxWidth ? kAudioBubbleMaxWidth : audioBubbleWidth;
    return audioBubbleWidth;
}

- (void)updateSubViewsLayout:(RCHQVoiceMessage *)voiceMessage{
    CGFloat audioBubbleWidth = [self getBubbleWidth:voiceMessage.duration];
    CGFloat voiceHeight = RCKitConfigCenter.ui.globalMessagePortraitSize.height;
    BOOL showsQuoteCard = [RCReferencedContentView shouldShowQuoteCardForMessageModel:self.model];
    BOOL hasVisibleReactions = [self.model rc_hasVisibleReactions];
    CGFloat reactionLeadingInset = (!showsQuoteCard && hasVisibleReactions) ? REACTION_VOICE_BUBBLE_HORIZONTAL_INSET : 0;
    CGFloat reactionTrailingInset = reactionLeadingInset;
    CGFloat reactionVerticalInset = (!showsQuoteCard && hasVisibleReactions) ? REACTION_VOICE_BUBBLE_VERTICAL_INSET : 0;
    BOOL reservesUnreadTagSpace = !showsQuoteCard && hasVisibleReactions &&
                                  self.model.messageDirection == MessageDirection_RECEIVE &&
                                  !self.model.receivedStatusInfo.isListened;
    if (reservesUnreadTagSpace) {
        CGFloat unreadTagInset = REACTION_VOICE_UNREAD_TAG_SPACING + voice_Unread_View_Width +
                                 REACTION_VOICE_UNREAD_TAG_EDGE_INSET;
        if ([RCKitUtility isRTL]) {
            reactionLeadingInset = MAX(reactionLeadingInset, unreadTagInset);
        } else {
            reactionTrailingInset = MAX(reactionTrailingInset, unreadTagInset);
        }
    }
    CGFloat voiceBubbleWidth = audioBubbleWidth;
    CGFloat contentWidth = audioBubbleWidth;
    if (showsQuoteCard) {
        CGFloat quoteVoiceRequiredWidth = QUOTE_VOICE_HORIZONTAL_INSET + audioBubbleWidth + QUOTE_VOICE_HORIZONTAL_INSET;
        if (self.model.messageDirection == MessageDirection_RECEIVE && !self.model.receivedStatusInfo.isListened) {
            quoteVoiceRequiredWidth = QUOTE_VOICE_HORIZONTAL_INSET + audioBubbleWidth +
                                      REACTION_VOICE_UNREAD_TAG_SPACING + voice_Unread_View_Width +
                                      REACTION_VOICE_UNREAD_TAG_EDGE_INSET;
        }
        contentWidth = RCHQVoiceMessageQuoteBubbleWidth(self.model, quoteVoiceRequiredWidth);
    } else if (hasVisibleReactions) {
        contentWidth = MIN(audioBubbleWidth + reactionLeadingInset + reactionTrailingInset,
                           [RCMessageCellTool getMessageContentViewMaxWidth]);
        voiceBubbleWidth = MAX(contentWidth - reactionLeadingInset - reactionTrailingInset, 0);
    }
    CGFloat quoteOffset = showsQuoteCard ? RCHQVoiceMessageQuoteContentOffset(self.model, contentWidth) : 0;
    CGFloat bodyTopSpacing = showsQuoteCard ? RCHQVoiceMessageQuoteBodyTopSpacing() : 0;
    CGFloat voiceRowHeight = showsQuoteCard ? RCHQVoiceMessageQuoteVoiceRowHeight() : voiceHeight;
    CGFloat contentHeight = showsQuoteCard ? quoteOffset + RCHQVoiceMessageQuoteBodyHeight() : voiceHeight + reactionVerticalInset * 2;
    self.messageContentView.contentSize = CGSizeMake(contentWidth, contentHeight);
    self.quoteDividerView.hidden = !showsQuoteCard;
    if (showsQuoteCard) {
        CGFloat dividerWidth = MAX(contentWidth - QUOTE_DIVIDER_HORIZONTAL_INSET * 2, 0);
        self.quoteDividerView.frame = CGRectMake(QUOTE_DIVIDER_HORIZONTAL_INSET,
                                                 quoteOffset + QUOTE_DIVIDER_TOP_SPACING,
                                                 dividerWidth,
                                                 QUOTE_DIVIDER_HEIGHT);
        [self.messageContentView bringSubviewToFront:self.quoteDividerView];
    } else {
        self.quoteDividerView.frame = CGRectZero;
    }
    [self updateQuoteDividerLayoutIfNeeded];
    CGFloat voiceRowX = showsQuoteCard ? QUOTE_VOICE_HORIZONTAL_INSET : reactionLeadingInset;
    CGFloat voiceRowY = quoteOffset + bodyTopSpacing + reactionVerticalInset;
    RCMessageDirection layoutDirection = RCVoiceMessageUsesThreadStyle(self.model)
        ? MessageDirection_RECEIVE : self.model.messageDirection;
    BOOL usesThreadReplyColors = [self isThreadReplyInConversation];
    UIColor *threadTextColor = (self.model.threadDetailStyle || usesThreadReplyColors)
        ? RCDynamicColor(@"thread_detail_text_color", @"0x020814", @"0xFFFFFFCC") : nil;
    self.playVoiceView.tintColor = usesThreadReplyColors ? threadTextColor : nil;
    if ([RCKitUtility isRTL]) {
        if (layoutDirection == MessageDirection_SEND) {
            self.playVoiceView.image = RCHQVoiceMessageVoiceImage(usesThreadReplyColors, MessageDirection_RECEIVE, 3);
            self.voiceDurationLabel.textColor = threadTextColor ?: RCDynamicColor(@"text_primary_color", @"0x111f2c", @"0xffffffcc");
            self.voiceDurationLabel.textAlignment = NSTextAlignmentLeft;
            self.playVoiceView.frame = CGRectMake(voiceRowX + 12, voiceRowY + (voiceHeight - Play_Voice_View_Width)/2, Play_Voice_View_Width, Play_Voice_View_Width);
            self.voiceDurationLabel.frame = CGRectMake(CGRectGetMaxX(self.playVoiceView.frame) + 8, voiceRowY, MAX(voiceRowX + voiceBubbleWidth - (CGRectGetMaxX(self.playVoiceView.frame) + 8), 0), voiceHeight);
        } else {
            self.voiceDurationLabel.textAlignment = NSTextAlignmentRight;
            self.playVoiceView.frame = CGRectMake(voiceRowX + voiceBubbleWidth - 12 - Play_Voice_View_Width, voiceRowY + (voiceHeight - Play_Voice_View_Width)/2, Play_Voice_View_Width, Play_Voice_View_Width);
            self.voiceDurationLabel.frame = CGRectMake(voiceRowX + 12, voiceRowY, MAX(CGRectGetMinX(self.playVoiceView.frame) - voiceRowX - 20, 0), voiceHeight);
            self.voiceDurationLabel.textColor = threadTextColor ?: RCDynamicColor(@"text_primary_color", @"0x111f2c", @"0x040A0F");
            self.playVoiceView.image = RCHQVoiceMessageVoiceImage(usesThreadReplyColors, MessageDirection_SEND, 3);
        }
    } else {
        
        if (layoutDirection == MessageDirection_SEND) {
            self.voiceDurationLabel.textAlignment = NSTextAlignmentRight;
            self.playVoiceView.frame = CGRectMake(voiceRowX + voiceBubbleWidth - 12 - Play_Voice_View_Width, voiceRowY + (voiceHeight - Play_Voice_View_Width)/2, Play_Voice_View_Width, Play_Voice_View_Width);
            self.voiceDurationLabel.frame = CGRectMake(voiceRowX + 12, voiceRowY, MAX(CGRectGetMinX(self.playVoiceView.frame) - voiceRowX - 20, 0), voiceHeight);
            self.voiceDurationLabel.textColor = threadTextColor ?: RCDynamicColor(@"text_primary_color", @"0x111f2c", @"0x040A0F");
            self.playVoiceView.image = RCHQVoiceMessageVoiceImage(usesThreadReplyColors, layoutDirection, 3);
        }else{
            self.playVoiceView.image = RCHQVoiceMessageVoiceImage(usesThreadReplyColors, layoutDirection, 3);
            self.voiceDurationLabel.textColor = threadTextColor ?: RCDynamicColor(@"text_primary_color", @"0x111f2c", @"0xffffffcc");
            self.voiceDurationLabel.textAlignment = NSTextAlignmentLeft;
            self.playVoiceView.frame = CGRectMake(voiceRowX + 12, voiceRowY + (voiceHeight - Play_Voice_View_Width)/2, Play_Voice_View_Width, Play_Voice_View_Width);
            self.voiceDurationLabel.frame = CGRectMake(CGRectGetMaxX(self.playVoiceView.frame) + 8, voiceRowY, MAX(voiceRowX + voiceBubbleWidth - (CGRectGetMaxX(self.playVoiceView.frame) + 8), 0), voiceHeight);
        }
    }
    [self updateReactionVoiceBubbleFrame:CGRectMake(voiceRowX, voiceRowY, voiceBubbleWidth, voiceRowHeight)];
    
    [self addVoiceUnreadTagView];
}

- (void)updateVoiceDownloadStatusView:(RCHQVoiceMessage *)voiceMessage{
    if (self.model.messageDirection == MessageDirection_SEND && self.model.sentStatus != SentStatus_SENT) {
        return;
    }
    if (voiceMessage.localPath.length <= 0) {
        RCMessage *msg = [self converetMsgModelToMsg:self.model];
        [[RCHQVoiceMsgDownloadManager defaultManager] pushVoiceMsgs:@[ msg ] priority:YES];
        if ([[RCCoreClient sharedCoreClient] getCurrentNetworkStatus] == RC_NotReachable) {
            [self indicatorHiding];
            [self showFailedStatusView];
        } else {
            [self indicatorAnimating];
        }
    } else {
        [self indicatorHiding];
        [self hideFailedStatusView];
    }
}

// todo cyenux
- (void)resetByExtensionModelEvents {
    [self stopPlayingVoice];
}

- (void)addVoiceUnreadTagView{
    RCHQVoiceMessage *voiceMessage = (RCHQVoiceMessage *)self.model.content;
    [self.voiceUnreadTagView removeFromSuperview];
    self.voiceUnreadTagView.image = nil;
    [self.voiceUnreadTagView setHidden:YES];
    CGSize size = self.messageContentView.contentSize;
    if (MessageDirection_RECEIVE == self.model.messageDirection) {
        if (NO == self.model.receivedStatusInfo.isListened) {
            // 红点应对齐语音条的垂直中心，而非整个 contentSize（含引用卡片区域）
            BOOL showsQuoteCard = [RCReferencedContentView shouldShowQuoteCardForMessageModel:self.model];
            CGFloat x = [self voiceUnreadTagXWithShowsQuoteCard:showsQuoteCard];
            CGFloat voiceBarCenterY = [self voiceUnreadTagCenterYWithShowsQuoteCard:showsQuoteCard contentWidth:size.width];
            self.voiceUnreadTagView = [[RCBaseImageView alloc] initWithFrame:CGRectMake(x, self.messageContentView.frame.origin.y + voiceBarCenterY - voice_Unread_View_Width / 2.0, voice_Unread_View_Width, voice_Unread_View_Width)];
            self.voiceUnreadTagView.accessibilityLabel = @"voiceUnreadTagView";
            if (voiceMessage.localPath.length > 0) {
                [self.voiceUnreadTagView setHidden:NO];
            } else {
                [self.voiceUnreadTagView setHidden:YES];
            }
            [self.baseContentView addSubview:self.voiceUnreadTagView];
            self.voiceUnreadTagView.image = RCDynamicImage(@"conversation_msg_cell_voice_unread_img",@"voice_unread");
        }
    }
}

- (void)removeUnreadTagView {
    if (self.voiceUnreadTagView) {
        self.voiceUnreadTagView.hidden = YES;
        [self.voiceUnreadTagView removeFromSuperview];
        self.voiceUnreadTagView = nil;
    }
    [self updateLayoutAfterUnreadTagRemovedIfNeeded];
}

- (void)updateLayoutAfterUnreadTagRemovedIfNeeded {
    BOOL showsQuoteCard = [RCReferencedContentView shouldShowQuoteCardForMessageModel:self.model];
    if ((!showsQuoteCard && ![self.model rc_hasVisibleReactions]) || !self.model.receivedStatusInfo.isListened) {
        return;
    }
    RCHQVoiceMessage *voiceMessage = (RCHQVoiceMessage *)self.model.content;
    [self updateSubViewsLayout:voiceMessage];
    [self setNeedsLayout];
}

- (BOOL)usesTopQuoteCardLayout {
    return YES;
}

- (BOOL)isThreadReplyInConversation {
    return !self.model.threadDetailStyle && self.model.parentId.length > 0;
}

- (void)updateReactionVoiceBubbleFrame:(CGRect)frame {
    BOOL showsQuoteCard = [RCReferencedContentView shouldShowQuoteCardForMessageModel:self.model];
    if (!showsQuoteCard && ![self.model rc_hasVisibleReactions]) {
        self.reactionVoiceBubbleView.hidden = YES;
        self.reactionVoiceBubbleView.frame = CGRectZero;
        return;
    }
    self.reactionVoiceBubbleView.hidden = NO;
    if (self.model.threadDetailStyle || [self isThreadReplyInConversation]) {
        self.reactionVoiceBubbleView.image = nil;
        self.reactionVoiceBubbleView.backgroundColor = RCVoiceMessageBubbleColor(self.model);
        self.reactionVoiceBubbleView.layer.cornerRadius = 10.0;
        self.reactionVoiceBubbleView.layer.masksToBounds = YES;
    } else {
        self.reactionVoiceBubbleView.backgroundColor = UIColor.clearColor;
        self.reactionVoiceBubbleView.layer.cornerRadius = 0;
        self.reactionVoiceBubbleView.layer.masksToBounds = NO;
        self.reactionVoiceBubbleView.image = [RCHQVoiceMessageCell reactionBubbleBackgroundImageForDirection:self.model.messageDirection];
    }
    self.reactionVoiceBubbleView.frame = frame;
}

- (CGFloat)voiceUnreadTagXWithShowsQuoteCard:(BOOL)showsQuoteCard {
    if (!self.reactionVoiceBubbleView.hidden && !CGRectIsEmpty(self.reactionVoiceBubbleView.frame)) {
        CGFloat contentMinX = CGRectGetMinX(self.messageContentView.frame);
        CGFloat bubbleMinX = contentMinX + CGRectGetMinX(self.reactionVoiceBubbleView.frame);
        CGFloat bubbleMaxX = contentMinX + CGRectGetMaxX(self.reactionVoiceBubbleView.frame);
        if ([RCKitUtility isRTL]) {
            return bubbleMinX - REACTION_VOICE_UNREAD_TAG_SPACING - voice_Unread_View_Width;
        }
        return bubbleMaxX + REACTION_VOICE_UNREAD_TAG_SPACING;
    }
    if ([RCKitUtility isRTL]) {
        return CGRectGetMinX(self.messageContentView.frame) - 8 - voice_Unread_View_Width;
    }
    return CGRectGetMaxX(self.messageContentView.frame) + 8;
}

- (CGFloat)voiceUnreadTagCenterYWithShowsQuoteCard:(BOOL)showsQuoteCard contentWidth:(CGFloat)contentWidth {
    if (!self.reactionVoiceBubbleView.hidden && !CGRectIsEmpty(self.reactionVoiceBubbleView.frame)) {
        return CGRectGetMidY(self.reactionVoiceBubbleView.frame);
    }
    if (showsQuoteCard) {
        CGFloat quoteOffset = RCHQVoiceMessageQuoteContentOffset(self.model, contentWidth);
        return quoteOffset + RCHQVoiceMessageQuoteBodyTopSpacing() + RCHQVoiceMessageQuoteVoiceRowHeight() / 2.0;
    }
    return self.messageContentView.contentSize.height - Voice_Height / 2.0;
}

#pragma mark - Overwrite
- (void)messageContentViewFrameDidChange {
    [super messageContentViewFrameDidChange];
    [self updateQuoteDividerLayoutIfNeeded];
    [self configureSTTContentViewIfNeed];
    if (MessageDirection_RECEIVE == self.model.messageDirection) {
        CGSize size = self.messageContentView.contentSize;
        if (MessageDirection_RECEIVE == self.model.messageDirection) {
            if (NO == self.model.receivedStatusInfo.isListened) {
                // 红点对齐语音条垂直中心
                BOOL showsQuoteCard = [RCReferencedContentView shouldShowQuoteCardForMessageModel:self.model];
                CGFloat x = [self voiceUnreadTagXWithShowsQuoteCard:showsQuoteCard];
                CGFloat voiceBarCenterY = [self voiceUnreadTagCenterYWithShowsQuoteCard:showsQuoteCard contentWidth:size.width];
                self.voiceUnreadTagView.frame = CGRectMake(x, self.messageContentView.frame.origin.y + voiceBarCenterY - voice_Unread_View_Width / 2.0, voice_Unread_View_Width, voice_Unread_View_Width);
            }
        }
    }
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

#pragma mark - STT
- (void)layoutSubviews {
    [super layoutSubviews];
    if (self.sttContentView) {
        [self.sttContentView bindCollectionView:self.hostCollectionView];
        [self.sttContentView layoutContentView];
    }
}

+ (CGFloat)sstInfoHeight:(RCMessageModel *)model {
    RCSTTContentViewModel *vm =  [model stt_sttViewModel];
    return [vm speedToTextContentHeight]+4;
}

- (void)configureSTTContentViewIfNeed {
    RCSTTContentViewModel *vm = [self.model stt_sttViewModel];
    if (vm) {
        if (!self.sttContentView) {
            self.sttContentView = [RCSTTContentView new];
            __weak __typeof(self)weakSelf = self;
            self.sttContentView.sttFinishedBlock = ^(){
                [weakSelf removeUnreadTagView];
            };
            [self.baseContentView addSubview:self.sttContentView];
        }
    }
    [self.sttContentView bindViewModel:vm
                             baseFrame:self.messageContentView.frame];
}

- (void)setDelegate:(id<RCMessageCellDelegate>)delegate {
    [super setDelegate:delegate];
    [self.sttContentView bindGestureDelegate:delegate];
}

#pragma mark - stop and disable timer during background mode.
- (void)resetActiveEventInBackgroundMode {
    [self stopPlayingVoice];
}

- (void)stopPlayingVoiceDataIfNeed:(NSNotification *)notification {
    long messageId = [notification.object longValue];
    if (notification.userInfo[@"owner"] == ((id)self.delegate ?: self) && messageId == self.model.messageId) {
        [self disableCurrentAnimationTimer];
        [self startDestruct];
    }
}

- (void)showFailedStatusView {
    // 无需对发送方的语音消息进行操作，发送方本地一定有音频文件
//    if (self.model.messageDirection == MessageDirection_RECEIVE) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.messageFailedStatusView) {
                self.statusContentView.hidden = NO;
                self.messageFailedStatusView.hidden = NO;
            }
        });
//    }
}

- (void)hideFailedStatusView {
    // 无需对发送方的语音消息进行操作，发送方本地一定有音频文件
//    if (self.model.messageDirection == MessageDirection_RECEIVE) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.messageFailedStatusView) {
                self.messageFailedStatusView.hidden = YES;
            }
        });
//    }
}

- (void)indicatorAnimating {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.messageActivityIndicatorView && MessageDirection_RECEIVE == self.model.messageDirection) {
            self.statusContentView.hidden = NO;
            self.messageActivityIndicatorView.hidden = NO;
            [self.messageActivityIndicatorView startAnimating];
        }
    });
}

- (void)indicatorHiding {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.messageActivityIndicatorView) {
            self.messageActivityIndicatorView.hidden = YES;
            [self.messageActivityIndicatorView stopAnimating];
        }
    });
}

- (void)enableCurrentAnimationTimer {
    self.animationTimer = [NSTimer scheduledTimerWithTimeInterval:0.5
                                                           target:self
                                                         selector:@selector(scheduleAnimationOperation)
                                                         userInfo:nil
                                                          repeats:YES];
    [[NSRunLoop currentRunLoop] addTimer:self.animationTimer forMode:NSRunLoopCommonModes];
    [self.animationTimer fire];

}


/**
 *  Implement the animation operation
 */
- (void)scheduleAnimationOperation {
    DebugLog(@"%s", __FUNCTION__);

    self.animationIndex++;
    UIImage *image = RCHQVoiceMessageVoiceImage([self isThreadReplyInConversation],
                                                RCHQVoiceMessageImageDirection(self.model), self.animationIndex % 4);
    self.playVoiceView.image = image;
}

- (void)disableCurrentAnimationTimer {
    if (self.animationTimer && [self.animationTimer isValid]) {
        [self.animationTimer invalidate];
        self.animationTimer = nil;
        self.animationIndex = 0;
    }
    self.playVoiceView.image = RCHQVoiceMessageVoiceImage([self isThreadReplyInConversation],
                                                         RCHQVoiceMessageImageDirection(self.model), 3);
}

#pragma mark - Getter

- (RCVoicePlayer *)voicePlayer{
    if (!_voicePlayer) {
        _voicePlayer = [RCVoicePlayer defaultPlayer];
    }
    return _voicePlayer;
}

- (RCBaseImageView *)playVoiceView{
    if (!_playVoiceView) {
        _playVoiceView = [[RCBaseImageView alloc] initWithFrame:CGRectZero];
    }
    return _playVoiceView;
}

- (RCBaseImageView *)reactionVoiceBubbleView {
    if (!_reactionVoiceBubbleView) {
        _reactionVoiceBubbleView = [[RCBaseImageView alloc] initWithFrame:CGRectZero];
        _reactionVoiceBubbleView.hidden = YES;
    }
    return _reactionVoiceBubbleView;
}

- (UILabel *)voiceDurationLabel{
    if (!_voiceDurationLabel) {
        _voiceDurationLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _voiceDurationLabel.textAlignment = NSTextAlignmentLeft;
        _voiceDurationLabel.font = [[RCKitConfig defaultConfig].font fontOfGuideLevel];
    }
    return _voiceDurationLabel;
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
