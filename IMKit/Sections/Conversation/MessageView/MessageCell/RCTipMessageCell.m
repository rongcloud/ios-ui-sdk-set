//
//  RCTipMessageCell.m
//  RongIMKit
//
//  Created by xugang on 15/1/29.
//  Copyright (c) 2015年 RongCloud. All rights reserved.
//

#import "RCTipMessageCell.h"
#import "RCKitUtility.h"
#import "RCUserInfoCacheManager.h"
#import "RCKitCommonDefine.h"
#import "RCReeditMessageManager.h"
#import "RCKitConfig.h"
#import "RCMessageCell.h"
#import "RCloudImageView.h"
#import "RCInfoNotificationCenter.h"
#import <RongDiscussion/RongDiscussion.h>

static const CGFloat RCTipHorizontalPadding = 10.0;
static const CGFloat RCTipEditInset = 7.0;

@interface RCTipMessageCell () <RCAttributedLabelDelegate, UIGestureRecognizerDelegate>

@property (nonatomic, strong) NSMutableSet *relatedUserIdList;

@property (nonatomic, strong) UILabel *reeditLabel;
@property (nonatomic, strong) RCloudImageView *threadPortraitImageView;
@property (nonatomic, strong) UILabel *threadNicknameLabel;
@property (nonatomic, assign) BOOL threadRecallStyle;

- (void)removeRecallObservers;
- (BOOL)isCurrentThreadRecallModel:(RCMessageModel *)model
                         messageId:(long)messageId
                       messageUId:(NSString *)messageUId;
- (void)refreshThreadRecallWithModel:(RCMessageModel *)model
                           messageId:(long)messageId
                         messageUId:(NSString *)messageUId;

@end

@implementation RCTipMessageCell
#pragma mark - Life Cycle
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        [self.baseContentView addSubview:self.tipMessageLabel];
        [self.baseContentView addSubview:self.threadPortraitImageView];
        [self.baseContentView addSubview:self.threadNicknameLabel];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [self removeRecallObservers];
    [self.reeditLabel removeFromSuperview];
    self.threadRecallStyle = NO;
    self.relatedUserIdList = nil;
    self.model = nil;
    [self.tipMessageLabel setText:nil dataDetectorEnabled:NO];
    self.threadNicknameLabel.text = nil;
    [self.threadPortraitImageView setImageURL:nil];
    [self updateThreadRecallVisibility];
}

#pragma mark - Super Methods
+ (CGSize)sizeForMessageModel:(RCMessageModel *)model
      withCollectionViewWidth:(CGFloat)collectionViewWidth
         referenceExtraHeight:(CGFloat)extraHeight {
    BOOL threadRecall = [self isThreadRecallModel:model];
    CGFloat editWidth = threadRecall && [self reeditIntervalForModel:model] > 0 ? [self reeditTitleWidth] : 0;
    CGSize size = [self tipSizeForText:[self tipTextForModel:model] model:model
                        containerWidth:collectionViewWidth editWidth:editWidth];
    if (threadRecall) {
        extraHeight = BASE_CONTENT_VIEW_BOTTOM + (model.threadParentStyle ? RCThreadDetailParentContentTop : 0);
    }
    return CGSizeMake(collectionViewWidth, size.height + extraHeight);
}

+ (BOOL)isThreadRecallModel:(RCMessageModel *)model {
    return model.threadDetailStyle && [model.content isKindOfClass:[RCRecallNotificationMessage class]];
}

+ (NSString *)tipTextForModel:(RCMessageModel *)model {
    if ([self isThreadRecallModel:model] && !((RCRecallNotificationMessage *)model.content).operatorId.length) {
        return RCLocalizedString(@"ThreadParentRecalled");
    }
    return [RCKitUtility formatMessage:model.content targetId:model.targetId conversationType:model.conversationType
                         isAllMessage:YES];
}

