//
//  RCMessageCell.m
//  RongIMKit
//
//  Created by xugang on 15/1/28.
//  Copyright (c) 2015年 RongCloud. All rights reserved.
//

#import "RCMessageCell.h"
#import "RCMessageCell+Edit.h"
#import "RCKitCommonDefine.h"
#import "RCKitUtility.h"
#import "RCUserInfoCacheManager.h"
#import "RCloudImageView.h"
#import "RCAlertView.h"
#import "RCKitConfig.h"
#import "RCMessageCellTool.h"
#import "RCResendManager.h"
#import "RCCoreClient+Destructing.h"
#import "RCReferencedContentView.h"
#import <RongPublicService/RongPublicService.h>
#import "RCIM.h"
#import "RCMessageModel+StreamCellVM.h"
#import "RCMessageModel+RRS.h"
#import "RCMessageModel+MessageReaction.h"
#import "RCRRSUtil.h"
#import "RCMessageReactionView.h"
#import "RCMessageReactionItemView.h"
#import "RCThreadReplyCountView.h"
#import "RCThreadMessageManager.h"

// 头像
#define PortraitImageViewTop 0
// 气泡
#define ContentViewBottom 14
#define DefaultMessageContentViewWidth 200
#define StatusContentViewWidth 100
#define DestructBtnWidth 20
#define StatusViewAndContentViewSpace 8
#define QuoteCardHorizontalInset 12
static CGFloat const RCReadReceiptV5ViewSize = 16.0;
static CGFloat const RCReadReceiptV5MinVisibleProgress = 0.10;

NSString *const KNotificationMessageBaseCellUpdateCanReceiptStatus =
    @"KNotificationMessageBaseCellUpdateCanReceiptStatus";
@interface RCMessageCell() <RCReferencedContentViewDelegate, RCMessageReactionViewInternalDelegate, UIGestureRecognizerDelegate> {
    BOOL _showPortrait;
}
@property (nonatomic, assign) BOOL showBubbleBackgroundView;
//当前 cell 正在展示的用户信息，消息携带用户信息且频发发送，会导致 cell 频发刷新
//cell 复用的时候，检测如果是即将刷新的是同一个用户信息，那么就跳过刷新
//IMSDK-2705
@property (nonatomic, strong) RCUserInfo *currentDisplayedUserInfo;

@property (nonatomic, weak, readwrite) UICollectionView *hostCollectionView;

/// 消息编辑状态
@property (nonatomic, assign) RCMessageModifyStatus editStatus;
@property (nonatomic, assign) CGSize quoteCardBaseContentSize;
@property (nonatomic, assign) BOOL quoteCardLayoutApplied;
@property (nonatomic, assign) CGSize messageReactionBaseContentSize;
@property (nonatomic, assign) BOOL adjustingMessageReactionContentLayout;
@property (nonatomic, strong) UILabel *threadTimestampLabel;
@property (nonatomic, strong) UIView *threadSeparatorView;

- (BOOL)updateMessageReactionViewLayout;
- (void)updateThreadDetailChromeLayout;
- (CGFloat)threadContentInsetX;
- (CGFloat)threadBubbleInsetX;
- (BOOL)isThreadParentModel;
- (CGSize)portraitSizeForCurrentLayout;
- (CGFloat)portraitTopForCurrentLayout;
- (CGFloat)portraitEdgeInsetForCurrentLayout;
- (void)updatePortraitVerticalAlignmentIfNeeded;
- (CGFloat)threadNicknameTopForCurrentLayout;
- (CGFloat)threadMessageContentTopForCurrentLayout;
- (void)resetThreadPresentationState;

@end
@implementation RCMessageCell

#pragma mark - Life Cycle

- (instancetype)initWithCoder:(NSCoder *)aDecoder {
    self = [super initWithCoder:aDecoder];
    if (self) {
        [self rcinit];
    }
    return self;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        [self rcinit];
    }
    return self;
}

- (void)rcinit{
    _showPortrait = YES;
    [self setupMessageCellView];
    [self registerMessageCellNotification];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)setShowPortrait:(BOOL)showPortrait {
    if (showPortrait != _showPortrait) {
        _showPortrait = showPortrait;
        [self relayoutViewBy:_showPortrait];
    }
    self.portraitImageView.hidden = !_showPortrait;
}

- (BOOL)showPortrait {
    return _showPortrait;
}
#pragma mark - Super Methods

- (void)setDataModel:(RCMessageModel *)model {
    [self resetThreadPresentationState];
    [super setDataModel:model];
    [self resetQuoteCardLayoutState];
    self.messageReactionBaseContentSize = CGSizeZero;
    self.adjustingMessageReactionContentLayout = NO;
    [self p_showBubbleBackgroundView];
    self.messageFailedStatusView.hidden = YES;
    [self p_setReadStatus];
    self.currentDisplayedUserInfo = nil;
    [self p_setUserInfo];
    [self setCellAutoLayout];
    [self updateThreadReplyCountLayout];
    [self updateThreadDetailChromeLayout];
    [self messageDestructing];
    [self edit_showEditStatusIfNeeded];
    [self updateReadReceiptViewV5];
    [self.messageReactionView updateWithMessageModel:model];
    // 相同尺寸的 cell 重新配置后也需恢复引用卡片，不能依赖尺寸变化触发布局。
    [self setNeedsLayout];
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [self resetThreadPresentationState];
    self.currentDisplayedUserInfo = nil;
    self.model = nil;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    BOOL reactionChangedContentFrame = [self updateMessageReactionViewLayout];
    if (!reactionChangedContentFrame) {
        [self messageContentViewFrameDidChange];
    }
    [self updatePortraitVerticalAlignmentIfNeeded];
}

- (UICollectionView *)hostCollectionView {
    if (!_hostCollectionView) {
        _hostCollectionView = [self parentCollectionView];
    }
    return _hostCollectionView;
}
- (UICollectionView *)parentCollectionView {
    UIView *view = self.superview;
    while (view) {
        if ([view isKindOfClass:[UICollectionView class]]) {
            return (UICollectionView *)view;
        }
        view = view.superview;
    }
    return nil;
}
#pragma mark - Public Methods

- (void)updateStatusContentView:(RCMessageModel *)model {
    dispatch_async(dispatch_get_main_queue(), ^{
        self.messageActivityIndicatorView.hidden = YES;
        if (model.messageDirection == MessageDirection_RECEIVE) {
            return;
        }
        switch (model.sentStatus) {
            case SentStatus_SENDING:
                [self updateStatusContentViewForSending:model];
                break;
            case SentStatus_FAILED:
                [self updateStatusContentViewForFailed:model];
                break;
            case SentStatus_CANCELED:
                [self updateStatusContentViewForCanceled:model];
                break;
            case SentStatus_SENT:
                [self updateStatusContentViewForSent:model];
                break;
            case SentStatus_READ:
                [self updateStatusContentViewForRead:model];
                break;
            default:
                break;
        }
    });
}

- (void)updateStatusContentViewForSending:(RCMessageModel *)model {
    self.messageFailedStatusView.hidden = YES;
    if (self.messageActivityIndicatorView) {
        self.messageActivityIndicatorView.hidden = NO;
        if (self.messageActivityIndicatorView.isAnimating == NO) {
            [self.messageActivityIndicatorView startAnimating];
        }
    }
}

- (void)updateStatusContentViewForFailed:(RCMessageModel *)model {
    self.receiptView.hidden = YES;
    self.receiptStatusLabel.hidden = YES;
    self.messageFailedStatusView.hidden = YES;
    if ([[RCResendManager sharedManager] needResend:model.messageId]) {
        if (self.messageActivityIndicatorView) {
            self.messageActivityIndicatorView.hidden = NO;
            if (self.messageActivityIndicatorView.isAnimating == NO) {
                [self.messageActivityIndicatorView startAnimating];
            }
        }
    } else {
        self.messageFailedStatusView.hidden = NO;
        if (self.messageActivityIndicatorView) {
            self.messageActivityIndicatorView.hidden = YES;
            if (self.messageActivityIndicatorView.isAnimating == YES) {
                [self.messageActivityIndicatorView stopAnimating];
            }
        }
    }
}

- (void)updateStatusContentViewForCanceled:(RCMessageModel *)model {
    self.messageFailedStatusView.hidden = YES;
    if (self.messageActivityIndicatorView) {
        self.messageActivityIndicatorView.hidden = YES;
        if (self.messageActivityIndicatorView.isAnimating == YES) {
            [self.messageActivityIndicatorView stopAnimating];
        }
    }
}

- (void)updateStatusContentViewForSent:(RCMessageModel *)model {
    self.messageFailedStatusView.hidden = YES;
    if (self.messageActivityIndicatorView) {
        self.messageActivityIndicatorView.hidden = YES;
        if (self.messageActivityIndicatorView.isAnimating == YES) {
            [self.messageActivityIndicatorView stopAnimating];
        }
    }
    // 已读 v5 处理逻辑
    if ([RCRRSUtil isSupportReadReceiptV5]) {
        [self updateReadReceiptViewV5];
    } else if (model.isCanSendReadReceipt) {
        self.receiptView.hidden = NO;
        self.receiptView.userInteractionEnabled = YES;
        self.receiptStatusLabel.hidden = YES;
    } else {
        self.receiptView.hidden = YES;
        self.receiptStatusLabel.hidden = NO;
    }
}

- (void)updateStatusContentViewForRead:(RCMessageModel *)model {
    if ([RCRRSUtil isSupportReadReceiptV5]) {
        return;
    }
    BOOL isDisplayReadStatus = self.isDisplayReadStatus;
    BOOL isReadStatusType = model.conversationType == ConversationType_PRIVATE ||
    model.conversationType == ConversationType_Encrypted;
    if (!isDisplayReadStatus || !isReadStatusType) {
        return;
    }
    if (model.messageUId.length > 0) {
        self.receiptStatusLabel.hidden = YES;
        self.receiptStatusLabel.userInteractionEnabled = NO;
        self.receiptView.hidden = NO;
    }
    self.messageFailedStatusView.hidden = YES;
    if (self.messageActivityIndicatorView) {
        self.messageActivityIndicatorView.hidden = YES;
        if (self.messageActivityIndicatorView.isAnimating == YES) {
            [self.messageActivityIndicatorView stopAnimating];
        }
    }
}

