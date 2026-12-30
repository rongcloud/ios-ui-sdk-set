//
//  RCConversationDataSource.m
//  RongIMKit
//
//  Created by Sin on 2020/7/6.
//  Copyright © 2020 RongCloud. All rights reserved.
//

#import "RCConversationDataSource.h"
#import <RongIMLibCore/RongIMLibCore.h>
#import "RCMessageModel.h"
#import "RCConversationViewController.h"
#import "RCKitConfig.h"
#import "RCKitUtility.h"
#import "RCConversationVCUtil.h"
#import "RCConversationCSUtil.h"
#import "RCCustomerServiceMessageModel.h"
#import "RCConversationCollectionViewHeader.h"
#import "RCConversationViewLayout.h"
#import "RCOldMessageNotificationMessage.h"
#import "RCIM.h"
#import "RCKitCommonDefine.h"
#import "RCMessageCell.h"
#import <RongChatRoom/RongChatRoom.h>
#import <RongIMLibCore/RCRecallNotificationMessage.h>
#import "RCConversationViewController+internal.h"
#import "RCAlertView.h"
#import "RCStreamMessageCell.h"
#import "RCConversationDataSource+Edit.h"
#import "RCConversationDataSource+RRS.h"
#import "RCConversationViewController+RRS.h"
#import "RCMenuController.h"
#import "RCRRSUtil.h"
#import "RCMessageReactionSummaryLoader.h"
#import "RCThreadMessageManager.h"
#import "RCThreadMessageDetailViewController.h"

@interface RCConversationViewController (MessageReactionPreviewUserInfo)

- (void)rc_preloadMessageReactionPreviewUserInfosForModel:(RCMessageModel *)model;
- (void)rc_preloadMessageReactionPreviewUserInfosForModels:(NSArray<RCMessageModel *> *)models;

@end

typedef enum : NSUInteger {
    RCConversationLoadMessageVersion1,//消息先加载本地，本地加载完之后加载远端
    RCConversationLoadMessageVersion2,//使用消息断档方法异步加载
} RCConversationLoadMessageVersion;

#define COLLECTION_VIEW_REFRESH_CONTROL_HEIGHT 30
#define COLLECTION_VIEW_CELL_MAX_COUNT 3000
#define COLLECTION_VIEW_CELL_REMOVE_COUNT 200

static BOOL msgRoamingServiceAvailable = YES;
static NSString *const RCInternalRecallCommandObjectName = @"RC:RcCmd";
static const int64_t RCThreadMessageMaxTimestamp = 4102416000000LL;

static NSComparisonResult RCCompareThreadMessageModels(RCMessageModel *first, RCMessageModel *second) {
    if (first.sentTime != second.sentTime) {
        return first.sentTime < second.sentTime ? NSOrderedAscending : NSOrderedDescending;
    }
    if (first.messageId != second.messageId) {
        return first.messageId < second.messageId ? NSOrderedAscending : NSOrderedDescending;
    }
    return [(first.messageUId ?: @"") compare:(second.messageUId ?: @"")];
}

@interface RCConversationDataSource ()

@property (nonatomic, weak) RCConversationViewController *chatVC;
@property (nonatomic, strong) NSOperationQueue *appendMessageQueue;

@property (nonatomic, assign) BOOL loadHistoryMessageFromRemote;
@property (nonatomic, assign) BOOL isLoadingHistoryMessage;//是否正在加载历史消息

@property (nonatomic, assign) BOOL isShowingLastestMessage;//是否展示最新的消息

@property (nonatomic, assign) BOOL allMessagesAreLoaded; /// YES  表示所有消息都已加载完 NO 表示还有剩余消息
@property (nonatomic, assign) BOOL threadAfterHasMore;
@property (nonatomic, assign) BOOL threadCanFollowLoadedBottom;
@property (nonatomic, assign) int64_t threadBeforeTimestamp;
@property (nonatomic, assign) int64_t threadAfterTimestamp;
@property (nonatomic, assign) BOOL isIndicatorLoading;
@property (atomic, assign) NSUInteger threadHistoryRequestVersion;
@property (atomic, assign) BOOL threadInitialHistoryLoading;
@property (nonatomic, strong) NSMutableArray<RCMessage *> *pendingInitialThreadMessages;

@property (nonatomic, assign) long long recordTime;
@property (nonatomic, assign) long long showUnreadViewMessageId; //显示查看未读的消息 id

//会话页面的CollectionView Layout
@property (nonatomic, strong) RCConversationViewLayout *customFlowLayout;
@property (nonatomic, strong) RCMessage *firstUnreadMessage; //第一条未读消息,进入会话时存储起来，因为加载消息之后会改变所有消息的未读状态
@property (nonatomic, copy) void(^throttleReloadAction)(void);

@property (nonatomic, assign) RCConversationLoadMessageVersion loadMessageVersion;

@property (nonatomic, strong) RCMessageReactionSummaryLoader *messageReactionSummaryLoader;

- (void)replaceRecalledMessage:(nullable RCMessage *)recalledMsg
             fallbackMessageId:(long)recalledMsgId;

//是否因为点击@人按钮, 检查清空未读按钮
@property (nonatomic, assign) BOOL hideUnreadBtnForMentioned;

@end

@implementation RCConversationDataSource

#if DEBUG
- (void)rc_logThreadScroll:(NSString *)event {
    RCConversationViewController *chatVC = self.chatVC;
    if (![NSThread isMainThread] || !chatVC.isThreadMessageDetail || !chatVC.isViewLoaded) {
        return;
    }
    UICollectionView *collection = chatVC.conversationMessageCollectionView;
    CGFloat contentBottomInset = collection.contentInset.bottom;
    CGFloat adjustedBottomInset = contentBottomInset;
    if (@available(iOS 11.0, *)) {
        adjustedBottomInset = collection.adjustedContentInset.bottom;
    }
    CGFloat gap = collection.contentSize.height + contentBottomInset - CGRectGetMaxY(collection.bounds);
    NSString *line = [NSString stringWithFormat:
        @"[ThreadScroll] %.3f vc=%p %@ | y=%.2f height=%.2f content=%.2f inset=%.2f adjusted=%.2f gap=%.2f "
         "protected=%d locating=%d more=%d followLoaded=%d followReply=%d touch=%d dragging=%d decel=%d loading=%d send=%d count=%lu",
        NSDate.date.timeIntervalSince1970, chatVC, event, collection.contentOffset.y, collection.bounds.size.height,
        collection.contentSize.height, contentBottomInset, adjustedBottomInset, gap,
        [chatVC rc_isThreadMessageLocationProtected], chatVC.threadLocatedMessageUId.length > 0, self.threadAfterHasMore,
        self.threadCanFollowLoadedBottom, chatVC.threadShouldFollowNewIncomingMessages,
        chatVC.isTouchScrolled, collection.dragging, collection.decelerating, self.isLoadingHistoryMessage,
        chatVC.sendMsgAndNeedScrollToBottom, (unsigned long)chatVC.conversationDataRepository.count];
    static dispatch_queue_t logQueue;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        logQueue = dispatch_queue_create("cn.rongcloud.threadScrollLog", DISPATCH_QUEUE_SERIAL);
    });
    dispatch_async(logQueue, ^{
        NSLog(@"%@", line);
        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"RCThreadScroll.log"];
        unsigned long long size = [[NSFileManager.defaultManager attributesOfItemAtPath:path error:nil] fileSize];
        FILE *file = fopen(path.fileSystemRepresentation, size < 1024 * 1024 ? "a" : "w");
        if (file) {
            fprintf(file, "%s\n", line.UTF8String);
            fclose(file);
        }
    });
}
#endif

- (instancetype)init:(RCConversationViewController *)chatVC {
    self = [super init];
    if(self) {
        self.cachedReloadMessages = [NSMutableArray new];
        self.pendingInitialThreadMessages = [NSMutableArray array];
        self.chatVC = chatVC;
        self.loadHistoryMessageFromRemote = NO;
        self.allMessagesAreLoaded = NO;
        self.isShowingLastestMessage = YES;
        self.threadAfterHasMore = YES;
        self.customFlowLayout = [[RCConversationViewLayout alloc] init];
        self.isIndicatorLoading = NO;
        self.unreadNewMsgArr = [NSMutableArray new];

        self.appendMessageQueue = [NSOperationQueue new];
        self.appendMessageQueue.maxConcurrentOperationCount = 1;
        self.appendMessageQueue.name = @"cn.rongcloud.appendMessageQueue";
        self.messageReactionSummaryLoader = [[RCMessageReactionSummaryLoader alloc] init];
        self.unreadMentionedMessages = [[NSMutableArray alloc] init];
        self.loadMessageVersion = RCConversationLoadMessageVersion2;
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(streamMessageCellDidUpdate:) name:RCStreamMessageCellUpdateEndNotification object:nil];
    }
    return self;
}

#pragma mark - 消息数据源处理
- (void)getInitialMessage:(RCConversation *)conversation {
    if (self.chatVC.threadParentId.length > 0) {
        if (self.chatVC.threadWaitingForRetry) {
            return;
        }
        if ([RCThreadMessageManager isThreadMessageEnabled]) {
            [self loadThreadLatestHistoryMessage];
        } else {
            [self.chatVC rc_threadMessageLoadDidFail:RC_CHANNEL_INVALID isInitial:YES];
        }
        return;
    }
    if(self.chatVC.conversationType == ConversationType_CHATROOM) {
        //聊天室从服务器拉取消息，设置初始状态为为加载完成
        [self joinChatRoomIfNeed];
    }else {
        //非聊天室加载历史数据
        [self loadLatestHistoryMessage];
        self.chatVC.unReadMessage = conversation.unreadMessageCount;
        if (self.chatVC.unReadMessage) {
            [[RCCoreClient sharedCoreClient] getFirstUnreadMessage:self.chatVC.conversationType targetId:self.chatVC.targetId completion:^(RCMessage * _Nullable message) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    self.firstUnreadMessage = message;
                });
            }];
        }
        if((self.chatVC.conversationType == ConversationType_GROUP || self.chatVC.conversationType == ConversationType_DISCUSSION || self.chatVC.conversationType == ConversationType_ULTRAGROUP)) {
            if(RCKitConfigCenter.message.enableMessageMentioned) {
                self.chatVC.chatSessionInputBarControl.isMentionedEnabled = YES;
                self.chatVC.editInputBarControl.isMentionedEnabled = YES;
                if (conversation.hasUnreadMentioned) {
                    self.unreadMentionedMessages =
                        [[[RCCoreClient sharedCoreClient] getUnreadMentionedMessages:self.chatVC.conversationType targetId:self.chatVC.targetId] mutableCopy];
                }
            }
        }else if (self.chatVC.conversationType == ConversationType_CUSTOMERSERVICE) {
            [self.chatVC.csUtil startCustomerService];
        }else if(ConversationType_APPSERVICE == self.chatVC.conversationType ||
                 ConversationType_PUBLICSERVICE == self.chatVC.conversationType) {
            [self.chatVC fetchPublicServiceProfile];
        }
    }
}

- (BOOL)isInternalRecallCommandMessage:(RCMessage *)message {
    return [message.objectName isEqualToString:RCInternalRecallCommandObjectName];
}

- (BOOL)isInternalRecallCommandModel:(RCMessageModel *)model {
    return [model.objectName isEqualToString:RCInternalRecallCommandObjectName];
}

- (void)appendAndDisplayMessage:(RCMessage *)rcMessage {
    if (!rcMessage || [self isInternalRecallCommandMessage:rcMessage]) {
        return;
    }
    if (self.chatVC.isThreadMessageDetail) {
        NSUInteger requestVersion = self.threadHistoryRequestVersion;
        NSString *parentId = [self.chatVC.threadParentId copy];
        dispatch_main_async_safe(^{
            if (self.threadHistoryRequestVersion != requestVersion ||
                ![self.chatVC.threadParentId isEqualToString:parentId] ||
                (self.chatVC.threadWaitingForRetry && (!self.threadInitialHistoryLoading || ![self p_enableCurrentConversation:rcMessage])) ||
                (rcMessage.threadInfo.parentId.length > 0 && ![rcMessage.threadInfo.parentId isEqualToString:parentId])) {
                return;
            }
            if (self.threadInitialHistoryLoading) {
                RCThreadScrollLog(self, @"append.pendingInitial");
                [self appendThreadMessageImmediately:rcMessage requestVersion:requestVersion parentId:parentId];
                return;
            }
            RCMessageModel *model = [RCMessageModel modelWithMessage:rcMessage];
            [self configureThreadDetailModel:model];
            [self.chatVC.util figureOutLatestModel:model];
            [self.cachedReloadMessages addObject:model];
            self.throttleReloadAction();
        });
        return;
    }
    __weak typeof(self) ws = self;
    RCConversationViewController *chatVC = self.chatVC;
    [self.appendMessageQueue addOperationWithBlock:^{
        dispatch_async(dispatch_get_main_queue(), ^{
            @autoreleasepool {
                RCMessageModel *model = [RCMessageModel modelWithMessage:rcMessage];
                [ws configureThreadDetailModel:model];
                [chatVC.util figureOutLatestModel:model];
                if ([ws appendMessageModel:model]) {
                    [self.cachedReloadMessages addObject:model];
                    if (model.parentId.length > 0) {
                        DebugLog(@"[QuoteReference] queued thread reply, messageId:%ld, explicitQuote:%d, pendingCount:%lu",
                                 model.messageId, model.quoteInfo.messageUId.length > 0, (unsigned long)self.cachedReloadMessages.count);
                    }
                    ws.throttleReloadAction();
                }
            }
        });
        [NSThread sleepForTimeInterval:0.01];
    }];
}

- (void)appendThreadMessageImmediately:(RCMessage *)rcMessage
                        requestVersion:(NSUInteger)requestVersion
                             parentId:(NSString *)parentId {
    __weak typeof(self) weakSelf = self;
    dispatch_main_async_safe(^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || strongSelf.threadHistoryRequestVersion != requestVersion ||
            !strongSelf.chatVC.isThreadMessageDetail ||
            ![strongSelf.chatVC.threadParentId isEqualToString:parentId] ||
            (rcMessage.threadInfo.parentId.length > 0 && ![rcMessage.threadInfo.parentId isEqualToString:parentId])) {
            return;
        }
        if (strongSelf.threadInitialHistoryLoading) {
            [strongSelf.pendingInitialThreadMessages addObject:rcMessage];
            return;
        }
        if (strongSelf.chatVC.threadWaitingForRetry) {
            return;
        }
        RCMessageModel *model = [RCMessageModel modelWithMessage:rcMessage];
        [strongSelf configureThreadDetailModel:model];
        [strongSelf.chatVC.util figureOutLatestModel:model];
        NSUInteger previousCount = strongSelf.chatVC.conversationDataRepository.count;
        NSArray<RCMessageModel *> *addedModels = [strongSelf mergeThreadMessageModels:@[ model ]];
        if (addedModels.count <= 0) {
            if (strongSelf.chatVC.threadShouldScrollToBottomAfterSend) {
                strongSelf.threadCanFollowLoadedBottom = YES;
                strongSelf.chatVC.threadShouldScrollToBottomAfterSend = NO;
                [strongSelf.chatVC scrollToBottomAnimated:YES];
            }
            return;
        }
        [strongSelf rrs_fetchReadReceiptV5Info:addedModels];
        [strongSelf loadQuotedMessagesForModels:addedModels];
        [strongSelf loadThreadMessageCountsForModels:addedModels parentId:@""];
        [strongSelf.chatVC rc_preloadMessageReactionPreviewUserInfosForModels:addedModels];
        [strongSelf displayAddedThreadModels:addedModels previousCount:previousCount];
        [strongSelf scheduleLoadMessageReactionSummariesAfterBatchUpdateForModels:addedModels];
        [strongSelf.chatVC.util sendReadReceiptResponseForMessages:@[ rcMessage ]];
        if (strongSelf.chatVC.threadShouldScrollToBottomAfterSend) {
            strongSelf.threadCanFollowLoadedBottom = YES;
            strongSelf.chatVC.threadShouldScrollToBottomAfterSend = NO;
            [strongSelf.chatVC scrollToBottomAnimated:YES];
        }
    });
}

- (void)sortThreadMessageRepository {
    [self.chatVC.conversationDataRepository sortUsingComparator:^NSComparisonResult(RCMessageModel *obj1, RCMessageModel *obj2) {
        return RCCompareThreadMessageModels(obj1, obj2);
    }];
}