+ (CGFloat)reeditTitleWidth {
    return [RCKitUtility getTextDrawingSize:RCLocalizedString(@"RecallEdit")
                                        font:[[RCKitConfig defaultConfig].font fontOfFourthLevel]
                             constrainedSize:CGSizeMake([self getMaxLabelWidth], MAXFLOAT)].width;
}

+ (CGSize)tipSizeForText:(NSString *)text
                   model:(RCMessageModel *)model
          containerWidth:(CGFloat)containerWidth
               editWidth:(CGFloat)editWidth {
    CGFloat padding = RCTipHorizontalPadding * 2 + editWidth;
    CGFloat maxWidth = [self getMaxLabelWidth] + padding;
    if ([self isThreadRecallModel:model]) {
        CGFloat contentInset = model.threadParentStyle ? RCThreadDetailContentInset : RCThreadDetailPortraitViewEdgeSpace;
        maxWidth = MIN(maxWidth, MAX(containerWidth - contentInset - RCThreadDetailContentViewTrailingInset, 0));
    }
    CGSize textSize = [RCKitUtility getTextDrawingSize:text
                                                  font:[[RCKitConfig defaultConfig].font fontOfFourthLevel]
                                       constrainedSize:CGSizeMake(MAX(maxWidth - padding, 0), MAXFLOAT)];
    return CGSizeMake(MIN(ceilf(textSize.width) + padding, maxWidth), ceilf(textSize.height) + 6);
}

- (void)setDataModel:(RCMessageModel *)model {
    [super setDataModel:model];

    [self.reeditLabel removeFromSuperview];
    RCMessageContent *content = model.content;
    self.relatedUserIdList = [self getRelatedUserIdList:content];

    [self removeRecallObservers];

    self.threadRecallStyle = [[self class] isThreadRecallModel:model];
    [self updateThreadRecallVisibility];
    NSString *text = [[self class] tipTextForModel:model];
    BOOL canReedit = [content isMemberOfClass:[RCRecallNotificationMessage class]] && [self canReeditMessage];
    if (canReedit) {
        self.reeditLabel.font = self.tipMessageLabel.font;
        [self.tipMessageLabel addSubview:self.reeditLabel];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(updateRecallStatus:)
                                                     name:RCKitNeedUpdateRecallStatusNotification
                                                   object:nil];
    }
    if (self.threadRecallStyle) {
        if (canReedit) {
            [[NSNotificationCenter defaultCenter] addObserver:self
                                                     selector:@selector(updateRecallStatus:)
                                                         name:UIApplicationWillEnterForegroundNotification
                                                       object:nil];
        }
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(onThreadRecallUserInfoUpdate:)
                                                     name:RCKitDispatchUserInfoUpdateNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(onThreadRecallUserInfoUpdate:)
                                                     name:RCKitDispatchGroupUserInfoUpdateNotification
                                                   object:nil];
        [self.tipMessageLabel setText:text dataDetectorEnabled:!canReedit];
        if (model.threadParentStyle && model.senderUserId.length) {
            [self configureThreadParentInfoWithModel:model];
        }
        [self setNeedsLayout];
        return;
    }

    self.tipMessageLabel.text = canReedit ? [NSString stringWithFormat:@"  %@", text] : text;
    [self layoutTipForText:text];
}

- (void)updateThreadRecallVisibility {
    BOOL showSender = self.threadRecallStyle && self.model.threadParentStyle && self.model.senderUserId.length;
    self.threadPortraitImageView.hidden = !showSender;
    self.threadNicknameLabel.hidden = !showSender;
}

