//
//  RCConversationViewController+internal.h
//  RongIMKit
//
//  Created by 张改红 on 2020/12/23.
//  Copyright © 2020 RongCloud. All rights reserved.
//

#ifndef RCConversationViewController_internal_h
#define RCConversationViewController_internal_h

#import "RCConversationViewController.h"

@class RCConversationVCUtil;
@class RCConversationDataSource;
@class RCConversationCSUtil;
@class RCConversationCollectionViewHeader;
@class RCConversationLayoutScrollPosition;
@class RCReferenceInputBarView;

@interface RCConversationViewController ()
@property (nonatomic, strong, readonly) RCConversationVCUtil *util;
@property (nonatomic, strong, readonly) RCConversationDataSource *dataSource;
@property (nonatomic, strong, readonly) RCConversationCSUtil *csUtil;
@property (nonatomic, strong, readonly) RCConversationCollectionViewHeader *collectionViewHeader;
@property (nonatomic, assign, readonly) BOOL isConversationAppear;
@property (nonatomic, assign) BOOL sendMsgAndNeedScrollToBottom;
@property (nonatomic, assign) BOOL threadShouldScrollToBottomAfterSend;
@property (nonatomic, assign) BOOL threadShouldFollowNewIncomingMessages;
@property (nonatomic, assign) BOOL isTouchScrolled;
@property (nonatomic, copy) NSString *threadParentId;
@property (nonatomic, copy) NSString *threadLocatedMessageUId;
@property (nonatomic, assign) BOOL threadShowInConversation;
@property (nonatomic, assign) BOOL isThreadMessageDetail;
@property (atomic, assign) BOOL threadWaitingForRetry;
@property (nonatomic, strong) RCMessage *threadParentMessage;
@property (nonatomic, assign) int32_t threadParentStatus;
@property (nonatomic, assign) NSInteger threadReplyCount;
@property (nonatomic, strong, readonly) RCReferenceInputBarView *activeReferenceInputBarView;

- (void)updateUnreadMsgCountLabel;
- (void)voiceMessageListened:(NSNotification *)notification;
- (RCConversationLayoutScrollPosition *)captureConversationScrollPosition;
- (void)restoreConversationScrollPosition:(RCConversationLayoutScrollPosition *)position;
- (void)clearConversationUnreadStatus;
- (void)clearConversationUnreadStatusBeforeTimestamp:(long long)timestamp;
- (void)updateForMessageSendSuccess:(RCMessage *)message;
- (void)fetchPublicServiceProfile;
- (void)setupUnReadMessageView;
- (void)updateMessageReactionSummaries:(NSDictionary<NSString *, NSArray<RCMessageReaction *> *> *)reactionsMap;
- (NSDictionary *)getDraftExtraInfo;
- (void)didSetDraft:(NSDictionary *)info;
- (void)openThreadMessageDetailWithParentModel:(RCMessageModel *)parentModel
                                targetReplyModel:(nullable RCMessageModel *)targetReplyModel;
- (void)rc_threadMessageResultDidLoad:(RCThreadMessageResult *)result;
- (void)rc_updateThreadParentWithResult:(RCThreadMessageResult *)result;
- (void)rc_threadMessageLoadDidFail:(RCErrorCode)errorCode isInitial:(BOOL)isInitial;
- (void)rc_threadMessageReplyDidUpdate:(RCMessage *)reply;
- (void)rc_threadMessageCountDidUpdateWithUserInfo:(NSDictionary *)userInfo;
- (void)rc_refreshThreadCountCellsForModels:(NSArray<RCMessageModel *> *)models;
- (void)rc_threadMessageDataSourceDidUpdate;
- (void)rc_reloadThreadMessages;
- (BOOL)rc_isThreadMessageLocationProtected;
- (BOOL)rc_scrollToThreadLocatedMessageIfLoaded;
- (void)rc_failThreadMessageLocation;
- (nullable Class)rc_registeredMessageCellClassForModel:(RCMessageModel *)model;
- (RCMessageBaseCell *)rc_messageCellForModel:(RCMessageModel *)model width:(CGFloat)width;
- (void)deleteMessage:(RCMessageModel *)model memoryOnly:(BOOL)memoryOnly;
- (void)createChatSessionInputBarControl;
- (float)getSafeAreaExtraBottomHeight;
- (void)inputTextViewDidChange:(UITextView *)textView;
- (void)inputTextViewDidChangeOnEndVoiceTransfer:(UITextView *)inputTextView;
- (nullable RCMessageModel *)rc_threadReplyQuoteParentModel;
- (void)removeReferencingView;
- (void)showReferenceInputBarView:(RCReferenceInputBarView *)referenceView size:(CGSize)size;
- (void)dismissReferencingView:(RCReferencingView *)referencingView;
- (RCMessageModel *)translationModelForMessageID:(NSInteger)messageId;
- (void)uploadTranslationByModel:(RCMessageModel *)model;
@end

#endif /* RCConversationViewController_internal_h */