- (void)updateReadReceiptViewV5 {
    if (![self.model rrs_shouldFetchReadReceiptV5]) {
        return;
    }
    
    RCReadReceiptInfoV5 *readReceiptInfoV5 = self.model.readReceiptInfoV5;
    NSInteger readCount = readReceiptInfoV5.readCount;
    NSInteger unreadCount = readReceiptInfoV5.unreadCount;
    NSInteger totalCount = readReceiptInfoV5.totalCount > 0 ? readReceiptInfoV5.totalCount : readCount + unreadCount;
    
    if (readCount == 0) {
        self.receiptView.hidden = NO;
        self.receiptProgressView.hidden = YES;
        self.receiptView.userInteractionEnabled = YES;
        
        // 未读状态，显示未读图标
        UIImage *image = RCDynamicImage(@"conversation_msg_rrs_v5_unread_gray_img", @"msg_rrs_v5_unread_gray");
        [self.receiptView setImage:image forState:UIControlStateNormal];
    } else if (totalCount > 0 && readCount >= totalCount) {
        // 100% 全部已读，显示已读图标
        self.receiptView.hidden = NO;
        self.receiptProgressView.hidden = YES;
        self.receiptView.userInteractionEnabled = YES;
        
        UIImage *image = RCDynamicImage(@"conversation_msg_rrs_v5_read_img", @"msg_rrs_v5_read");
        [self.receiptView setImage:image forState:UIControlStateNormal];
    } else {
        // 部分已读，显示进度视图
        self.receiptView.hidden = YES;
        self.receiptProgressView.hidden = NO;
        CGFloat progress = totalCount > 0 ? MIN(1.0, (CGFloat)readCount / (CGFloat)totalCount) : 0;
        if (readCount > 0 && progress < RCReadReceiptV5MinVisibleProgress) {
            progress = RCReadReceiptV5MinVisibleProgress;
        }
        self.receiptProgressView.progress = progress;
    }
}

- (void)showBubbleBackgroundView:(BOOL)show{
    self.showBubbleBackgroundView = show;
    self.bubbleBackgroundView.userInteractionEnabled = show;
    if (show){
        [self.messageContentView sendSubviewToBack:self.bubbleBackgroundView];
    }else{
        self.bubbleBackgroundView = nil;
    }
}

#pragma mark - Private Methods

- (void)setupMessageCellView {
    self.allowsSelection = YES;
    self.delegate = nil;

    [self.baseContentView addSubview:self.portraitImageView];
    [self.baseContentView addSubview:self.nicknameLabel];
    [self.baseContentView addSubview:self.messageContentView];
    [self.baseContentView addSubview:self.threadReplyCountView];
    [self.baseContentView addSubview:self.threadTimestampLabel];
    [self.baseContentView addSubview:self.threadSeparatorView];
    [self.baseContentView addSubview:self.statusContentView];
    [self.messageContentView addSubview:self.quoteCardView];
    
    [self.messageContentView addSubview:self.destructView];
    [self.messageContentView addSubview:self.messageReactionView];
    
    [self.destructView addSubview:self.destructBtn];
    
    [self.statusContentView addSubview:self.messageFailedStatusView];
    [self.statusContentView addSubview:self.messageActivityIndicatorView];
    self.messageActivityIndicatorView.hidden = YES;
    [self.statusContentView addSubview:self.receiptStatusLabel];
    [self.statusContentView addSubview:self.receiptView];
    [self.statusContentView addSubview:self.receiptProgressView];
    
    [self.baseContentView addSubview:self.editStatusContentView];
    [self.editStatusContentView addSubview:self.editStatusLabel];
    [self.editStatusContentView addSubview:self.editRetryButton];
    [self.editStatusContentView addSubview:self.editCircularLoadingView];
    
    [self setPortraitStyle:RCKitConfigCenter.ui.globalMessageAvatarStyle];
}

- (void)registerMessageCellNotification{
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onUserInfoUpdate:)
                                                 name:RCKitDispatchUserInfoUpdateNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onGroupUserInfoUpdate:)
                                                 name:RCKitDispatchGroupUserInfoUpdateNotification
                                               object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onReceiptStatusUpdate:)
                                                 name:KNotificationMessageBaseCellUpdateCanReceiptStatus
                                               object:nil];
    
    [self registerFrameUpdateLayoutIfNeed];
    [self registerSizeUpdateLayoutIfNeed];
    
}

- (void)registerFrameUpdateLayoutIfNeed{
    __weak typeof(self) weakSelf = self;
    [self.messageContentView registerFrameChangedEvent:^(CGRect frame) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (strongSelf.model) {
            RCMessageDirection layoutDirection = strongSelf.model.threadDetailStyle ? MessageDirection_RECEIVE : strongSelf.model.messageDirection;
            BOOL showsOwnThreadReceipt = strongSelf.model.threadDetailStyle &&
                strongSelf.model.messageDirection == MessageDirection_SEND;
            strongSelf.receiptStatusLabel.textAlignment = showsOwnThreadReceipt
                ? ([RCKitUtility isRTL] ? NSTextAlignmentRight : NSTextAlignmentLeft)
                : ([RCKitUtility isRTL] ? NSTextAlignmentLeft : NSTextAlignmentRight);
            if ([RCKitUtility isRTL]) {
                if (layoutDirection == MessageDirection_SEND) {
                    CGRect statusFrame = CGRectMake(CGRectGetMaxX(frame)+StatusViewAndContentViewSpace, frame.origin.y, StatusContentViewWidth, frame.size.height);
                    strongSelf.statusContentView.frame = statusFrame;
                    strongSelf.receiptStatusLabel.frame = CGRectMake(0 , statusFrame.size.height - 12,statusFrame.size.width, 12);
                    
                    [strongSelf setupReceiptViewFrame:statusFrame];
                    
                    strongSelf.messageFailedStatusView.frame = CGRectMake(0, (statusFrame.size.height-16)/2, 16, 16);
                } else {
                    CGRect statusFrame = CGRectMake(frame.origin.x - StatusContentViewWidth-StatusViewAndContentViewSpace, frame.origin.y, StatusContentViewWidth, frame.size.height);
                    strongSelf.statusContentView.frame = statusFrame;
                    if (showsOwnThreadReceipt) {
                        strongSelf.receiptStatusLabel.frame = CGRectMake(0, statusFrame.size.height - 12,
                                                                         statusFrame.size.width, 12);
                        [strongSelf setupReceiptViewFrame:statusFrame];
                    }
                    strongSelf.messageFailedStatusView.frame = CGRectMake(statusFrame.size.width-16, (statusFrame.size.height-16)/2, 16, 16);
                }
                strongSelf.messageActivityIndicatorView.frame = strongSelf.messageFailedStatusView.frame;
            } else {
                if (layoutDirection == MessageDirection_SEND) {
                    CGRect statusFrame = CGRectMake(frame.origin.x - StatusContentViewWidth-StatusViewAndContentViewSpace, frame.origin.y, StatusContentViewWidth, frame.size.height);
                    strongSelf.statusContentView.frame = statusFrame;
                    strongSelf.receiptStatusLabel.frame = CGRectMake(0 , statusFrame.size.height - 12,statusFrame.size.width, 12);
                    
                    [strongSelf setupReceiptViewFrame:statusFrame];
                    
                    strongSelf.messageFailedStatusView.frame = CGRectMake(statusFrame.size.width-16, (statusFrame.size.height-16)/2, 16, 16);
                    strongSelf.messageActivityIndicatorView.frame = strongSelf.messageFailedStatusView.frame;
                } else {
                    CGRect statusFrame = CGRectMake(CGRectGetMaxX(frame)+StatusViewAndContentViewSpace, frame.origin.y, StatusContentViewWidth, frame.size.height);
                    strongSelf.statusContentView.frame = statusFrame;
                    if (showsOwnThreadReceipt) {
                        strongSelf.receiptStatusLabel.frame = CGRectMake(0, statusFrame.size.height - 12,
                                                                         statusFrame.size.width, 12);
                        [strongSelf setupReceiptViewFrame:statusFrame];
                    }
                    strongSelf.messageFailedStatusView.frame = CGRectMake(0, (statusFrame.size.height-16)/2, 16, 16);
                    strongSelf.messageActivityIndicatorView.frame = strongSelf.messageFailedStatusView.frame;
                }
            }
            
            if (strongSelf.showBubbleBackgroundView) {
                strongSelf.bubbleBackgroundView.frame = strongSelf.messageContentView.bounds;
            }
            [strongSelf updateMessageReactionViewLayout];
        }
    }];
}

- (void)registerSizeUpdateLayoutIfNeed{
    __weak typeof(self) weakSelf = self;
    [self.messageContentView registerSizeChangedEvent:^(CGSize size) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (strongSelf.model && !strongSelf.adjustingMessageReactionContentLayout){
            strongSelf.messageReactionBaseContentSize = size;
            CGRect rect = CGRectMake(0, 0, size.width, size.height);
            CGFloat protraitWidth = [strongSelf portraitSizeForCurrentLayout].width;
            CGFloat portraitTop = [strongSelf portraitTopForCurrentLayout];
            CGFloat portraitEdge = [strongSelf portraitEdgeInsetForCurrentLayout];
            RCMessageDirection layoutDirection = strongSelf.model.threadDetailStyle ? MessageDirection_RECEIVE : strongSelf.model.messageDirection;

            if ([RCKitUtility isRTL]) {
                if(layoutDirection == MessageDirection_RECEIVE) {
                    if (strongSelf.showPortrait) {
                        CGFloat trailingInset = strongSelf.model.threadDetailStyle
                            ? [strongSelf threadBubbleInsetX]
                            : HeadAndContentSpacing + protraitWidth + portraitEdge;
                        rect.origin.x = strongSelf.baseContentView.bounds.size.width - (size.width + trailingInset);
                    } else {
                        rect.origin.x = strongSelf.baseContentView.bounds.size.width - (size.width + portraitEdge);
                    }
                    rect.origin.y = portraitTop;
                    if (strongSelf.model.isDisplayNickname) {
                        rect.origin.y = [strongSelf threadMessageContentTopForCurrentLayout];
                    }
                } else {
                    if (strongSelf.showPortrait) {
                        rect.origin.x = portraitEdge + protraitWidth + HeadAndContentSpacing;
                    } else {
                        rect.origin.x = portraitEdge;
                    }
                    rect.origin.y = portraitTop;
                }
            } else {
                if(layoutDirection == MessageDirection_RECEIVE) {
                    if (strongSelf.showPortrait) {
                        rect.origin.x = strongSelf.model.threadDetailStyle
                            ? [strongSelf threadBubbleInsetX]
                            : portraitEdge + protraitWidth + HeadAndContentSpacing;
                    } else {
                        rect.origin.x = portraitEdge;
                    }
                    CGFloat messageContentViewY = portraitTop;
                    if (strongSelf.model.isDisplayNickname) {
                        messageContentViewY = [strongSelf threadMessageContentTopForCurrentLayout];
                    }
                    rect.origin.y = messageContentViewY;
                } else {
                    if (strongSelf.showPortrait) {
                        rect.origin.x = strongSelf.baseContentView.bounds.size.width - (size.width + HeadAndContentSpacing + protraitWidth + portraitEdge);
                    } else {
                        rect.origin.x = strongSelf.baseContentView.bounds.size.width - (size.width + portraitEdge);
                    }
                    
                    rect.origin.y = portraitTop;
                }
            }
            strongSelf.messageContentView.frame = rect;
            [strongSelf setDestructViewLayout];
            [strongSelf updatePortraitVerticalAlignmentIfNeeded];
        }
    }];
}

