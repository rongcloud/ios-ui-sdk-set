//
//  RCConversationDataSource+Edit.m
//  RongIMKit
//
//  Created by Lang on 2025/7/26.
//  Copyright © 2025 RongCloud. All rights reserved.
//

#import "RCConversationDataSource+Edit.h"
#import <RongIMLibCore/RongIMLibCore.h>
#import "RCConversationViewController.h"
#import "RCConversationViewController+internal.h"
#import "RCKitCommonDefine.h"
#import "RCMessageModel+Edit.h"
#import "RCReferencedContentView.h"
#import "RCConversationVCUtil.h"
#import "RCThreadMessageDetailViewController.h"

@interface RCThreadMessageDetailViewController (MessageEdit)
- (void)edit_refreshThreadParentMessageWithModel:(RCMessageModel *)model;
- (void)invalidateThreadHeaderLayout;
@end

@interface RCConversationDataSource ()

@property (nonatomic, weak) RCConversationViewController *chatVC;

@end

@interface RCConversationDataSource (EditPrivate)

- (nullable RCMessage *)quotedMessageFromRepositoryModel:(RCMessageModel *)model;
- (BOOL)edit_applyReferenceModel:(RCMessageModel *)refModel
                 withEditedModel:(RCMessageModel *)newModel
                    storedMessage:(nullable RCMessage *)storedMessage;
- (void)edit_reconcileThreadReferenceSnapshotForModel:(RCMessageModel *)model
                                               changed:(BOOL)changed
                                            completion:(nullable void (^)(BOOL changed))completion;

@end

@implementation RCConversationDataSource (Edit)

- (void)edit_refreshReferenceMessage:(NSArray<RCMessage *> *)messages
                            complete:(void (^)(NSArray<RCMessage *> * _Nonnull))complete {
    
    if (self.chatVC.conversationType != ConversationType_PRIVATE
        && self.chatVC.conversationType != ConversationType_GROUP) {
        if (complete) {
            complete(messages);
        }
        return;
    }
    // 筛选出 引用消息
    NSMutableArray *referenceMessages = [NSMutableArray array];
    for (RCMessage *message in messages) {
        if ([message.content isMemberOfClass:[RCReferenceMessage class]]) {
            RCReferenceMessage *refMsg = (RCReferenceMessage *)message.content;
            if (refMsg.referMsgStatus == RCReferenceMessageStatusDefault
                || refMsg.referMsgStatus == RCReferenceMessageStatusModified) {
                if (message.messageUId.length > 0) {
                    [referenceMessages addObject:message.messageUId];
                }
            }
        }
    }
    if (referenceMessages.count == 0) {
        if (complete) {
            complete(messages);
        }
        return;
    }
    
    RCRefreshReferenceMessageParams *params = [[RCRefreshReferenceMessageParams alloc] init];
    RCConversationIdentifier *conversationIdentifier = [[RCConversationIdentifier alloc] init];
    conversationIdentifier.type = self.chatVC.conversationType;
    conversationIdentifier.targetId = self.chatVC.targetId;
    params.conversationIdentifier = conversationIdentifier;
    params.messageUIds = referenceMessages;
    
    // 初始化合并回调状态
    [self edit_setupCombineCallbackWithMessages:messages complete:complete];
    
    [[RCCoreClient sharedCoreClient] refreshReferenceMessageWithParams:params localMessageBlock:^(NSArray<RCMessageResult *> * _Nonnull results) {
        [self edit_handleLocalResults:results];
    } remoteMessageBlock:^(NSArray<RCMessageResult *> * _Nonnull results) {
        [self edit_handleRemoteResults:results];
    } errorBlock:^(RCErrorCode code) {
        [self edit_handleError:code];
    }];
}

// 传入被引用消息的 UId 数组，设置指定的消息编辑状态, 最后更新列表指定项
- (void)edit_setUIReferenceMessagesEditStatus:(RCReferenceMessageStatus)status
                        forMessageUIds:(NSArray<NSString *> *)messageUIds {
    [self edit_setUIReferenceMessagesEditStatus:status forMessageUIds:messageUIds recalledMessage:nil];
}