- (NSArray<RCMessageModel *> *)mergeThreadMessageModels:(NSArray<RCMessageModel *> *)models {
    if (models.count == 0) {
        return @[];
    }
    NSMutableSet<NSString *> *existingUIDs = [NSMutableSet set];
    NSMutableSet<NSNumber *> *existingIDs = [NSMutableSet set];
    for (NSArray<RCMessageModel *> *source in @[ self.chatVC.conversationDataRepository, self.cachedReloadMessages ]) {
        for (RCMessageModel *model in source) {
            if (model.messageUId.length > 0) {
                [existingUIDs addObject:model.messageUId];
            }
            if (model.messageId > 0) {
                [existingIDs addObject:@(model.messageId)];
            }
        }
    }
    NSMutableArray<RCMessageModel *> *addedModels = [NSMutableArray array];
    RCMessageModel *lastModel = self.chatVC.conversationDataRepository.lastObject;
    BOOL orderedAppend = YES;
    for (RCMessageModel *model in models) {
        // 临时提示（messageId == -1）保持不去重的既有语义；messageId <= 0（如未落本地库的远端消息）仅按 messageUId 去重。
        if (model.messageId != -1 &&
            ((model.messageUId.length > 0 && [existingUIDs containsObject:model.messageUId]) ||
             (model.messageId > 0 && [existingIDs containsObject:@(model.messageId)]))) {
            continue;
        }
        if (![self prepareMessageModelForAppend:model]) {
            continue;
        }
        if (lastModel && RCCompareThreadMessageModels(lastModel, model) == NSOrderedDescending) {
            orderedAppend = NO;
        }
        [self.chatVC.conversationDataRepository addObject:model];
        [addedModels addObject:model];
        if (model.messageUId.length > 0) {
            [existingUIDs addObject:model.messageUId];
        }
        if (model.messageId > 0) {
            [existingIDs addObject:@(model.messageId)];
        }
        lastModel = model;
    }
    if (addedModels.count > 0 && !orderedAppend) {
        [self sortThreadMessageRepository];
    }
    return addedModels.copy;
}

- (void)displayAddedThreadModels:(NSArray<RCMessageModel *> *)models previousCount:(NSUInteger)previousCount {
    if (models.count == 0) {
        return;
    }
    [self.chatVC rc_threadMessageDataSourceDidUpdate];
    UICollectionView *collectionView = self.chatVC.conversationMessageCollectionView;
    NSArray<RCMessageModel *> *repository = self.chatVC.conversationDataRepository;
    BOOL canInsert = [collectionView numberOfItemsInSection:0] == previousCount &&
        repository.count == previousCount + models.count;
    NSSet<RCMessageModel *> *addedSet = [NSSet setWithArray:models];
    NSMutableArray<NSIndexPath *> *indexPaths = [NSMutableArray arrayWithCapacity:models.count];
    for (NSUInteger index = previousCount; canInsert && index < repository.count; index++) {
        canInsert = [addedSet containsObject:repository[index]];
        [indexPaths addObject:[NSIndexPath indexPathForItem:index inSection:0]];
    }
    RCThreadScrollLog(self, @"append.display insert=%d added=%lu", canInsert, (unsigned long)models.count);
    if (canInsert) {
        [collectionView insertItemsAtIndexPaths:indexPaths];
    } else {
        [collectionView reloadData];
    }
}

- (void(^)(void))getThrottleActionWithTimeInteval:(double)timeInteval action:(void(^)(void))action {
    __block BOOL canAction = NO;
    __weak typeof(self) weakSelf = self;
    return ^{
        if (weakSelf.chatVC.sendMsgAndNeedScrollToBottom) {
            canAction = NO;
            dispatch_main_async_safe(^{
                action();
            });
            return;
        }else if (canAction == NO) {
            canAction = YES;
        } else {
            return;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(timeInteval * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (!canAction) {
                return;
            }
            canAction = NO;
            action();
        });
    };
}

- (nullable RCMessage *)quotedMessageFromRepositoryModel:(RCMessageModel *)model {
    if (!model || model.messageUId.length <= 0 || !model.content) {
        return nil;
    }
    RCMessage *message = [[RCMessage alloc] initWithType:model.conversationType
                                                targetId:model.targetId
                                               channelId:model.channelId
                                               direction:model.messageDirection
                                                 content:model.content];
    message.messageId = model.messageId;
    message.messageUId = model.messageUId;
    message.senderUserId = model.senderUserId;
    message.objectName = model.objectName;
    message.sentTime = model.sentTime;
    message.receivedTime = model.receivedTime;
    message.hasChanged = model.hasChanged;
    return message;
}

- (void)loadQuotedMessagesForModels:(NSArray<RCMessageModel *> *)models {
    [self loadQuotedMessagesForModels:models availableMessage:self.chatVC.threadParentMessage];
}

- (void)refreshQuoteReferences {
    if (self.chatVC.isThreadMessageDetail) {
        return;
    }
    NSArray<RCMessageModel *> *models = self.chatVC.conversationDataRepository.copy;
    NSMutableDictionary<NSString *, RCMessage *> *available = [NSMutableDictionary dictionary];
    for (RCMessageModel *model in models) {
        [self setModelIsDisplayNickName:model];
        NSString *uid = [RCReferencedContentView referenceMessageUIdForMessageModel:model];
        RCMessage *message = [self quotedMessageFromRepositoryModel:model];
        if (uid.length > 0 && message) {
            available[uid] = message;
        }
    }
    [RCConversationVCUtil loadQuotedMessagesForModels:models availableMessagesByUId:available
                                          forceRefresh:YES completion:^(NSArray<RCMessageModel *> *reloadModels) {
        [self reloadQuoteReferenceCellsForModels:reloadModels];
    }];
}

- (void)loadQuotedMessagesForModels:(NSArray<RCMessageModel *> *)models availableMessage:(nullable RCMessage *)availableMessage {
    if (models.count <= 0) {
        return;
    }

    dispatch_group_t reconcileGroup = dispatch_group_create();
    NSMutableArray<RCMessageModel *> *reconciledModels = [NSMutableArray array];
    __weak typeof(self) weakSelf = self;
    for (RCMessageModel *model in models) {
        dispatch_group_enter(reconcileGroup);
        [self edit_reconcileThreadReplySnapshot:model completion:^(BOOL changed) {
            if (changed) {
                [reconciledModels addObject:model];
            }
            dispatch_group_leave(reconcileGroup);
        }];
    }

    dispatch_group_notify(reconcileGroup, dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            return;
        }
        [strongSelf reloadQuoteReferenceCellsForModels:reconciledModels];

        NSMutableDictionary<NSString *, RCMessageModel *> *repositoryModelsByUId = [NSMutableDictionary dictionary];
        for (RCMessageModel *repositoryModel in strongSelf.chatVC.conversationDataRepository) {
            if (repositoryModel.messageUId.length > 0 && repositoryModel.content) {
                repositoryModelsByUId[repositoryModel.messageUId] = repositoryModel;
            }
        }

        NSMutableDictionary<NSString *, RCMessage *> *availableMessagesByUId = [NSMutableDictionary dictionary];
        if (availableMessage.messageUId.length > 0 && availableMessage.content) {
            availableMessagesByUId[availableMessage.messageUId] = availableMessage;
        }
        for (RCMessageModel *model in models) {
            NSString *quotedUId = [RCReferencedContentView referenceMessageUIdForMessageModel:model];
            if (quotedUId.length > 0 && !availableMessagesByUId[quotedUId]) {
                RCMessage *quotedMessage = [strongSelf quotedMessageFromRepositoryModel:repositoryModelsByUId[quotedUId]];
                if (quotedMessage) {
                    availableMessagesByUId[quotedUId] = quotedMessage;
                }
            }
        }

        [RCConversationVCUtil loadQuotedMessagesForModels:models
                                    availableMessagesByUId:availableMessagesByUId
                                              forceRefresh:NO
                                               completion:^(NSArray<RCMessageModel *> *reloadModels) {
            [weakSelf reloadQuoteReferenceCellsForModels:reloadModels];
        }];
    });
}

- (void)scheduleLoadMessageReactionSummariesForModels:(NSArray<RCMessageModel *> *)models {
    if (!RCKitConfigCenter.message.enableMessageReaction || models.count <= 0) {
        return;
    }
    NSArray<RCMessageModel *> *targetModels = models.copy;
    RCConversationIdentifier *identifier = [[RCConversationIdentifier alloc] init];
    identifier.type = self.chatVC.conversationType;
    identifier.targetId = self.chatVC.targetId;
    identifier.channelId = self.chatVC.channelId;
    __weak typeof(self) weakSelf = self;
    void (^loadSummariesBlock)(void) = ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            return;
        }
        [strongSelf.messageReactionSummaryLoader loadSummariesForModels:targetModels
                                                  conversationIdentifier:identifier
                                                              completion:^(NSDictionary<NSString *,NSArray<RCMessageReaction *> *> *reactionsMap) {
            [strongSelf.chatVC updateMessageReactionSummaries:reactionsMap];
        }];
    };
    if ([NSThread isMainThread]) {
        loadSummariesBlock();
    } else {
        dispatch_async(dispatch_get_main_queue(), loadSummariesBlock);
    }
}

- (void)scheduleLoadMessageReactionSummariesAfterBatchUpdateForModels:(NSArray<RCMessageModel *> *)models {
    if (!RCKitConfigCenter.message.enableMessageReaction || models.count <= 0) {
        return;
    }
    [self scheduleLoadMessageReactionSummariesForModels:models.copy];
}

- (NSIndexPath *)quoteReferenceTopVisibleIndexPathInCollectionView:(UICollectionView *)collectionView {
    NSArray<NSIndexPath *> *visibleIndexPaths = [collectionView indexPathsForVisibleItems];
    if (visibleIndexPaths.count <= 0) {
        return nil;
    }
    NSIndexPath *anchorIndexPath = nil;
    CGFloat minY = CGFLOAT_MAX;
    for (NSIndexPath *indexPath in visibleIndexPaths) {
        UICollectionViewLayoutAttributes *attributes =
            [collectionView layoutAttributesForItemAtIndexPath:indexPath];
        if (!attributes) {
            continue;
        }
        if (attributes.frame.origin.y < minY) {
            minY = attributes.frame.origin.y;
            anchorIndexPath = indexPath;
        }
    }
    return anchorIndexPath;
}

- (CGFloat)quoteReferenceVisibleOffsetForIndexPath:(NSIndexPath *)indexPath
                                   collectionView:(UICollectionView *)collectionView {
    if (!indexPath) {
        return 0;
    }
    UICollectionViewLayoutAttributes *attributes =
        [collectionView layoutAttributesForItemAtIndexPath:indexPath];
    if (!attributes) {
        return 0;
    }
    return attributes.frame.origin.y - collectionView.contentOffset.y;
}

- (RCMessageModel *)quoteReferenceVisibleModelForIndexPath:(NSIndexPath *)indexPath
                                            collectionView:(UICollectionView *)collectionView {
    if (!indexPath) {
        return nil;
    }
    UICollectionViewCell *cell = [collectionView cellForItemAtIndexPath:indexPath];
    if ([cell isKindOfClass:[RCMessageBaseCell class]]) {
        return ((RCMessageBaseCell *)cell).model;
    }
    return nil;
}

- (NSIndexPath *)quoteReferenceIndexPathForModel:(RCMessageModel *)model
                               fallbackIndexPath:(NSIndexPath *)fallbackIndexPath {
    NSIndexPath *targetIndexPath = fallbackIndexPath;
    if (model) {
        NSUInteger index = [self.chatVC.conversationDataRepository indexOfObjectIdenticalTo:model];
        if (index == NSNotFound) {
            index = [self.chatVC.conversationDataRepository indexOfObject:model];
        }
        if (index != NSNotFound) {
            targetIndexPath = [NSIndexPath indexPathForItem:index inSection:0];
        }
    }
    return targetIndexPath;
}

- (void)restoreQuoteReferenceVisibleOffset:(CGFloat)visibleOffset
                                  forModel:(RCMessageModel *)model
                         fallbackIndexPath:(NSIndexPath *)fallbackIndexPath
                            collectionView:(UICollectionView *)collectionView {
    NSIndexPath *indexPath = [self quoteReferenceIndexPathForModel:model
                                                 fallbackIndexPath:fallbackIndexPath];
    if (!indexPath || indexPath.item >= [collectionView numberOfItemsInSection:indexPath.section]) {
        return;
    }
    UICollectionViewLayoutAttributes *attributes =
        [collectionView layoutAttributesForItemAtIndexPath:indexPath];
    if (!attributes) {
        return;
    }
    UIEdgeInsets contentInset = collectionView.contentInset;
    CGFloat minOffsetY = -contentInset.top;
    CGFloat maxOffsetY = MAX(minOffsetY,
                             collectionView.contentSize.height -
                             collectionView.bounds.size.height +
                             contentInset.bottom);
    CGFloat offsetY = attributes.frame.origin.y - visibleOffset;
    offsetY = MIN(MAX(offsetY, minOffsetY), maxOffsetY);
    RCThreadScrollLog(self, @"quote.restore target=%.2f", offsetY);
    collectionView.contentOffset = CGPointMake(collectionView.contentOffset.x, offsetY);
}

- (void)reloadQuoteReferenceCellsForModels:(NSArray<RCMessageModel *> *)models {
    if (models.count <= 0 || self.chatVC.conversationDataRepository.count <= 0) {
        return;
    }
    if ([self.chatVC isKindOfClass:[RCThreadMessageDetailViewController class]]) {
        for (RCMessageModel *model in models) {
            [(RCThreadMessageDetailViewController *)self.chatVC clearThreadReplyHeightCacheForModel:model];
        }
    }

    UICollectionView *collectionView = self.chatVC.conversationMessageCollectionView;
    BOOL shouldKeepAtBottom = [self isAtTheBottomOfTableView];
    NSIndexPath *anchorIndexPath = nil;
    RCMessageModel *anchorModel = nil;
    CGFloat anchorVisibleOffset = 0;
    if (!shouldKeepAtBottom) {
        anchorIndexPath = [self quoteReferenceTopVisibleIndexPathInCollectionView:collectionView];
        anchorModel = [self quoteReferenceVisibleModelForIndexPath:anchorIndexPath
                                                    collectionView:collectionView];
        anchorVisibleOffset = [self quoteReferenceVisibleOffsetForIndexPath:anchorIndexPath
                                                             collectionView:collectionView];
    }
    NSInteger itemCount = [self.chatVC.conversationMessageCollectionView numberOfItemsInSection:0];
    if (itemCount != self.chatVC.conversationDataRepository.count) {
        NSArray<RCMessageModel *> *modelsToReload = [models copy];
        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) {
                return;
            }
            UICollectionView *retryCollectionView = strongSelf.chatVC.conversationMessageCollectionView;
            NSInteger retryItemCount = [retryCollectionView numberOfItemsInSection:0];
            if (retryItemCount == strongSelf.chatVC.conversationDataRepository.count) {
                [strongSelf reloadQuoteReferenceCellsForModels:modelsToReload];
                return;
            }
            NSIndexPath *retryAnchorIndexPath = nil;
            RCMessageModel *retryAnchorModel = nil;
            CGFloat retryAnchorVisibleOffset = 0;
            if (!shouldKeepAtBottom) {
                retryAnchorIndexPath =
                    [strongSelf quoteReferenceTopVisibleIndexPathInCollectionView:retryCollectionView];
                retryAnchorModel =
                    [strongSelf quoteReferenceVisibleModelForIndexPath:retryAnchorIndexPath
                                                        collectionView:retryCollectionView];
                retryAnchorVisibleOffset =
                    [strongSelf quoteReferenceVisibleOffsetForIndexPath:retryAnchorIndexPath
                                                         collectionView:retryCollectionView];
            }
            [UIView performWithoutAnimation:^{
                [retryCollectionView.collectionViewLayout invalidateLayout];
                [retryCollectionView reloadData];
                [retryCollectionView layoutIfNeeded];
                if (shouldKeepAtBottom) {
                    [strongSelf.chatVC scrollToBottomAnimated:NO];
                } else {
                    [strongSelf restoreQuoteReferenceVisibleOffset:retryAnchorVisibleOffset
                                                          forModel:retryAnchorModel
                                                 fallbackIndexPath:retryAnchorIndexPath
                                                    collectionView:retryCollectionView];
                }
            }];
        });
        return;
    }

    NSMutableArray<NSIndexPath *> *indexPaths = [NSMutableArray array];
    for (RCMessageModel *model in models) {
        NSUInteger index = [self.chatVC.conversationDataRepository indexOfObjectIdenticalTo:model];
        if (index == NSNotFound) {
            index = [self.chatVC.conversationDataRepository indexOfObject:model];
        }
        BOOL shouldReload = index != NSNotFound && index < itemCount;
        if (model.parentId.length > 0 && !model.threadDetailStyle) {
            DebugLog(@"[QuoteReference] reload thread reply, messageId:%ld, referenceId:%ld, loadStatus:%ld, matched:%d",
                     model.messageId, model.quoteReferencedMessage.messageId, (long)model.quoteReferenceLoadStatus, shouldReload);
        }
        if (shouldReload) {
            [indexPaths addObject:[NSIndexPath indexPathForItem:index inSection:0]];
        }
    }
    if (indexPaths.count <= 0) {
        return;
    }
    [UIView performWithoutAnimation:^{
        [collectionView.collectionViewLayout invalidateLayout];
        [collectionView reloadItemsAtIndexPaths:indexPaths];
        [collectionView layoutIfNeeded];
        if (shouldKeepAtBottom) {
            [self.chatVC scrollToBottomAnimated:NO];
        } else {
            [self restoreQuoteReferenceVisibleOffset:anchorVisibleOffset
                                            forModel:anchorModel
                                   fallbackIndexPath:anchorIndexPath
                                      collectionView:collectionView];
        }
    }];
}