- (void)configureThreadParentInfoWithModel:(RCMessageModel *)model {
    NSString *senderId = model.senderUserId;
    RCCoreClient *coreClient = [RCCoreClient sharedCoreClient];
    RCUserInfo *userInfo = nil;
    if ([senderId isEqualToString:coreClient.currentUserInfo.userId]) {
        userInfo = coreClient.currentUserInfo;
    } else if (model.conversationType == ConversationType_GROUP && model.targetId.length > 0) {
        userInfo = [[RCUserInfoCacheManager sharedManager] getUserInfo:senderId inGroupId:model.targetId];
    } else {
        userInfo = [[RCUserInfoCacheManager sharedManager] getUserInfo:senderId];
    }
    NSURL *portraitURL = userInfo.portraitUri.length > 0 ? [NSURL URLWithString:userInfo.portraitUri] : nil;
    [self.threadPortraitImageView setImageURL:portraitURL];
    NSString *senderName = [RCKitUtility getDisplayName:userInfo];
    self.threadNicknameLabel.text = senderName.length > 0 ? senderName : senderId;
}

- (void)removeRecallObservers {
    [[NSNotificationCenter defaultCenter] removeObserver:self name:RCKitNeedUpdateRecallStatusNotification object:nil];
    [[NSNotificationCenter defaultCenter] removeObserver:self name:UIApplicationWillEnterForegroundNotification object:nil];
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                     name:RCKitDispatchUserInfoUpdateNotification
                                                   object:nil];
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                     name:RCKitDispatchGroupUserInfoUpdateNotification
                                                   object:nil];
}

- (BOOL)isCurrentThreadRecallModel:(RCMessageModel *)model
                         messageId:(long)messageId
                       messageUId:(NSString *)messageUId {
    if (!self.threadRecallStyle || self.model != model || ![[self class] isThreadRecallModel:model]) {
        return NO;
    }
    if (self.model.messageId != messageId) {
        return NO;
    }
    return messageUId.length == 0 || [self.model.messageUId isEqualToString:messageUId];
}

- (void)onThreadRecallUserInfoUpdate:(NSNotification *)notification {
    NSDictionary *userInfo = notification.object;
    RCMessageModel *model = self.model;
    if (![[self class] isThreadRecallModel:model]) {
        return;
    }
    if ([notification.name isEqualToString:RCKitDispatchGroupUserInfoUpdateNotification] &&
        (model.conversationType != ConversationType_GROUP || ![model.targetId isEqualToString:userInfo[@"inGroupId"]])) {
        return;
    }
    RCRecallNotificationMessage *recall = (RCRecallNotificationMessage *)model.content;
    NSString *userId = userInfo[@"userId"];
    BOOL isParentSender = model.threadParentStyle && [model.senderUserId isEqualToString:userId];
    if (!userId.length || (!isParentSender && ![recall.operatorId isEqualToString:userId])) {
        return;
    }

    long messageId = model.messageId;
    NSString *messageUId = [model.messageUId copy];
    dispatch_async(dispatch_get_main_queue(), ^{
        [self refreshThreadRecallWithModel:model messageId:messageId messageUId:messageUId];
    });
}