- (void)setupReceiptViewFrame:(CGRect)statusFrame {
    // 判断是否为私聊或加密会话
    BOOL isPrivateOrEncrypted = (self.model.conversationType == ConversationType_PRIVATE || 
                                  self.model.conversationType == ConversationType_Encrypted);
    
    // 根据会话类型确定尺寸和图片
    CGFloat size = isPrivateOrEncrypted ? 16 : 14;
    UIImage *receiptImage = isPrivateOrEncrypted ? 
        RCDynamicImage(@"conversation_msg_cell_msg_read_img", @"message_read_status") :
        RCDynamicImage(@"conversation_msg_cell_receipt_img", @"receipt");

    if ([RCRRSUtil isSupportReadReceiptV5]) {
        size = RCReadReceiptV5ViewSize;
    }
    // 计算位置
    CGFloat y = statusFrame.size.height - size;
    BOOL isOwnThreadMessage = self.model.threadDetailStyle && self.model.messageDirection == MessageDirection_SEND;
    CGFloat x = isOwnThreadMessage ? ([RCKitUtility isRTL] ? StatusContentViewWidth - size : 0)
                                  : ([RCKitUtility isRTL] ? 0 : StatusContentViewWidth - size);
    
    // 设置 frame 和图片
    self.receiptView.frame = CGRectMake(x, y, size, size);
    
    if ([RCRRSUtil isSupportReadReceiptV5]) {
        // 已读回执 V5 需要设置已读进度视图的 frame
        self.receiptProgressView.frame = CGRectMake(x, y, size, size);
    } else {
        [self.receiptView setImage:receiptImage forState:UIControlStateNormal];
    }
}

- (void)messageContentViewFrameDidChange {
    [self updateQuoteCardLayout];
    [self updateThreadReplyCountLayout];
    [self updateThreadDetailChromeLayout];
}

- (void)updateThreadDetailChromeLayout {
    BOOL isThreadDetail = self.model.threadDetailStyle;
    self.threadTimestampLabel.hidden = !isThreadDetail;
    self.threadSeparatorView.hidden = !isThreadDetail || [self isThreadParentModel];
    self.messageContentView.transform = CGAffineTransformIdentity;
    if (!isThreadDetail) {
        self.threadTimestampLabel.frame = CGRectZero;
        self.threadSeparatorView.frame = CGRectZero;
        return;
    }

    self.threadTimestampLabel.text = [RCKitUtility convertMessageTime:self.model.sentTime / 1000];
    UIFont *font = [[RCKitConfig defaultConfig].font fontOfAnnotationLevel];
    self.threadTimestampLabel.font = font;
    CGSize timeSize = [RCKitUtility getTextDrawingSize:self.threadTimestampLabel.text
                                                  font:font
                                       constrainedSize:CGSizeMake(CGFLOAT_MAX, NameHeight)];
    CGFloat timestampWidth = ceil(timeSize.width);
    CGFloat viewWidth = CGRectGetWidth(self.baseContentView.bounds);
    CGFloat edgeInset = RCThreadDetailPortraitViewEdgeSpace;
    CGFloat nameSpacing = 8.0;
    CGFloat contentInset = [self threadContentInsetX];
    CGFloat nicknameTop = [self threadNicknameTopForCurrentLayout];
    CGRect nicknameFrame = self.nicknameLabel.frame;

    if ([RCKitUtility isRTL]) {
        self.threadTimestampLabel.textAlignment = NSTextAlignmentLeft;
        self.threadTimestampLabel.frame = CGRectMake(edgeInset, nicknameTop, timestampWidth, NameHeight);
        CGFloat nameX = CGRectGetMaxX(self.threadTimestampLabel.frame) + nameSpacing;
        nicknameFrame = CGRectMake(nameX, nicknameTop, MAX(viewWidth - contentInset - nameX, 0), NameHeight);
        self.nicknameLabel.textAlignment = NSTextAlignmentRight;
    } else {
        self.threadTimestampLabel.textAlignment = NSTextAlignmentRight;
        self.threadTimestampLabel.frame =
            CGRectMake(MAX(viewWidth - edgeInset - timestampWidth, contentInset), nicknameTop, timestampWidth,
                       NameHeight);
        CGFloat nameX = contentInset;
        CGFloat nameWidth = MAX(CGRectGetMinX(self.threadTimestampLabel.frame) - nameX - nameSpacing, 0);
        nicknameFrame = CGRectMake(nameX, nicknameTop, nameWidth, NameHeight);
        self.nicknameLabel.textAlignment = NSTextAlignmentLeft;
    }
    self.nicknameLabel.frame = nicknameFrame;

    CGFloat hairline = 1.0 / MAX(UIScreen.mainScreen.scale, 1.0);
    CGFloat separatorWidth = MAX(viewWidth - edgeInset * 2, 0);
    self.threadSeparatorView.frame =
        CGRectMake(edgeInset, MAX(CGRectGetHeight(self.bounds) - hairline, 0), separatorWidth, hairline);
    [self.baseContentView bringSubviewToFront:self.threadSeparatorView];
}

- (CGFloat)threadContentInsetX {
    if (self.model.threadDetailStyle) {
        return [self portraitEdgeInsetForCurrentLayout] + [self portraitSizeForCurrentLayout].width + 6.0;
    }
    CGFloat edgeInset = [self portraitEdgeInsetForCurrentLayout];
    CGSize portraitSize = [self portraitSizeForCurrentLayout];
    return self.showPortrait ? edgeInset + portraitSize.width + HeadAndContentSpacing : edgeInset;
}

- (BOOL)isThreadParentModel {
    return self.model.threadParentStyle;
}

- (CGFloat)threadBubbleInsetX {
    if (self.model.threadDetailStyle) {
        // Figma 中父消息与回复内容起点分别为 54pt、73pt，头像与正文间距统一为 6pt。
        return [self threadContentInsetX];
    }
    CGFloat edgeInset = [self portraitEdgeInsetForCurrentLayout];
    CGSize portraitSize = [self portraitSizeForCurrentLayout];
    return self.showPortrait ? edgeInset + portraitSize.width + HeadAndContentSpacing : edgeInset;
}

- (CGSize)portraitSizeForCurrentLayout {
    if (self.model.threadDetailStyle) {
        return CGSizeMake(RCThreadDetailPortraitViewSize, RCThreadDetailPortraitViewSize);
    }
    return RCKitConfigCenter.ui.globalMessagePortraitSize;
}

- (void)updatePortraitVerticalAlignmentIfNeeded {
    if (!self.model || self.model.threadDetailStyle || !self.showPortrait || self.model.isDisplayNickname) {
        return;
    }
    CGFloat contentHeight = CGRectGetHeight(self.messageContentView.frame);
    CGSize portraitSize = [self portraitSizeForCurrentLayout];
    if (contentHeight <= portraitSize.height) {
        return;
    }
    CGFloat centeredTop = CGRectGetMinY(self.messageContentView.frame) +
                          (contentHeight - portraitSize.height) / 2.0;
    CGRect portraitFrame = self.portraitImageView.frame;
    portraitFrame.origin.y = MAX(centeredTop, PortraitImageViewTop);
    self.portraitImageView.frame = portraitFrame;
}

- (CGFloat)portraitTopForCurrentLayout {
    if (self.model.threadDetailStyle) {
        return [self isThreadParentModel] ? RCThreadDetailParentPortraitViewTop : RCThreadDetailPortraitViewTop;
    }
    return PortraitImageViewTop;
}

- (CGFloat)portraitEdgeInsetForCurrentLayout {
    if (self.model.threadDetailStyle) {
        return [self isThreadParentModel] ? RCThreadDetailPortraitViewEdgeSpace
                                          : RCThreadDetailReplyPortraitViewEdgeSpace;
    }
    return PortraitViewEdgeSpace;
}

- (CGFloat)threadNicknameTopForCurrentLayout {
    return [self isThreadParentModel] ? RCThreadDetailParentNameTop : [self portraitTopForCurrentLayout] + 7.0;
}

- (CGFloat)threadMessageContentTopForCurrentLayout {
    if ([self isThreadParentModel]) {
        return RCThreadDetailParentContentTop;
    }
    return [self threadNicknameTopForCurrentLayout] + NameHeight + 4.0;
}

- (void)updateThreadReplyCountLayout {
    if (!self.model) {
        self.threadReplyCountView.hidden = YES;
        self.threadReplyCountView.frame = CGRectZero;
        return;
    }
    BOOL shouldShow = [RCThreadMessageManager shouldShowThreadReplyCountForModel:self.model];
    self.threadReplyCountView.hidden = !shouldShow;
    if (!shouldShow) {
        self.threadReplyCountView.frame = CGRectZero;
        return;
    }
    self.threadReplyCountView.replyCount = self.model.threadReplyCount;
    CGRect contentFrame = self.messageContentView.frame;
    CGSize countSize = [RCThreadReplyCountView preferredSizeForReplyCount:self.model.threadReplyCount];
    CGFloat width = countSize.width;
    CGFloat height = countSize.height;
    BOOL alignsRight = !self.model.threadDetailStyle && self.model.messageDirection == MessageDirection_SEND;
    if ([RCKitUtility isRTL]) {
        alignsRight = !alignsRight;
    }
    CGFloat x = alignsRight
        ? CGRectGetMaxX(contentFrame) - width
        : (self.nicknameLabel.hidden ? CGRectGetMinX(contentFrame)
                                      : CGRectGetMinX(self.nicknameLabel.frame));
    x = MAX(0, MIN(x, CGRectGetWidth(self.baseContentView.bounds) - width));
    self.threadReplyCountView.alignsRight = alignsRight;
    self.threadReplyCountView.frame = CGRectMake(x, CGRectGetMaxY(contentFrame) + 2.0, width, height);
}

- (BOOL)updateMessageReactionViewLayout {
    if (!RCKitConfigCenter.message.enableMessageReaction || self.messageReactionView.hidden) {
        self.messageReactionView.frame = CGRectZero;
        return NO;
    }
    CGSize baseContentSize = CGSizeEqualToSize(self.messageReactionBaseContentSize, CGSizeZero) ? self.messageContentView.bounds.size : self.messageReactionBaseContentSize;
    if (baseContentSize.width <= 0 || baseContentSize.height <= 0) {
        self.messageReactionView.frame = CGRectZero;
        return NO;
    }
    CGFloat containerWidth = self.hostCollectionView ? CGRectGetWidth(self.hostCollectionView.bounds) : CGRectGetWidth(self.bounds);
    CGFloat maxWidth = MIN([RCMessageCellTool getMessageContentViewMaxWidthWithContainerWidth:containerWidth], containerWidth - 80);
    CGSize reactionSize = [RCMessageReactionView sizeForMessageModel:self.model maxWidth:maxWidth];
    if (reactionSize.height <= 0) {
        self.messageReactionView.frame = CGRectZero;
        return NO;
    }
    CGSize contentSize = CGSizeMake(MAX(baseContentSize.width, reactionSize.width), baseContentSize.height + reactionSize.height);
    CGRect contentFrame = self.messageContentView.frame;
    BOOL didChangeContentFrame = NO;
    if (!self.adjustingMessageReactionContentLayout &&
        (fabs(contentFrame.size.width - contentSize.width) > 0.5 || fabs(contentFrame.size.height - contentSize.height) > 0.5)) {
        if ([self shouldAlignMessageContentViewRight]) {
            contentFrame.origin.x = CGRectGetMaxX(contentFrame) - contentSize.width;
        }
        contentFrame.size = contentSize;
        self.adjustingMessageReactionContentLayout = YES;
        self.messageContentView.frame = contentFrame;
        [self messageContentViewFrameDidChange];
        self.adjustingMessageReactionContentLayout = NO;
        didChangeContentFrame = YES;
    }
    self.messageReactionView.frame = CGRectMake(0, baseContentSize.height, contentSize.width, reactionSize.height);
    return didChangeContentFrame;
}