- (void (^)(void))throttleReloadAction{
    if (!_throttleReloadAction) {
        __weak typeof(self) ws = self;
        _throttleReloadAction = [self getThrottleActionWithTimeInteval:0.3 action:^{
                if(ws.cachedReloadMessages.count <= 0) {
                    return;
                }
                RCConversationViewController *chatVC = ws.chatVC;
                if (chatVC.isThreadMessageDetail) {
                    if (ws.threadInitialHistoryLoading) {
                        return;
                    }
                    BOOL locationProtected = [chatVC rc_isThreadMessageLocationProtected];
                    BOOL wasAtLatestBottom = locationProtected && [ws isAtTheBottomOfTableView];
                    RCThreadScrollLog(ws, @"batch.before protectedBottom=%d pending=%lu", wasAtLatestBottom,
                                      (unsigned long)ws.cachedReloadMessages.count);
                    NSArray<RCMessageModel *> *pendingModels = ws.cachedReloadMessages.copy;
                    [ws.cachedReloadMessages removeAllObjects];
                    NSUInteger previousCount = chatVC.conversationDataRepository.count;
                    NSArray<RCMessageModel *> *addedModels = [ws mergeThreadMessageModels:pendingModels];
                    [ws rrs_fetchReadReceiptV5Info:addedModels];
                    [ws loadQuotedMessagesForModels:addedModels];
                    [chatVC rc_preloadMessageReactionPreviewUserInfosForModels:addedModels];
                    [ws displayAddedThreadModels:addedModels previousCount:previousCount];
                    [ws scheduleLoadMessageReactionSummariesAfterBatchUpdateForModels:addedModels];
                    BOOL shouldFollowSentReply = chatVC.threadShouldScrollToBottomAfterSend;
                    BOOL shouldFollowBottom = shouldFollowSentReply ||
                        (locationProtected ? wasAtLatestBottom : [ws isAtTheBottomOfTableView]);
                    RCThreadScrollLog(ws, @"batch.after follow=%d added=%lu", shouldFollowBottom, (unsigned long)addedModels.count);
                    chatVC.sendMsgAndNeedScrollToBottom = NO;
                    if (shouldFollowSentReply) {
                        chatVC.threadShouldScrollToBottomAfterSend = NO;
                        ws.threadCanFollowLoadedBottom = YES;
                    }
                    if ((addedModels.count > 0 && shouldFollowBottom) || shouldFollowSentReply) {
                        [chatVC scrollToBottomAnimated:YES];
                    }
                    return;
                }
                NSUInteger dataRepositorycount = ws.chatVC.conversationDataRepository.count;
                NSArray<RCMessageModel *> *addedModels = ws.cachedReloadMessages.copy;
                [chatVC.conversationDataRepository addObjectsFromArray:addedModels];
                [chatVC rc_threadMessageDataSourceDidUpdate];
                [chatVC rc_preloadMessageReactionPreviewUserInfosForModels:addedModels];
                [ws loadQuotedMessagesForModels:addedModels];
                [ws loadThreadMessageCountsForModels:addedModels parentId:@""];
            
                // v5
                NSMutableArray *itemToFetchReceipt = [NSMutableArray array];
                [itemToFetchReceipt addObjectsFromArray:ws.cachedReloadMessages];
                [self rrs_fetchReadReceiptV5Info:itemToFetchReceipt];
            
                NSInteger itemsCount = [chatVC.conversationMessageCollectionView numberOfItemsInSection:0];
                NSInteger differenceValue = chatVC.conversationDataRepository.count - itemsCount;
            
                // 符合insert条件才执行
                if (itemsCount > 0 && ws.cachedReloadMessages.count == differenceValue) {
                    NSMutableArray *reloadIndexPaths = [NSMutableArray new];
                    for (int i=0 ; i<ws.cachedReloadMessages.count ; i++) {
                        NSIndexPath *indexPath = [NSIndexPath indexPathForItem:(dataRepositorycount + i) inSection:0];
                        [reloadIndexPaths addObject:indexPath];
                    }
                    [chatVC.conversationMessageCollectionView insertItemsAtIndexPaths:reloadIndexPaths];
                } else {
                    [chatVC.conversationMessageCollectionView reloadData];
                }
                [ws scheduleLoadMessageReactionSummariesAfterBatchUpdateForModels:addedModels];

                [ws.cachedReloadMessages removeAllObjects];
       
                if (![chatVC rc_isThreadMessageLocationProtected] &&
                    (chatVC.sendMsgAndNeedScrollToBottom || [ws isAtTheBottomOfTableView])) {
                    [chatVC scrollToBottomAnimated:YES];
                    chatVC.sendMsgAndNeedScrollToBottom = NO;
                } else {
                    if (chatVC.conversationType == ConversationType_CHATROOM) {
                        [chatVC scrollToBottomAnimated:NO];
                    } else {
                        [chatVC updateUnreadMsgCountLabel];
                    }
                }
          
        }];
    }
    return _throttleReloadAction;
}

- (BOOL)appendMessageModel:(RCMessageModel *)model {
    if ([self isInternalRecallCommandModel:model]) {
        return NO;
    }
    long newId = model.messageId;
    /*
     fix:PAASIOSDEV-392
     */
    NSMutableArray *array = [NSMutableArray arrayWithArray:self.chatVC.conversationDataRepository];
    if (self.cachedReloadMessages.count) {
        [array addObjectsFromArray:self.cachedReloadMessages];
    }
    for (RCMessageModel *__item in array) {

        /*
         * 当id为－1时，不检查是否重复，直接插入
         * 该场景用于插入临时提示。
         */
        if (newId == -1) {
            break;
        }
        if (self.chatVC.isThreadMessageDetail && model.messageUId.length > 0 &&
            [model.messageUId isEqualToString:__item.messageUId]) {
            return NO;
        }
        if (newId == __item.messageId) {
            return NO;
        }
    }
    
    return [self prepareMessageModelForAppend:model];
}

- (BOOL)prepareMessageModelForAppend:(RCMessageModel *)model {
    if ([self isInternalRecallCommandModel:model]) {
        return NO;
    }
    long newId = model.messageId;
    BOOL isUnknown = [RCKitUtility isUnkownMessage:model.messageId content:model.content];
    if (isUnknown && !RCKitConfigCenter.message.showUnkownMessage) {// 未知消息设置不显示
        return NO;
    }
    if (newId != -1 && !([[model.content class] persistentFlag] & MessagePersistent_ISPERSISTED)) {// 不入库不显示
        return NO;
    }

    model = [self setModelIsDisplayNickName:model];
    if (model.messageDirection != MessageDirection_RECEIVE) {
        if ([self isShowUnreadView:model]) {
            model.isCanSendReadReceipt = YES;
            if (!model.readReceiptInfo) {
                model.readReceiptInfo = [[RCReadReceiptInfo alloc] init];
            }
        }
    }
    return YES;
}

- (BOOL)pushOldMessageModel:(RCMessageModel *)model {
    if ([self isInternalRecallCommandModel:model]) {
        return NO;
    }
    BOOL isUnknown = [RCKitUtility isUnkownMessage:model.messageId content:model.content];
    if (isUnknown && !RCKitConfigCenter.message.showUnkownMessage) {// 未知消息设置不显示
        return NO;
    }
    if (!([[model.content class] persistentFlag] & MessagePersistent_ISPERSISTED)) {
        return NO;
    }

    long ne_wId = model.messageId;
    for (RCMessageModel *__item in self.chatVC.conversationDataRepository) {

        if (ne_wId == __item.messageId && ne_wId != -1) {
            return NO;
        }
    }
    model = [self setModelIsDisplayNickName:model];
    if (![self appendMessageModel:model]) {
        return NO;
    }
    [self.chatVC.conversationDataRepository insertObject:model atIndex:0];
    return YES;
}

- (RCConversationIdentifier *)threadConversationIdentifier {
    return [[RCConversationIdentifier alloc] initWithConversationIdentifier:self.chatVC.conversationType
                                                                   targetId:self.chatVC.targetId
                                                                  channelId:self.chatVC.channelId];
}

- (void)configureThreadDetailModel:(RCMessageModel *)model {
    if (!self.chatVC.isThreadMessageDetail || !model) {
        return;
    }
    model.threadDetailStyle = YES;
    model.threadParentStyle = NO;
    model.isDisplayNickname = YES;
    model.isDisplayMessageTime = NO;
}

- (void)applyThreadPresentationFromModel:(RCMessageModel *)source toModel:(RCMessageModel *)target {
    if (!source || !target) {
        return;
    }
    target.threadDetailStyle = source.threadDetailStyle;
    target.threadParentStyle = source.threadParentStyle;
    target.isDisplayMessageTime = source.isDisplayMessageTime;
    target.isDisplayNickname = source.isDisplayNickname;
}

- (NSArray<RCMessage *> *)threadReplies:(NSArray<RCMessage *> *)messages ascending:(BOOL)ascending {
    NSMutableArray<RCMessage *> *filtered = [NSMutableArray array];
    NSString *parentId = self.chatVC.threadParentId ?: @"";
    for (RCMessage *message in messages) {
        if ([message.threadInfo.parentId isEqualToString:parentId]) {
            [filtered addObject:message];
        }
    }
    [filtered sortUsingComparator:^NSComparisonResult(RCMessage *obj1, RCMessage *obj2) {
        NSComparisonResult result = NSOrderedSame;
        if (obj1.sentTime < obj2.sentTime) {
            result = NSOrderedAscending;
        } else if (obj1.sentTime > obj2.sentTime) {
            result = NSOrderedDescending;
        } else if (obj1.messageId < obj2.messageId) {
            result = NSOrderedAscending;
        } else if (obj1.messageId > obj2.messageId) {
            result = NSOrderedDescending;
        }
        return ascending ? result : (result == NSOrderedAscending ? NSOrderedDescending :
                                    (result == NSOrderedDescending ? NSOrderedAscending : NSOrderedSame));
    }];
    return filtered.copy;
}

- (void)continueInitialThreadBottomPosition {
    if ([self.chatVC rc_isThreadMessageLocationProtected]) {
        return;
    }
    if (self.threadAfterHasMore) {
        [self loadThreadMoreNewerMessageForInitialBottomPosition:YES];
    } else if (self.chatVC.conversationDataRepository.count > 0) {
        // 先完成详情页布局（包含可见性栏的底部留白），再按消息区的实际尺寸贴底。
        [self.chatVC.view layoutIfNeeded];
        [self.chatVC scrollToBottomAnimated:NO];
    }
}

- (void)loadThreadLatestHistoryMessage {
    NSUInteger requestVersion = ++self.threadHistoryRequestVersion;
    NSString *parentId = [self.chatVC.threadParentId copy];
    [self.pendingInitialThreadMessages removeAllObjects];
    [self.cachedReloadMessages removeAllObjects];
    self.threadInitialHistoryLoading = YES;
    // 首屏成功前尚未确认最新端；重载失败后仍允许从首屏重试。
    self.threadAfterHasMore = YES;
    self.threadCanFollowLoadedBottom = NO;
    self.threadAfterTimestamp = 0;
    self.isLoadingHistoryMessage = YES;
    self.isIndicatorLoading = YES;
    long long timestamp = self.chatVC.locatedMessageSentTime;
    BOOL locateMessage = self.chatVC.threadLocatedMessageUId.length > 0;
    if (locateMessage && timestamp <= 0) {
        self.threadInitialHistoryLoading = NO;
        self.isLoadingHistoryMessage = NO;
        self.isIndicatorLoading = NO;
        [self.chatVC rc_failThreadMessageLocation];
        return;
    }
    RCThreadMessageOption *option = [[RCThreadMessageOption alloc] init];
    option.timestamp = timestamp == 0 ? RCThreadMessageMaxTimestamp : timestamp;
    option.includeMessageAtTimestamp = locateMessage;
    option.beforeCount = 20;
    option.afterCount = locateMessage ? 20 : 0;
    option.order = locateMessage ? RCThreadMessageOrderAsc : RCThreadMessageOrderDesc;
    option.includeParentMessage = YES;
    RCConversationIdentifier *identifier = [self threadConversationIdentifier];
    __weak typeof(self) weakSelf = self;
    [[RCChannelClient sharedChannelManager]
        getThreadMessages:identifier
                 parentId:parentId
                   option:option
                  success:^(RCThreadMessageResult *threadResult) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf || strongSelf.threadHistoryRequestVersion != requestVersion ||
                ![strongSelf.chatVC.threadParentId isEqualToString:parentId]) {
                return;
            }
            NSMutableArray<RCMessage *> *replies = [NSMutableArray array];
            for (RCMessage *reply in threadResult.list) {
                if ([reply.threadInfo.parentId isEqualToString:parentId]) {
                    [replies addObject:reply];
                }
            }
            [replies addObjectsFromArray:strongSelf.pendingInitialThreadMessages];
            [strongSelf.pendingInitialThreadMessages removeAllObjects];
            strongSelf.threadInitialHistoryLoading = NO;
            NSMutableArray<RCMessageModel *> *historyModels = [NSMutableArray array];
            for (RCMessage *reply in replies) {
                RCMessageModel *model = [RCMessageModel modelWithMessage:reply];
                [strongSelf configureThreadDetailModel:model];
                model = [strongSelf setModelIsDisplayNickName:model];
                [historyModels addObject:model];
            }
            NSArray<RCMessageModel *> *models = [strongSelf mergeThreadMessageModels:historyModels];
            [strongSelf.chatVC.util sendReadReceiptResponseForMessages:replies];
            [strongSelf loadQuotedMessagesForModels:models availableMessage:threadResult.parentMessage];
            [strongSelf.chatVC.util figureOutAllConversationDataRepository];
            [strongSelf.chatVC rc_preloadMessageReactionPreviewUserInfosForModels:models];
            strongSelf.chatVC.unReadMessage = 0;
            strongSelf.threadAfterHasMore = threadResult.afterHasMore;
            strongSelf.threadBeforeTimestamp = threadResult.beforeTimestamp;
            strongSelf.threadAfterTimestamp = threadResult.afterTimestamp;
            strongSelf.allMessagesAreLoaded = !threadResult.beforeHasMore;
            strongSelf.isLoadingHistoryMessage = NO;
            strongSelf.isIndicatorLoading = NO;
            if (strongSelf.chatVC.conversationDataRepository.lastObject) {
                [strongSelf showUnreadViewInMessageCell:strongSelf.chatVC.conversationDataRepository.lastObject];
            }
            [strongSelf.chatVC.collectionViewHeader stopAnimating];
            [strongSelf.chatVC rc_threadMessageResultDidLoad:threadResult];
            RCMessageModel *parent = [strongSelf.chatVC rrs_modelsForMessageUId:parentId].firstObject;
            [strongSelf rrs_fetchReadReceiptV5Info:parent ? [models arrayByAddingObject:parent] : models];
            [strongSelf.chatVC.conversationMessageCollectionView reloadData];
            NSMutableArray<RCMessageModel *> *reactionModels = [models mutableCopy];
            if (threadResult.parentMessage) {
                [reactionModels addObject:[RCMessageModel modelWithMessage:threadResult.parentMessage]];
            }
            [strongSelf scheduleLoadMessageReactionSummariesAfterBatchUpdateForModels:reactionModels];
            BOOL locatedMessage = NO;
            if (locateMessage) {
                [strongSelf.chatVC.view layoutIfNeeded];
                locatedMessage = [strongSelf.chatVC rc_scrollToThreadLocatedMessageIfLoaded];
                if (!locatedMessage) {
                    [strongSelf.chatVC rc_failThreadMessageLocation];
                }
            }
            if (strongSelf.chatVC.threadShouldScrollToBottomAfterSend) {
                strongSelf.threadCanFollowLoadedBottom = YES;
                strongSelf.chatVC.threadShouldScrollToBottomAfterSend = NO;
                strongSelf.chatVC.sendMsgAndNeedScrollToBottom = NO;
                [strongSelf.chatVC scrollToBottomAnimated:NO];
                if (!locateMessage) {
                    [strongSelf continueInitialThreadBottomPosition];
                }
            } else if (!locateMessage) {
                [strongSelf continueInitialThreadBottomPosition];
            } else if (locatedMessage) {
                strongSelf.threadCanFollowLoadedBottom = [strongSelf isAtLoadedThreadBottom];
            }
            RCThreadScrollLog(strongSelf, @"page.initial locate=%d", locateMessage);
        });
    } error:^(RCErrorCode status) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf || strongSelf.threadHistoryRequestVersion != requestVersion ||
                ![strongSelf.chatVC.threadParentId isEqualToString:parentId]) {
                return;
            }
            NSArray<RCMessage *> *pendingMessages = strongSelf.chatVC.threadWaitingForRetry
                ? @[] : strongSelf.pendingInitialThreadMessages.copy;
            [strongSelf.pendingInitialThreadMessages removeAllObjects];
            strongSelf.threadInitialHistoryLoading = NO;
            NSMutableArray<RCMessageModel *> *pendingModels = [NSMutableArray arrayWithCapacity:pendingMessages.count];
            for (RCMessage *reply in pendingMessages) {
                RCMessageModel *model = [RCMessageModel modelWithMessage:reply];
                [strongSelf configureThreadDetailModel:model];
                model = [strongSelf setModelIsDisplayNickName:model];
                [pendingModels addObject:model];
            }
            NSArray<RCMessageModel *> *addedModels = [strongSelf mergeThreadMessageModels:pendingModels];
            [strongSelf.chatVC.util sendReadReceiptResponseForMessages:pendingMessages];
            [strongSelf rrs_fetchReadReceiptV5Info:addedModels];
            [strongSelf loadQuotedMessagesForModels:addedModels];
            if (addedModels.count > 0) {
                [strongSelf.chatVC.util figureOutAllConversationDataRepository];
            }
            [strongSelf.chatVC rc_preloadMessageReactionPreviewUserInfosForModels:addedModels];
            strongSelf.isLoadingHistoryMessage = NO;
            strongSelf.isIndicatorLoading = NO;
            [strongSelf.chatVC.collectionViewHeader stopAnimating];
            if (locateMessage && !strongSelf.chatVC.threadWaitingForRetry) {
                [strongSelf.chatVC rc_failThreadMessageLocation];
            }
            if (addedModels.count > 0) {
                [strongSelf.chatVC rc_threadMessageDataSourceDidUpdate];
            }
            [strongSelf.chatVC rc_threadMessageLoadDidFail:status isInitial:YES];
            if (addedModels.count > 0 &&
                [strongSelf.chatVC.conversationMessageCollectionView numberOfItemsInSection:0] !=
                    (NSInteger)strongSelf.chatVC.conversationDataRepository.count) {
                [strongSelf.chatVC.conversationMessageCollectionView reloadData];
            }
            [strongSelf scheduleLoadMessageReactionSummariesAfterBatchUpdateForModels:addedModels];
            if (strongSelf.chatVC.threadShouldScrollToBottomAfterSend &&
                !strongSelf.chatVC.threadWaitingForRetry && strongSelf.chatVC.conversationDataRepository.count > 0) {
                [strongSelf.chatVC.view layoutIfNeeded];
                [strongSelf.chatVC.conversationMessageCollectionView layoutIfNeeded];
                strongSelf.threadCanFollowLoadedBottom = YES;
                strongSelf.chatVC.threadShouldScrollToBottomAfterSend = NO;
                strongSelf.chatVC.sendMsgAndNeedScrollToBottom = NO;
                [strongSelf.chatVC scrollToBottomAnimated:NO];
            }
        });
    }];
}