- (void)refreshThreadRecallWithModel:(RCMessageModel *)model
                           messageId:(long)messageId
                         messageUId:(NSString *)messageUId {
    if (![self isCurrentThreadRecallModel:model messageId:messageId messageUId:messageUId]) {
        return;
    }

    [self setDataModel:model];
    model.cellSize = CGSizeZero;
    [self setNeedsLayout];

    UICollectionView *collectionView = nil;
    UIView *view = self.superview;
    while (view) {
        if ([view isKindOfClass:[UICollectionView class]]) {
            collectionView = (UICollectionView *)view;
            break;
        }
        view = view.superview;
    }
    [collectionView.collectionViewLayout invalidateLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (self.threadRecallStyle) {
        [self layoutTipForText:self.tipMessageLabel.text];
    }
}

- (void)layoutTipForText:(NSString *)text {
    CGFloat width = CGRectGetWidth(self.baseContentView.bounds);
    BOOL isParent = self.threadRecallStyle && self.model.threadParentStyle;
    BOOL isRTL = [RCKitUtility isRTL];
    CGFloat editWidth = self.reeditLabel.superview ? [[self class] reeditTitleWidth] : 0;
    CGSize bubbleSize = [[self class] tipSizeForText:text model:self.model containerWidth:width editWidth:editWidth];
    CGFloat bubbleX = (width - bubbleSize.width) / 2;
    CGFloat bubbleY = 0;
    if (isParent) {
        [self layoutThreadParentInfoWithWidth:width];
        bubbleX = isRTL ? width - RCThreadDetailContentInset - bubbleSize.width : RCThreadDetailContentInset;
        bubbleY = RCThreadDetailParentContentTop;
    } else if (self.threadRecallStyle) {
        self.baseContentView.frame = self.contentView.bounds;
        bubbleY = (CGRectGetHeight(self.baseContentView.bounds) - bubbleSize.height) / 2;
    }
    self.tipMessageLabel.frame = CGRectMake(bubbleX, bubbleY, bubbleSize.width, bubbleSize.height);
    BOOL alignLeading = isParent || editWidth > 0;
    self.tipMessageLabel.textAlignment = alignLeading ? (isRTL ? NSTextAlignmentRight : NSTextAlignmentLeft)
                                                     : NSTextAlignmentCenter;
    UIEdgeInsets insets = UIEdgeInsetsMake(0.5, 0.5, 0.5, 0.5);
    if (self.threadRecallStyle && alignLeading) {
        insets.left = RCTipHorizontalPadding + (isRTL ? editWidth : 0);
        insets.right = RCTipHorizontalPadding + (isRTL ? 0 : editWidth);
    }
    self.tipMessageLabel.marginInsets = insets;
    if (editWidth > 0) {
        CGFloat editX = isRTL ? RCTipEditInset : bubbleSize.width - RCTipEditInset - editWidth;
        self.reeditLabel.frame = self.threadRecallStyle ? CGRectMake(editX, 0, editWidth, bubbleSize.height)
                                                       : CGRectMake(editX, 1, editWidth, 22);
    }
}

- (void)layoutThreadParentInfoWithWidth:(CGFloat)width {
    CGFloat edgeInset = RCThreadDetailPortraitViewEdgeSpace;
    CGFloat trailingInset = RCThreadDetailContentViewTrailingInset;
    CGFloat portraitSize = RCThreadDetailPortraitViewSize;
    CGFloat contentInset = RCThreadDetailContentInset;
    BOOL isRTL = [RCKitUtility isRTL];

    CGFloat portraitX = isRTL ? width - edgeInset - portraitSize : edgeInset;
    self.threadPortraitImageView.frame = CGRectMake(portraitX, RCThreadDetailParentPortraitViewTop, portraitSize, portraitSize);
    self.threadPortraitImageView.layer.cornerRadius = portraitSize / 2.0;
    self.threadNicknameLabel.frame = CGRectMake(isRTL ? trailingInset : contentInset, RCThreadDetailParentNameTop,
                                                MAX(width - contentInset - trailingInset, 0), NameHeight);
    self.threadNicknameLabel.textAlignment = isRTL ? NSTextAlignmentRight : NSTextAlignmentLeft;
}

#pragma mark - RCAttributedLabelDelegate

- (void)attributedLabel:(RCAttributedLabel *)label didSelectLinkWithURL:(NSURL *)url {
    NSString *urlString = [url absoluteString];
    urlString = [RCKitUtility checkOrAppendHttpForUrl:urlString];
    if ([self.delegate respondsToSelector:@selector(didTapUrlInMessageCell:model:)]) {
        [self.delegate didTapUrlInMessageCell:urlString model:self.model];
        return;
    }
}

- (void)attributedLabel:(RCAttributedLabel *)label didSelectLinkWithAddress:(NSDictionary *)addressComponents {
}

- (void)attributedLabel:(RCAttributedLabel *)label didSelectLinkWithPhoneNumber:(NSString *)phoneNumber {
    if (!phoneNumber) {
        DebugLog(@"didSelectLinkWithPhoneNumber phoneNumber is nil");
        return;
    }
    NSString *number = [@"tel://" stringByAppendingString:phoneNumber];
    if ([self.delegate respondsToSelector:@selector(didTapPhoneNumberInMessageCell:model:)]) {
        [self.delegate didTapPhoneNumberInMessageCell:number model:self.model];
        return;
    }
}

- (void)attributedLabel:(RCAttributedLabel *)label didTapLabel:(NSString *)content {
    if ([self.delegate respondsToSelector:@selector(didTapMessageCell:)]) {
        [self.delegate didTapMessageCell:self.model];
    }
}

#pragma mark - Private Methods
+ (CGFloat)getMaxLabelWidth{
    return SCREEN_WIDTH - 30 * 2;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer
    shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    return self.threadRecallStyle && [otherGestureRecognizer isKindOfClass:UITapGestureRecognizer.class] &&
        otherGestureRecognizer.delegate == (id)self.delegate;
}

- (void)reeditAction:(UITapGestureRecognizer *)gestureRecognizer {
    if ([gestureRecognizer state] != UIGestureRecognizerStateEnded) {
        return;
    }
    if (self.threadRecallStyle && [[self class] reeditIntervalForModel:self.model] <= 0) {
        [self refreshThreadRecallWithModel:self.model messageId:self.model.messageId messageUId:self.model.messageUId];
        return;
    }
    if ([self.delegate respondsToSelector:@selector(didTapReedit:)]) {
        [self.delegate didTapReedit:self.model];
    }
}

- (NSMutableSet *)getRelatedUserIdList:(RCMessageContent *)content {
    if ([content isKindOfClass:[RCDiscussionNotificationMessage class]]) {
        RCDiscussionNotificationMessage *messageContent = (RCDiscussionNotificationMessage *)content;
        NSMutableSet *relatedUserIdList = [[NSMutableSet alloc] init];
        if (messageContent.operatorId) {
            [relatedUserIdList addObject:messageContent.operatorId];
        }

        if (messageContent.type == RCInviteDiscussionNotification ||
            messageContent.type == RCRemoveDiscussionMemberNotification) {
            NSArray *targetUserList = [[messageContent.extension
                stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]
                componentsSeparatedByString:@","];
            if (targetUserList && targetUserList.count > 0) {
                [relatedUserIdList addObjectsFromArray:targetUserList];
            }
        }
        return relatedUserIdList;
    } else if ([content isKindOfClass:[RCRecallNotificationMessage class]]) {
        RCRecallNotificationMessage *messageContent = (RCRecallNotificationMessage *)content;
        NSMutableSet *relatedUserIdList = [[NSMutableSet alloc] init];
        if (messageContent.operatorId) {
            [relatedUserIdList addObject:messageContent.operatorId];
        }
        return relatedUserIdList;
    } else {
        return nil;
    }
}

- (void)onUserInfoUpdate:(NSNotification *)notification {
    NSDictionary *userInfoDic = notification.object;

    //    RCUserInfo *userInfo = userInfoDic[@"userInfo"];
    if ([self.relatedUserIdList containsObject:userInfoDic[@"userId"]]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self setDataModel:self.model];
        });
    }
}