- (NSArray<RCMessageModel *> *)edit_setUIReferenceMessagesEditStatus:(RCReferenceMessageStatus)status
                                                      forMessageUIds:(NSArray<NSString *> *)messageUIds
                                                     recalledMessage:(RCMessage *)recalledMessage {
    if (messageUIds.count == 0) {
        return @[];
    }
    RCQuoteMessageStatus quoteStatus = RCQuoteMessageStatusDefault;
    RCQuoteReferenceLoadStatus quoteLoadStatus = RCQuoteReferenceLoadStatusUnknown;
    if (status == RCReferenceMessageStatusDeleted) {
        quoteStatus = RCQuoteMessageStatusDeleted;
        quoteLoadStatus = RCQuoteReferenceLoadStatusDeleted;
    } else if (status == RCReferenceMessageStatusRecalled) {
        quoteStatus = RCQuoteMessageStatusRecalled;
        quoteLoadStatus = RCQuoteReferenceLoadStatusRecalled;
    }
    if (quoteStatus != RCQuoteMessageStatusDefault) {
        [RCConversationVCUtil markQuoteMessageUIds:messageUIds
                                  conversationType:self.chatVC.conversationType
                                          targetId:self.chatVC.targetId
                                         channelId:self.chatVC.channelId
                                             status:quoteStatus];
    }
    NSSet<NSString *> *uidSet = [NSSet setWithArray:messageUIds];
    NSMutableArray *indexPaths = [NSMutableArray array];
    NSMutableArray<RCMessageModel *> *recalledReferences = [NSMutableArray array];
    NSArray<RCMessageModel *> *repository = self.chatVC.conversationDataRepository;
    RCThreadMessageDetailViewController *threadVC = [self.chatVC isKindOfClass:RCThreadMessageDetailViewController.class]
        ? (RCThreadMessageDetailViewController *)self.chatVC : nil;
    RCMessageModel *parent = [threadVC rc_threadReplyQuoteParentModel];
    if (parent && [self edit_model:parent quotesMessageUIdInSet:uidSet]) {
        repository = [(repository ?: @[]) arrayByAddingObject:parent];
    }
    for (NSUInteger i = 0; i < repository.count; i++) {
        RCMessageModel *model = repository[i];
        BOOL shouldUpdate = NO;
        // v1: RCReferenceMessage 类型
        if ([model.content isKindOfClass:[RCReferenceMessage class]]) {
            RCReferenceMessage *refMsg = (RCReferenceMessage *)model.content;
            if (refMsg.referMsgUid.length > 0 && [uidSet containsObject:refMsg.referMsgUid]) {
                refMsg.referMsgStatus = status;
                shouldUpdate = YES;
            }
        }
        NSString *displayUId = [RCReferencedContentView referenceMessageUIdForMessageModel:model];
        if (displayUId.length > 0 && [uidSet containsObject:displayUId]) {
            if (quoteStatus != RCQuoteMessageStatusDefault) {
                if (model.quoteInfo.messageUId.length > 0) {
                    model.quoteInfo.quoteMessageStatus = quoteStatus;
                } else {
                    model.threadParentStatus = quoteStatus == RCQuoteMessageStatusDeleted ? 2 : 1;
                }
                model.quoteReferenceLoadStatus = quoteLoadStatus;
                RCMessage *recall = recalledMessage ?: model.quoteReferencedMessage;
                model.quoteReferencedMessage = quoteStatus == RCQuoteMessageStatusRecalled &&
                    [recall.messageUId isEqualToString:displayUId] &&
                    [recall.content isKindOfClass:[RCRecallNotificationMessage class]] &&
                    !((RCRecallNotificationMessage *)recall.content).isDelete ? recall : nil;
            }
            shouldUpdate = YES;
        }
        if (shouldUpdate) {
            model.quoteReferenceVersion++;
            model.cellSize = CGSizeZero;
            if (model == parent) {
                [threadVC clearThreadReplyHeightCacheForModel:model];
                [threadVC invalidateThreadHeaderLayout];
                continue;
            }
            if (recalledMessage && model.quoteReferencedMessage == recalledMessage) {
                [recalledReferences addObject:model];
                continue;
            }
            [threadVC clearThreadReplyHeightCacheForModel:model];
            [indexPaths addObject:[NSIndexPath indexPathForItem:i inSection:0]];
        }
    }
    if (indexPaths.count > 0) {
        dispatch_main_async_safe(^{
            [self.chatVC.conversationMessageCollectionView reloadItemsAtIndexPaths:indexPaths];
        });
    }
    return recalledReferences;
}

- (NSArray<NSString *> *)edit_quotedMessageUIdsForModel:(RCMessageModel *)model {
    if (!model) {
        return @[];
    }
    NSString *displayUId = [RCReferencedContentView referenceMessageUIdForMessageModel:model];
    if (displayUId.length > 0 || model.quoteInfo.messageUId.length > 0) {
        return displayUId.length > 0 ? @[displayUId] : @[];
    }
    NSMutableArray<NSString *> *messageUIds = [NSMutableArray arrayWithCapacity:2];
    if ([model.content isKindOfClass:[RCReferenceMessage class]]) {
        RCReferenceMessage *refMsg = (RCReferenceMessage *)model.content;
        if (refMsg.referMsgUid.length > 0) {
            [messageUIds addObject:refMsg.referMsgUid];
        }
    }
    return messageUIds.copy;
}

- (BOOL)edit_model:(RCMessageModel *)model quotesMessageUIdInSet:(NSSet<NSString *> *)uidSet {
    if (uidSet.count == 0) {
        return NO;
    }
    for (NSString *messageUId in [self edit_quotedMessageUIdsForModel:model]) {
        if ([uidSet containsObject:messageUId]) {
            return YES;
        }
    }
    return NO;
}