- (void)failThreadPaginationWithError:(RCErrorCode)errorCode {
    [self.chatVC.collectionViewHeader stopAnimating];
    self.isIndicatorLoading = NO;
    [self.chatVC rc_threadMessageLoadDidFail:errorCode isInitial:NO];
}

- (void)requestThreadPageWithOption:(RCThreadMessageOption *)option
                            success:(void (^)(RCConversationDataSource *, RCThreadMessageResult *))success {
    NSUInteger requestVersion = self.threadHistoryRequestVersion;
    NSString *parentId = [self.chatVC.threadParentId copy];
    __weak typeof(self) weakSelf = self;
    __block BOOL completed = NO;
    // 成功和失败回调共用主线程完成路径，每页只处理一次。
    void (^finish)(RCThreadMessageResult *, RCErrorCode) = ^(RCThreadMessageResult *page, RCErrorCode errorCode) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (completed || !strongSelf || strongSelf.threadHistoryRequestVersion != requestVersion ||
                ![strongSelf.chatVC.threadParentId isEqualToString:parentId]) {
                return;
            }
            completed = YES;
            if (page) {
                success(strongSelf, page);
            } else {
                [strongSelf failThreadPaginationWithError:errorCode];
            }
        });
    };
    [[RCChannelClient sharedChannelManager] getThreadMessages:[self threadConversationIdentifier]
                                                     parentId:parentId
                                                       option:option
                                                      success:^(RCThreadMessageResult *page) {
        finish(page, RC_SUCCESS);
    } error:^(RCErrorCode errorCode) {
        finish(nil, errorCode);
    }];
}

- (void)loadThreadMoreHistoryMessage {
    if (self.chatVC.threadWaitingForRetry) {
        return;
    }
    RCMessageModel *firstModel = self.chatVC.conversationDataRepository.firstObject;
    if (!firstModel) {
        self.allMessagesAreLoaded = YES;
        self.isIndicatorLoading = NO;
        [self.chatVC.collectionViewHeader stopAnimating];
        return;
    }
    self.isIndicatorLoading = YES;
    RCThreadMessageOption *option = [[RCThreadMessageOption alloc] init];
    option.timestamp = self.threadBeforeTimestamp > 0 ? self.threadBeforeTimestamp : firstModel.sentTime;
    option.includeMessageAtTimestamp = NO;
    option.beforeCount = 20;
    option.afterCount = 0;
    option.order = RCThreadMessageOrderDesc;
    option.includeParentMessage = NO;
    [self requestThreadPageWithOption:option success:^(RCConversationDataSource *dataSource, RCThreadMessageResult *page) {
        NSArray<RCMessage *> *replies = [dataSource threadReplies:page.list ascending:NO];
        dataSource.threadBeforeTimestamp = page.beforeTimestamp;
        dataSource.allMessagesAreLoaded = !page.beforeHasMore;
        if (replies.count > 0 || dataSource.allMessagesAreLoaded) {
            [dataSource handleMessagesAfterLoadMore:replies];
        }
        dataSource.isIndicatorLoading = NO;
        [dataSource.chatVC.collectionViewHeader stopAnimating];
    }];
}

- (void)loadThreadMoreNewerMessageForInitialBottomPosition:(BOOL)initialBottomPosition {
    if (self.chatVC.threadWaitingForRetry || self.isLoadingHistoryMessage) {
        return;
    }
    if (!self.threadAfterHasMore) {
        self.isIndicatorLoading = NO;
        if (initialBottomPosition) {
            [self continueInitialThreadBottomPosition];
        }
        return;
    }
    RCMessageModel *lastModel = self.chatVC.conversationDataRepository.lastObject;
    if (initialBottomPosition && self.threadAfterTimestamp <= 0) {
        [self failThreadPaginationWithError:INVALID_PARAMETER];
        return;
    }
    if (!lastModel && self.threadAfterTimestamp <= 0) {
        [self loadThreadLatestHistoryMessage];
        return;
    }
    self.isIndicatorLoading = YES;
    long long timestamp = self.threadAfterTimestamp > 0 ? self.threadAfterTimestamp : lastModel.sentTime;
    RCThreadMessageOption *option = [[RCThreadMessageOption alloc] init];
    option.timestamp = timestamp;
    option.includeMessageAtTimestamp = NO;
    option.beforeCount = 0;
    option.afterCount = 20;
    option.order = RCThreadMessageOrderAsc;
    option.includeParentMessage = NO;
    [self requestThreadPageWithOption:option success:^(RCConversationDataSource *dataSource, RCThreadMessageResult *page) {
        if (initialBottomPosition && page.afterHasMore && page.afterTimestamp <= timestamp) {
            // 游标未推进时保留当前页和游标，避免重复请求或把当前页当成末页。
            [dataSource failThreadPaginationWithError:INVALID_PARAMETER];
            return;
        }
        NSArray<RCMessage *> *replies = [dataSource threadReplies:page.list ascending:YES];
        dataSource.threadAfterHasMore = page.afterHasMore;
        dataSource.threadAfterTimestamp = page.afterTimestamp;
        NSUInteger previousCount = dataSource.chatVC.conversationDataRepository.count;
        [dataSource loadMoreNewerMessageV2:replies];
        NSUInteger addedCount = dataSource.chatVC.conversationDataRepository.count - previousCount;
        dataSource.threadCanFollowLoadedBottom = !initialBottomPosition && addedCount == 0 && page.afterTimestamp > timestamp;
        dataSource.isIndicatorLoading = NO;
        RCThreadScrollLog(dataSource, @"page.newer initial=%d raw=%lu replies=%lu added=%lu advanced=%d", initialBottomPosition,
                          (unsigned long)page.list.count, (unsigned long)replies.count, (unsigned long)addedCount,
                          page.afterTimestamp > timestamp);
        if (initialBottomPosition) {
            [dataSource continueInitialThreadBottomPosition];
        }
    }];
}

- (void)loadThreadMessageCountsForModels:(NSArray<RCMessageModel *> *)models
                               parentId:(NSString *)parentId {
    if (![RCThreadMessageManager isThreadMessageEnabled] || parentId.length > 0 || self.chatVC.isThreadMessageDetail) {
        return;
    }
    [[RCThreadMessageManager sharedManager] loadCountsForModels:models
                                        conversationIdentifier:[self threadConversationIdentifier]];
}

- (void)loadLatestHistoryMessage {
    if (self.chatVC.threadParentId.length > 0) {
        [self loadThreadLatestHistoryMessage];
        return;
    }
    if (self.loadMessageVersion == RCConversationLoadMessageVersion1 || self.chatVC.conversationType == ConversationType_CHATROOM) {
        [self loadLatestHistoryMessageV1];
    }else{
        if (self.chatVC.locatedMessageSentTime > 0) {
            [self loadHistorylocatedMessageV2];
        }else{
            [self loadHistoryMessageBeforeTimeV2:0];
            //PAASIOSDEV-77 解决用户点击聊天列表中的"新消息"按钮后, 输入文字频繁刷新问题(isLoadingHistoryMessage为YES, 引起频繁刷新)
            self.isLoadingHistoryMessage = NO;
        }
        
    }
}

- (void)showUnreadViewInMessageCell:(RCMessageModel *)model {
    if ([self isSupportReadReceiptV5]) {
        return;
    }
    RCMessageModel *lastModel = self.chatVC.conversationDataRepository.lastObject;

    if (!self.showUnreadViewMessageId && !self.isLoadingHistoryMessage &&
        [RCKitConfigCenter.message.enabledReadReceiptConversationTypeList containsObject:@(self.chatVC.conversationType)] &&
        (self.chatVC.conversationType == ConversationType_DISCUSSION || self.chatVC.conversationType == ConversationType_GROUP) &&
        lastModel.messageId == model.messageId) {
        if (model.messageDirection == MessageDirection_SEND) {
            NSTimeInterval nowTime = [[NSDate date] timeIntervalSince1970] * 1000;
            if (((nowTime - model.sentTime) < 1000 * RCKitConfigCenter.message.maxReadRequestDuration) &&
                [self.chatVC.util enabledReadReceiptMessage:model] && model.sentTime && !model.readReceiptInfo) {
                model.isCanSendReadReceipt = YES;
                self.showUnreadViewMessageId = model.messageId;
                if (!model.readReceiptInfo) {
                    model.readReceiptInfo = [[RCReadReceiptInfo alloc] init];
                }
            }
        }
    }
}

- (void)loadMoreHistoryMessage {
    if (self.chatVC.threadParentId.length > 0) {
        [self loadThreadMoreHistoryMessage];
        return;
    }
    if (self.loadMessageVersion == RCConversationLoadMessageVersion1 ||  self.chatVC.conversationType == ConversationType_CHATROOM) {
        msgRoamingServiceAvailable = YES;
        NSArray *__messageArray = [self loadMoreLocalMessage];
        
        if (__messageArray.count == 0 && self.loadHistoryMessageFromRemote && msgRoamingServiceAvailable &&
            self.chatVC.conversationType != ConversationType_CHATROOM) {
            [self loadRemoteHistoryMessages];
        }
    }else{
        self.recordTime = 0;
        if (self.chatVC.conversationDataRepository.count > 0) {
            for (RCMessageModel *model in self.chatVC.conversationDataRepository) {
                if (![model.content isKindOfClass:[RCOldMessageNotificationMessage class]]) {
                    self.recordTime = model.sentTime;
                    break;
                }
            }
        }
        [self loadHistoryMessageBeforeTimeV2:self.recordTime];
    }
    
}

- (NSArray *)loadMoreLocalMessage {
    long lastMessageId = -1;
    self.recordTime = 0;
    if (self.chatVC.conversationDataRepository.count > 0) {
        for (RCMessageModel *model in self.chatVC.conversationDataRepository) {
            if (![model.content isKindOfClass:[RCOldMessageNotificationMessage class]]) {
                lastMessageId = model.messageId;
                self.recordTime = model.sentTime;
                break;
            }
        }
    }
    
    NSArray *__messageArray = [[RCCoreClient sharedCoreClient] getHistoryMessages:self.chatVC.conversationType
                                                                       targetId:self.chatVC.targetId
                                                                oldestMessageId:lastMessageId
                                                                          count:self.chatVC.defaultMessageCount];
    [self.chatVC.util sendReadReceiptResponseForMessages:__messageArray];
    if (__messageArray.count > 0) {
        [self handleMessagesAfterLoadMore:__messageArray];
        RCMessage *message = __messageArray.lastObject;
        self.recordTime = message.sentTime;
    }
    if (__messageArray.count < self.chatVC.defaultMessageCount) {
        self.allMessagesAreLoaded = NO;
        self.loadHistoryMessageFromRemote = YES;
        [self loadRemoteHistoryMessages];
    }
    self.isIndicatorLoading = NO;
    [self.chatVC.collectionViewHeader stopAnimating];
    return __messageArray;;
}


- (void)loadMoreHistoryMessageIfNeed {
    if (!self.isIndicatorLoading && !self.allMessagesAreLoaded) {
        self.isIndicatorLoading = YES;
        [self loadMoreHistoryMessage];
    }
}

- (void)loadRemoteHistoryMessages {
    RCConversationType conversationType = self.chatVC.conversationType;
    NSString *targetId = self.chatVC.targetId;
    if (conversationType == ConversationType_Encrypted) {
        self.allMessagesAreLoaded = YES;
        [self.chatVC.collectionViewHeader stopAnimating];
        self.isIndicatorLoading = NO;
        return;
    }
    
    RCRemoteHistoryMsgOption *option = [RCRemoteHistoryMsgOption new];
    option.recordTime = self.recordTime;
    option.count = self.chatVC.defaultMessageCount;
    option.order = RCRemoteHistoryOrderDesc;
    __weak __typeof(self)weakSelf = self;
    [[RCCoreClient sharedCoreClient] getRemoteHistoryMessages:conversationType
        targetId:targetId
        option:option
        success:^(NSArray *messages, BOOL isRemaining) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
            dispatch_async(dispatch_get_main_queue(), ^{
                strongSelf.allMessagesAreLoaded = !isRemaining;
                if (!isRemaining && messages.count == 0) {
                    [strongSelf resetSectionHeaderView];
                } else {
                    [strongSelf handleMessagesAfterLoadMore:messages];
                }
                [strongSelf.chatVC.collectionViewHeader stopAnimating];
                strongSelf.isIndicatorLoading = NO;
            });
        }
        error:^(RCErrorCode status) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (status == MSG_ROAMING_SERVICE_UNAVAILABLE) {
                    msgRoamingServiceAvailable = NO;
                }
                self.allMessagesAreLoaded = YES;
                [self resetSectionHeaderView];
                [self.chatVC.collectionViewHeader stopAnimating];
                self.isIndicatorLoading = NO;
            });

            DebugLog(@"load remote history message failed(%ld)", (long)status);
        }];
}