- (BOOL)shouldAlignMessageContentViewRight {
    RCMessageDirection layoutDirection = self.model.threadDetailStyle ? MessageDirection_RECEIVE : self.model.messageDirection;
    if ([RCKitUtility isRTL]) {
        return layoutDirection == MessageDirection_RECEIVE;
    }
    return layoutDirection == MessageDirection_SEND;
}

- (BOOL)shouldShowQuoteCard {
    return [RCReferencedContentView shouldShowQuoteCardForMessageModel:self.model];
}

- (BOOL)usesTopQuoteCardLayout {
    return NO;
}

- (void)updateQuoteCardLayout {
    if (![self shouldShowQuoteCard]) {
        if (_quoteCardView) {
            _quoteCardView.hidden = YES;
            _quoteCardView.frame = CGRectZero;
        }
        return;
    }

    CGSize contentSize = self.messageContentView.contentSize;
    if (contentSize.width <= 0 || contentSize.height <= 0) {
        return;
    }
    CGFloat cardWidth = MAX(contentSize.width - QuoteCardHorizontalInset * 2, 0);
    CGFloat cardHeight = [RCReferencedContentView quoteCardHeightForMessageModel:self.model maxWidth:cardWidth];
    if ([self usesTopQuoteCardLayout]) {
        CGRect cardFrame = CGRectMake(QuoteCardHorizontalInset, RCQuoteCardTopMargin,
                                      cardWidth, cardHeight);
        self.quoteCardView.hidden = NO;
        [self.messageContentView bringSubviewToFront:self.quoteCardView];
        // setMessage:contentSize: 内部会用 CGRectMake(0,0,...) 重置 origin，
        // 必须先调用它，再设置最终 frame，否则外部设好的 x 偏移会被覆盖。
        [self.quoteCardView setMessage:self.model contentSize:cardFrame.size];
        self.quoteCardView.frame = cardFrame;
        return;
    }
    if (!self.quoteCardLayoutApplied) {
        self.quoteCardBaseContentSize = contentSize;
        self.quoteCardLayoutApplied = YES;
        self.messageContentView.contentSize = CGSizeMake(contentSize.width,
                                                         contentSize.height + RCQuoteCardTopMargin + cardHeight);
        contentSize = self.quoteCardBaseContentSize;
    } else if (!CGSizeEqualToSize(self.quoteCardBaseContentSize, CGSizeZero)) {
        contentSize = self.quoteCardBaseContentSize;
    }

    CGRect cardFrame = CGRectMake(QuoteCardHorizontalInset, contentSize.height + RCQuoteCardTopMargin,
                                  cardWidth, cardHeight);
    self.quoteCardView.hidden = NO;
    [self.messageContentView bringSubviewToFront:self.quoteCardView];
    [self.quoteCardView setMessage:self.model contentSize:cardFrame.size];
    self.quoteCardView.frame = cardFrame;
}

- (void)setPortraitStyle:(RCUserAvatarStyle)portraitStyle {
    _portraitStyle = portraitStyle;
    if (_portraitStyle == RC_USER_AVATAR_RECTANGLE) {
        self.portraitImageView.layer.cornerRadius = RCKitConfigCenter.ui.portraitImageViewCornerRadius;
    }
    if (_portraitStyle == RC_USER_AVATAR_CYCLE) {
        self.portraitImageView.layer.cornerRadius = [RCKitConfigCenter.ui globalMessagePortraitSize].height / 2;
    }
    self.portraitImageView.layer.masksToBounds = YES;
}

- (void)relayoutViewBy:(BOOL)show {
    CGFloat protraitWidth = [self portraitSizeForCurrentLayout].width;
    CGFloat portraitEdge = [self portraitEdgeInsetForCurrentLayout];

    CGRect nicknameFrame = self.nicknameLabel.frame;
    CGRect contentFrame = self.messageContentView.frame;
    CGSize size = contentFrame.size;
    RCMessageDirection layoutDirection =
        self.model.threadDetailStyle ? MessageDirection_RECEIVE : self.model.messageDirection;
    if ([RCKitUtility isRTL]) {
        // receiver
        if (MessageDirection_RECEIVE == layoutDirection) {
            CGFloat nameOffset_X = 0;
            if (self.showPortrait) {
                contentFrame.origin.x = self.baseContentView.bounds.size.width -
                    (size.width + HeadAndContentSpacing + protraitWidth + portraitEdge);
                nameOffset_X =
                    self.portraitImageView.frame.origin.x - DefaultMessageContentViewWidth - HeadAndContentSpacing;
            } else {
                nameOffset_X = self.baseContentView.bounds.size.width - (DefaultMessageContentViewWidth + portraitEdge);
                contentFrame.origin.x = self.baseContentView.bounds.size.width - (size.width + portraitEdge);
            }
            nicknameFrame.origin.x = nameOffset_X;
        } else {  // owner
            if (self.showPortrait) {
                contentFrame.origin.x = portraitEdge + protraitWidth + HeadAndContentSpacing;
            } else {
                contentFrame.origin.x = portraitEdge;
            }
        }

    } else {
        // receiver
        if (MessageDirection_RECEIVE == layoutDirection) {
            CGFloat nameOffset_X = 0;
            if (self.showPortrait) {
                contentFrame.origin.x = [self threadBubbleInsetX];
                nameOffset_X = [self threadContentInsetX];
            } else {
                contentFrame.origin.x = portraitEdge;
                nameOffset_X = self.portraitImageView.frame.origin.x;
            }
            nicknameFrame.origin = CGPointMake(nameOffset_X, PortraitImageViewTop);
            self.nicknameLabel.frame = nicknameFrame;
        } else {  // owner
            if (self.showPortrait) {
                contentFrame.origin.x = self.baseContentView.bounds.size.width -
                    (size.width + HeadAndContentSpacing + protraitWidth + portraitEdge);
            } else {
                contentFrame.origin.x = self.baseContentView.bounds.size.width - (size.width + portraitEdge);
            }
        }
    }
    self.nicknameLabel.frame = nicknameFrame;
    self.messageContentView.frame = contentFrame;
    [self messageContentViewFrameDidChange];
}

- (void)setCellAutoLayout {
    CGSize portraitSize = [self portraitSizeForCurrentLayout];
    CGFloat protraitWidth = portraitSize.width;
    CGFloat protraitHeight = portraitSize.height;
    CGFloat portraitTop = [self portraitTopForCurrentLayout];
    CGFloat portraitEdge = [self portraitEdgeInsetForCurrentLayout];
    CGFloat nicknameTop = [self threadNicknameTopForCurrentLayout];
    RCMessageDirection layoutDirection =
        self.model.threadDetailStyle ? MessageDirection_RECEIVE : self.model.messageDirection;

    if ([RCKitUtility isRTL]) {
        // receiver
        if (MessageDirection_RECEIVE == layoutDirection) {
            [self.nicknameLabel setTextAlignment:NSTextAlignmentRight];
            self.nicknameLabel.hidden = !self.model.isDisplayNickname;
            CGFloat portraitImageX = self.baseContentView.bounds.size.width - (protraitWidth + portraitEdge);
            self.portraitImageView.frame = CGRectMake(portraitImageX, portraitTop, protraitWidth, protraitHeight);
            if (self.showPortrait) {
                self.nicknameLabel.frame =
                    CGRectMake(portraitImageX - DefaultMessageContentViewWidth - HeadAndContentSpacing,
                               nicknameTop, DefaultMessageContentViewWidth, NameHeight);
            } else {
                self.nicknameLabel.frame =
                    CGRectMake(self.baseContentView.bounds.size.width - (DefaultMessageContentViewWidth + portraitEdge),
                               nicknameTop, DefaultMessageContentViewWidth, NameHeight);
            }
        } else {  // owner
            self.nicknameLabel.hidden = YES;
            CGFloat portraitImageX = portraitEdge;
            self.portraitImageView.frame = CGRectMake(portraitImageX, portraitTop, protraitWidth, protraitHeight);
        }
        self.messageContentView.contentSize =
            CGSizeMake(DefaultMessageContentViewWidth, self.baseContentView.bounds.size.height - ContentViewBottom);
    } else {
        // receiver
        if (MessageDirection_RECEIVE == layoutDirection) {
            [self.nicknameLabel setTextAlignment:NSTextAlignmentLeft];
            self.nicknameLabel.hidden = !self.model.isDisplayNickname;
            CGFloat portraitImageX = portraitEdge;
            self.portraitImageView.frame = CGRectMake(portraitImageX, portraitTop, protraitWidth, protraitHeight);
            if (self.showPortrait) {
                self.nicknameLabel.frame =
                    CGRectMake([self threadContentInsetX], nicknameTop,
                               MAX(DefaultMessageContentViewWidth, 0), NameHeight);
            } else {
                self.nicknameLabel.frame =
                    CGRectMake(portraitImageX, nicknameTop, DefaultMessageContentViewWidth, NameHeight);
            }
        } else {  // owner
            self.nicknameLabel.hidden = YES;
            CGFloat portraitImageX = self.baseContentView.bounds.size.width - (protraitWidth + portraitEdge);
            self.portraitImageView.frame = CGRectMake(portraitImageX, portraitTop, protraitWidth, protraitHeight);
        }
        self.messageContentView.contentSize =
            CGSizeMake(DefaultMessageContentViewWidth, self.baseContentView.bounds.size.height - ContentViewBottom);
    }
    if (self.model.threadDetailStyle || self.portraitStyle == RC_USER_AVATAR_CYCLE) {
        self.portraitImageView.layer.cornerRadius = protraitHeight / 2;
    } else {
        self.portraitImageView.layer.cornerRadius = RCKitConfigCenter.ui.portraitImageViewCornerRadius;
    }
    self.portraitImageView.layer.masksToBounds = YES;
    [self updateStatusContentView:self.model];
}
- (void)setDestructViewLayout {
    self.destructBtn.frame = CGRectMake(0, 0, DestructBtnWidth, DestructBtnWidth);
    if (self.model.content.destructDuration > 0) {
        self.destructView.hidden = NO;
        [self.messageContentView bringSubviewToFront:self.destructView];
        CGRect frame = self.destructBtn.frame;
        if (self.destructBtn.titleLabel.text > 0) {
            CGFloat textWidth = [RCKitUtility getTextDrawingSize:self.destructBtn.titleLabel.text font:self.destructBtn.titleLabel.font constrainedSize:CGSizeMake(MAXFLOAT, DestructBtnWidth)].width + 6;
            textWidth = textWidth < DestructBtnWidth ? DestructBtnWidth : textWidth;
            frame.size.width = textWidth;
            self.destructBtn.frame = frame;
        }
        if ([RCKitUtility isRTL]) {
            if (self.messageDirection == MessageDirection_RECEIVE) {
                self.destructView.frame = CGRectMake(- frame.size.width/2, - frame.size.height/2, frame.size.width, frame.size.height);
            } else {
                self.destructView.frame = CGRectMake(self.messageContentView.frame.size.width - frame.size.width/2, - frame.size.height/2, frame.size.width, frame.size.height);
            }
        } else {
            if (self.messageDirection == MessageDirection_RECEIVE) {
                self.destructView.frame = CGRectMake(self.messageContentView.frame.size.width - frame.size.width/2, - frame.size.height/2, frame.size.width, frame.size.height);
            } else {
                self.destructView.frame = CGRectMake( - frame.size.width/2, - frame.size.height/2, frame.size.width, frame.size.height);
            }
        }
    } else {
        self.destructView.hidden = YES;
        self.destructView.frame = CGRectZero;
    }
}