- (void)updateRecallStatus:(NSNotification *)notification {
    RCMessageModel *model = self.model;
    long messageId = model.messageId;
    if ([notification.name isEqualToString:RCKitNeedUpdateRecallStatusNotification] &&
        [notification.object[@"messageId"] longValue] != messageId) {
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.threadRecallStyle) {
            [self refreshThreadRecallWithModel:model messageId:messageId messageUId:model.messageUId];
        } else if (self.model == model) {
            [self setDataModel:model];
        }
    });
}

// 判断是否可以重新编辑，可编辑时间从 RCIM 中的 reeditDuration 获取
+ (long long)reeditIntervalForModel:(RCMessageModel *)model {
    RCRecallNotificationMessage *recallMessage = (RCRecallNotificationMessage *)model.content;
    if (model.messageDirection != MessageDirection_SEND || ![recallMessage isKindOfClass:RCRecallNotificationMessage.class] ||
        recallMessage.recallActionTime <= 0) {
        return 0;
    }
    if (model.threadDetailStyle) {
        NSString *currentUserId = [RCCoreClient sharedCoreClient].currentUserInfo.userId;
        if (!currentUserId.length || ![recallMessage.operatorId isEqualToString:currentUserId] ||
            ![model.senderUserId isEqualToString:currentUserId] || recallMessage.isAdmin || recallMessage.isDelete ||
            ![recallMessage.originalObjectName isEqualToString:[RCTextMessage getObjectName]] || !recallMessage.recallContent.length) {
            return 0;
        }
    }
    long long cTime = [[NSDate date] timeIntervalSince1970] * 1000;
    long long interval = cTime - recallMessage.recallActionTime;
    NSUInteger reeditDuration = RCKitConfigCenter.message.reeditDuration * 1000;
    if (interval < 0 || reeditDuration == 0 || interval > reeditDuration) {
        return 0;
    }
    return model.threadDetailStyle ? MAX(interval, 1) : interval;
}