- (void)loadMoreNewerMessage {
    if (self.chatVC.threadParentId.length > 0) {
        [self loadThreadMoreNewerMessageForInitialBottomPosition:NO];
        return;
    }
    if (self.loadMessageVersion == RCConversationLoadMessageVersion1 || self.chatVC.conversationType == ConversationType_CHATROOM) {
        [self loadMoreNewerMessageV1];
    }else{
        RCMessageModel *model = self.chatVC.conversationDataRepository.lastObject;
        [self loadHistoryMessageAfterTimeV2:model.sentTime];
    }
}

/// 返回添加入conversationDataRepository中的消息模型
- (NSArray<RCMessageModel *> *)appendLastestMessageToDataSource {
    NSArray *messageArray =
        [[RCCoreClient sharedCoreClient] getLatestMessages:self.chatVC.conversationType targetId:self.chatVC.targetId count:self.chatVC.defaultMessageCount];
    if (!messageArray || messageArray.count < self.chatVC.defaultMessageCount) {
        self.isLoadingHistoryMessage = NO;
    }
    [self.chatVC.util sendReadReceiptResponseForMessages:messageArray];
    NSMutableArray *itemToFetchReceipt = [NSMutableArray array];
    for (RCMessage *message in messageArray.reverseObjectEnumerator.allObjects) {
        if ([self isInternalRecallCommandMessage:message]) {
            continue;
        }
        RCMessage *checkedmessage = [self.chatVC willAppendAndDisplayMessage:message];
        if (checkedmessage) {
            RCMessageModel *model = [RCMessageModel modelWithMessage:checkedmessage];
            [self configureThreadDetailModel:model];
            [self.chatVC.util figureOutLatestModel:model];
            [self.chatVC.conversationDataRepository addObject:model];
            [itemToFetchReceipt addObject:model];
        }
    }
    [self.chatVC rc_preloadMessageReactionPreviewUserInfosForModels:itemToFetchReceipt];
    [self rrs_fetchReadReceiptV5Info:itemToFetchReceipt];
    [self loadQuotedMessagesForModels:itemToFetchReceipt];
    [self loadThreadMessageCountsForModels:itemToFetchReceipt parentId:@""];
    self.isIndicatorLoading = NO;
    return itemToFetchReceipt.copy;
}
- (void)handleMessagesAfterLoadMore:(NSArray *)__messageArray {
    [self handleMessagesAfterLoadMore:__messageArray checkUnreadMessage:YES];
}
- (void)handleMessagesAfterLoadMore:(NSArray *)__messageArray checkUnreadMessage:(BOOL)check {
    BOOL revealThreadParent = self.chatVC.isThreadMessageDetail && self.allMessagesAreLoaded;
    RCConversationLayoutScrollPosition *position = revealThreadParent ? [self.chatVC captureConversationScrollPosition] : nil;
    CGFloat increasedHeight = 0;
    NSMutableArray *indexPathes = [[NSMutableArray alloc] initWithCapacity:self.chatVC.defaultMessageCount];
    int indexPathCount = 0;
    NSMutableArray *itemToFetchReceipt = [NSMutableArray array];
    
    for (int i = 0; i < __messageArray.count; i++) {
        RCMessage *rcMsg = [__messageArray objectAtIndex:i];
        RCMessageModel *model = [RCMessageModel modelWithMessage:rcMsg];
        [self configureThreadDetailModel:model];
        //__messageArray 数据源是倒序的，所以采用下列判断
        
        if ([model isKindOfClass:[RCCustomerServiceMessageModel class]]) {
            RCCustomerServiceMessageModel *csModel = (RCCustomerServiceMessageModel *)model;
            [csModel disableEvaluate];
        }
        if ([self pushOldMessageModel:model]) {
            [itemToFetchReceipt addObject:model];
            [self.chatVC rc_preloadMessageReactionPreviewUserInfosForModel:model];
            [self showUnreadViewInMessageCell:model];
            [indexPathes addObject:[NSIndexPath indexPathForItem:indexPathCount++ inSection:0]];
            CGSize itemSize = [self.chatVC collectionView:self.chatVC.conversationMessageCollectionView
                                                   layout:self.customFlowLayout
                                   sizeForItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
            increasedHeight += itemSize.height;
            if (!self.chatVC.isThreadMessageDetail && [self p_showTime:__messageArray index:i]) {
                CGFloat increment = [RCConversationVCUtil incrementOfTimeLabelBy:model];

                CGSize size = model.cellSize;
                size.height = model.cellSize.height + increment;
                model.cellSize = size;
                model.isDisplayMessageTime = YES;
                increasedHeight += increment;
            }
        }
        if (self.firstUnreadMessage && rcMsg.messageId == self.firstUnreadMessage.messageId &&
            self.chatVC.enableUnreadMessageIcon && !self.chatVC.unReadButton.selected && self.chatVC.unReadMessage > self.chatVC.defaultMessageCount) {
            //如果会话里都是未注册自定义消息，这时获取到的数据源是 0，点击右上角未读按钮会崩溃
            if (self.chatVC.conversationDataRepository.count > 0) {
                RCMessageModel *model = [RCMessageModel modelWithMessage:[self generateOldMessage]];
                model.messageId = rcMsg.messageId;
                [self.chatVC.conversationDataRepository insertObject:model atIndex:0];
                [itemToFetchReceipt addObject:model];
                [indexPathes addObject:[NSIndexPath indexPathForItem:indexPathCount++ inSection:0]];
                CGSize itemSize = [self.chatVC collectionView:self.chatVC.conversationMessageCollectionView
                                                layout:self.customFlowLayout
                                sizeForItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
                increasedHeight += itemSize.height;
            }
            if (check) {
                [self.chatVC.unReadButton removeFromSuperview];
                self.chatVC.unReadButton = nil;
                self.chatVC.unReadMessage = 0;
            }
        }
    }
    [self rrs_fetchReadReceiptV5Info:itemToFetchReceipt];
    [self loadQuotedMessagesForModels:itemToFetchReceipt];
    [self loadThreadMessageCountsForModels:itemToFetchReceipt parentId:@""];
    NSArray<RCMessageModel *> *messageReactionModels = itemToFetchReceipt.copy;

    if (revealThreadParent) {
        self.customFlowLayout.collectionViewNewContentSize = CGSizeZero;
        [self.chatVC.conversationMessageCollectionView reloadData];
        [self.chatVC restoreConversationScrollPosition:position];
        [self scheduleLoadMessageReactionSummariesAfterBatchUpdateForModels:messageReactionModels];
        return;
    }

    if (self.chatVC.conversationDataRepository.count <= 0) {
        return;
    }

    if (indexPathes.count <= 0) {
        return;
    }

    CGSize contentSize = self.chatVC.conversationMessageCollectionView.contentSize;
    contentSize.height += increasedHeight;
    if (self.allMessagesAreLoaded) {
        contentSize.height -= COLLECTION_VIEW_REFRESH_CONTROL_HEIGHT;
    }
    self.customFlowLayout.collectionViewNewContentSize = contentSize;
    
    [UIView setAnimationsEnabled:NO];
    @try {
        if (self.chatVC.conversationDataRepository.count == 1 ||
            [self.chatVC.conversationMessageCollectionView numberOfItemsInSection:0] ==
                self.chatVC.conversationDataRepository.count) {
            [self.chatVC.conversationMessageCollectionView reloadData];
            [self scheduleLoadMessageReactionSummariesAfterBatchUpdateForModels:messageReactionModels];
        } else {
            if (check) { // @人按钮点击后(check=NO) 前边的数据源已经刷新过, 后续scrollToSpecifiedPosition 会重新刷新, 此时, 已无需更新
                // ios15上可能出现只insert不reload，导致cell重用未刷新
                [self.chatVC.conversationMessageCollectionView performBatchUpdates:^{
                    [self.chatVC.conversationMessageCollectionView insertItemsAtIndexPaths:indexPathes];
                } completion:^(BOOL finished) {
                    [self scheduleLoadMessageReactionSummariesAfterBatchUpdateForModels:messageReactionModels];
                }];
            } else {
                [self scheduleLoadMessageReactionSummariesAfterBatchUpdateForModels:messageReactionModels];
            }
           
        }
        [UIView setAnimationsEnabled:YES];
        [self.chatVC.collectionViewHeader stopAnimating];
        self.isIndicatorLoading = NO;
        if (self.allMessagesAreLoaded) {
            UICollectionViewLayout *layout = self.chatVC.conversationMessageCollectionView.collectionViewLayout;
            [self.chatVC.conversationMessageCollectionView.collectionViewLayout invalidateLayout];
            [self.chatVC.conversationMessageCollectionView setCollectionViewLayout:layout];
        }
    } @catch (NSException *except) {
        DebugLog(@"----handleMessagesAfterLoadMore %@", except.description);
    }
}

- (BOOL)p_showTime:(NSArray *)messageArray index:(int)index{
    BOOL showTime = NO;
    if (index == messageArray.count - 1) {
        showTime = YES;
    } else {
        NSInteger previousIndex = index + 1;
        RCMessageModel *premodel = messageArray[previousIndex];
        RCMessage *rcMsg = messageArray[index];

        long long previous_time = premodel.sentTime;
        long long current_time = rcMsg.sentTime;
        long long interval = llabs(current_time - previous_time);
        showTime = interval / 1000 > 3 * 60;
    }
    return showTime;
}

#pragma mark - loadMessageV1
- (void)loadLatestHistoryMessageV1{
    self.loadHistoryMessageFromRemote = NO;
    int beforeCount = self.chatVC.defaultMessageCount;
    int afterCount = self.chatVC.defaultMessageCount;

    if ([RCKitUtility currentDeviceIsIPad]) {
        beforeCount = 15;
        afterCount = 15;
    }
    NSArray *__messageArray = [[RCCoreClient sharedCoreClient] getHistoryMessages:self.chatVC.conversationType
                                                                       targetId:self.chatVC.targetId
                                                                       sentTime:self.chatVC.locatedMessageSentTime
                                                                    beforeCount:beforeCount
                                                                     afterCount:afterCount];
    [self.chatVC.util sendReadReceiptResponseForMessages:__messageArray];

    // 1.如果 self.locatedMessageSentTime == 0,
    // ==0,__messageArray.count<self.defaultMessageCount,证明本地消息已经拉完，如果再次拉取，需要从远端拉消息
    if (self.chatVC.conversationType != ConversationType_CHATROOM) {
        if (!self.chatVC.locatedMessageSentTime && __messageArray.count < self.chatVC.defaultMessageCount) {
            self.loadHistoryMessageFromRemote = YES;
            self.isLoadingHistoryMessage = NO;
            self.recordTime = ((RCMessage *)__messageArray.lastObject).sentTime;
//            [self loadRemoteHistoryMessages];
        }
        self.allMessagesAreLoaded = NO;
    }

    NSMutableArray *itemToLoadQuoteReference = [NSMutableArray array];
    for (int i = 0; i < __messageArray.count; i++) {
        RCMessage *rcMsg = [__messageArray objectAtIndex:i];
        RCMessageModel *model = [RCMessageModel modelWithMessage:rcMsg];
        [self configureThreadDetailModel:model];
        if ([model isKindOfClass:[RCCustomerServiceMessageModel class]]) {
            RCCustomerServiceMessageModel *csModel = (RCCustomerServiceMessageModel *)model;
            [csModel disableEvaluate];
        }
        if ([self pushOldMessageModel:model]) {
            [itemToLoadQuoteReference addObject:model];
        }
        [self showUnreadViewInMessageCell:model];
        // 2.如果 self.locatedMessageSentTime
        //不为0,判断定位的那条消息之前的消息如果小于拉取的数量self.defaultMessageCount，则再次拉取需要从远端拉消息，如果定位的那条消息之后的消息大于拉取的数量self.defaultMessageCount，证明此时已经没有最新消息，isLoadingHistoryMessage
        if (self.chatVC.locatedMessageSentTime && model.sentTime == self.chatVC.locatedMessageSentTime) {
            if (i < self.chatVC.defaultMessageCount) {
                self.isLoadingHistoryMessage = NO;
            } else {
                self.isLoadingHistoryMessage = YES;
            }
            if (__messageArray.count - 1 - i < self.chatVC.defaultMessageCount) {
                self.loadHistoryMessageFromRemote = YES;
            }
        }
    }
    [self loadQuotedMessagesForModels:itemToLoadQuoteReference];
    [self loadThreadMessageCountsForModels:itemToLoadQuoteReference parentId:@""];
    [self.chatVC rc_preloadMessageReactionPreviewUserInfosForModels:itemToLoadQuoteReference];
    [self.chatVC.util figureOutAllConversationDataRepository];
    [self handleAfterLoadLastestMessage];
    [self scheduleLoadMessageReactionSummariesAfterBatchUpdateForModels:itemToLoadQuoteReference.copy];
}

- (void)loadMoreNewerMessageV1{
    RCMessageModel *model = self.chatVC.conversationDataRepository.lastObject;
    NSArray *messageArray = [[RCCoreClient sharedCoreClient] getHistoryMessages:self.chatVC.conversationType
                                                                     targetId:self.chatVC.targetId
                                                                   objectName:nil
                                                                baseMessageId:model.messageId
                                                                    isForward:NO
                                                                        count:self.chatVC.defaultMessageCount];
    if (!messageArray || messageArray.count < self.chatVC.defaultMessageCount) {
        self.isLoadingHistoryMessage = NO;
    }
    [self.chatVC.util sendReadReceiptResponseForMessages:messageArray];
    for (RCMessage *message in messageArray) {
        RCMessage *checkedmessage = [self.chatVC willAppendAndDisplayMessage:message];
        if (checkedmessage) {
            [self appendAndDisplayMessage:message];
        }
    }
    self.isIndicatorLoading = NO;
}

#pragma mark - loadMessageV2

- (void)loadHistorylocatedMessageV2{
    __weak typeof(self) weakSelf = self;
    [self getHistoryMessageV2:self.chatVC.locatedMessageSentTime+1 order:RCHistoryMessageOrderDesc loadType:self.chatVC.loadMessageType complete:^(NSArray *oldMsgs, BOOL isRemaining, RCConversationLoadMessageType type, BOOL isDoubleCallback) {
        long long time = self.chatVC.locatedMessageSentTime-1;
        if (oldMsgs.count > 0) {
            RCMessage *msg = oldMsgs.firstObject;
            time = msg.sentTime;
        }
        [self getHistoryMessageV2:time order:RCHistoryMessageOrderAsc loadType:type complete:^(NSArray *newMsgs, BOOL isRemaining, RCConversationLoadMessageType type, BOOL isDoubleCallback) {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (oldMsgs.count < strongSelf.chatVC.defaultMessageCount) {
                strongSelf.allMessagesAreLoaded = YES;
            }else{
                strongSelf.allMessagesAreLoaded = NO;
            }
            if (newMsgs.count < strongSelf.chatVC.defaultMessageCount) {
                weakSelf.isLoadingHistoryMessage = NO;
            }else{
                strongSelf.isLoadingHistoryMessage = YES;
            }
            NSMutableArray *msgArr = [[NSMutableArray alloc] init];
            [msgArr addObjectsFromArray:[[newMsgs reverseObjectEnumerator] allObjects]];
            [msgArr addObjectsFromArray:oldMsgs];
            [strongSelf loadLatestHistoryMessageV2:msgArr isDoubleCallback:isDoubleCallback];
        }];
    }];
}

- (void)loadHistoryMessageBeforeTimeV2:(long long)time{
    __weak typeof(self) weakSelf = self;
    [self getHistoryMessageV2:time order:RCHistoryMessageOrderDesc loadType:self.chatVC.loadMessageType complete:^(NSArray *messages, BOOL isRemaining, RCConversationLoadMessageType type, BOOL isDoubleCallback) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        strongSelf.allMessagesAreLoaded = !isRemaining;
        
        if (messages.count > 0) {
            if (time == 0) {
                [strongSelf loadLatestHistoryMessageV2:messages isDoubleCallback:isDoubleCallback];
            }else{
                [strongSelf.chatVC.util sendReadReceiptResponseForMessages:messages];
                [strongSelf handleMessagesAfterLoadMore:messages];
                RCMessage *message = messages.lastObject;
                strongSelf.recordTime = message.sentTime;
            }
        }
    }];
}

- (void)loadHistoryMessageAfterTimeV2:(long long)time{
    __weak typeof(self) weakSelf = self;
    [self getHistoryMessageV2:time order:RCHistoryMessageOrderAsc loadType:self.chatVC.loadMessageType complete:^(NSArray *messages, BOOL isRemaining, RCConversationLoadMessageType type, BOOL isDoubleCallback) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (messages.count < strongSelf.chatVC.defaultMessageCount) {
            strongSelf.isLoadingHistoryMessage = NO;
        }else{
            strongSelf.isLoadingHistoryMessage = YES;
        }
        [strongSelf loadMoreNewerMessageV2:messages];
    }];
}