- (RCMessageContent *)edit_displayContentForEditedModel:(RCMessageModel *)model {
    if (model.modifyInfo.status == RCMessageModifyStatusSuccess && model.modifyInfo.content) {
        return model.modifyInfo.content;
    }
    return model.content;
}

- (void)edit_preserveReferenceFromModel:(RCMessageModel *)model inContent:(RCMessageContent *)content {
    if (![model.content isKindOfClass:RCReferenceMessage.class] || ![content isKindOfClass:RCReferenceMessage.class]) {
        return;
    }
    RCReferenceMessage *current = (RCReferenceMessage *)model.content;
    RCReferenceMessage *updated = (RCReferenceMessage *)content;
    if (current.referMsgStatus > updated.referMsgStatus && [current.referMsgUid isEqualToString:updated.referMsgUid]) {
        updated.referMsgStatus = current.referMsgStatus;
        updated.referMsg = current.referMsg;
    }
}

- (void)edit_addReferenceIndex:(NSUInteger)idx
                forMessageUId:(NSString *)messageUId
             referUidToIndexes:(NSMutableDictionary<NSString *, NSMutableIndexSet *> *)referUidToIndexes {
    if (messageUId.length == 0) {
        return;
    }
    NSMutableIndexSet *set = referUidToIndexes[messageUId];
    if (!set) {
        set = [NSMutableIndexSet indexSet];
        referUidToIndexes[messageUId] = set;
    }
    [set addIndex:idx];
}

- (BOOL)edit_isThreadMessage:(RCMessageModel *)model {
    return model.parentId.length > 0 || model.isParent ||
        (self.chatVC.isThreadMessageDetail && [model.messageUId isEqualToString:self.chatVC.threadParentId]);
}

- (BOOL)edit_canRefreshQuote:(RCMessageModel *)model {
    return [RCReferencedContentView referenceMessageStatusForMessageModel:model] == RCQuoteMessageStatusDefault &&
        model.quoteReferenceLoadStatus != RCQuoteReferenceLoadStatusDeleted &&
        model.quoteReferenceLoadStatus != RCQuoteReferenceLoadStatusRecalled;
}

- (BOOL)edit_matchesCurrentConversation:(RCMessageModel *)model {
    return model.conversationType == self.chatVC.conversationType && [model.targetId isEqualToString:self.chatVC.targetId] &&
        [(model.channelId ?: @"") isEqualToString:(self.chatVC.channelId ?: @"")];
}

- (BOOL)edit_applyReferenceModel:(RCMessageModel *)refModel withEditedModel:(RCMessageModel *)newModel {
    return [self edit_applyReferenceModel:refModel withEditedModel:newModel storedMessage:nil];
}

- (BOOL)edit_applyReferenceModel:(RCMessageModel *)refModel
                 withEditedModel:(RCMessageModel *)newModel
                    storedMessage:(RCMessage *)storedMessage {
    BOOL isThreadMessage = [self edit_isThreadMessage:newModel];
    if (newModel.modifyInfo.status != RCMessageModifyStatusSuccess) {
        return NO;
    }
    RCMessageContent *editedContent = [self edit_displayContentForEditedModel:newModel];
    if (refModel.quoteInfo.messageUId.length == 0 &&
        ![RCReferencedContentView shouldShowQuoteCardForMessageModel:refModel] &&
        [refModel.content isKindOfClass:[RCReferenceMessage class]]) {
        RCReferenceMessage *refMsg = (RCReferenceMessage *)refModel.content;
        if (![refMsg.referMsgUid isEqualToString:newModel.messageUId] ||
            refMsg.referMsgStatus >= RCReferenceMessageStatusRecalled) {
            return NO;
        }
        if (newModel.hasChanged) {
            refMsg.referMsgStatus = RCReferenceMessageStatusModified;
        }

        if ([editedContent isKindOfClass:[RCTextMessage class]] &&
            [refMsg.referMsg isKindOfClass:[RCTextMessage class]]) {
            ((RCTextMessage *)refMsg.referMsg).content = ((RCTextMessage *)editedContent).content;
        } else if ([editedContent isKindOfClass:[RCReferenceMessage class]] &&
                   [refMsg.referMsg isKindOfClass:[RCReferenceMessage class]]) {
            ((RCReferenceMessage *)refMsg.referMsg).content = ((RCReferenceMessage *)editedContent).content;
        }
    } else if ([[RCReferencedContentView referenceMessageUIdForMessageModel:refModel]
                isEqualToString:newModel.messageUId]) {
        if (![self edit_canRefreshQuote:refModel]) {
            return NO;
        }
        RCMessage *quotedMessage = refModel.quoteReferencedMessage;
        if (isThreadMessage || (storedMessage.hasChanged && storedMessage.modifyInfo.status == RCMessageModifyStatusSuccess &&
                                storedMessage.modifyInfo.timestamp >= newModel.modifyInfo.timestamp)) {
            // 保留 Lib 消息的真实编辑时间，供仍在途的引用查询比较版本。
            if (!storedMessage.hasChanged || !storedMessage.content ||
                storedMessage.modifyInfo.status != RCMessageModifyStatusSuccess ||
                ![storedMessage.messageUId isEqualToString:newModel.messageUId] ||
                storedMessage.conversationType != refModel.conversationType ||
                ![storedMessage.targetId isEqualToString:refModel.targetId] ||
                ![(storedMessage.channelId ?: @"") isEqualToString:(refModel.channelId ?: @"")] ||
                [storedMessage.content isKindOfClass:[RCRecallNotificationMessage class]] ||
                storedMessage.modifyInfo.timestamp < newModel.modifyInfo.timestamp ||
                storedMessage.modifyInfo.timestamp < quotedMessage.modifyInfo.timestamp) {
                return NO;
            }
            refModel.quoteReferencedMessage = storedMessage;
        } else {
            if (!newModel.hasChanged || quotedMessage.modifyInfo.timestamp > newModel.modifyInfo.timestamp) {
                return NO;
            }
            if (!quotedMessage) {
                if (newModel.messageId <= 0 || ![self edit_matchesCurrentConversation:newModel]) {
                    return NO;
                }
                quotedMessage = [self quotedMessageFromRepositoryModel:newModel];
                refModel.quoteReferencedMessage = quotedMessage;
            }
            quotedMessage.content = editedContent;
            quotedMessage.objectName = newModel.objectName;
            quotedMessage.hasChanged = newModel.hasChanged;
            quotedMessage.modifyInfo.timestamp = newModel.modifyInfo.timestamp;
            quotedMessage.messageId = newModel.messageId;
            quotedMessage.senderUserId = newModel.senderUserId;
            quotedMessage.sentTime = newModel.sentTime;
            quotedMessage.receivedTime = newModel.receivedTime;
            quotedMessage.extra = newModel.extra;
        }
        refModel.quoteReferenceLoadStatus = RCQuoteReferenceLoadStatusLoaded;
    } else {
        return NO;
    }
    refModel.cellSize = CGSizeZero;
    refModel.quoteReferenceVersion++;
    return YES;
}