- (void)messageDestructing {
    NSNumber *whisperMsgDuration =
        [[RCCoreClient sharedCoreClient] getDestructMessageRemainDuration:self.model.messageUId];
    if (whisperMsgDuration == nil) {
        [self.destructBtn setTitle:@"" forState:UIControlStateNormal];
        [self.destructBtn setImage:RCDynamicImage(@"conversation_msg_cell_fire_identify_img",@"fire_identify") forState:UIControlStateNormal];
        self.destructBtn.backgroundColor = [UIColor clearColor];
    } else {
        NSDecimalNumber *subTime =
            [NSDecimalNumber decimalNumberWithString:[NSString stringWithFormat:@"%@", whisperMsgDuration]];
        NSDecimalNumber *divTime = [NSDecimalNumber decimalNumberWithString:@"1"];
        NSDecimalNumberHandler *handel = [NSDecimalNumberHandler decimalNumberHandlerWithRoundingMode:NSRoundBankers
                                                                                                scale:0
                                                                                     raiseOnExactness:NO
                                                                                      raiseOnOverflow:NO
                                                                                     raiseOnUnderflow:NO
                                                                                  raiseOnDivideByZero:NO];
        NSDecimalNumber *showTime = [subTime decimalNumberByDividingBy:divTime withBehavior:handel];
        [self.destructBtn setImage:nil forState:UIControlStateNormal];
        [self.destructBtn setTitle:[NSString stringWithFormat:@"%@", showTime] forState:UIControlStateNormal];
        self.destructBtn.backgroundColor = RCDynamicColor(@"common_background_color", @"0xf4b50b", @"0xf4b50b");
        [self setDestructViewLayout];
    }
}

- (void)onReceiptStatusUpdate:(NSNotification *)notification {
    // 更新消息状态
    NSDictionary *statusDic = notification.object;
    NSUInteger conversationType = [statusDic[@"conversationType"] integerValue];
    NSString *targetId = statusDic[@"targetId"];
    long messageId = [statusDic[@"messageId"] longValue];
    if (self.model.conversationType == conversationType && [self.model.targetId isEqualToString:targetId]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (messageId == self.model.messageId) {
                self.receiptView.hidden = NO;
                self.receiptView.userInteractionEnabled = YES;
                self.receiptStatusLabel.hidden = YES;
                self.model.isCanSendReadReceipt = YES;
            } else {
                self.receiptView.hidden = YES;
                self.receiptStatusLabel.hidden = NO;
                self.model.isCanSendReadReceipt = NO;
            }
        });
    }
}

- (void)messageCellUpdateSendingStatusEvent:(NSNotification *)notification {
    RCMessageCellNotificationModel *notifyModel = notification.object;
    if (self.model.messageId == notifyModel.messageId) {
        DebugLog(@"messageCellUpdateSendingStatusEvent >%@ ", notifyModel.actionName);
        if ([notifyModel.actionName isEqualToString:CONVERSATION_CELL_STATUS_SEND_BEGIN]) {
            self.model.sentStatus = SentStatus_SENDING;
            [self updateStatusContentView:self.model];
        } else if ([notifyModel.actionName isEqualToString:CONVERSATION_CELL_STATUS_SEND_FAILED]) {
            if ([[RCResendManager sharedManager] needResend:self.model.messageId]) {
                self.model.sentStatus = SentStatus_SENDING;
            } else {
                self.model.sentStatus = SentStatus_FAILED;
            }
            [self updateStatusContentView:self.model];
        } else if ([notifyModel.actionName isEqualToString:CONVERSATION_CELL_STATUS_SEND_CANCELED]) {
            self.model.sentStatus = SentStatus_CANCELED;
            [self updateStatusContentView:self.model];
        } else if ([notifyModel.actionName isEqualToString:CONVERSATION_CELL_STATUS_SEND_SUCCESS]) {
            if (self.model.sentStatus != SentStatus_READ) {
                self.model.sentStatus = SentStatus_SENT;
                [self updateStatusContentView:self.model];
            }
        } else if ([notifyModel.actionName isEqualToString:CONVERSATION_CELL_STATUS_SEND_PROGRESS]) {
            self.model.sentStatus = SentStatus_SENDING;
            self.messageFailedStatusView.hidden = YES;
        } else if ([notifyModel.actionName isEqualToString:CONVERSATION_CELL_STATUS_SEND_HASREAD] &&
                   [RCKitConfigCenter.message.enabledReadReceiptConversationTypeList containsObject:@(self.model.conversationType)] &&
                   (self.model.conversationType == ConversationType_PRIVATE ||
                    self.model.conversationType == ConversationType_Encrypted)) {
            self.model.sentStatus = SentStatus_READ;
            [self updateStatusContentView:self.model];
        } else if ([notifyModel.actionName isEqualToString:CONVERSATION_CELL_STATUS_SEND_READCOUNT] &&
                   [RCKitConfigCenter.message.enabledReadReceiptConversationTypeList containsObject:@(self.model.conversationType)] &&
                   (self.model.conversationType == ConversationType_GROUP ||
                    self.model.conversationType == ConversationType_DISCUSSION)) {
            self.receiptView.hidden = YES;
            self.receiptStatusLabel.hidden = NO;
            self.receiptStatusLabel.userInteractionEnabled = YES;
            self.receiptStatusLabel.text = [NSString
                stringWithFormat:RCLocalizedString(@"readNum"), notifyModel.progress];
            [self updateStatusContentView:self.model];
        } else if ([notifyModel.actionName isEqualToString:CONVERSATION_CELL_STATUS_SEND_READ_RECEIPT_INFO_V5]) {
            self.model.readReceiptInfoV5 = notifyModel.readReceiptInfoV5;
            [self updateReadReceiptViewV5];
        }
    }
}

- (void)sendMessageReadReceiptRequest:(NSString *)messageUId {
    RCMessage *message = [[RCCoreClient sharedCoreClient] getMessage:self.model.messageId];
    if (message) {
        if (!messageUId || [messageUId isEqualToString:@""]) {
            return;
        }
        [[RCCoreClient sharedCoreClient] sendReadReceiptRequest:message success:^{
            self.model.isCanSendReadReceipt = NO;
            dispatch_async(dispatch_get_main_queue(), ^{
                self.receiptView.hidden = YES;
                self.receiptView.userInteractionEnabled = NO;
                self.receiptStatusLabel.hidden = NO;
                self.receiptStatusLabel.userInteractionEnabled = YES;
                self.receiptStatusLabel.text =
                [NSString stringWithFormat:RCLocalizedString(@"readNum"), 0];
                if (!self.model.readReceiptInfo) {
                    self.model.readReceiptInfo = [[RCReadReceiptInfo alloc] init];
                }
                self.model.readReceiptInfo.isReceiptRequestMessage = YES;
                if ([self.delegate respondsToSelector:@selector(didTapNeedReceiptView:)]) {
                    [self.delegate didTapNeedReceiptView:self.model];
                }
            });
        }error:^(RCErrorCode nErrorCode) {
            dispatch_async(dispatch_get_main_queue(), ^{
                NSString *tip = RCLocalizedString(@"SendReadReceiptRequestFailed");
                if (tip.length > 0 && ![tip isEqualToString:@"SendReadReceiptRequestFailed"]) {
                    [RCAlertView showAlertController:nil message:RCLocalizedString(@"SendReadReceiptRequestFailed") hiddenAfterDelay:1];
                }
            });
        }];
    }
}

- (void)p_showBubbleBackgroundView{
    if (self.showBubbleBackgroundView) {
        BOOL usesThreadStyle = [RCThreadMessageManager usesThreadStyleForMessageModel:self.model];
        if (usesThreadStyle && self.model.threadDetailStyle) {
            self.bubbleBackgroundView.image = nil;
            self.bubbleBackgroundView.layer.masksToBounds = YES;
            self.bubbleBackgroundView.layer.cornerRadius = 6.0;
            if ([self isThreadParentModel]) {
                self.bubbleBackgroundView.backgroundColor =
                    RCDynamicColor(@"thread_parent_background_color", @"0xFFFFFF", @"0x2D2D32");
            } else {
                self.bubbleBackgroundView.backgroundColor =
                    RCDynamicColor(@"thread_reply_background_color", @"0xFFFFFF", @"0x2D2D32");
            }
        } else {
            self.bubbleBackgroundView.image = [self getDefaultMessageCellBackgroundImage];
            self.bubbleBackgroundView.backgroundColor = UIColor.clearColor;
            self.bubbleBackgroundView.layer.cornerRadius = 0;
            self.bubbleBackgroundView.layer.masksToBounds = NO;
        }
    }
}

- (UIImage *)getDefaultMessageCellBackgroundImage {
    UIImage *bubbleImage;
    
    // 根据消息方向选择对应的气泡背景图片
    if (MessageDirection_RECEIVE == self.model.messageDirection) {
        bubbleImage = RCDynamicImage(@"conversation_msg_cell_bg_from_img", @"chat_from_bg_normal");
    } else {
        // 根据消息类型判断是否使用白色气泡
        NSArray *whiteBackgroundMessageTypes = @[@"RC:FileMsg", @"RC:CardMsg", @"RC:LBSMsg", @"RC:CombineMsg"];
        if ([RCKitUtility isTraditionInnerThemes]) { // 传统模式不包含合并转发消息
            whiteBackgroundMessageTypes = @[@"RC:FileMsg", @"RC:CardMsg", @"RC:LBSMsg"];
        }
        if ([whiteBackgroundMessageTypes containsObject:self.model.objectName]) {
            bubbleImage = RCDynamicImage(@"conversation_msg_cell_bg_white_img", @"chat_to_bg_white");
        } else {
            bubbleImage = RCDynamicImage(@"conversation_msg_cell_bg_to_img", @"chat_to_bg_normal");
        }
    }
    
    // 处理动态图片：先获取当前trait对应的图片
    // 注意：必须在RTL翻转之前处理imageAsset，因为imageFlippedForRightToLeftLayoutDirection
    // 返回的新图片的imageAsset中注册的仍是原始图片，会导致RTL翻转失效
    if (bubbleImage.imageAsset) {
        bubbleImage = [bubbleImage.imageAsset imageWithTraitCollection:self.traitCollection];
    }
    
    // 处理RTL布局
    if ([RCKitUtility isRTL]) {
        bubbleImage = [bubbleImage imageFlippedForRightToLeftLayoutDirection];
    }
    
    // 应用resizable
    bubbleImage = [self applyResizableCapInsets:bubbleImage];
    
    return bubbleImage;
}