// 只有首次加载数据才会触发 double callback，isDoubleCallback 表明两次返回同一批数据源（第一次返回本地数据，第二次返回远端数据， 以第二次数据为准）
- (void)loadLatestHistoryMessageV2:(NSArray *)messages isDoubleCallback:(BOOL)isDoubleCallback {
    if (messages.count <= 0) {
        return;
    }
    [self.chatVC.util sendReadReceiptResponseForMessages:messages];
    if (self.chatVC.conversationType != ConversationType_CHATROOM) {
        if (!self.chatVC.locatedMessageSentTime && messages.count < self.chatVC.defaultMessageCount) {
            self.isLoadingHistoryMessage = NO;
            self.recordTime = ((RCMessage *)messages.lastObject).sentTime;
        }
    }

    NSArray<RCMessageModel *> *localModels = nil;
    // 只有首次加载数据才会触发 double callback，isDoubleCallback 表明两次返回同一批数据源（第一次返回本地数据，第二次返回远端数据， 以第二次数据为准）， 需要先 remove 第一批的数据
    if (isDoubleCallback) {
        localModels = self.chatVC.conversationDataRepository.copy;
        [self.chatVC.conversationDataRepository removeAllObjects];
    }
    NSMutableArray *itemToFetchReceipt = [NSMutableArray array];
    
    for (int i = 0; i < messages.count; i++) {
        RCMessage *rcMsg = [messages objectAtIndex:i];
        RCMessageModel *model = [RCMessageModel modelWithMessage:rcMsg];
        [self configureThreadDetailModel:model];
        if ([self pushOldMessageModel:model]) {
            [itemToFetchReceipt addObject:model];
        }
        [self showUnreadViewInMessageCell:model];
    }
    if (localModels.count > 0) {
        [RCConversationVCUtil restoreLoadedQuotesForModels:itemToFetchReceipt fromLocalModels:localModels];
    }
    [self rrs_fetchReadReceiptV5Info:itemToFetchReceipt];
    [self loadQuotedMessagesForModels:itemToFetchReceipt];
    [self loadThreadMessageCountsForModels:itemToFetchReceipt parentId:@""];
    NSArray<RCMessageModel *> *messageReactionModels = itemToFetchReceipt.copy;
    [self.chatVC.util figureOutAllConversationDataRepository];
    [self.chatVC rc_preloadMessageReactionPreviewUserInfosForModels:messageReactionModels];
    [self.chatVC.conversationMessageCollectionView reloadData];
    [self scheduleLoadMessageReactionSummariesAfterBatchUpdateForModels:messageReactionModels];
    [self handleAfterLoadLastestMessage];
}

- (void)loadMoreNewerMessageV2:(NSArray *)messages{
    if (messages.count <= 0) {
        return;
    }
    [self.chatVC.util sendReadReceiptResponseForMessages:messages];
    if (self.chatVC.isThreadMessageDetail) {
        NSUInteger previousCount = self.chatVC.conversationDataRepository.count;
        NSMutableArray<RCMessageModel *> *models = [NSMutableArray arrayWithCapacity:messages.count];
        for (RCMessage *message in messages) {
            RCMessage *checkedMessage = [self.chatVC willAppendAndDisplayMessage:message];
            if (checkedMessage && ![self isInternalRecallCommandMessage:checkedMessage]) {
                RCMessageModel *model = [RCMessageModel modelWithMessage:checkedMessage];
                [self configureThreadDetailModel:model];
                [self.chatVC.util figureOutLatestModel:model];
                [models addObject:model];
            }
        }
        NSArray<RCMessageModel *> *addedModels = [self mergeThreadMessageModels:models];
        [self rrs_fetchReadReceiptV5Info:addedModels];
        [self loadQuotedMessagesForModels:addedModels];
        [self.chatVC rc_preloadMessageReactionPreviewUserInfosForModels:addedModels];
        [self displayAddedThreadModels:addedModels previousCount:previousCount];
        [self scheduleLoadMessageReactionSummariesAfterBatchUpdateForModels:addedModels];
        return;
    }
    NSMutableArray *indexPaths = [NSMutableArray array];
    NSMutableArray *itemToFetchReceipt = [NSMutableArray array];
    for (RCMessage *message in messages) {
        if ([self isInternalRecallCommandMessage:message]) {
            continue;
        }
        RCMessage *checkedmessage = [self.chatVC willAppendAndDisplayMessage:message];
        if (checkedmessage) {
            RCMessageModel *model = [RCMessageModel modelWithMessage:message];
            [self configureThreadDetailModel:model];
            [self.chatVC.util figureOutLatestModel:model];
            if ([self appendMessageModel:model]) {
                [self.chatVC.conversationDataRepository addObject:model];
                [itemToFetchReceipt addObject:model];
                NSIndexPath *indexPath = [NSIndexPath indexPathForItem:self.chatVC.conversationDataRepository.count - 1 inSection:0];
                [indexPaths addObject:indexPath];
            }
        }
    }
    [self rrs_fetchReadReceiptV5Info:itemToFetchReceipt];
    [self loadQuotedMessagesForModels:itemToFetchReceipt];
    [self loadThreadMessageCountsForModels:itemToFetchReceipt parentId:@""];
    [self.chatVC rc_preloadMessageReactionPreviewUserInfosForModels:itemToFetchReceipt];
    if (indexPaths.count > 0) {
        /* bugfix:PAASIOSDEV-259
         调用在 insertItemsAtIndexPaths 时, 需要满足以下公式:
         要更新的indexPaths 数量 + 当前collectionView的cell数量 = 数据源数量
         否则 会导致 App 在 iOS 12 crash
         */
        
        [self.chatVC.conversationMessageCollectionView reloadData];
        [self scheduleLoadMessageReactionSummariesAfterBatchUpdateForModels:itemToFetchReceipt.copy];
    }
}
    
// 只有首次加载数据才会触发 double callback，isDoubleCallback 表明两次返回同一批数据源（第一次返回本地数据，第二次返回远端数据， 以第二次数据为准）
- (void)getHistoryMessageV2:(long long)time order:(RCHistoryMessageOrder)order loadType:(RCConversationLoadMessageType)loadType complete:(void (^)(NSArray *messages, BOOL isRemaining, RCConversationLoadMessageType type, BOOL isDoubleCallback))complete{
    RCHistoryMessageOption *option = [[RCHistoryMessageOption alloc] init];
    option.recordTime = time;
    option.count = self.chatVC.defaultMessageCount;
    option.order = order;
    RCConversationIdentifier *identifier = [self threadConversationIdentifier];
    __weak typeof(self) weakSelf = self;
    
    void (^updateMessageListBlock)(NSArray *messages, BOOL isRemaining, RCErrorCode code, BOOL isDoubleCallback) = ^(NSArray *messages, BOOL isRemaining, RCErrorCode code, BOOL isDoubleCallback) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            RCConversationViewController *chatVC = strongSelf.chatVC;
            if (!chatVC || identifier.type != chatVC.conversationType ||
                ![identifier.targetId isEqualToString:chatVC.targetId] ||
                ![(identifier.channelId ?: @"") isEqualToString:(chatVC.channelId ?: @"")]) {
                return;
            }
            strongSelf.isIndicatorLoading = NO;
            [strongSelf.chatVC.collectionViewHeader stopAnimating];
            if (code == RC_SUCCESS) {
                if (complete) {
                    complete(messages, isRemaining, loadType, isDoubleCallback);
                }
            }else{
                switch (loadType) {
                    case RCConversationLoadMessageTypeAlways:{
                        if (complete) {
                            complete(messages, isRemaining,loadType, isDoubleCallback);
                        }
                    }break;
                    case RCConversationLoadMessageTypeAsk:{
                        [RCAlertView showAlertController:nil message:RCLocalizedString(@"LoadMsgAskInfo") actionTitles:nil cancelTitle:RCLocalizedString(@"Cancel") confirmTitle:RCLocalizedString(@"OK") preferredStyle:(UIAlertControllerStyleAlert) actionsBlock:nil cancelBlock:nil confirmBlock:^{
                            if (complete) {
                                complete(messages, isRemaining, RCConversationLoadMessageTypeAlways, isDoubleCallback);
                            }
                        } inViewController:strongSelf.chatVC];
                    }break;
                    default:
                        break;
                }
            }
        });
    };
    
    
    void (^completeHandle)(NSArray *messages, BOOL isRemaining, RCErrorCode code, BOOL isDoubleCallback) = ^(NSArray *messages, BOOL isRemaining, RCErrorCode code, BOOL isDoubleCallback) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        [strongSelf edit_refreshReferenceMessage:messages complete:^(NSArray<RCMessage *> *results) {
            updateMessageListBlock(results, isRemaining, code, isDoubleCallback);
        }];
    };
    
    if (self.chatVC.conversationType == ConversationType_ULTRAGROUP) {
        [[RCChannelClient sharedChannelManager] getMessages:self.chatVC.conversationType targetId:self.chatVC.targetId channelId:self.chatVC.channelId option:option complete:^(NSArray<RCMessage *> * _Nullable messages, long long timestamp, BOOL isRemaining, RCErrorCode code) {
            completeHandle(messages, isRemaining, code, NO);
        } error:^(RCErrorCode status) {
            completeHandle(nil, YES, status, NO);
        }];
    } else {
        // 首页加载，time 为 0 时，才需要先加载本地
        BOOL isFirstLoadLocal = (0 == time);
        if (isFirstLoadLocal) {
            // 普通单群聊, 自 V5.6.1, 先读取本地，再读取断档接口
            // 解决弱网下首页白屏问题
            // 1. 先读取本地
            void (^localCompletion)(NSArray<RCMessage *> *) = ^(NSArray<RCMessage *> *messages) {
                if (!weakSelf.chatVC) {
                    return;
                }
                completeHandle(messages, YES, RC_SUCCESS, NO);

                // 2. 再读取断档接口
                [[RCChannelClient sharedChannelManager] getMessages:identifier.type targetId:identifier.targetId channelId:identifier.channelId option:option complete:^(NSArray<RCMessage *> * _Nullable messages, long long timestamp, BOOL isRemaining, RCErrorCode code) {
                    // 因为消息列表做了排重，需要先清空步骤 1 拉取到的消息，防止断档拉到的消息排序有问题
                    // 清空数据源的操作，由二次回调，通知上一级调用者来统一操作（防止数据源和UI数据不一致），清空后再使用本次返回的消息
                    // isDoubleCallback YES 表明两次返回同一批数据源（第一次返回本地数据，第二次返回远端数据， 以第二次数据为准）， 调用者需要先 remove 第一次的数据
                    completeHandle(messages, isRemaining, code, YES);
                } error:^(RCErrorCode status) {
                    completeHandle(nil, YES, status, YES);
                }];
            };
            if (self.chatVC.conversationType == ConversationType_GROUP && [RCThreadMessageManager isThreadMessageEnabled]) {
                // 按消息 ID 查本地会把仅在线程中可见的回复算入首屏。按时间从 0 向前查，
                // 与断档接口一样先排除隐藏回复再分页，父消息不会被最新的隐藏回复挤掉。
                [[RCChannelClient sharedChannelManager] getHistoryMessages:self.chatVC.conversationType
                                                                  targetId:self.chatVC.targetId
                                                                 channelId:self.chatVC.channelId
                                                                  sentTime:0
                                                               beforeCount:self.chatVC.defaultMessageCount
                                                                afterCount:0
                                                                completion:localCompletion];
            } else {
                [[RCCoreClient sharedCoreClient] getHistoryMessages:self.chatVC.conversationType targetId:self.chatVC.targetId oldestMessageId:-1 count:self.chatVC.defaultMessageCount completion:localCompletion];
            }
        }else {
            [[RCChannelClient sharedChannelManager] getMessages:self.chatVC.conversationType targetId:self.chatVC.targetId channelId:self.chatVC.channelId option:option complete:^(NSArray<RCMessage *> * _Nullable messages, long long timestamp, BOOL isRemaining, RCErrorCode code) {
                completeHandle(messages, isRemaining, code, NO);
            } error:^(RCErrorCode status) {
                completeHandle(nil, YES, status, NO);
            }];
        }
    }
}

- (void)handleAfterLoadLastestMessage{
    [self.chatVC updateUnreadMsgCountLabel];
    if (self.chatVC.unReadMessage > 0) {
        [self.chatVC.util syncReadStatus];
        [self.chatVC.util sendReadReceipt];
        [self.chatVC clearConversationUnreadStatus];
    }

    if (self.chatVC.conversationDataRepository.count == 0 && self.chatVC.unReadButton != nil) {
        [self.chatVC.unReadButton removeFromSuperview];
        self.chatVC.unReadMessage = 0;
    }
    if (self.chatVC.unReadMessage > self.chatVC.defaultMessageCount && self.chatVC.enableUnreadMessageIcon == YES && !self.chatVC.unReadButton.selected) {
        [self.chatVC setupUnReadMessageView];
    }
    if (self.chatVC.locatedMessageSentTime > 0) {
        [self scrollToSuitablePosition];
    }else{
        [self.chatVC scrollToBottomAnimated:NO];
    }
    [self setupUnReadMentionedButton];
}

#pragma mark - Notification Selector
- (void)didReceiveMessageNotification:(RCMessage *)message leftDic:(NSDictionary *)leftDic {
    if ([self isInternalRecallCommandMessage:message]) {
        return;
    }
    __block RCMessage *rcMessage = message;
    BOOL threadHistoryWasLoading = self.chatVC.isThreadMessageDetail && self.threadInitialHistoryLoading;
    NSUInteger threadHistoryRequestVersion = self.threadHistoryRequestVersion;
    NSString *threadHistoryParentId = [self.chatVC.threadParentId copy];
    if (self.chatVC.threadWaitingForRetry) {
        if (threadHistoryWasLoading && [self p_enableCurrentConversation:message]) {
            [self appendThreadMessageImmediately:message requestVersion:threadHistoryRequestVersion parentId:threadHistoryParentId];
        }
        return;
    }
    if ([RCThreadMessageManager isThreadMessageEnabled] && rcMessage.threadInfo.parentId.length > 0) {
        [self.chatVC rc_threadMessageReplyDidUpdate:rcMessage];
        if (!self.chatVC.isThreadMessageDetail && rcMessage.threadInfo.hideInConversation) {
            return;
        }
    }
    RCMessageModel *model = [RCMessageModel modelWithMessage:rcMessage];
    [self configureThreadDetailModel:model];
    if ([self p_enableCurrentConversation:message]) {
        [self.chatVC.csUtil startNotReciveMessageAlertTimer];
        [self p_setMessageReadStats:rcMessage];
        
        Class messageContentClass = model.content.class;

        NSInteger persistentFlag = [messageContentClass persistentFlag];
        //如果开启消息回执，收到消息要发送已读消息，发送失败存入数据库
        if (leftDic && [leftDic[@"left"] isEqual:@(0)]) {
            [self p_receiveMessageAndUpdateReadStatus:message persistentFlag:persistentFlag];
        }

        __weak typeof(self) __blockSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(__blockSelf) strongSelf = __blockSelf;

            if (strongSelf.chatVC.isThreadMessageDetail &&
                (strongSelf.threadHistoryRequestVersion != threadHistoryRequestVersion ||
                 ![strongSelf.chatVC.threadParentId isEqualToString:threadHistoryParentId])) {
                return;
            }

            if (!strongSelf.chatVC.isViewLoaded && (persistentFlag & MessagePersistent_ISCOUNTED)) {
                strongSelf.chatVC.unReadMessage++;
            }
            //数量不可能无限制的大，这里限制收到消息过多时，就对显示消息数量进行限制。
            //用户可以手动下拉更多消息，查看更多历史消息。
            [strongSelf clearOldestMessagesWhenMemoryWarning];
            rcMessage = [strongSelf.chatVC willAppendAndDisplayMessage:rcMessage];
            if (rcMessage) {
                if (rcMessage.messageDirection == MessageDirection_SEND) {
                    strongSelf.showUnreadViewMessageId = rcMessage.messageId;
                }
                if (threadHistoryWasLoading && strongSelf.threadInitialHistoryLoading) {
                    [strongSelf appendThreadMessageImmediately:rcMessage
                                                  requestVersion:threadHistoryRequestVersion
                                                       parentId:threadHistoryParentId];
                } else if (strongSelf.chatVC.isThreadMessageDetail || !strongSelf.isLoadingHistoryMessage) {
                    [strongSelf appendAndDisplayMessage:rcMessage];
                    if (strongSelf.chatVC.isThreadMessageDetail && !strongSelf.threadInitialHistoryLoading) {
                        [strongSelf.chatVC.util sendReadReceiptResponseForMessages:@[ rcMessage ]];
                    }
                }
                if (rcMessage.messageDirection == MessageDirection_SEND) {
                    [strongSelf.appendMessageQueue addOperationWithBlock:^{
                        dispatch_async(dispatch_get_main_queue(), ^{
                            [strongSelf.chatVC updateForMessageSendSuccess:rcMessage];
                        });
                    }];
                }
                UIMenuController *menu = [UIMenuController sharedMenuController];
                menu.menuVisible = NO;
                [[RCMenuController sharedMenuController] hideMenuAnimated:NO];
                // 是否显示右下未读消息数
                if (strongSelf.chatVC.enableNewComingMessageIcon == YES
                    && (MessagePersistent_ISCOUNTED == persistentFlag)
                    && ![strongSelf isAtTheBottomOfTableView]
                    && ![rcMessage.senderUserId isEqualToString:[RCIM sharedRCIM].currentUserInfo.userId]) {
                    [strongSelf.unreadNewMsgArr addObject:rcMessage];
                    [strongSelf.chatVC updateUnreadMsgCountLabel];
                }
                if(![strongSelf isAtTheBottomOfTableView] && ![rcMessage.senderUserId isEqualToString:[RCIM sharedRCIM].currentUserInfo.userId]){
                    RCMentionedInfo *mentionedInfo = rcMessage.content.mentionedInfo;
                    if (mentionedInfo.isMentionedMe) {
                        [strongSelf.unreadMentionedMessages addObject:rcMessage];
                        [strongSelf setupUnReadMentionedButton];
                    }
                }

            }
        });
    } else {
        if (leftDic && [leftDic[@"left"] isEqual:@(0)]) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self.chatVC notifyUpdateUnreadMessageCount];
            });
        }
    }
}