- (void)edit_reconcileThreadReplySnapshot:(RCMessageModel *)model {
    [self edit_reconcileThreadReplySnapshot:model completion:nil];
}

- (void)edit_reconcileThreadReplySnapshot:(RCMessageModel *)model completion:(void (^)(BOOL))completion {
    [self edit_reconcileThreadReplySnapshot:model storedMessages:nil completion:completion];
}

- (void)edit_reconcileThreadReplySnapshot:(RCMessageModel *)model
                           storedMessages:(NSMutableDictionary<NSString *, RCMessage *> *)storedMessages
                               completion:(void (^)(BOOL))completion {
    if (!model) {
        dispatch_main_async_safe(^{
            if (completion) {
                completion(NO);
            }
        });
        return;
    }

    BOOL needsMessageLookup = model.messageUId.length > 0 &&
        ((model.parentId.length > 0 &&
          ([model.content isKindOfClass:[RCTextMessage class]] ||
           [model.content isKindOfClass:[RCReferenceMessage class]])) ||
         (model.parentId.length == 0 && model.hasChanged) ||
         (storedMessages && [self edit_isThreadMessage:model] && model.modifyInfo.status == RCMessageModifyStatusSuccess));
    if (!needsMessageLookup) {
        dispatch_main_async_safe(^{
            [self edit_reconcileThreadReferenceSnapshotForModel:model changed:NO completion:completion];
        });
        return;
    }

    NSString *messageUId = model.messageUId;
    [[RCCoreClient sharedCoreClient] getMessageByUId:messageUId completion:^(RCMessage *_Nullable stored) {
        dispatch_main_async_safe(^{
            BOOL changed = NO;
            if ([model.messageUId isEqualToString:messageUId] && [stored.messageUId isEqualToString:messageUId] &&
                stored.conversationType == model.conversationType && [stored.targetId isEqualToString:model.targetId] &&
                [(stored.channelId ?: @"") isEqualToString:(model.channelId ?: @"")]) {
                storedMessages[messageUId] = stored;
                if (model.parentId.length == 0 && model.hasChanged && stored.threadInfo.parentId.length > 0) {
                    model.parentId = stored.threadInfo.parentId;
                    model.threadParentStatus = stored.threadInfo.parentStatus;
                }
                if ((model.parentId.length > 0 || (storedMessages && [self edit_isThreadMessage:model])) &&
                    ([model.content isKindOfClass:[RCTextMessage class]] ||
                     [model.content isKindOfClass:[RCReferenceMessage class]]) &&
                    stored.hasChanged && stored.modifyInfo.timestamp > model.modifyInfo.timestamp &&
                    stored.modifyInfo.status == RCMessageModifyStatusSuccess &&
                    [stored.objectName isEqualToString:model.objectName]) {
                    model.content = stored.content;
                    model.hasChanged = stored.hasChanged;
                    model.modifyInfo = stored.modifyInfo;
                    model.cellSize = CGSizeZero;
                    changed = YES;
                }
            }
            [self edit_reconcileThreadReferenceSnapshotForModel:model changed:changed completion:completion];
        });
    }];
}