- (BOOL)canReeditMessage {
    long long interval = [[self class] reeditIntervalForModel:self.model];
    if (interval <= 0) {
        return NO;
    }
    [[RCReeditMessageManager defaultManager] addReeditDuration:interval messageId:self.model.messageId];
    return YES;
}

#pragma mark - Getter
- (RCTipLabel *)tipMessageLabel{
    if (!_tipMessageLabel) {
        _tipMessageLabel = [RCTipLabel greyTipLabel];
        _tipMessageLabel.backgroundColor = RCDynamicColor(@"common_background_color", @"0xc9c9c9", @"0x232323");
        _tipMessageLabel.textColor = RCDynamicColor(@"text_secondary_color", @"0xffffff", @"0x707070");
        _tipMessageLabel.delegate = self;
        _tipMessageLabel.userInteractionEnabled = YES;
    }
    return _tipMessageLabel;
}

- (RCloudImageView *)threadPortraitImageView {
    if (!_threadPortraitImageView) {
        _threadPortraitImageView =
            [[RCloudImageView alloc] initWithPlaceholderImage:RCDynamicImage(@"conversation-list_cell_portrait_msg_img",
                                                                             @"default_portrait_msg")];
        _threadPortraitImageView.contentMode = UIViewContentModeScaleAspectFill;
        _threadPortraitImageView.layer.masksToBounds = YES;
    }
    return _threadPortraitImageView;
}

- (UILabel *)threadNicknameLabel {
    if (!_threadNicknameLabel) {
        _threadNicknameLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _threadNicknameLabel.font = [[RCKitConfig defaultConfig].font fontOfAnnotationLevel];
        _threadNicknameLabel.textColor = RCDynamicColor(@"text_secondary_color", @"0x7C838E", @"0xFFFFFF99");
        _threadNicknameLabel.textAlignment = NSTextAlignmentLeft;
        _threadNicknameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    }
    return _threadNicknameLabel;
}

- (UILabel *)reeditLabel{
    if (!_reeditLabel) {
        _reeditLabel = [[UILabel alloc] init];
        _reeditLabel.text = RCLocalizedString(@"RecallEdit");
        _reeditLabel.userInteractionEnabled = YES;
        _reeditLabel.accessibilityTraits = UIAccessibilityTraitButton;
        _reeditLabel.textColor = RCDynamicColor(@"primary_color", @"0x0099ff", @"0x0099ff");
        _reeditLabel.font = [[RCKitConfig defaultConfig].font fontOfFourthLevel];
        UITapGestureRecognizer *tapGestureRecognizer =
            [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(reeditAction:)];
        tapGestureRecognizer.delegate = self;
        [_reeditLabel addGestureRecognizer:tapGestureRecognizer];
    }
    return _reeditLabel;
}

@end