- (BOOL)p_enableCurrentConversation:(RCMessage *)message{
    BOOL sameConversation = message.conversationType == self.chatVC.conversationType &&
                            [message.targetId isEqual:self.chatVC.targetId] &&
                            ([message.channelId isEqual:self.chatVC.channelId] ||
                             (message.channelId.length == 0 && self.chatVC.channelId.length == 0));
    if (!sameConversation) {
        return NO;
    }
    if (self.chatVC.isThreadMessageDetail) {
        return message.threadInfo.parentId.length > 0 && [message.threadInfo.parentId isEqualToString:self.chatVC.threadParentId];
    }
    return message.threadInfo.parentId.length == 0 || !message.threadInfo.hideInConversation;
}

- (void)p_setMessageReadStats:(RCMessage *)message {
    if (self.chatVC.isConversationAppear) {
        if (self.chatVC.conversationType != ConversationType_CHATROOM && message.messageId > 0) {
            [message.receivedStatusInfo markAsRead];
            [[RCCoreClient sharedCoreClient] setMessageReceivedStatus:message.messageId
                                                   receivedStatusInfo:message.receivedStatusInfo
                                                           completion:^(BOOL ret) {
                if (!ret) {
                    return;
                }
                RCConversationIdentifier *identifier = [[RCConversationIdentifier alloc]
                    initWithConversationIdentifier:message.conversationType targetId:message.targetId channelId:message.channelId];
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:RCKitConversationReadStatusDidChangeNotification
                                                                        object:identifier];
                });
            }];
        }
    }
}

- (void)p_receiveMessageAndUpdateReadStatus:(RCMessage *)model persistentFlag:(NSInteger)persistentFlag{
    if (self.chatVC.isConversationAppear && model.messageDirection == MessageDirection_RECEIVE &&
        (persistentFlag & MessagePersistent_ISPERSISTED)) {
        if (!self.chatVC.isThreadMessageDetail) {
            [self.chatVC.util syncReadStatus:model.sentTime needDelay:YES];
        }
        if (![RCRRSUtil isSupportReadReceiptV5] &&
            [RCKitConfigCenter.message.enabledReadReceiptConversationTypeList containsObject:@(self.chatVC.conversationType)] &&
            (self.chatVC.conversationType == ConversationType_PRIVATE ||
             self.chatVC.conversationType == ConversationType_Encrypted)) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self delaySendReadReceiptMessage:model.sentTime];
            });
        }
    }
}

- (void)setAllMessagesAreLoaded:(BOOL)allMessagesAreLoaded {
    _allMessagesAreLoaded = allMessagesAreLoaded;
    if (allMessagesAreLoaded && [self.loadDelegate respondsToSelector:@selector(noMoreMessageToFetch)]) {
        [self.loadDelegate noMoreMessageToFetch];
    }
}

#pragma mark - util
- (void)joinChatRoomIfNeed {
    if(self.chatVC.conversationType != ConversationType_CHATROOM) {
        return;
    }
    __weak typeof(self) weakSelf = self;
    [[RCChatRoomClient sharedChatRoomClient] joinChatRoom:self.chatVC.targetId messageCount:self.chatVC.defaultHistoryMessageCountOfChatRoom success:^{
    } error:^(RCErrorCode status) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (status == KICKED_FROM_CHATROOM) {
                [weakSelf.chatVC alertErrorAndLeft:RCLocalizedString(@"JoinChatRoomRejected")];
            } else {
                [weakSelf.chatVC
                    alertErrorAndLeft:RCLocalizedString(@"JoinChatRoomFailed")];
            }
        });
    }];
}

- (void)quitChatRoomIfNeed {
    if (self.chatVC.conversationType == ConversationType_CHATROOM) {
        [[RCChatRoomClient sharedChatRoomClient] quitChatRoom:self.chatVC.targetId
            success:^{

            }
            error:^(RCErrorCode status){

            }];
    }
}
- (RCMessageModel *)setModelIsDisplayNickName:(RCMessageModel *)model {
    if (!model) {
        return nil;
    }
    if (self.chatVC.isThreadMessageDetail) {
        model.threadDetailStyle = YES;
        model.isDisplayNickname = YES;
    } else if (model.messageDirection == MessageDirection_RECEIVE) {
        // Restore the ordinary conversation context if this model was rendered
        // in the thread detail controller before returning to this list.
        model.threadDetailStyle = NO;
        model.threadParentStyle = NO;
        model.isDisplayNickname = self.chatVC.displayUserNameInCell;
    } else {
        model.threadDetailStyle = NO;
        model.threadParentStyle = NO;
        model.isDisplayNickname = NO;
    }
    [self hideUnreadButtonAfterLoadMetionedMessageWith:model];
    return model;
}

- (void)appendSendOutMessage:(RCMessage *)message {
    __weak typeof(self) __weakself = self;
    RCConversationViewController *chatVC = self.chatVC;

    RCMessage *tempMessage = [chatVC willAppendAndDisplayMessage:message];
    self.showUnreadViewMessageId = message.messageId;
    [self appendAndDisplayMessage:tempMessage];
}

- (void)didRecallMessage:(RCMessage *)recalledMsg{
    // 更新右下角未读数(条件：同一个会话／开启提示／未在底部／不是搜索进入的界面／未读数不为0)
    if (self.chatVC.enableNewComingMessageIcon && recalledMsg.conversationType == self.chatVC.conversationType &&
        [recalledMsg.targetId isEqual:self.chatVC.targetId] && ![self isAtTheBottomOfTableView] &&
        self.chatVC.locatedMessageSentTime == 0 && self.unreadNewMsgArr.count != 0) {
        for (RCMessage *messagge in self.unreadNewMsgArr) {
            if (messagge.messageId == recalledMsg.messageId) {
                [self.unreadNewMsgArr removeObject:messagge];
                break;
            }
        }
        
        
        [self.chatVC updateUnreadMsgCountLabel];
    }
    if (self.firstUnreadMessage && self.firstUnreadMessage.messageId == recalledMsg.messageId) {
    }
    [self didReloadRecalledMessageWithMessage:recalledMsg];
}

//cell 展示时
- (void)removeMentionedMessage:(long )curMessageId {
    if (self.unreadMentionedMessages.count <= 0 || !curMessageId) {
        return;
    }
    NSArray *tempUnreadMentionedMessages = self.unreadMentionedMessages;
    for (RCMessage *message in tempUnreadMentionedMessages) {
        if (message.messageId == curMessageId) {
            [self.unreadMentionedMessages removeObject:message];
            [self setupUnReadMentionedButton];
            break;
        }
    }
}

- (void)didReloadRecalledMessageWithMessage:(RCMessage *)recalledMsg {
    [self replaceRecalledMessage:recalledMsg fallbackMessageId:recalledMsg.messageId];
}

- (void)didReloadRecalledMessage:(long)recalledMsgId {
    [[RCCoreClient sharedCoreClient] getMessage:recalledMsgId completion:^(RCMessage * _Nullable newMsg) {
        [self replaceRecalledMessage:newMsg fallbackMessageId:recalledMsgId];
    }];
}

- (void)replaceRecalledMessage:(RCMessage *)recalledMsg fallbackMessageId:(long)recalledMsgId {
    BOOL isDelete = !recalledMsg || ![recalledMsg.content isKindOfClass:[RCRecallNotificationMessage class]] ||
        ((RCRecallNotificationMessage *)recalledMsg.content).isDelete;
    dispatch_main_async_safe(^{
        if (recalledMsg.messageUId.length > 0) {
            RCReferenceMessageStatus status = isDelete ? RCReferenceMessageStatusDeleted : RCReferenceMessageStatusRecalled;
            NSArray<RCMessageModel *> *references = [self edit_setUIReferenceMessagesEditStatus:status
                                                                                forMessageUIds:@[ recalledMsg.messageUId ]
                                                                               recalledMessage:isDelete ? nil : recalledMsg];
            [self reloadQuoteReferenceCellsForModels:references];
        }
        NSUInteger index = NSNotFound;
        RCMessageModel *msgModel = nil;
        BOOL (^matchesModel)(RCMessageModel *) = ^BOOL(RCMessageModel *candidate) {
            if ([candidate.content isKindOfClass:[RCOldMessageNotificationMessage class]]) {
                return NO;
            }
            if (recalledMsg.messageUId.length > 0 &&
                [candidate.messageUId isEqualToString:recalledMsg.messageUId]) {
                return YES;
            }
            return recalledMsgId > 0 && candidate.messageId == recalledMsgId;
        };

        for (NSUInteger i = 0; i < self.cachedReloadMessages.count; i++) {
            RCMessageModel *candidate = self.cachedReloadMessages[i];
            if (matchesModel(candidate)) {
                index = i;
                msgModel = candidate;
                break;
            }
        }
        if (index != NSNotFound) {
            if (recalledMsg && !isDelete) {
                RCMessageModel *newModel = [RCMessageModel modelWithMessage:recalledMsg];
                [self applyThreadPresentationFromModel:msgModel toModel:newModel];
                self.cachedReloadMessages[index] = newModel;
            } else {
                [self.cachedReloadMessages removeObjectAtIndex:index];
            }
            return;
        }

        for (NSUInteger i = 0; i < self.chatVC.conversationDataRepository.count; i++) {
            RCMessageModel *candidate = self.chatVC.conversationDataRepository[i];
            if (matchesModel(candidate)) {
                index = i;
                msgModel = candidate;
                break;
            }
        }
        if (index == NSNotFound) {
            return;
        }

        NSIndexPath *indexPath = [NSIndexPath indexPathForItem:index inSection:0];
        [self.chatVC.conversationDataRepository removeObjectAtIndex:index];
        if (recalledMsg && !isDelete) {
            RCMessageModel *newModel = [RCMessageModel modelWithMessage:recalledMsg];
            [self applyThreadPresentationFromModel:msgModel toModel:newModel];
            [self.chatVC.conversationDataRepository insertObject:newModel atIndex:index];
            [self.chatVC.conversationMessageCollectionView reloadItemsAtIndexPaths:@[ indexPath ]];
        } else {
            NSInteger collectionCount = [self.chatVC.conversationMessageCollectionView numberOfItemsInSection:0];
            if (collectionCount == (NSInteger)self.chatVC.conversationDataRepository.count + 1 &&
                indexPath.item < collectionCount) {
                [self.chatVC.conversationMessageCollectionView deleteItemsAtIndexPaths:@[ indexPath ]];
            } else {
                [self.chatVC.conversationMessageCollectionView reloadData];
            }
            if (self.chatVC.isThreadMessageDetail) {
                [self.chatVC rc_threadMessageDataSourceDidUpdate];
            }
        }
    });
}

- (void)scrollToLoadMoreHistoryMessage {
    self.isIndicatorLoading = YES;
    [self performSelector:@selector(loadMoreHistoryMessage) withObject:nil afterDelay:0.5f];
}

- (void)scrollToLoadMoreNewerMessage {
    if (self.chatVC.threadParentId.length > 0) {
        if (self.isIndicatorLoading || self.isLoadingHistoryMessage || !self.threadAfterHasMore) {
            return;
        }
        self.isIndicatorLoading = YES;
        NSUInteger requestVersion = self.threadHistoryRequestVersion;
        NSString *parentId = [self.chatVC.threadParentId copy];
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf || strongSelf.threadHistoryRequestVersion != requestVersion ||
                ![strongSelf.chatVC.threadParentId isEqualToString:parentId]) {
                return;
            }
            [strongSelf loadMoreNewerMessage];
        });
        return;
    }
    self.isIndicatorLoading = YES;
    [self performSelector:@selector(loadMoreNewerMessage) withObject:nil afterDelay:0.5f];
}

- (void)scrollToSuitablePosition {
    //滚动到用户指定时间的消息
    [self scrollToLocatedMessage];
}

- (void)cancelAppendMessageQueue {
    [self.appendMessageQueue cancelAllOperations];
    if (self.chatVC.isThreadMessageDetail) {
        [NSObject cancelPreviousPerformRequestsWithTarget:self
                                                selector:@selector(loadMoreHistoryMessage)
                                                  object:nil];
        self.threadHistoryRequestVersion++;
        self.threadInitialHistoryLoading = NO;
        self.isLoadingHistoryMessage = NO;
        self.isIndicatorLoading = NO;
        [self.pendingInitialThreadMessages removeAllObjects];
        [self.cachedReloadMessages removeAllObjects];
        [self.chatVC.collectionViewHeader stopAnimating];
    }
}

- (void)tapRightBottomMsgCountIcon:(UIGestureRecognizer *)gesture {
    [self.unreadNewMsgArr removeAllObjects];
    if (gesture.state == UIGestureRecognizerStateEnded) {
        if (self.chatVC.isThreadMessageDetail) {
            self.chatVC.threadShouldFollowNewIncomingMessages = YES;
        }
        if (self.isLoadingHistoryMessage) {
            /// 0.35 的作用时在滚动动画完成后执行 滚动动画的执行时间大约是0.35
            dispatch_after(
                dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    NSArray<RCMessageModel *> *messageReactionModels = [self appendLastestMessageToDataSource];
                    NSInteger count = messageReactionModels.count;
                    NSInteger totalcount = self.chatVC.conversationDataRepository.count;
                    [self.chatVC.conversationDataRepository removeObjectsInRange:NSMakeRange(0, totalcount - count)];
                    [self.chatVC.conversationMessageCollectionView reloadData];
                    [self scheduleLoadMessageReactionSummariesAfterBatchUpdateForModels:messageReactionModels];
                });
        }
        [self.chatVC scrollToBottomAnimated:YES];
    }
    self.isLoadingHistoryMessage = NO;
}

- (void)tapRightTopMsgUnreadButton {
    self.isLoadingHistoryMessage = YES;
    [self loadRightTopUnreadMessages];
}

- (void)addOldMessageNotificationMessage {
    if (self.chatVC.unReadButton != nil && self.chatVC.enableUnreadMessageIcon) {
        //如果会话里都是未注册自定义消息，这时获取到的数据源是 0，点击右上角未读按钮会崩溃
        if (self.chatVC.conversationDataRepository.count > 0) {
            RCMessageModel *model = [RCMessageModel modelWithMessage:[self generateOldMessage]];
            RCMessageModel *lastMessageModel = [self.chatVC.conversationDataRepository objectAtIndex:0];
            model.messageId = lastMessageModel.messageId;
            [self.chatVC.conversationDataRepository insertObject:model atIndex:0];
            if (model) {
                [self rrs_fetchReadReceiptV5Info:@[model]];
            }
        }
        [self.chatVC.unReadButton removeFromSuperview];
        self.chatVC.unReadButton = nil;
        self.chatVC.unReadMessage = 0;
    }
}