- (void)edit_reconcileThreadReferenceSnapshotForModel:(RCMessageModel *)model
                                               changed:(BOOL)changed
                                            completion:(void (^)(BOOL))completion {
    if (![model.content isKindOfClass:[RCReferenceMessage class]]) {
        if (completion) {
            completion(changed);
        }
        return;
    }

    RCReferenceMessage *reference = (RCReferenceMessage *)model.content;
    NSString *referMessageUId = reference.referMsgUid;
    if (referMessageUId.length == 0 || reference.referMsgStatus >= RCReferenceMessageStatusRecalled) {
        if (completion) {
            completion(changed);
        }
        return;
    }

    [[RCCoreClient sharedCoreClient] getMessageByUId:referMessageUId completion:^(RCMessage *_Nullable quoted) {
        dispatch_main_async_safe(^{
            BOOL didChange = changed;
            RCReferenceMessage *currentReference = [model.content isKindOfClass:[RCReferenceMessage class]]
                ? (RCReferenceMessage *)model.content : nil;
            if (quoted && [currentReference.referMsgUid isEqualToString:referMessageUId] &&
                currentReference.referMsgStatus < RCReferenceMessageStatusRecalled &&
                quoted.threadInfo.parentId.length > 0 && quoted.hasChanged &&
                quoted.modifyInfo.status == RCMessageModifyStatusSuccess &&
                ![quoted.content isKindOfClass:[RCRecallNotificationMessage class]]) {
                RCMessageModel *quotedModel = [RCMessageModel modelWithMessage:quoted];
                didChange = [self edit_applyReferenceModel:model
                                          withEditedModel:quotedModel
                                             storedMessage:quoted] || didChange;
            }
            if (completion) {
                completion(didChange);
            }
        });
    }];
}

- (void)edit_reconcileAndRefreshEditedModels:(NSArray<RCMessageModel *> *)models
                                 completion:(void (^)(NSArray<RCMessageModel *> *))completion {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self edit_reconcileAndRefreshEditedModels:models completion:completion];
        });
        return;
    }
    NSDictionary<NSString *, RCMessageModel *> *edited = [self edit_buildUIdToModelDict:models];
    NSArray<RCMessageModel *> *uniqueModels = edited.allValues;
    NSMutableDictionary<NSString *, RCMessage *> *storedMessages = [NSMutableDictionary dictionary];
    dispatch_group_t reconcileGroup = dispatch_group_create();
    for (RCMessageModel *model in uniqueModels) {
        dispatch_group_enter(reconcileGroup);
        [self edit_reconcileThreadReplySnapshot:model storedMessages:storedMessages completion:^(BOOL changed) {
            dispatch_group_leave(reconcileGroup);
        }];
    }
    dispatch_group_notify(reconcileGroup, dispatch_get_main_queue(), ^{
        if (uniqueModels.count && [self edit_matchesCurrentConversation:uniqueModels.firstObject]) {
            [self edit_refreshEditedMessagesByUId:edited storedMessages:storedMessages];
        } else {
            if (completion) {
                completion(@[]);
            }
            return;
        }
        if (completion) {
            completion(uniqueModels);
        }
    });
}

- (void)edit_refreshUIMessagesEditedStatus:(NSArray<RCMessageModel *> *)models {
    dispatch_main_async_safe(^{
        [self edit_refreshEditedMessagesByUId:[self edit_buildUIdToModelDict:models] storedMessages:nil];
    });
}