#pragma mark - Private Helper Methods

- (UIImage *)applyResizableCapInsets:(UIImage *)image {
    if (!image) return nil;
    
    CGFloat halfWidth = image.size.width * 0.5;
    CGFloat halfHeight = image.size.height * 0.5;
    UIEdgeInsets capInsets = UIEdgeInsetsMake(halfHeight, halfWidth, halfHeight, halfWidth);
    
    return [image resizableImageWithCapInsets:capInsets];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    
    // iOS 13+ 深色模式支持
    if (@available(iOS 13.0, *)) {
        if (previousTraitCollection && 
            [previousTraitCollection hasDifferentColorAppearanceComparedToTraitCollection:self.traitCollection]) {
            // 当系统外观模式发生变化时，更新气泡背景图片
            [self p_showBubbleBackgroundView];
        }
    }
}

- (void)p_setReadStatus{
    if ([RCRRSUtil isSupportReadReceiptV5]) {
        self.receiptView.hidden = YES;
        self.receiptView.userInteractionEnabled = NO;
        self.receiptProgressView.hidden = YES;
        self.receiptStatusLabel.hidden = YES;
        self.receiptStatusLabel = nil;
        return;
    }
    if (self.model.readReceiptInfo.isReceiptRequestMessage && self.model.messageDirection == MessageDirection_SEND && [RCKitConfigCenter.message.enabledReadReceiptConversationTypeList containsObject:@(self.model.conversationType)]) {
        self.receiptStatusLabel.hidden = NO;
        self.receiptStatusLabel.userInteractionEnabled = YES;
        self.receiptStatusLabel.text = [NSString
            stringWithFormat:RCLocalizedString(@"readNum"), self.model.readReceiptCount];
    } else {
        self.receiptStatusLabel.hidden = YES;
        self.receiptStatusLabel.userInteractionEnabled = NO;
        self.receiptStatusLabel.text = nil;
    }

    if (self.model.messageDirection == MessageDirection_SEND && self.model.sentStatus == SentStatus_SENT) {
        if (self.model.isCanSendReadReceipt) {
            self.receiptView.hidden = NO;
            self.receiptView.userInteractionEnabled = YES;
            self.receiptStatusLabel.hidden = YES;
        } else {
            self.receiptView.hidden = YES;
            self.receiptStatusLabel.hidden = NO;
        }
    }else{
        self.receiptView.hidden = YES;
    }
}

- (void)p_setUserInfo{
    RCMessageModel *model = self.model;
    // DebugLog(@"%s", __FUNCTION__);
    //如果是客服，更换默认头像
    if (ConversationType_CUSTOMERSERVICE == model.conversationType) {
        [self p_setCustomerServiceInfo:model];
    } else if (ConversationType_APPSERVICE == model.conversationType ||
               ConversationType_PUBLICSERVICE == model.conversationType) {
        [self p_setPublicServiceInfo:model];
    } else if (ConversationType_GROUP == model.conversationType) {
        [self p_setGroupInfo:model];
    } else {
        //优先使用 RCMessage.senderUserId 确定用户，控制头像的显示
        //否则使用 RCMessage.content.senderUserInfo.userId 确定用户，控制头像的显示
        NSString *userId = model.senderUserId;
        if (userId.length <= 0) {
            userId = model.content.senderUserInfo.userId;
        }
        
        if ([RCIM sharedRCIM].currentDataSourceType == RCDataSourceTypeInfoManagement && [model.content.senderUserInfo.userId isEqualToString:model.senderUserId]) {
            if (model.conversationType != ConversationType_Encrypted) {
                [self.portraitImageView setImageURL:[NSURL URLWithString:model.content.senderUserInfo.portraitUri]];
            }
            [self.nicknameLabel setText:[RCKitUtility getDisplayName:model.content.senderUserInfo]];

        } else {
            RCUserInfo *userInfo = [[RCUserInfoCacheManager sharedManager] getUserInfo:userId];
            model.userInfo = userInfo;
            if (userInfo) {
                if (model.conversationType != ConversationType_Encrypted) {
                    [self.portraitImageView setImageURL:[NSURL URLWithString:userInfo.portraitUri]];
                }
                [self.nicknameLabel setText:[RCKitUtility getDisplayName:userInfo]];
            } else {
                [self.portraitImageView setImageURL:nil];
                [self.nicknameLabel setText:nil];
            }
        }
    }
}

- (void)p_setCustomerServiceInfo:(RCMessageModel *)model{
    if (model.messageDirection == MessageDirection_RECEIVE) {
        UIImage *image = RCDynamicImage(@"conversation-list_cell_portrait_kefu_img",@"portrait_kefu");
        [self.portraitImageView setPlaceholderImage:image];

        model.userInfo = model.content.senderUserInfo;
        if (model.content.senderUserInfo != nil) {
            [self.portraitImageView setImageURL:[NSURL URLWithString:model.content.senderUserInfo.portraitUri]];
            [self.nicknameLabel setText:[RCKitUtility getDisplayName:model.content.senderUserInfo]];
        } else {
            UIImage *image = RCDynamicImage(@"conversation-list_cell_portrait_kefu_img",@"portrait_kefu");
            [self.portraitImageView setImage:image];
            [self.nicknameLabel setText:nil];
        }
    } else {
        RCUserInfo *userInfo = [[RCUserInfoCacheManager sharedManager] getUserInfo:model.senderUserId];
        model.userInfo = userInfo;
        [self.portraitImageView setPlaceholderImage:RCDynamicImage(@"conversation-list_cell_portrait_msg_img",@"default_portrait_msg")];
        if (userInfo) {
            [self.portraitImageView setImageURL:[NSURL URLWithString:userInfo.portraitUri]];
            [self.nicknameLabel setText:[RCKitUtility getDisplayName:userInfo]];
        } else {
            [self.portraitImageView setImageURL:nil];
            [self.nicknameLabel setText:nil];
        }
    }
}

- (void)p_setPublicServiceInfo:(RCMessageModel *)model{
    if (model.messageDirection == MessageDirection_RECEIVE) {
        RCPublicServiceProfile *serviceProfile = nil;
        if ([RCIM sharedRCIM].publicServiceInfoDataSource) {
            serviceProfile = [[RCUserInfoCacheManager sharedManager] getPublicServiceProfile:model.targetId];
        } else {
            serviceProfile =
                [[RCPublicServiceClient sharedPublicServiceClient] getPublicServiceProfile:(RCPublicServiceType)model.conversationType
                                                       publicServiceId:model.targetId];
        }
        model.userInfo = model.content.senderUserInfo;
        if (serviceProfile) {
            [self.portraitImageView setImageURL:[NSURL URLWithString:serviceProfile.portraitUrl]];
            [self.nicknameLabel setText:serviceProfile.name];
        }
    } else {
        RCUserInfo *userInfo = [[RCUserInfoCacheManager sharedManager] getUserInfo:model.senderUserId];
        model.userInfo = userInfo;
        if (userInfo) {
            [self.portraitImageView setImageURL:[NSURL URLWithString:userInfo.portraitUri]];
            [self.nicknameLabel setText:[RCKitUtility getDisplayName:userInfo]];
        } else {
            [self.portraitImageView setImageURL:nil];
            [self.nicknameLabel setText:nil];
        }
    }
}

- (RCUserInfo *)mergedGroupUserInfoForUserId:(NSString *)userId groupId:(NSString *)groupId {
    RCUserInfo *groupUserInfo = [[RCUserInfoCacheManager sharedManager] getUserInfo:userId inGroupId:groupId];
    RCUserInfo *tempUserInfo = [[RCUserInfoCacheManager sharedManager] getUserInfo:userId];
    if (groupUserInfo) {
        RCUserInfo *mergedUserInfo = [[RCUserInfo alloc] initWithUserId:groupUserInfo.userId
                                                                   name:groupUserInfo.name
                                                               portrait:groupUserInfo.portraitUri];
        mergedUserInfo.alias = tempUserInfo.alias.length > 0 ? tempUserInfo.alias : groupUserInfo.alias;
        mergedUserInfo.extra = groupUserInfo.extra;
        if (mergedUserInfo.name.length <= 0 && tempUserInfo.name.length > 0) {
            mergedUserInfo.name = tempUserInfo.name;
        }
        if (mergedUserInfo.portraitUri.length <= 0 && tempUserInfo.portraitUri.length > 0) {
            mergedUserInfo.portraitUri = tempUserInfo.portraitUri;
        }
        return mergedUserInfo;
    }
    return tempUserInfo;
}

- (void)p_setGroupInfo:(RCMessageModel *)model{
    if ([RCIM sharedRCIM].currentDataSourceType == RCDataSourceTypeInfoManagement && [model.content.senderUserInfo.userId isEqualToString:model.senderUserId]) {
        if (model.conversationType != ConversationType_Encrypted) {
            [self.portraitImageView setImageURL:[NSURL URLWithString:model.content.senderUserInfo.portraitUri]];
        }
        [self.nicknameLabel setText:[RCKitUtility getDisplayName:model.content.senderUserInfo]];
        return;
    }
    model.userInfo = [self mergedGroupUserInfoForUserId:model.senderUserId groupId:self.model.targetId];
    if (model.userInfo) {
        [self.portraitImageView setImageURL:[NSURL URLWithString:model.userInfo.portraitUri]];
        [self.nicknameLabel setText:[RCKitUtility getDisplayName:model.userInfo]];
    } else {
        [self.portraitImageView setImageURL:nil];
        [self.nicknameLabel setText:nil];
    }
}

#pragma mark - UserInfo Update
- (void)onUserInfoUpdate:(NSNotification *)notification {
    NSDictionary *userInfoDic = notification.object;
    if ([RCIM sharedRCIM].currentDataSourceType == RCDataSourceTypeInfoManagement && [self.model.content.senderUserInfo.userId isEqualToString:self.model.senderUserId]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self refreshMessageReactionViewIfNeededForUserId:userInfoDic[@"userId"] inGroupId:nil];
        });
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        [self refreshMessageReactionViewIfNeededForUserId:userInfoDic[@"userId"] inGroupId:nil];
        if ([self.model.senderUserId isEqualToString:userInfoDic[@"userId"]]) {
            if (self.model.conversationType == ConversationType_GROUP) {
                //重新取一下混合的用户信息
                RCUserInfo *userInfo = [self mergedGroupUserInfoForUserId:self.model.senderUserId groupId:self.model.targetId];
                [self updateUserInfoUI:userInfo];
            } else if (self.model.messageDirection == MessageDirection_SEND) {
                [self updateUserInfoUI:userInfoDic[@"userInfo"]];
            } else if (self.model.conversationType != ConversationType_APPSERVICE &&
                       self.model.conversationType != ConversationType_PUBLICSERVICE) {
                if (self.model.conversationType == ConversationType_CUSTOMERSERVICE && self.model.content.senderUserInfo) {
                    return;
                }
                [self updateUserInfoUI:userInfoDic[@"userInfo"]];
            }
        }
    });
}