- (RCMessage *)generateOldMessage{
    RCOldMessageNotificationMessage *oldMessageTip = [[RCOldMessageNotificationMessage alloc] init];
    RCMessage *oldMessage = [[RCMessage alloc] initWithType:self.chatVC.conversationType targetId:self.chatVC.targetId direction:MessageDirection_SEND content:oldMessageTip];
    return oldMessage;
}

- (void)loadUnReadMentionedMessages{
    RCMessage *firstUnReadMentionedMessagge = [self.unreadMentionedMessages firstObject];
    long long localTime = firstUnReadMentionedMessagge.sentTime;
    __weak typeof(self) weakSelf = self;
    [self getHistoryMessageV2:localTime+1 order:RCHistoryMessageOrderDesc loadType:self.chatVC.loadMessageType complete:^(NSArray *oldMsgs, BOOL isRemaining, RCConversationLoadMessageType type, BOOL isDoubleCallback) {
        __strong typeof(weakSelf) strongSelf = weakSelf;

        long long time = localTime-1;
        if (oldMsgs.count > 0) {
            RCMessage *msg = oldMsgs.firstObject;
            time = msg.sentTime;
        }
        __weak typeof(strongSelf) weakSelf2 = strongSelf;

        [strongSelf getHistoryMessageV2:time order:RCHistoryMessageOrderAsc loadType:type complete:^(NSArray *newMsgs, BOOL isRemaining, RCConversationLoadMessageType type, BOOL isDoubleCallback) {
            __strong typeof(weakSelf2) strongSelf2 = weakSelf2;

            NSMutableArray *msgArr = [NSMutableArray array];
            if (oldMsgs != nil) {
                msgArr = [[oldMsgs reverseObjectEnumerator] allObjects].mutableCopy;
            }
            [msgArr addObjectsFromArray:newMsgs];
            
            if (strongSelf2.firstUnreadMessage) {
                for (int i = 0; i < msgArr.count; i ++) {
                    RCMessage *message = msgArr[i];
                    if(message.messageId == strongSelf2.firstUnreadMessage.messageId){
                        RCMessage *oldMsg = [strongSelf2 generateOldMessage];
                        if(oldMsg) {
                            [msgArr insertObject:oldMsg atIndex:i];
                        }
                        break;
                    }
                }
            }
            //移除所有的已经加载的消息
            [strongSelf2.chatVC.conversationDataRepository removeAllObjects];
            [strongSelf2.chatVC.conversationMessageCollectionView reloadData];
            /*
             bugID=50466:
             reloadData 之后 collectionView 还没有完成渲染, 此时直接访问 collectionView 的 UI 内容会有问题, 需要先标记视图
             为脏数据, 再启用渲染, 之后的 UI 访问才能正常
             */
            [strongSelf2.chatVC.conversationMessageCollectionView setNeedsLayout];
            [strongSelf2.chatVC.conversationMessageCollectionView layoutIfNeeded];

            [strongSelf2 loadMoreNewerMessageV2:msgArr];
           
            [strongSelf2 scrollToSpecifiedPosition:YES baseMeassage:firstUnReadMentionedMessagge];
            // message 加载完成后, 再次滚动需要检测是否移除未读消息按钮
            if (RC_IOS_SYSTEM_VERSION_GREATER_THAN_OR_EQUAL_TO(@"18.0")) {
                if (firstUnReadMentionedMessagge.messageId == self.firstUnreadMessage.messageId) {
                    self.hideUnreadBtnForMentioned = NO;
                    [self.chatVC.unReadButton removeFromSuperview];
                    self.chatVC.unReadButton = nil;
                    self.chatVC.unReadMessage = 0;
                } else {
                    strongSelf2.hideUnreadBtnForMentioned = YES;
                }
            } else {
                strongSelf2.hideUnreadBtnForMentioned = YES;
            }

            //判断是否是最后一条消息,如果是，隐藏底部新消息按钮
            NSArray *latestMessageArray = [[RCCoreClient sharedCoreClient] getLatestMessages:weakSelf.chatVC.conversationType targetId:weakSelf.chatVC.targetId count:1];
            if (latestMessageArray.count > 0) {
                RCMessage *curLastMessage = [msgArr lastObject];
                RCMessage *latestMessage = [latestMessageArray lastObject];
                if (latestMessage.messageId == curLastMessage.messageId) {
                    strongSelf2.chatVC.unreadRightBottomIcon.hidden = YES;
                    [strongSelf2.unreadNewMsgArr removeAllObjects];
                }
            }
            [strongSelf2.unreadMentionedMessages removeObject:firstUnReadMentionedMessagge];
            [strongSelf2 setupUnReadMentionedButton];
        }];
    }];
}

- (void)hideUnreadButtonAfterLoadMetionedMessageWith:(RCMessageModel *)message {
// bugfix: 50540
    if (!self.hideUnreadBtnForMentioned) {
        return;
    }
    if (self.chatVC.unReadMessage == 0) {
        self.hideUnreadBtnForMentioned = NO;
        return;
    }
    if(message.messageId == self.firstUnreadMessage.messageId) {
        self.hideUnreadBtnForMentioned = NO;
        [self.chatVC.unReadButton removeFromSuperview];
        self.chatVC.unReadButton = nil;
        self.chatVC.unReadMessage = 0;
    }
}

- (void)loadRightTopUnreadMessages{
    __weak typeof(self) weakSelf = self;
    [self getHistoryMessageV2:self.firstUnreadMessage.sentTime order:RCHistoryMessageOrderAsc loadType:self.chatVC.loadMessageType complete:^(NSArray *messages, BOOL isRemaining, RCConversationLoadMessageType type, BOOL isDoubleCallback) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        //移除所有的已经加载的消息，页面只剩下从第一条未读开始的消息
        [strongSelf.chatVC.conversationDataRepository removeAllObjects];
        NSMutableArray *oldMessageArray = [NSMutableArray array];
        if (strongSelf.firstUnreadMessage) {
            [oldMessageArray addObject:strongSelf.firstUnreadMessage];
        }
        [oldMessageArray addObjectsFromArray:messages];
        if (oldMessageArray.count > 0) {
            RCMessage *oldMsg = [strongSelf generateOldMessage];
            if(oldMsg) {
                [oldMessageArray insertObject:oldMsg atIndex:0];
            }
        }
        [strongSelf loadMoreNewerMessageV2:oldMessageArray];
        [strongSelf scrollToSpecifiedPosition:NO baseMeassage:strongSelf.firstUnreadMessage];
        [strongSelf.chatVC.unReadButton removeFromSuperview];
        strongSelf.chatVC.unReadButton = nil;
        strongSelf.chatVC.unReadMessage = 0;
    }];
}

- (void)scrollToSpecifiedPosition:(BOOL)ifUnReadMentioned baseMeassage:(RCMessage *)baseMeassage{
    [self.chatVC.conversationMessageCollectionView reloadData];
    [self.chatVC.conversationMessageCollectionView setNeedsLayout];
    [self.chatVC.conversationMessageCollectionView layoutIfNeeded];
    if (self.chatVC.conversationDataRepository.count > 0) {
        if (ifUnReadMentioned) {
            for (int i = 0; i < self.chatVC.conversationDataRepository.count; i++) {
                RCMessageModel *model = self.chatVC.conversationDataRepository[i];
                if (baseMeassage.messageId == model.messageId) {
                    NSIndexPath *indexPath = [NSIndexPath indexPathForRow:i inSection:0];
                    [self.chatVC.conversationMessageCollectionView scrollToItemAtIndexPath:indexPath
                                                                   atScrollPosition:UICollectionViewScrollPositionTop
                                                                           animated:NO];
                    break;
                }
            }
        }else {
            [self.chatVC.conversationMessageCollectionView scrollToItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]
                                                           atScrollPosition:UICollectionViewScrollPositionTop
                                                                   animated:YES];
        }
        
    }
}

- (void)setupUnReadMentionedButton {
    if (self.chatVC.conversationDataRepository.count > 0) {
        if (self.unreadMentionedMessages && self.chatVC.enableUnreadMentionedIcon == YES) {
            if (self.unreadMentionedMessages.count == 0) {
                self.chatVC.unReadMentionedButton.hidden = YES;
            }else{
                self.chatVC.unReadMentionedButton.hidden = NO;
                NSString *unReadMentionedMessagesCount = [NSString stringWithFormat:@"%ld", (long)self.unreadMentionedMessages.count];
                NSString *stringUnReadMentioned = [NSString stringWithFormat:RCLocalizedString(@"HaveMentionedMeCount"), unReadMentionedMessagesCount];
                
                self.chatVC.unReadMentionedLabel.text = stringUnReadMentioned;
                [self.chatVC.util adaptUnreadButtonSize:self.chatVC.unReadMentionedLabel];
            }
        }else {
            self.chatVC.unReadMentionedButton.hidden = YES;
        }
    }else {
        [self.unreadMentionedMessages removeAllObjects];
        self.chatVC.unReadMentionedButton.hidden = YES;
    }
}

- (void)tapRightTopUnReadMentionedButton:(UIButton *)sender {
    if (self.unreadMentionedMessages.count <= 0) {
        return;
    }
    self.isLoadingHistoryMessage = YES;
    [self loadUnReadMentionedMessages];
}

- (BOOL)isShowUnreadView:(RCMessageModel *)model {
    if (model.messageDirection == MessageDirection_SEND && model.sentStatus == SentStatus_SENT &&
        model.messageId == self.showUnreadViewMessageId) {
        if ([RCKitConfigCenter.message.enabledReadReceiptConversationTypeList containsObject:@(self.chatVC.conversationType)] &&
            [self.chatVC.util enabledReadReceiptMessage:model] &&
            (self.chatVC.conversationType == ConversationType_DISCUSSION || self.chatVC.conversationType == ConversationType_GROUP)) {
            return YES;
        }
    }
    return NO;
}


- (void)resetSectionHeaderView {
    self.isIndicatorLoading = YES;
    CGPoint offset = self.chatVC.conversationMessageCollectionView.contentOffset;
    if (!self.allMessagesAreLoaded) {
        offset.y += COLLECTION_VIEW_REFRESH_CONTROL_HEIGHT;
    }
    [UIView setAnimationsEnabled:NO];
    UICollectionViewLayout *layout = self.chatVC.conversationMessageCollectionView.collectionViewLayout;
    [self.chatVC.conversationMessageCollectionView.collectionViewLayout invalidateLayout];
    [self.chatVC.conversationMessageCollectionView setCollectionViewLayout:layout];
    [self.chatVC.conversationMessageCollectionView performBatchUpdates:^{
        self.chatVC.conversationMessageCollectionView.contentOffset = offset;
    }
        completion:^(BOOL finished) {
            self.isIndicatorLoading = NO;
            [UIView setAnimationsEnabled:YES];
        }];
}



- (void)delaySendReadReceiptMessage:(long long)sentTime {
    if (sentTime > 0) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if ([RCRRSUtil isSupportReadReceiptV5]) {
                return;
            }
            [[RCCoreClient sharedCoreClient] sendReadReceiptMessage:self.chatVC.conversationType
                                                         targetId:self.chatVC.targetId
                                                             time:sentTime
                                                          success:nil
                                                            error:nil];
        });
    }
}

//数量不可能无限制的大，这里限制收到消息过多时，就对显示消息数量进行限制。
//用户可以手动下拉更多消息，查看更多历史消息。
- (void)clearOldestMessagesWhenMemoryWarning {
    if (self.chatVC.conversationDataRepository.count > COLLECTION_VIEW_CELL_MAX_COUNT) {
        NSArray *array = [self.chatVC.conversationMessageCollectionView indexPathsForVisibleItems];
        if (array.count > 0) {
            NSIndexPath *indexPath = array.firstObject;
            //当前可见的 cell 是否在即将清理的 200
            //条数据源内，如果在，用户可能正在拉取历史消息，或者查看历史消息，暂不清理，判断大于300，预留100个数据缓冲，避免用户感觉突兀
            if (indexPath.row > 300) {
                NSRange range = NSMakeRange(0, COLLECTION_VIEW_CELL_REMOVE_COUNT);
                [self.chatVC.conversationDataRepository removeObjectsInRange:range];
                [self.chatVC.conversationMessageCollectionView reloadData];
            }
        } else {
            //聊天页面生命周期未结束但是又不在当前展示页面，直接清理
            NSRange range = NSMakeRange(0, COLLECTION_VIEW_CELL_REMOVE_COUNT);
            [self.chatVC.conversationDataRepository removeObjectsInRange:range];
            [self.chatVC.conversationMessageCollectionView reloadData];
        }
    }
}

- (void)scrollToLocatedMessage {
    if (self.chatVC.locatedMessageSentTime != 0) {
        for (int i = 0; i < self.chatVC.conversationDataRepository.count; i++) {
            RCMessageModel *model = self.chatVC.conversationDataRepository[i];
            if (model.sentTime == self.chatVC.locatedMessageSentTime) {
                NSIndexPath *indexPath = [NSIndexPath indexPathForRow:i inSection:0];
                [self.chatVC.conversationMessageCollectionView scrollToItemAtIndexPath:indexPath
                                                               atScrollPosition:UICollectionViewScrollPositionTop
                                                                       animated:NO];
                self.chatVC.locatedMessageSentTime = 0;
                break;
            }
        }
    }
}

- (void)scrollDidEnd{
    if (!self.isLoadingHistoryMessage) {
        CGFloat height = self.chatVC.conversationMessageCollectionView.frame.size.height;
        CGFloat contentOffsetY = self.chatVC.conversationMessageCollectionView.contentOffset.y;
        CGFloat bottomOffset = self.chatVC.conversationMessageCollectionView.contentSize.height - contentOffsetY;
        //经常出现滚动到底部bottomOffset比height大，误差值在0.2左右，这里加10是规避误差值
        if (bottomOffset <= height+10){
            //在最底部
            self.isShowingLastestMessage = YES;
        }else{
            self.isShowingLastestMessage = NO;
        }
    }
}

- (BOOL)isAtLoadedThreadBottom {
    UICollectionView *collection = self.chatVC.conversationMessageCollectionView;
    return CGRectGetMaxY(collection.bounds) >= collection.contentSize.height + collection.contentInset.bottom - 1.0;
}

- (BOOL)isAtTheBottomOfTableView {
    if ([self.chatVC rc_isThreadMessageLocationProtected]) {
        if (!self.chatVC.threadShouldFollowNewIncomingMessages && self.chatVC.threadLocatedMessageUId.length <= 0) {
            return NO;
        }
    }
    return [self isAtTheBottomOfTableViewForLayout];
}

- (BOOL)isAtTheBottomOfTableViewForLayout {
    if ([self.chatVC rc_isThreadMessageLocationProtected]) {
        if (self.chatVC.threadLocatedMessageUId.length > 0 || self.chatVC.conversationMessageCollectionView.dragging ||
            (self.threadAfterHasMore && !self.threadCanFollowLoadedBottom)) {
            return NO;
        }
        return [self isAtLoadedThreadBottom];
    }
    if (self.isLoadingHistoryMessage){
        return NO;
    }
    if (!self.isShowingLastestMessage) {
        NSIndexPath *lastIndexPath = [NSIndexPath indexPathForItem:self.chatVC.conversationDataRepository.count - 1
                                                         inSection:0];
        BOOL isLastMessageVisible = [[self.chatVC.conversationMessageCollectionView indexPathsForVisibleItems] containsObject:lastIndexPath];
        self.isShowingLastestMessage = isLastMessageVisible;
    }
    return self.isShowingLastestMessage;
}

- (BOOL)isLoadingHistoryMessage {
    if (self.chatVC.conversationDataRepository.count == 0) {
        return NO;
    }
    return _isLoadingHistoryMessage;
}

- (void)streamMessageCellDidUpdate:(NSNotification *)notifi {
    if (![self.chatVC rc_isThreadMessageLocationProtected] &&
        (self.isShowingLastestMessage || [self isAtTheBottomOfTableView])) {
        [self.chatVC scrollToBottomAnimated:YES];
    }
}

- (BOOL)isSupportReadReceiptV5 {
    return [[RCCoreClient sharedCoreClient] getAppSettings].readReceiptVersion == RCMessageReadReceiptVersion5;
}

#pragma mark - getter

- (BOOL)isMentionedEnabled {
    if((self.chatVC.conversationType == ConversationType_GROUP || self.chatVC.conversationType == ConversationType_DISCUSSION || self.chatVC.conversationType == ConversationType_ULTRAGROUP)) {
        return RCKitConfigCenter.message.enableMessageMentioned;
    }
    return NO;
}

@end