- (void)edit_refreshEditedMessagesByUId:(NSDictionary<NSString *, RCMessageModel *> *)newMessageDict
                        storedMessages:(NSDictionary<NSString *, RCMessage *> *)storedMessages {
    if (newMessageDict.count == 0) {
        return;
    }

    if ([self.chatVC isKindOfClass:[RCThreadMessageDetailViewController class]]) {
        RCThreadMessageDetailViewController *threadVC = (RCThreadMessageDetailViewController *)self.chatVC;
        RCMessageModel *parent = [threadVC rc_threadReplyQuoteParentModel];
        RCMessageModel *editedParent = threadVC.threadParentId.length ? newMessageDict[threadVC.threadParentId] : nil;
        if (editedParent) {
            [self edit_preserveReferenceFromModel:parent inContent:[self edit_displayContentForEditedModel:editedParent]];
            [threadVC edit_refreshThreadParentMessageWithModel:editedParent];
        }
        NSString *quoteUId = [self edit_quotedMessageUIdsForModel:parent].firstObject;
        RCMessageModel *editedQuote = quoteUId.length ? newMessageDict[quoteUId] : nil;
        if (editedQuote && [self edit_applyReferenceModel:parent withEditedModel:editedQuote storedMessage:storedMessages[quoteUId]]) {
            [threadVC clearThreadReplyHeightCacheForModel:parent];
            [threadVC invalidateThreadHeaderLayout];
        }
    }

    NSArray<RCMessageModel *> *repository = self.chatVC.conversationDataRepository;
    if (repository.count == 0) {
        return;
    }
    NSMutableDictionary<NSString *, NSNumber *> *uidToIndex = [NSMutableDictionary dictionaryWithCapacity:repository.count];
    NSMutableDictionary<NSString *, NSMutableIndexSet *> *referUidToIndexes = [NSMutableDictionary dictionary];
    [self edit_buildRepositoryIndexes:repository uidToIndex:uidToIndex referUidToIndexes:referUidToIndexes];
    NSIndexSet *needUpdateIndexes = [self edit_applyUpdatesWithNewMessageDict:newMessageDict
                                                                   repository:repository
                                                                   uidToIndex:uidToIndex
                                                            referUidToIndexes:referUidToIndexes
                                                               storedMessages:storedMessages];
    [self reloadCollectionViewAtIndexes:needUpdateIndexes];
}

#pragma mark - 私有辅助方法

// 构建 messageUId -> model 的字典
- (NSDictionary<NSString *, RCMessageModel *> *)edit_buildUIdToModelDict:(NSArray<RCMessageModel *> *)models {
    if (models.count == 0) {
        return @{};
    }
    NSMutableDictionary<NSString *, RCMessageModel *> *dict = [NSMutableDictionary dictionaryWithCapacity:models.count];
    for (RCMessageModel *model in models) {
        if (model.messageUId.length > 0 && [self edit_displayContentForEditedModel:model]) {
            RCMessageModel *previous = dict[model.messageUId];
            if (previous.modifyInfo.status == RCMessageModifyStatusSuccess &&
                model.modifyInfo.status == RCMessageModifyStatusSuccess &&
                previous.modifyInfo.timestamp > model.modifyInfo.timestamp) {
                continue;
            }
            dict[model.messageUId] = model;
        }
    }
    return dict.copy;
}

// 构建 messageUId -> index 的字典，以及 referMsgUid -> index 集合的字典
- (void)edit_buildRepositoryIndexes:(NSArray<RCMessageModel *> *)repository
                         uidToIndex:(NSMutableDictionary<NSString *, NSNumber *> *)uidToIndex
                  referUidToIndexes:(NSMutableDictionary<NSString *, NSMutableIndexSet *> *)referUidToIndexes {
    for (NSUInteger idx = 0; idx < repository.count; idx++) {
        RCMessageModel *model = repository[idx];
        if (model.messageUId.length > 0) {
            uidToIndex[model.messageUId] = @(idx);
        }
        for (NSString *quotedMessageUId in [self edit_quotedMessageUIdsForModel:model]) {
            [self edit_addReferenceIndex:idx
                           forMessageUId:quotedMessageUId
                        referUidToIndexes:referUidToIndexes];
        }
    }
}

- (void)edit_loadThreadQuoteForModel:(RCMessageModel *)edited
                            versions:(NSMapTable<RCMessageModel *, NSNumber *> *)versions {
    NSString *uid = edited.messageUId;
    [[RCCoreClient sharedCoreClient] getMessageByUId:uid completion:^(RCMessage *stored) {
        dispatch_main_async_safe(^{
            if (!stored || ![edited.messageUId isEqualToString:uid] || ![self edit_matchesCurrentConversation:edited]) {
                return;
            }
            NSMutableIndexSet *changed = [NSMutableIndexSet indexSet];
            NSArray<RCMessageModel *> *repository = self.chatVC.conversationDataRepository;
            [repository enumerateObjectsUsingBlock:^(RCMessageModel *model, NSUInteger index, BOOL *stop) {
                NSNumber *version = [versions objectForKey:model];
                BOOL newerEdit = model.quoteReferenceLoadStatus == RCQuoteReferenceLoadStatusLoaded &&
                    stored.modifyInfo.timestamp > model.quoteReferencedMessage.modifyInfo.timestamp;
                if (version && (version.unsignedIntegerValue == model.quoteReferenceVersion || newerEdit) &&
                    [[RCReferencedContentView referenceMessageUIdForMessageModel:model] isEqualToString:uid] &&
                    [self edit_applyReferenceModel:model withEditedModel:edited storedMessage:stored]) {
                    [changed addIndex:index];
                }
            }];
            [self reloadCollectionViewAtIndexes:changed];
        });
    }];
}