- (void)onGroupUserInfoUpdate:(NSNotification *)notification {
    NSDictionary *groupUserInfoDic = (NSDictionary *)notification.object;
    if ([RCIM sharedRCIM].currentDataSourceType == RCDataSourceTypeInfoManagement && [self.model.content.senderUserInfo.userId isEqualToString:self.model.senderUserId]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self refreshMessageReactionViewIfNeededForUserId:groupUserInfoDic[@"userId"]
                                                    inGroupId:groupUserInfoDic[@"inGroupId"]];
        });
        return;
    }
    if (self.model.conversationType == ConversationType_GROUP) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if ([self.model.targetId isEqualToString:groupUserInfoDic[@"inGroupId"]]) {
                [self refreshMessageReactionViewIfNeededForUserId:groupUserInfoDic[@"userId"]
                                                        inGroupId:groupUserInfoDic[@"inGroupId"]];
                if ([self.model.senderUserId isEqualToString:groupUserInfoDic[@"userId"]]) {
                    //重新取一下混合的用户信息
                    RCUserInfo *userInfo = [self mergedGroupUserInfoForUserId:self.model.senderUserId groupId:self.model.targetId];
                    [self updateUserInfoUI:userInfo];
                }
            }
        });
    }
}

- (void)refreshMessageReactionViewIfNeededForUserId:(NSString *)userId inGroupId:(NSString *)groupId {
    if (!RCKitConfigCenter.message.enableMessageReaction || userId.length <= 0 || !self.model) {
        return;
    }
    if (groupId.length > 0 &&
        (self.model.conversationType != ConversationType_GROUP || ![self.model.targetId isEqualToString:groupId])) {
        return;
    }
    BOOL containsUser = NO;
    for (RCMessageReaction *reaction in [self.model rc_visibleReactions]) {
        for (RCMessageReactionUser *user in reaction.users) {
            if ([user.userId isEqualToString:userId]) {
                containsUser = YES;
                break;
            }
        }
        if (containsUser) {
            break;
        }
    }
    if (!containsUser) {
        return;
    }
    [self rc_refreshMessageReactionView];
}

- (void)rc_refreshMessageReactionView {
    [self.messageReactionView updateWithMessageModel:self.model];
    if (self.messageReactionView.hidden && !CGSizeEqualToSize(self.messageReactionBaseContentSize, CGSizeZero)) {
        self.messageContentView.contentSize = self.messageReactionBaseContentSize;
    }
    [self updateMessageReactionViewLayout];
    [self setNeedsLayout];
}

- (void)updateUserInfoUI:(RCUserInfo *)userInfo {
    if ([self isSameUserInfo:self.currentDisplayedUserInfo other:userInfo]) {
        return;
    }
    if (userInfo) {
        RCUserInfo *snapshot = [[RCUserInfo alloc] initWithUserId:userInfo.userId
                                                             name:userInfo.name
                                                         portrait:userInfo.portraitUri];
        snapshot.alias = userInfo.alias;
        snapshot.extra = userInfo.extra;
        self.currentDisplayedUserInfo = snapshot;
    } else {
        self.currentDisplayedUserInfo = nil;
    }
    
    self.model.userInfo = userInfo;
    if (userInfo.portraitUri.length > 0) {
        [self.portraitImageView setImageURL:[NSURL URLWithString:userInfo.portraitUri]];
    }
    [self.nicknameLabel setText:[RCKitUtility getDisplayName:userInfo]];
}

- (BOOL)isSameUserInfo:(RCUserInfo *)currentUserInfo other:(RCUserInfo *)other {
    if (!currentUserInfo || !other) {
        return NO;
    }
    if (![currentUserInfo.userId isEqualToString:other.userId] &&
        (currentUserInfo.userId.length > 0 || other.userId.length > 0)) {
        return NO;
    }
    if (![currentUserInfo.name isEqualToString:other.name] &&
        (currentUserInfo.name.length > 0 || other.name.length > 0)) {
        return NO;
    }
    if (![currentUserInfo.portraitUri isEqualToString:other.portraitUri] &&
        (currentUserInfo.portraitUri.length > 0 || other.portraitUri.length > 0)) {
        return NO;
    }
    if (![currentUserInfo.alias isEqualToString:other.alias] &&
        (currentUserInfo.alias.length > 0 || other.alias.length > 0)) {
        return NO;
    }
    return YES;
}

#pragma mark - Target Action
- (void)didClickMsgFailedView:(UIButton *)button {
    self.messageFailedStatusView.hidden = YES;
    self.model.sentStatus = SentStatus_SENDING;
    if (self.delegate) {
        if ([self.delegate respondsToSelector:@selector(didTapmessageFailedStatusViewForResend:)]) {
            [self.delegate didTapmessageFailedStatusViewForResend:self.model];
        }
    }
}

- (void)enableShowReceiptView:(UIButton *)sender {
    if ([RCRRSUtil isSupportReadReceiptV5]) {
        [self didTapReceiptStatusView:sender];
        return;
    }
    if (!self.model.messageUId) {
        RCMessage *message = [[RCCoreClient sharedCoreClient] getMessage:self.model.messageId];
        if (message) {
            [self sendMessageReadReceiptRequest:message.messageUId];
        }
    } else {
        [self sendMessageReadReceiptRequest:self.model.messageUId];
    }
}

- (void)clickReceiptCountView:(id)sender {
    if ([self.delegate respondsToSelector:@selector(didTapReceiptCountView:)]) {
        if (self.receiptStatusLabel.text != nil) {
            [self.delegate didTapReceiptCountView:self.model];
        }
        return;
    }
}

- (void)didTapReceiptStatusView:(id)sender {
    if (self.model.conversationType != ConversationType_GROUP) {
        return;
    }
    if ([self.delegate respondsToSelector:@selector(didTapReceiptStatusView:)]) {
        [self.delegate didTapReceiptStatusView:self.model];
    }
}

- (void)tapUserPortaitEvent:(UIGestureRecognizer *)gestureRecognizer {
    __weak typeof(self) weakSelf = self;
    if ([self.delegate respondsToSelector:@selector(didTapCellPortrait:)]) {
        [self.delegate didTapCellPortrait:weakSelf.model.senderUserId];
    }
}

- (void)longPressUserPortaitEvent:(UIGestureRecognizer *)gestureRecognizer {
    __weak typeof(self) weakSelf = self;
    if (gestureRecognizer.state == UIGestureRecognizerStateBegan) {
        if ([self.delegate respondsToSelector:@selector(didLongPressCellPortrait:)]) {
            [self.delegate didLongPressCellPortrait:weakSelf.model.senderUserId];
        }
    }
}

- (void)longPressedMessageContentView:(id)sender {
    UILongPressGestureRecognizer *press = (UILongPressGestureRecognizer *)sender;
    if (press.state == UIGestureRecognizerStateEnded) {
        return;
    } else if (press.state == UIGestureRecognizerStateBegan) {
        [self.delegate didLongTouchMessageCell:self.model inView:self.messageContentView];
    }
}

/// 拦截 messageContentView 的 tap，当触摸点落在引用卡片所在区域（含周边 margin/分隔线）时
/// 直接 return 不处理，避免触发原始消息操作（如语音播放、文件打开等）。
- (void)handleMessageContentViewTap:(UITapGestureRecognizer *)gesture {
    if (_quoteCardView && !_quoteCardView.hidden) {
        CGPoint point = [gesture locationInView:self.messageContentView];
        // quoteCardView.frame 不包含外围 margin 和分隔线区域，
        // 需将拦截范围扩展到整个引用区段，防止点击 margin 空白处穿透
        if ([self usesTopQuoteCardLayout]) {
            // 引用卡片在顶部：拦截从 y=0 到卡片底部 + 分隔线间距的全部区域
            if (point.y <= CGRectGetMaxY(_quoteCardView.frame) + 10) {
                return;
            }
        } else {
            // 引用卡片在底部：拦截从卡片顶部 - 间距到底部的全部区域
            if (point.y >= CGRectGetMinY(_quoteCardView.frame) - 10) {
                return;
            }
        }
    }
    [self didTapMessageContentView];
}

- (void)didTapMessageContentView{
    DebugLog(@"%s", __FUNCTION__);
    if ([self.delegate respondsToSelector:@selector(didTapMessageCell:)]) {
        [self.delegate didTapMessageCell:self.model];
    }
}

- (void)didTapReferencedContentView:(RCMessageModel *)message {
    if ([self.delegate respondsToSelector:@selector(didTapReferencedContentView:)]) {
        [self.delegate didTapReferencedContentView:message];
    }
}

- (void)didTapThreadReplyCountView:(id)sender {
    if ([self.delegate respondsToSelector:@selector(didTapThreadReplyCountView:)]) {
        [self.delegate didTapThreadReplyCountView:self.model];
    }
}

- (void)messageCellReferenceContentView:(RCMessageCellReferenceContentView *)referenceContentView
                       didPerformAction:(NSString *)action
                                  extra:(nullable NSDictionary *)extra {
    if ([self.delegate respondsToSelector:@selector(messageCell:referenceContentView:didPerformAction:extra:)]) {
        [self.delegate messageCell:self
         referenceContentView:referenceContentView
            didPerformAction:action
                              extra:extra];
    }
}

- (void)resetQuoteCardLayoutState {
    self.quoteCardBaseContentSize = CGSizeZero;
    self.quoteCardLayoutApplied = NO;
    if (_quoteCardView) {
        _quoteCardView.hidden = YES;
        _quoteCardView.frame = CGRectZero;
    }
}

- (void)resetThreadPresentationState {
    self.nicknameLabel.text = nil;
    self.nicknameLabel.hidden = YES;
    self.nicknameLabel.frame = CGRectZero;

    self.threadTimestampLabel.text = nil;
    self.threadTimestampLabel.hidden = YES;
    self.threadTimestampLabel.frame = CGRectZero;
    self.threadSeparatorView.hidden = YES;
    self.threadSeparatorView.frame = CGRectZero;

    self.threadReplyCountView.hidden = YES;
    self.threadReplyCountView.frame = CGRectZero;
    self.messageContentView.transform = CGAffineTransformIdentity;

    self.bubbleBackgroundView.image = nil;
    self.bubbleBackgroundView.backgroundColor = UIColor.clearColor;
    self.bubbleBackgroundView.layer.cornerRadius = 0;
    self.bubbleBackgroundView.layer.masksToBounds = NO;
    [self resetQuoteCardLayoutState];
    self.messageReactionBaseContentSize = CGSizeZero;
    self.adjustingMessageReactionContentLayout = NO;
    self.messageReactionView.hidden = YES;
    self.messageReactionView.frame = CGRectZero;
}

#pragma mark - Getter && Setter
- (RCBaseButton *)receiptView {
    if (!_receiptView) {
        _receiptView = [[RCBaseButton alloc] init];
        [_receiptView setImage:RCDynamicImage(@"conversation_msg_cell_msg_read_img", @"message_read_status")
                      forState:UIControlStateNormal];
        [_receiptView addTarget:self
                         action:@selector(enableShowReceiptView:)
               forControlEvents:UIControlEventTouchUpInside];
        _receiptView.userInteractionEnabled = NO;
        _receiptView.hidden = YES;
    }
    return _receiptView;
}