// 应用更新，返回需要更新的 index 集合
- (NSIndexSet *)edit_applyUpdatesWithNewMessageDict:(NSDictionary<NSString *, RCMessageModel *> *)newMessageDict
                                         repository:(NSArray<RCMessageModel *> *)repository
                                         uidToIndex:(NSDictionary<NSString *, NSNumber *> *)uidToIndex
                                  referUidToIndexes:(NSDictionary<NSString *, NSMutableIndexSet *> *)referUidToIndexes
                                     storedMessages:(NSDictionary<NSString *, RCMessage *> *)storedMessages {
    NSMutableIndexSet *needUpdateIndexes = [NSMutableIndexSet indexSet];
    
    [newMessageDict enumerateKeysAndObjectsUsingBlock:^(NSString *uid, RCMessageModel *newModel, BOOL *stop) {
        NSNumber *indexNumber = uidToIndex[uid];
        if (indexNumber) {
            NSUInteger idx = indexNumber.unsignedIntegerValue;
            RCMessageModel *oldModel = repository[idx];
            if (oldModel.modifyInfo.timestamp > newModel.modifyInfo.timestamp) {
                return;
            }
            RCMessageContent *editedContent = [self edit_displayContentForEditedModel:newModel];
            
            [self edit_preserveReferenceFromModel:oldModel inContent:editedContent];
            oldModel.content = editedContent;
            oldModel.modifyInfo = newModel.modifyInfo;
            oldModel.hasChanged = newModel.hasChanged;
            oldModel.cellSize = CGSizeZero;
            [needUpdateIndexes addIndex:idx];
        }
        
        NSMutableIndexSet *refIndexes = referUidToIndexes[uid];
        if (refIndexes.count > 0) {
            BOOL needsLookup = !storedMessages && [self edit_isThreadMessage:newModel] &&
                newModel.modifyInfo.status == RCMessageModifyStatusSuccess;
            NSMapTable<RCMessageModel *, NSNumber *> *versions = needsLookup ?
                [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsObjectPointerPersonality
                                     valueOptions:NSPointerFunctionsStrongMemory] : nil;
            [refIndexes enumerateIndexesUsingBlock:^(NSUInteger refIdx, BOOL *stopRef) {
                RCMessageModel *refModel = repository[refIdx];
                if (needsLookup && [RCReferencedContentView shouldShowQuoteCardForMessageModel:refModel] &&
                    [self edit_canRefreshQuote:refModel]) {
                    [versions setObject:@(refModel.quoteReferenceVersion) forKey:refModel];
                } else if ([self edit_applyReferenceModel:refModel withEditedModel:newModel storedMessage:storedMessages[uid]]) {
                    [needUpdateIndexes addIndex:refIdx];
                }
            }];
            if (versions.count > 0) {
                [self edit_loadThreadQuoteForModel:newModel versions:versions];
            }
        }
    }];
    
    return needUpdateIndexes.copy;
}

/// 批量更新 CollectionView
- (void)reloadCollectionViewAtIndexes:(NSIndexSet *)indexes {
    if (indexes.count == 0) return;
    
    NSMutableArray<NSIndexPath *> *indexPaths = [NSMutableArray arrayWithCapacity:indexes.count];
    [indexes enumerateIndexesUsingBlock:^(NSUInteger idx, BOOL *stop) {
        if ([self.chatVC isKindOfClass:[RCThreadMessageDetailViewController class]] &&
            idx < self.chatVC.conversationDataRepository.count) {
            [(RCThreadMessageDetailViewController *)self.chatVC
                clearThreadReplyHeightCacheForModel:self.chatVC.conversationDataRepository[idx]];
        }
        [indexPaths addObject:[NSIndexPath indexPathForItem:idx inSection:0]];
    }];
    
    @try {
        [self.chatVC.conversationMessageCollectionView.collectionViewLayout invalidateLayout];
        [self.chatVC.conversationMessageCollectionView reloadItemsAtIndexPaths:indexPaths];
    } @catch (NSException *exception) {
        NSLog(@"CollectionView reload failed: %@", exception.reason);
        // 降级方案：重新加载整个 CollectionView
        [self.chatVC.conversationMessageCollectionView reloadData];
    }
}

#pragma mark - 合并回调优化方法

/**
 * 设置合并回调的初始状态和计时器
 * @param messages 原始消息列表
 * @param complete 完成回调
 */
- (void)edit_setupCombineCallbackWithMessages:(NSArray<RCMessage *> *)messages 
                                complete:(void (^)(NSArray<RCMessage *> *))complete {
    // 重置合并状态
    [self edit_cleanupCombineState];
    
    // 缓存原始数据
    self.pendingLocalMessages = messages;
    self.pendingCompleteBlock = complete;
    self.isWaitingForRemoteResults = YES;
    
    // 设置合并超时计时器 (1000ms)
    __weak typeof(self) weakSelf = self;
    dispatch_queue_t queue = dispatch_get_main_queue();
    self.combineTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, queue);
    dispatch_source_set_timer(self.combineTimer, dispatch_time(DISPATCH_TIME_NOW, 1000 * NSEC_PER_MSEC), DISPATCH_TIME_FOREVER, 0);
    dispatch_source_set_event_handler(self.combineTimer, ^{
        [weakSelf edit_handleCombineTimeout];
    });
    dispatch_resume(self.combineTimer);
}

/**
 * 处理本地查询结果
 * @param results 本地查询到的消息结果
 */
- (void)edit_handleLocalResults:(NSArray<RCMessageResult *> *)results {
    if (!self.isWaitingForRemoteResults) {
        return;
    }
    
    // 如果有本地结果，替换消息内容
    if (results.count > 0) {
        NSArray *updatedMessages = [self edit_replaceMessages:self.pendingLocalMessages withResults:results];
        self.pendingLocalMessages = updatedMessages;
    }
    
    // 本地结果处理完成，继续等待远程结果或超时
}

/**
 * 处理远程查询结果
 * @param results 远程查询到的消息结果
 */
- (void)edit_handleRemoteResults:(NSArray<RCMessageResult *> *)results {
    if (!self.isWaitingForRemoteResults) {
        // 如果合并时间窗口已过，按原有方式单独处理远程结果
        [self edit_handleRemoteReferenceMessageResults:results];
        return;
    }
    
    // 远程结果在时间窗口内到达，进行合并处理
    self.pendingRemoteResults = results;
    [self edit_executeCombinedCallback];
}

/**
 * 处理合并超时情况
 */
- (void)edit_handleCombineTimeout {
    if (!self.isWaitingForRemoteResults) {
        return;
    }
    
    // 超时处理：只返回本地结果，远程结果将单独处理
    [self edit_executeCombinedCallback];
}

/**
 * 处理查询错误
 * @param code 错误码
 */
- (void)edit_handleError:(RCErrorCode)code {
    void (^completeBlock)(NSArray<RCMessage *> *) = self.pendingCompleteBlock;
    NSArray<RCMessage *> *originalMessages = self.pendingLocalMessages;
    
    [self edit_cleanupCombineState];
    
    if (completeBlock) {
        // 发生错误时，返回原始消息列表
        completeBlock(originalMessages);
    }
}

/**
 * 执行合并回调逻辑
 */
- (void)edit_executeCombinedCallback {
    if (!self.isWaitingForRemoteResults) {
        return;
    }
    
    // 获取当前状态数据
    NSArray<RCMessage *> *localMessages = self.pendingLocalMessages;
    NSArray<RCMessageResult *> *remoteResults = self.pendingRemoteResults;
    void (^completeBlock)(NSArray<RCMessage *> *) = self.pendingCompleteBlock;
    
    // 清理状态（重要：在使用数据前清理，避免重复调用）
    [self edit_cleanupCombineState];
    
    if (completeBlock) {
        // 1. 处理本地和远程结果的消息替换
        NSArray *finalMessages = localMessages;
        if (remoteResults.count > 0) {
            finalMessages = [self edit_replaceMessages:finalMessages withResults:remoteResults];
        }
        // 2. 返回最终处理后的消息列表
        completeBlock(finalMessages);
    }
}

/**
 * 清理合并回调状态
 */
- (void)edit_cleanupCombineState {
    self.isWaitingForRemoteResults = NO;
    
    // 取消并清理计时器
    if (self.combineTimer) {
        dispatch_source_cancel(self.combineTimer);
        self.combineTimer = nil;
    }
    
    // 清理缓存数据
    self.pendingRemoteResults = nil;
    self.pendingLocalMessages = nil;
    self.pendingCompleteBlock = nil;
}

#pragma mark - Private Methods

- (NSArray<RCMessage *> *)edit_replaceMessages:(NSArray<RCMessage *> *)messages
                                   withResults:(NSArray<RCMessageResult *> *)results {
    if (messages.count == 0 && results.count == 0) {
        return nil;
    }
    if (results.count == 0) {
        return messages;
    }
    // 构建 UID -> Message 的字典，避免 O(n*m) 嵌套循环
    NSMutableDictionary<NSString *, RCMessage *> *uidToMessage = [NSMutableDictionary dictionaryWithCapacity:results.count];
    for (RCMessageResult *result in results) {
        if (result.messageUId.length > 0 && result.message) {
            uidToMessage[result.messageUId] = result.message;
        }
    }
    if (uidToMessage.count == 0) {
        return messages;
    }
    NSMutableArray *finalMessages = [NSMutableArray arrayWithCapacity:messages.count];
    for (RCMessage *message in messages) {
        RCMessage *replacement = uidToMessage[message.messageUId];
        [finalMessages addObject:(replacement ?: message)];
    }
    return finalMessages;
}

- (void)edit_handleRemoteReferenceMessageResults:(NSArray<RCMessageResult *> *)results {
    if (results.count == 0) {
        return;
    }
    NSMutableArray *models = [NSMutableArray array];
    for (RCMessageResult *result in results) {
        if (result.message.content) {
            RCMessageModel *model = [RCMessageModel modelWithMessage:result.message];
            if (model) {
                [models addObject:model];
            }
        }
    }
    [self edit_reconcileAndRefreshEditedModels:models completion:nil];
}

@end