- (UILabel *)receiptStatusLabel {
    if (!_receiptStatusLabel) {
        _receiptStatusLabel = [[UILabel alloc] init];
        _receiptStatusLabel.textAlignment = [RCKitUtility isRTL] ? NSTextAlignmentLeft : NSTextAlignmentRight;
        _receiptStatusLabel.font = [[RCKitConfig defaultConfig].font fontOfAssistantLevel];
        _receiptStatusLabel.textColor = RCDynamicColor(@"primary_color", @"0x0099ff", @"0x595959");
        _receiptStatusLabel.hidden = YES;
        UITapGestureRecognizer *clickReceiptCountView =
            [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(clickReceiptCountView:)];
        [_receiptStatusLabel addGestureRecognizer:clickReceiptCountView];
    }
    return _receiptStatusLabel;
}

- (UIView *)destructView {
    if (!_destructView) {
        _destructView = [[UIView alloc] init];
        _destructView.backgroundColor = [UIColor clearColor];
        _destructView.hidden = YES;
    }
    return _destructView;
}

- (RCBaseButton *)destructBtn {
    if (_destructBtn == nil) {
        _destructBtn = [[RCBaseButton alloc] initWithFrame:CGRectZero];
        [_destructBtn setTitleColor:RCDynamicColor(@"hint_color", @"0xffffff", @"0x111111") forState:UIControlStateNormal];
        _destructBtn.titleLabel.textAlignment = NSTextAlignmentCenter;
        _destructBtn.layer.cornerRadius = 10.f;
        _destructBtn.layer.masksToBounds = YES;
        _destructBtn.userInteractionEnabled = NO;
        _destructBtn.titleLabel.font = [[RCKitConfig defaultConfig].font fontOfAssistantLevel];
    }
    return _destructBtn;
}

- (UIActivityIndicatorView *)messageActivityIndicatorView {
    if (!_messageActivityIndicatorView) {
        if (@available(iOS 13.0, *)) {
            _messageActivityIndicatorView =
                [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        } else {
            _messageActivityIndicatorView =
                [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
        }
         _messageActivityIndicatorView.hidden = YES;
    }
    return _messageActivityIndicatorView;
}

- (RCButton *)messageFailedStatusView{
    if (!_messageFailedStatusView) {
        _messageFailedStatusView = [[RCButton alloc] init];
        [_messageFailedStatusView setImage:RCDynamicImage(@"conversation_msg_cell_msg_fail_img",@"sendMsg_failed_tip")
                                  forState:UIControlStateNormal];
        _messageFailedStatusView.hidden = YES;
        [_messageFailedStatusView addTarget:self
                                     action:@selector(didClickMsgFailedView:)
                           forControlEvents:UIControlEventTouchUpInside];
    }
    return _messageFailedStatusView;
}

- (RCloudImageView *)portraitImageView{
    if (!_portraitImageView) {
        _portraitImageView = [[RCloudImageView alloc] initWithPlaceholderImage:RCDynamicImage(@"conversation-list_cell_portrait_msg_img",@"default_portrait_msg")];
        //点击头像
        UITapGestureRecognizer *portraitTap =
            [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapUserPortaitEvent:)];
        portraitTap.numberOfTapsRequired = 1;
        portraitTap.numberOfTouchesRequired = 1;
        [_portraitImageView addGestureRecognizer:portraitTap];

        UILongPressGestureRecognizer *portraitLongPress =
            [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(longPressUserPortaitEvent:)];
        [_portraitImageView addGestureRecognizer:portraitLongPress];

        _portraitImageView.userInteractionEnabled = YES;
    }
    return _portraitImageView;
}

- (UILabel *)nicknameLabel{
    if (!_nicknameLabel) {
        _nicknameLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _nicknameLabel.backgroundColor = [UIColor clearColor];
        [_nicknameLabel setFont:[[RCKitConfig defaultConfig].font fontOfAnnotationLevel]];
        [_nicknameLabel
            setTextColor: RCDynamicColor(@"text_secondary_color", @"0x808080", @"0x707070")];
    }
    return _nicknameLabel;
}

- (UILabel *)threadTimestampLabel {
    if (!_threadTimestampLabel) {
        _threadTimestampLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _threadTimestampLabel.backgroundColor = [UIColor clearColor];
        _threadTimestampLabel.font = [[RCKitConfig defaultConfig].font fontOfAnnotationLevel];
        _threadTimestampLabel.textColor =
            RCDynamicColor(@"text_secondary_color", @"0x7C838E", @"0xFFFFFF99");
        _threadTimestampLabel.hidden = YES;
    }
    return _threadTimestampLabel;
}

- (UIView *)threadSeparatorView {
    if (!_threadSeparatorView) {
        _threadSeparatorView = [[UIView alloc] initWithFrame:CGRectZero];
        _threadSeparatorView.backgroundColor =
            RCDynamicColor(@"thread_detail_separator_color", @"0xE3E7EA", @"0xFFFFFF1A");
        _threadSeparatorView.hidden = YES;
    }
    return _threadSeparatorView;
}

- (UIView *)statusContentView{
    if (!_statusContentView) {
        _statusContentView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, StatusContentViewWidth, StatusContentViewWidth)];
        _statusContentView.backgroundColor = [UIColor clearColor];
    }
    return _statusContentView;
}

- (RCContentView *)messageContentView{
    if (!_messageContentView) {
        _messageContentView = [[RCContentView alloc] init];
        UILongPressGestureRecognizer *longPress =
        [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(longPressedMessageContentView:)];
        longPress.delegate = self;
        [_messageContentView addGestureRecognizer:longPress];

        UITapGestureRecognizer *tap =
            [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleMessageContentViewTap:)];
        tap.numberOfTapsRequired = 1;
        tap.numberOfTouchesRequired = 1;
        tap.delegate = self;
        [_messageContentView addGestureRecognizer:tap];
        _messageContentView.userInteractionEnabled = YES;
    }
    return _messageContentView;
}

- (RCReferencedContentView *)quoteCardView {
    if (!_quoteCardView) {
        _quoteCardView = [[RCReferencedContentView alloc] init];
        _quoteCardView.delegate = self;
        _quoteCardView.hidden = YES;
    }
    return _quoteCardView;
}

- (RCThreadReplyCountView *)threadReplyCountView {
    if (!_threadReplyCountView) {
        _threadReplyCountView = [[RCThreadReplyCountView alloc] initWithFrame:CGRectZero];
        _threadReplyCountView.hidden = YES;
        [_threadReplyCountView addTarget:self
                                  action:@selector(didTapThreadReplyCountView:)
                        forControlEvents:UIControlEventTouchUpInside];
    }
    return _threadReplyCountView;
}

- (RCMessageReactionView *)messageReactionView {
    if (!_messageReactionView) {
        _messageReactionView = [[RCMessageReactionView alloc] initWithFrame:CGRectZero];
        _messageReactionView.delegate = self;
        _messageReactionView.hidden = YES;
    }
    return _messageReactionView;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch {
    if ([touch.view isDescendantOfView:self.messageReactionView]) {
        if ([gestureRecognizer isKindOfClass:[UILongPressGestureRecognizer class]]) {
            return ![self isTouchViewInMessageReactionItem:touch.view];
        }
        return NO;
    }
    return YES;
}

- (BOOL)isTouchViewInMessageReactionItem:(UIView *)touchView {
    UIView *view = touchView;
    while (view && view != self.messageReactionView) {
        if ([view isKindOfClass:[RCMessageReactionItemView class]]) {
            return YES;
        }
        view = view.superview;
    }
    return NO;
}

#pragma mark - RCMessageReactionViewInternalDelegate

- (void)messageReactionView:(RCMessageReactionView *)reactionView didTapReaction:(RCMessageReaction *)reaction message:(RCMessageModel *)message {
    if ([self.delegate respondsToSelector:@selector(messageCell:didTapMessageReaction:message:)]) {
        [self.delegate messageCell:self didTapMessageReaction:reaction message:message];
    }
}

- (void)messageReactionView:(RCMessageReactionView *)reactionView didTapReactionDetail:(RCMessageReaction *)reaction message:(RCMessageModel *)message {
    if ([self.delegate respondsToSelector:@selector(messageCell:didTapMessageReactionDetail:message:)]) {
        [self.delegate messageCell:self didTapMessageReactionDetail:reaction message:message];
    }
}

- (RCBaseImageView *)bubbleBackgroundView{
    if (!_bubbleBackgroundView) {
        _bubbleBackgroundView = [[RCBaseImageView alloc] initWithFrame:CGRectZero];
        [self.messageContentView addSubview:self.bubbleBackgroundView];
    }
    return _bubbleBackgroundView;
}

#pragma mark - Edit

- (UIView *)editStatusContentView {
    if (!_editStatusContentView) {
        _editStatusContentView = [[UIView alloc] init];
        _editStatusContentView.hidden = YES;
    }
    return _editStatusContentView;
}

- (RCCircularLoadingView *)editCircularLoadingView {
    if (!_editCircularLoadingView) {
        _editCircularLoadingView = [[RCCircularLoadingView alloc] init];
        _editCircularLoadingView.hidden = YES;
    }
    return _editCircularLoadingView;
}

- (UILabel *)editStatusLabel {
    if (!_editStatusLabel) {
        _editStatusLabel = [[UILabel alloc] init];
        _editStatusLabel.font = [[RCKitConfig defaultConfig].font fontOfAnnotationLevel];
        _editStatusLabel.textColor = RCDynamicColor(@"primary_color", @"0x007AFF", @"0x007AFF");
        _editStatusLabel.textAlignment = NSTextAlignmentRight;
        _editStatusLabel.hidden = YES;
        _editStatusLabel.numberOfLines = 1;
        _editStatusLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    }
    return _editStatusLabel;
}

- (UIButton *)editRetryButton {
    if (!_editRetryButton) {
        NSString *title = [NSString stringWithFormat:@" %@", RCLocalizedString(@"MessageEditFailed")];
        _editRetryButton = [[UIButton alloc] init];
        [_editRetryButton setImage:RCDynamicImage(@"conversation_msg_edit_retry_img", @"edit_retry") forState:UIControlStateNormal];
        [_editRetryButton setTitle:title forState:UIControlStateNormal];
        [_editRetryButton setTitleColor:RCDynamicColor(@"hint_color", @"0xFF5A50", @"0xFF5A50") forState:UIControlStateNormal];
        _editRetryButton.titleLabel.font = [[RCKitConfig defaultConfig].font fontOfAnnotationLevel];
        [_editRetryButton addTarget:self action:@selector(edit_didTapEditRetryButton:) forControlEvents:UIControlEventTouchUpInside];
        _editRetryButton.hidden = YES;
    }
    return _editRetryButton;
}

- (RCReadReceiptProgressView *)receiptProgressView {
    if (!_receiptProgressView) {
        _receiptProgressView = [[RCReadReceiptProgressView alloc] init];
        _receiptProgressView.hidden = YES;
        _receiptProgressView.userInteractionEnabled = YES;
        UITapGestureRecognizer *tapGesture = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(didTapReceiptStatusView:)];
        [_receiptProgressView addGestureRecognizer:tapGesture];
    }
    return _receiptProgressView;
}

@end
