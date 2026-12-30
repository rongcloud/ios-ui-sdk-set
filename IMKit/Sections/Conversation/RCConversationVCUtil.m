//
//  RCConversationVCUtil.m
//  RongIMKit
//
//  Created by Sin on 2020/6/8.
//  Copyright © 2020 RongCloud. All rights reserved.
//

#import "RCConversationVCUtil.h"
#import "RCKitCommonDefine.h"
#import "RCMessageBaseCell.h"
#import "RCConversationViewController.h"
#import "RCOldMessageNotificationMessage.h"
#import "RCMessageCell.h"
#import "RCIM.h"
#import "RCloudMediaManager.h"
#import "RCKitUtility.h"
#import "RCGIFImage.h"
#import <AVFoundation/AVFoundation.h>
#import "RCVoiceMessageCell.h"
#import "RCHQVoiceMessageCell.h"
#import "RCKitConfig.h"
#import "RCSightMessage+imkit.h"
#import "RCConversationDataSource.h"
#import "RCReferencedContentView.h"
#import "RCReferenceInputBarView.h"
#import "RCMessageModel.h"
#import "NSMutableDictionary+RCOperation.h"
#import "RCRRSUtil.h"
#import "RCConversationVCUtil+internal.h"
#import "RCConversationViewController+internal.h"
#import "RCThreadMessageManager.h"
#import "RCThreadReplyCountView.h"

NSInteger const RCMessageCellDisplayTimeHeightForCommon = 45;
NSInteger const RCMessageCellDisplayTimeHeightForHQVoice = 36;
static NSUInteger const RCQuoteReferenceTerminalStatusCacheMaxCount = 50;

@interface RCConversationViewController ()
// 私有方法
- (void)onlySendMessage:(RCMessageContent *)messageContent pushContent:(NSString *)pushContent;
- (void)cancelReference;
- (RCReferenceInputBarView *)currentReferenceInputBarView;
@end

@interface RCConversationVCUtil ()
/*!
 开启已读回执功能的消息类型 objectName list, 默认为 @[@"RC:TxtMsg"],只支持文本消息

 @discussion 这些会话类型的消息在会话页面显示了之后会发送已读回执。目前仅支持单聊、群聊。
 */
@property (nonatomic, copy) NSArray<NSString *> *enabledReadReceiptMessageTypeList;
@property (nonatomic, assign) long long lastReadReceiptTime;//上次的已读回执时间戳
@end

@implementation RCConversationVCUtil

+ (NSMutableDictionary<NSString *, NSNumber *> *)quoteReferenceTerminalStatusCache {
    static NSMutableDictionary<NSString *, NSNumber *> *cache = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        cache = [NSMutableDictionary dictionary];
    });
    return cache;
}

+ (NSMutableArray<NSString *> *)quoteReferenceTerminalStatusCacheKeys {
    static NSMutableArray<NSString *> *cacheKeys = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        cacheKeys = [NSMutableArray array];
    });
    return cacheKeys;
}

+ (void)quoteReferenceTouchTerminalStatusCacheKey:(NSString *)cacheKey {
    if (cacheKey.length <= 0) {
        return;
    }
    NSMutableArray<NSString *> *cacheKeys = [self quoteReferenceTerminalStatusCacheKeys];
    [cacheKeys removeObject:cacheKey];
    [cacheKeys addObject:cacheKey];
}

+ (void)quoteReferenceRemoveTerminalStatusCacheKey:(NSString *)cacheKey {
    if (cacheKey.length <= 0) {
        return;
    }
    [[self quoteReferenceTerminalStatusCache] removeObjectForKey:cacheKey];
    [[self quoteReferenceTerminalStatusCacheKeys] removeObject:cacheKey];
}

+ (void)quoteReferenceTrimTerminalStatusCacheIfNeeded {
    NSMutableDictionary<NSString *, NSNumber *> *cache = [self quoteReferenceTerminalStatusCache];
    NSMutableArray<NSString *> *cacheKeys = [self quoteReferenceTerminalStatusCacheKeys];
    while (cacheKeys.count > RCQuoteReferenceTerminalStatusCacheMaxCount) {
        NSString *oldestKey = cacheKeys.firstObject;
        if (oldestKey.length > 0) {
            [cache removeObjectForKey:oldestKey];
        }
        [cacheKeys removeObjectAtIndex:0];
    }
}

+ (NSString *)quoteReferenceCacheKeyWithConversationType:(RCConversationType)conversationType
                                                targetId:(NSString *)targetId
                                               channelId:(NSString *)channelId
                                              messageUId:(NSString *)messageUId {
    if (targetId.length <= 0 || messageUId.length <= 0) {
        return nil;
    }
    return [NSString stringWithFormat:@"%ld\n%@\n%@\n%@",
                                      (long)conversationType,
                                      targetId ?: @"",
                                      channelId ?: @"",
                                      messageUId ?: @""];
}

+ (NSString *)quoteReferenceCacheKeyForModel:(RCMessageModel *)model {
    return [self quoteReferenceCacheKeyWithConversationType:model.conversationType
                                                   targetId:model.targetId
                                                  channelId:model.channelId
                                                 messageUId:[RCReferencedContentView referenceMessageUIdForMessageModel:model]];
}

+ (RCQuoteMessageStatus)cachedQuoteMessageStatusForModel:(RCMessageModel *)model {
    NSString *cacheKey = [self quoteReferenceCacheKeyForModel:model];
    if (cacheKey.length <= 0) {
        return RCQuoteMessageStatusDefault;
    }
    NSNumber *statusNumber = nil;
    @synchronized([RCConversationVCUtil class]) {
        statusNumber = [self quoteReferenceTerminalStatusCache][cacheKey];
        if (statusNumber) {
            [self quoteReferenceTouchTerminalStatusCacheKey:cacheKey];
        }
    }
    return statusNumber ? (RCQuoteMessageStatus)statusNumber.integerValue : RCQuoteMessageStatusDefault;
}

+ (void)markQuoteMessageUIds:(nonnull NSArray<NSString *> *)messageUIds
            conversationType:(RCConversationType)conversationType
                    targetId:(nonnull NSString *)targetId
                   channelId:(nullable NSString *)channelId
                       status:(RCQuoteMessageStatus)status {
    if (messageUIds.count <= 0 || targetId.length <= 0) {
        return;
    }
    @synchronized([RCConversationVCUtil class]) {
        NSMutableDictionary<NSString *, NSNumber *> *cache = [self quoteReferenceTerminalStatusCache];
        for (NSString *messageUId in messageUIds) {
            NSString *cacheKey = [self quoteReferenceCacheKeyWithConversationType:conversationType
                                                                         targetId:targetId
                                                                        channelId:channelId
                                                                       messageUId:messageUId];
            if (cacheKey.length <= 0) {
                continue;
            }
            if (status == RCQuoteMessageStatusDeleted || status == RCQuoteMessageStatusRecalled) {
                cache[cacheKey] = @(status);
                [self quoteReferenceTouchTerminalStatusCacheKey:cacheKey];
            } else {
                [self quoteReferenceRemoveTerminalStatusCacheKey:cacheKey];
            }
        }
        [self quoteReferenceTrimTerminalStatusCacheIfNeeded];
    }
}

+ (void)getMessagesByUIds:(nonnull NSArray<NSString *> *)messageUIds
         conversationType:(RCConversationType)conversationType
                 targetId:(nonnull NSString *)targetId
                channelId:(nullable NSString *)channelId
               completion:(nullable void (^)(NSArray<RCMessageResult *> *_Nonnull results, RCErrorCode code))completion {
    if (messageUIds.count <= 0 || targetId.length <= 0) {
        if (completion) {
            completion(@[], INVALID_PARAMETER);
        }
        return;
    }

    RCConversationIdentifier *identifier = [[RCConversationIdentifier alloc] init];
    identifier.type = conversationType;
    identifier.targetId = targetId;
    identifier.channelId = channelId;

    RCGetMessagesByUIdsParams *params = [[RCGetMessagesByUIdsParams alloc] init];
    params.conversationIdentifier = identifier;
    params.messageUIds = messageUIds;

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        [[RCCoreClient sharedCoreClient] getMessagesByUIds:params
                                                   success:^(NSArray<RCMessageResult *> *_Nonnull results) {
            if (completion) {
                completion(results ?: @[], RC_SUCCESS);
            }
        } error:^(RCErrorCode status) {
            if (completion) {
                completion(@[], status);
            }
        }];
    });
}

+ (void)getLocalQuoteMessagesByUIds:(NSArray<NSString *> *)uids
                      conversation:(RCConversationIdentifier *)conversation
                        completion:(void (^)(NSArray<RCMessage *> *messages))completion {
    RCConversationType type = conversation.type;
    if (type == ConversationType_PRIVATE || type == ConversationType_GROUP ||
        type == ConversationType_ULTRAGROUP || type == ConversationType_CHATROOM) {
        [[RCChannelClient sharedChannelManager] getBatchLocalMessages:type
                                                            targetId:conversation.targetId
                                                           channelId:conversation.channelId
                                                         messageUIDs:uids
                                                             success:^(NSArray<RCMessage *> *messages, NSArray<NSString *> *mismatch) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(messages); });
        } error:^(RCErrorCode status) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(@[]); });
        }];
        return;
    }

    NSMutableArray<RCMessage *> *messages = [NSMutableArray array];
    dispatch_group_t group = dispatch_group_create();
    for (NSString *uid in uids) {
        dispatch_group_enter(group);
        [[RCCoreClient sharedCoreClient] getMessageByUId:uid completion:^(RCMessage *message) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (message) {
                    [messages addObject:message];
                }
                dispatch_group_leave(group);
            });
        }];
    }
    dispatch_group_notify(group, dispatch_get_main_queue(), ^{ completion(messages); });
}

+ (BOOL)quoteModel:(RCMessageModel *)model matchesUId:(NSString *)uid
      conversation:(RCConversationIdentifier *)conversation
          versions:(NSMapTable<RCMessageModel *, NSNumber *> *)versions {
    NSNumber *version = [versions objectForKey:model];
    return version && version.unsignedIntegerValue == model.quoteReferenceVersion &&
        model.conversationType == conversation.type && [model.targetId isEqualToString:conversation.targetId] &&
        [(model.channelId ?: @"") isEqualToString:(conversation.channelId ?: @"")] &&
        [[RCReferencedContentView referenceMessageUIdForMessageModel:model] isEqualToString:uid];
}

+ (BOOL)quoteMessage:(RCMessage *)message matchesConversation:(RCConversationIdentifier *)conversation {
    return message.conversationType == conversation.type && [message.targetId isEqualToString:conversation.targetId] &&
        [(message.channelId ?: @"") isEqualToString:(conversation.channelId ?: @"")];
}

+ (BOOL)resolveLocalQuoteForModel:(RCMessageModel *)model
                          message:(RCMessage *)message
                     reloadModels:(NSMutableArray<RCMessageModel *> *)reloadModels {
    if ([self applyQuoteTerminalStatusIfNeededForModel:model]) {
        [reloadModels addObject:model];
        return YES;
    }
    BOOL recalled = [message.content isKindOfClass:[RCRecallNotificationMessage class]];
    if (!recalled && [RCReferencedContentView referenceMessageStatusForMessageModel:model] == RCQuoteMessageStatusRecalled) {
        return NO;
    }
    if (message.messageId <= 0 || !message.content) {
        return model.quoteReferenceLoadStatus == RCQuoteReferenceLoadStatusDeleted ||
            (model.quoteReferenceLoadStatus == RCQuoteReferenceLoadStatusLoaded &&
             model.quoteReferencedMessage.messageId > 0 && model.quoteReferencedMessage.content);
    }
    RCQuoteReferenceLoadStatus status = RCQuoteReferenceLoadStatusLoaded;
    if (recalled) {
        status = ((RCRecallNotificationMessage *)message.content).isDelete
            ? RCQuoteReferenceLoadStatusDeleted : RCQuoteReferenceLoadStatusRecalled;
        [self cacheQuoteTerminalStatusIfNeeded:status forModel:model];
    } else if (model.quoteReferencedMessage.hasChanged &&
               model.quoteReferencedMessage.modifyInfo.timestamp > message.modifyInfo.timestamp) {
        return YES;
    }
    if ([self updateQuoteReferenceModel:model status:status
                                message:status == RCQuoteReferenceLoadStatusDeleted ? nil : message]) {
        [reloadModels addObject:model];
    }
    return YES;
}

+ (void)restoreLoadedQuotesForModels:(NSArray<RCMessageModel *> *)models
                    fromLocalModels:(NSArray<RCMessageModel *> *)localModels {
    NSMutableDictionary<NSString *, RCMessageModel *> *loadedByUId = [NSMutableDictionary dictionary];
    for (RCMessageModel *local in localModels) {
        if (local.messageUId.length > 0 && local.quoteReferenceLoadStatus == RCQuoteReferenceLoadStatusLoaded &&
            [RCReferencedContentView referenceMessageStatusForMessageModel:local] == RCQuoteMessageStatusDefault) {
            loadedByUId[local.messageUId] = local;
        }
    }
    for (RCMessageModel *model in models) {
        RCMessageModel *local = loadedByUId[model.messageUId ?: @""];
        if (!local || ![[self quoteReferenceCacheKeyForModel:local] isEqualToString:[self quoteReferenceCacheKeyForModel:model]]) {
            continue;
        }
        RCMessage *quote = local.quoteReferencedMessage;
        if ([quote.messageUId isEqualToString:[RCReferencedContentView referenceMessageUIdForMessageModel:model]]) {
            [self resolveLocalQuoteForModel:model message:quote reloadModels:nil];
        }
    }
}

+ (void)loadQuotedMessagesForModels:(nonnull NSArray<RCMessageModel *> *)models
                          completion:(nullable void (^)(NSArray<RCMessageModel *> *_Nonnull reloadModels))completion {
    [self loadQuotedMessagesForModels:models availableMessagesByUId:@{} completion:completion];
}

+ (void)loadQuotedMessagesForModels:(NSArray<RCMessageModel *> *)models
              availableMessagesByUId:(NSDictionary<NSString *, RCMessage *> *)availableMessagesByUId
                          completion:(nullable void (^)(NSArray<RCMessageModel *> *reloadModels))completion {
    [self loadQuotedMessagesForModels:models availableMessagesByUId:availableMessagesByUId
                         forceRefresh:NO completion:completion];
}

+ (void)loadQuotedMessagesForModels:(NSArray<RCMessageModel *> *)models
              availableMessagesByUId:(NSDictionary<NSString *, RCMessage *> *)availableMessagesByUId
                        forceRefresh:(BOOL)forceRefresh
                          completion:(nullable void (^)(NSArray<RCMessageModel *> *reloadModels))completion {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self loadQuotedMessagesForModels:models availableMessagesByUId:availableMessagesByUId
                                 forceRefresh:forceRefresh completion:completion];
        });
        return;
    }
    if (models.count <= 0) {
        if (completion) {
            dispatch_main_async_safe(^{
                completion(@[]);
            });
        }
        return;
    }

    NSMutableDictionary<NSString *, NSMutableOrderedSet<NSString *> *> *uidsByGroupKey = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSMutableDictionary<NSString *, NSMutableArray<RCMessageModel *> *> *> *modelsByUidByGroupKey =
        [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, RCConversationIdentifier *> *contextsByGroupKey = [NSMutableDictionary dictionary];
    NSMutableArray<RCMessageModel *> *reloadModels = [NSMutableArray array];
    NSMapTable<RCMessageModel *, NSNumber *> *versions =
        [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsObjectPointerPersonality valueOptions:NSPointerFunctionsStrongMemory];
    RCLogI(@"[QuoteReference] begin, modelCount:%lu", (unsigned long)models.count);

    for (RCMessageModel *model in models) {
        NSString *quoteMessageUId = [RCReferencedContentView referenceMessageUIdForMessageModel:model];
        if (quoteMessageUId.length == 0) {
            RCLogI(@"[QuoteReference] skipped, messageId:%ld, messageUid:%@, parentId:%@, quoteUid:%@, "
                   "quoteStatus:%ld, loadStatus:%ld, targetId:%@, conversationType:%ld, channelId:%@",
                  model.messageId, model.messageUId, model.parentId ?: @"", model.quoteInfo.messageUId ?: @"",
                  (long)model.quoteInfo.quoteMessageStatus, (long)model.quoteReferenceLoadStatus, model.targetId,
                  (long)model.conversationType, model.channelId ?: @"");
            continue;
        }
        if (model.quoteInfo.messageUId.length == 0 &&
            [RCReferencedContentView referenceMessageStatusForMessageModel:model] != RCQuoteMessageStatusDefault) {
            [self applyQuoteTerminalStatusIfNeededForModel:model];
            [reloadModels addObject:model];
            continue;
        }
        if (!forceRefresh && [self applyQuoteTerminalStatusIfNeededForModel:model]) {
            [reloadModels addObject:model];
            continue;
        }

        if (!forceRefresh && model.quoteReferenceLoadStatus != RCQuoteReferenceLoadStatusRecalled &&
            model.quoteReferenceLoadStatus != RCQuoteReferenceLoadStatusLoaded &&
            model.quoteReferenceLoadStatus != RCQuoteReferenceLoadStatusDeleted) {
            [self updateQuoteReferenceModel:model
                                 status:RCQuoteReferenceLoadStatusLoading
                                message:nil];
        }
        model.quoteReferenceVersion++;
        [versions setObject:@(model.quoteReferenceVersion) forKey:model];

        NSString *targetId = model.targetId ?: @"";
        NSString *channelId = model.channelId ?: @"";
        NSString *groupKey =
            [NSString stringWithFormat:@"%ld\n%@\n%@", (long)model.conversationType, targetId, channelId];
        NSMutableOrderedSet<NSString *> *uids = uidsByGroupKey[groupKey];
        if (!uids) {
            uids = [NSMutableOrderedSet orderedSet];
            uidsByGroupKey[groupKey] = uids;
            contextsByGroupKey[groupKey] = [[RCConversationIdentifier alloc] initWithConversationIdentifier:model.conversationType
                                                                                                 targetId:targetId
                                                                                                channelId:channelId.length ? channelId : nil];
        }
        NSString *messageUId = quoteMessageUId;
        [uids addObject:messageUId];

        NSMutableDictionary<NSString *, NSMutableArray<RCMessageModel *> *> *modelsByUid = modelsByUidByGroupKey[groupKey];
        if (!modelsByUid) {
            modelsByUid = [NSMutableDictionary dictionary];
            modelsByUidByGroupKey[groupKey] = modelsByUid;
        }
        NSMutableArray<RCMessageModel *> *uidModels = modelsByUid[messageUId];
        if (!uidModels) {
            uidModels = [NSMutableArray array];
            modelsByUid[messageUId] = uidModels;
        }
        [uidModels addObject:model];
    }

    if (uidsByGroupKey.count <= 0) {
        if (completion) {
            dispatch_main_async_safe(^{
                completion([self uniqueQuoteReferenceModelsFromModels:reloadModels]);
            });
        }
        return;
    }

    dispatch_group_t queryGroup = dispatch_group_create();
    for (NSString *groupKey in uidsByGroupKey) {
        RCConversationIdentifier *conversation = contextsByGroupKey[groupKey];
        NSArray<NSString *> *uids = uidsByGroupKey[groupKey].array;
        NSMutableDictionary<NSString *, NSMutableArray<RCMessageModel *> *> *modelsByUid = modelsByUidByGroupKey[groupKey];

        for (NSUInteger index = 0; index < uids.count; index += 20) {
            NSRange range = NSMakeRange(index, MIN((NSUInteger)20, uids.count - index));
            NSArray<NSString *> *chunkUIds = [uids subarrayWithRange:range];
            dispatch_group_enter(queryGroup);
            void (^queryMissing)(NSArray<NSString *> *) = ^(NSArray<NSString *> *missing) {
                if (missing.count == 0) {
                    dispatch_group_leave(queryGroup);
                    return;
                }
                RCLogI(@"[QuoteReference] batch query start, uids:%@, targetId:%@, conversationType:%ld, channelId:%@",
                       [missing componentsJoinedByString:@","], conversation.targetId, (long)conversation.type, conversation.channelId ?: @"");
                [self getMessagesByUIds:missing conversationType:conversation.type targetId:conversation.targetId
                              channelId:conversation.channelId completion:^(NSArray<RCMessageResult *> *results, RCErrorCode code) {
                    dispatch_main_async_safe(^{
                        NSArray<RCMessageModel *> *changedModels =
                            [self updateQuoteReferenceModelsByUid:modelsByUid uids:missing results:results code:code
                                                    conversation:conversation versions:versions];
                        [reloadModels addObjectsFromArray:changedModels];
                        dispatch_group_leave(queryGroup);
                    });
                }];
            };
            if (forceRefresh) {
                queryMissing(chunkUIds);
                continue;
            }
            [self getLocalQuoteMessagesByUIds:chunkUIds conversation:conversation completion:^(NSArray<RCMessage *> *messages) {
                NSMutableDictionary<NSString *, RCMessage *> *local = [NSMutableDictionary dictionary];
                for (RCMessage *message in messages) {
                    if (message.messageUId.length && message.messageId > 0 && message.content &&
                        [self quoteMessage:message matchesConversation:conversation]) {
                        local[message.messageUId] = message;
                    }
                }
                NSMutableOrderedSet<NSString *> *missing = [NSMutableOrderedSet orderedSet];
                for (NSString *uid in chunkUIds) {
                    RCMessage *message = local[uid];
                    RCMessage *available = availableMessagesByUId[uid];
                    if (!message && [available.messageUId isEqualToString:uid] &&
                        [self quoteMessage:available matchesConversation:conversation]) {
                        message = available;
                    }
                    for (RCMessageModel *model in modelsByUid[uid]) {
                        if (![self quoteModel:model matchesUId:uid conversation:conversation versions:versions]) {
                            continue;
                        }
                        if ([self resolveLocalQuoteForModel:model message:message reloadModels:reloadModels]) {
                            [versions removeObjectForKey:model];
                        } else {
                            [versions setObject:@(model.quoteReferenceVersion) forKey:model];
                            [missing addObject:uid];
                        }
                    }
                }
                queryMissing(missing.array);
            }];
        }
    }

    dispatch_group_notify(queryGroup, dispatch_get_main_queue(), ^{
        if (completion) {
            completion([self uniqueQuoteReferenceModelsFromModels:reloadModels]);
        }
    });
}

+ (BOOL)applyQuoteInfoTerminalStatusIfNeededForModel:(RCMessageModel *)model {
    RCQuoteMessageStatus status = [RCReferencedContentView referenceMessageStatusForMessageModel:model];
    if (status == RCQuoteMessageStatusDeleted) {
        [self updateQuoteReferenceModel:model
                                 status:RCQuoteReferenceLoadStatusDeleted
                                message:nil];
        return YES;
    }
    if (status == RCQuoteMessageStatusRecalled) {
        RCMessage *recall = [model.quoteReferencedMessage.content isKindOfClass:[RCRecallNotificationMessage class]]
            ? model.quoteReferencedMessage : nil;
        [self updateQuoteReferenceModel:model
                                 status:RCQuoteReferenceLoadStatusRecalled
                                message:recall];
        return recall != nil;
    }
    return NO;
}

+ (NSArray<RCMessageModel *> *)updateQuoteReferenceModelsByUid:
                                    (NSDictionary<NSString *, NSMutableArray<RCMessageModel *> *> *)modelsByUid
                                                          uids:(NSArray<NSString *> *)uids
                                                       results:(NSArray<RCMessageResult *> *)results
                                                          code:(RCErrorCode)code
                                                  conversation:(RCConversationIdentifier *)conversation
                                                      versions:(NSMapTable<RCMessageModel *, NSNumber *> *)versions {
    NSMutableArray<RCMessageModel *> *reloadModels = [NSMutableArray array];
    NSMutableDictionary<NSString *, RCMessageResult *> *resultsByUid = [NSMutableDictionary dictionary];
    for (RCMessageResult *result in results) {
        if (result.messageUId.length > 0) {
            resultsByUid[result.messageUId] = result;
        }
    }

    for (NSString *uid in uids) {
        NSArray<RCMessageModel *> *models = modelsByUid[uid];
        if (models.count <= 0) {
            continue;
        }
        RCMessageResult *result = resultsByUid[uid];
        RCMessage *message = result.message;
        if (message && (![message.messageUId isEqualToString:uid] || ![self quoteMessage:message matchesConversation:conversation])) {
            message = nil;
        }
        for (RCMessageModel *model in models) {
            if (![self quoteModel:model matchesUId:uid conversation:conversation versions:versions]) {
                continue;
            }
            RCQuoteReferenceLoadStatus status = RCQuoteReferenceLoadStatusFailed;
            RCMessage *referencedMessage = nil;

            if ([self applyQuoteTerminalStatusIfNeededForModel:model]) {
                [reloadModels addObject:model];
                continue;
            }

            if (result && result.code != RC_SUCCESS) {
                status = result.code == RC_DB_DATA_NOT_FOUND ? RCQuoteReferenceLoadStatusDeleted
                                                              : RCQuoteReferenceLoadStatusFailed;
            } else if (code != RC_SUCCESS) {
                status = RCQuoteReferenceLoadStatusFailed;
            } else if ([message.content isKindOfClass:[RCRecallNotificationMessage class]]) {
                status = ((RCRecallNotificationMessage *)message.content).isDelete
                    ? RCQuoteReferenceLoadStatusDeleted : RCQuoteReferenceLoadStatusRecalled;
                referencedMessage = status == RCQuoteReferenceLoadStatusRecalled ? message : nil;
            } else if ([RCReferencedContentView referenceMessageStatusForMessageModel:model] == RCQuoteMessageStatusRecalled) {
                status = RCQuoteReferenceLoadStatusRecalled;
            } else if (message.messageId > 0 && message.content) {
                status = RCQuoteReferenceLoadStatusLoaded;
                referencedMessage = message;
            }

            if (status == RCQuoteReferenceLoadStatusFailed &&
                [self applyQuoteTerminalStatusIfNeededForModel:model]) {
                [reloadModels addObject:model];
                continue;
            }
            if (status == RCQuoteReferenceLoadStatusFailed &&
                [RCReferencedContentView referenceMessageStatusForMessageModel:model] == RCQuoteMessageStatusRecalled) {
                status = RCQuoteReferenceLoadStatusRecalled;
            }

            RCMessage *currentQuote = model.quoteReferencedMessage;
            if (currentQuote.hasChanged &&
                model.quoteReferenceLoadStatus == RCQuoteReferenceLoadStatusLoaded &&
                status == RCQuoteReferenceLoadStatusLoaded &&
                referencedMessage.modifyInfo.timestamp < currentQuote.modifyInfo.timestamp) {
                // 异步回查开始后，编辑通知可能已经更新了同一张引用卡片。
                continue;
            }

            RCLogI(@"[QuoteReference] resolve result, requestedUid:%@, resultPresent:%d, topCode:%ld, "
                   "resultCode:%ld, messageId:%ld, objectName:%@, finalStatus:%ld, quoteStatus:%ld, targetId:%@, "
                   "conversationType:%ld, channelId:%@",
                  uid, result != nil, (long)code, (long)result.code, message.messageId,
                  message.objectName ?: @"", (long)status, (long)model.quoteInfo.quoteMessageStatus, model.targetId,
                  (long)model.conversationType, model.channelId ?: @"");

            if (status == RCQuoteReferenceLoadStatusLoaded) {
                [self setReferenceStatus:RCQuoteMessageStatusDefault forModel:model];
                [self markQuoteMessageUIds:@[uid] conversationType:model.conversationType targetId:model.targetId
                                  channelId:model.channelId status:RCQuoteMessageStatusDefault];
            } else {
                [self cacheQuoteTerminalStatusIfNeeded:status forModel:model];
            }

            if ([self updateQuoteReferenceModel:model status:status message:referencedMessage]) {
                [reloadModels addObject:model];
            }
        }
    }
    return reloadModels;
}

+ (BOOL)applyQuoteTerminalStatusIfNeededForModel:(RCMessageModel *)model {
    RCQuoteMessageStatus cachedStatus = [self cachedQuoteMessageStatusForModel:model];
    if (cachedStatus == RCQuoteMessageStatusDeleted ||
        (cachedStatus == RCQuoteMessageStatusRecalled &&
         [RCReferencedContentView referenceMessageStatusForMessageModel:model] != RCQuoteMessageStatusDeleted)) {
        [self setReferenceStatus:cachedStatus forModel:model];
    }
    return [self applyQuoteInfoTerminalStatusIfNeededForModel:model];
}

+ (BOOL)updateQuoteReferenceModel:(RCMessageModel *)model
                            status:(RCQuoteReferenceLoadStatus)status
                           message:(nullable RCMessage *)message {
    BOOL changed = (model.quoteReferenceLoadStatus != status || model.quoteReferencedMessage != message);
    model.quoteReferenceLoadStatus = status;
    model.quoteReferencedMessage = message;
    if (changed) {
        model.quoteReferenceVersion++;
        model.cellSize = CGSizeZero;
    }
    return changed;
}

+ (void)cacheQuoteTerminalStatusIfNeeded:(RCQuoteReferenceLoadStatus)status
                                forModel:(RCMessageModel *)model {
    RCQuoteMessageStatus quoteStatus = RCQuoteMessageStatusDefault;
    if (status == RCQuoteReferenceLoadStatusDeleted) {
        quoteStatus = RCQuoteMessageStatusDeleted;
    } else if (status == RCQuoteReferenceLoadStatusRecalled) {
        quoteStatus = RCQuoteMessageStatusRecalled;
    } else {
        return;
    }
    [self setReferenceStatus:quoteStatus forModel:model];
    RCLogW(@"[QuoteReference] cache terminal status, messageUid:%@, quoteStatus:%ld, targetId:%@, "
           "conversationType:%ld, channelId:%@",
          [RCReferencedContentView referenceMessageUIdForMessageModel:model] ?: @"",
          (long)quoteStatus, model.targetId, (long)model.conversationType,
          model.channelId ?: @"");
    [self markQuoteMessageUIds:@[ [RCReferencedContentView referenceMessageUIdForMessageModel:model] ?: @"" ]
              conversationType:model.conversationType
                      targetId:model.targetId ?: @""
                     channelId:model.channelId
                         status:quoteStatus];
}

+ (void)setReferenceStatus:(RCQuoteMessageStatus)status forModel:(RCMessageModel *)model {
    if (model.quoteInfo.messageUId.length > 0) {
        model.quoteInfo.quoteMessageStatus = status;
    } else {
        model.threadParentStatus = status == RCQuoteMessageStatusDeleted ? 2 :
            (status == RCQuoteMessageStatusRecalled ? 1 : 0);
    }
}

+ (NSArray<RCMessageModel *> *)uniqueQuoteReferenceModelsFromModels:(NSArray<RCMessageModel *> *)models {
    NSMutableArray<RCMessageModel *> *uniqueModels = [NSMutableArray array];
    NSHashTable<RCMessageModel *> *seenModels =
        [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    for (RCMessageModel *model in models) {
        if (!model || [seenModels containsObject:model]) {
            continue;
        }
        [seenModels addObject:model];
        [uniqueModels addObject:model];
    }
    return uniqueModels;
}

- (NSString *)quoteObjectNameForModel:(RCMessageModel *)message {
    if (message.objectName.length > 0) {
        return message.objectName;
    }
    return [[message.content class] getObjectName];
}

- (NSString *)quoteObjectNameForMessage:(RCMessage *)message {
    if (message.objectName.length > 0) {
        return message.objectName;
    }
    return [[message.content class] getObjectName];
}

- (BOOL)isQuoteReplySupportedForObjectName:(NSString *)objectName {
    if (objectName.length <= 0) {
        return NO;
    }
    NSArray<NSString *> *whiteList = RCKitConfigCenter.message.quoteMessageTypeWhiteList;
    if ([whiteList containsObject:objectName]) {
        return YES;
    }
    // SealTalk 默认发送高清语音，外部如果配置“语音”白名单，应同时命中普通语音和高清语音。
    if ([objectName isEqualToString:[RCHQVoiceMessage getObjectName]]) {
        return [whiteList containsObject:[RCVoiceMessage getObjectName]];
    }
    if ([objectName isEqualToString:[RCVoiceMessage getObjectName]]) {
        return [whiteList containsObject:[RCHQVoiceMessage getObjectName]];
    }
    return NO;
}

- (instancetype)init:(RCConversationViewController *)chatVC {
    self = [super init];
    if(self) {
        self.chatVC = chatVC;
        self.enabledReadReceiptMessageTypeList = @[ [RCTextMessage getObjectName] ];
        self.lastReadReceiptTime = 0;
    }
    return self;
}
- (void)sendMessageStatusNotification:(NSString *)actionNametatus messageId:(long)messageId progress:(NSInteger)progress {
    RCMessageCellNotificationModel *notifyModel = [[RCMessageCellNotificationModel alloc] init];
    notifyModel.actionName = actionNametatus;
    notifyModel.messageId = messageId;
    notifyModel.progress = progress;
    dispatch_main_async_safe(^{
       [[NSNotificationCenter defaultCenter]
           postNotificationName:KNotificationMessageBaseCellUpdateSendingStatus
                         object:notifyModel];
    });
}

- (void)sendMessageReadReceiptV5Notification:(RCMessageModel *)model {
    RCMessageCellNotificationModel *notifyModel = [[RCMessageCellNotificationModel alloc] init];
    notifyModel.actionName = CONVERSATION_CELL_STATUS_SEND_READ_RECEIPT_INFO_V5;
    notifyModel.messageId = model.messageId;
    notifyModel.readReceiptInfoV5 = model.readReceiptInfoV5;
    dispatch_main_async_safe(^{
        [[NSNotificationCenter defaultCenter] postNotificationName:KNotificationMessageBaseCellUpdateSendingStatus object:notifyModel];
    });
}
- (RCInformationNotificationMessage *)getInfoNotificationMessageByErrorCode:(RCErrorCode)nErrorCode {
    RCInformationNotificationMessage *informationNotifiMsg = nil;
    if (NOT_IN_DISCUSSION == nErrorCode) {
        informationNotifiMsg = [RCInformationNotificationMessage
            notificationWithMessage:RCLocalizedString(@"NOT_IN_DISCUSSION")
                              extra:nil];
    } else if (NOT_IN_GROUP == nErrorCode) {
        informationNotifiMsg = [RCInformationNotificationMessage
            notificationWithMessage:RCLocalizedString(@"NOT_IN_GROUP")
                              extra:nil];
    } else if (NOT_IN_CHATROOM == nErrorCode) {
        informationNotifiMsg = [RCInformationNotificationMessage
            notificationWithMessage:RCLocalizedString(@"NOT_IN_CHATROOM")
                              extra:nil];
    } else if (REJECTED_BY_BLACKLIST == nErrorCode) {
        informationNotifiMsg = [RCInformationNotificationMessage
            notificationWithMessage:RCLocalizedString(@"Message rejected")
                              extra:nil];
    } else if (FORBIDDEN_IN_GROUP == nErrorCode) {
        informationNotifiMsg = [RCInformationNotificationMessage
            notificationWithMessage:RCLocalizedString(@"FORBIDDEN_IN_GROUP")
                              extra:nil];
    } else if (FORBIDDEN_IN_CHATROOM == nErrorCode) {
        informationNotifiMsg = [RCInformationNotificationMessage
            notificationWithMessage:RCLocalizedString(@"ForbiddenInChatRoom")
                              extra:nil];
    } else if (KICKED_FROM_CHATROOM == nErrorCode) {
        informationNotifiMsg = [RCInformationNotificationMessage
            notificationWithMessage:RCLocalizedString(@"KickedFromChatRoom")
                              extra:nil];
    }
    return informationNotifiMsg;
}

+ (CGFloat)incrementOfTimeLabelBy:(RCMessageModel *)model {
    if ([model.content isKindOfClass:[RCHQVoiceMessage class]]) {
        return RCMessageCellDisplayTimeHeightForHQVoice;
    } else {
        return RCMessageCellDisplayTimeHeightForCommon;
    }
}

- (void)figureOutAllConversationDataRepository {
    if (self.chatVC.isThreadMessageDetail) {
        for (RCMessageModel *model in self.chatVC.conversationDataRepository) {
            model.isDisplayMessageTime = NO;
        }
        return;
    }
    for (int i = 0; i < self.chatVC.conversationDataRepository.count; i++) {
        RCMessageModel *model = [self.chatVC.conversationDataRepository objectAtIndex:i];
        if (0 == i) {
            model.isDisplayMessageTime = YES;
        } else if (i > 0) {
            RCMessageModel *pre_model = [self.chatVC.conversationDataRepository objectAtIndex:i - 1];

            long long previous_time = pre_model.sentTime;

            long long current_time = model.sentTime;

            long long interval =
                current_time - previous_time > 0 ? current_time - previous_time : previous_time - current_time;
            CGFloat increment = [[self class] incrementOfTimeLabelBy:model];
            if (interval / 1000 <= 3 * 60) {
                if (model.isDisplayMessageTime && model.cellSize.height > 0) {
                    CGSize size = model.cellSize;
                    size.height = model.cellSize.height - increment;
                    model.cellSize = size;
                }
                model.isDisplayMessageTime = NO;
            } else if (![model.content isKindOfClass:[RCOldMessageNotificationMessage class]]) {
                if (!model.isDisplayMessageTime && model.cellSize.height > 0) {
                    CGSize size = model.cellSize;
                    size.height = model.cellSize.height + increment;
                    model.cellSize = size;
                }
                model.isDisplayMessageTime = YES;
            }
        }
        if ([model.content isKindOfClass:[RCOldMessageNotificationMessage class]]) {
            model.isDisplayMessageTime = NO;
        }
    }
}

- (void)figureOutLatestModel:(RCMessageModel *)model {
    if (self.chatVC.isThreadMessageDetail) {
        model.isDisplayMessageTime = NO;
        return;
    }
    if ([model.content isKindOfClass:RCOldMessageNotificationMessage.class]) {
        model.isDisplayMessageTime = NO;
        return;
    }
    NSMutableArray *messageArr = [NSMutableArray new];
    if (self.chatVC.conversationDataRepository.count > 0) {
        [messageArr addObjectsFromArray:self.chatVC.conversationDataRepository];
    }
    if (self.chatVC.dataSource.cachedReloadMessages.count > 0) {
        [messageArr addObjectsFromArray:self.chatVC.dataSource.cachedReloadMessages];
    }
    if (messageArr.count > 0) {

        RCMessageModel *pre_model = messageArr.lastObject;
        if ([pre_model.content isKindOfClass:RCOldMessageNotificationMessage.class]) {
            model.isDisplayMessageTime = YES;
            return;
        }
        long long previous_time = pre_model.sentTime;

        long long current_time = model.sentTime;

        long long interval =
            current_time - previous_time > 0 ? current_time - previous_time : previous_time - current_time;
        if (interval / 1000 <= 3 * 60) {
            model.isDisplayMessageTime = NO;
        } else {
            model.isDisplayMessageTime = YES;
        }
    } else {
        model.isDisplayMessageTime = YES;
    }
}

- (void)saveDraftIfNeed {
    if (self.chatVC.isThreadMessageDetail) {
        return;
    }
    RCConversationType type = self.chatVC.conversationType;
    NSString *targetId = self.chatVC.targetId?:@"";
    NSString *channelId = self.chatVC.channelId?:@"";
    NSString *draft = self.chatVC.chatSessionInputBarControl.draft?:@"";
    NSDictionary *userInfo = @{
        @"conversationType": @(type),
        @"targetId": targetId,
        @"channelId": channelId,
        @"draft": draft,
    };
    [[RCChannelClient sharedChannelManager] getTextMessageDraft:type targetId:targetId channelId:channelId completion:^(NSString * _Nullable draftInDB) {
        if (draft && [draft length] > 0) {
            if(![draft isEqualToString:draftInDB]) {
                [[RCChannelClient sharedChannelManager] saveTextMessageDraft:type targetId:targetId channelId:channelId content:draft completion:^(BOOL result) {
                    [[NSNotificationCenter defaultCenter] postNotificationName:RCKitDispatchConversationDraftUpdateNotification
                                                                        object:nil userInfo:userInfo];
                }];
            }
        } else if (draftInDB.length > 0){
            [[RCChannelClient sharedChannelManager] clearTextMessageDraft:self.chatVC.conversationType targetId:self.chatVC.targetId channelId:self.chatVC.channelId completion:^(BOOL result) {
                [[NSNotificationCenter defaultCenter] postNotificationName:RCKitDispatchConversationDraftUpdateNotification
                                                                    object:nil userInfo:userInfo];
            }];
        }
    }];
}


- (CGFloat)referenceExtraHeight:(Class)cellClass messageModel:(RCMessageModel *)model {
    CGFloat extraHeight = BASE_CONTENT_VIEW_BOTTOM;
    if ([cellClass isSubclassOfClass:RCMessageBaseCell.class]) {
        if (model.isDisplayMessageTime && !model.threadDetailStyle) {
            extraHeight += TIME_LABEL_TOP + TIME_LABEL_HEIGHT + TIME_LABEL_AND_BASE_CONTENT_VIEW_SPACE;
        }
    }
    if ([cellClass isSubclassOfClass:RCMessageCell.class]) {
        // name label height
        if (model.threadDetailStyle && model.threadParentStyle) {
            extraHeight = RCThreadDetailParentContentTop;
        } else if (model.isDisplayNickname &&
                   (model.messageDirection == MessageDirection_RECEIVE || model.threadDetailStyle)) {
            extraHeight += NameHeight + NameAndContentSpace;
        }
        if ([RCReferencedContentView shouldShowQuoteCardForMessageModel:model]) {
            extraHeight += [RCReferencedContentView
                quoteCardHeightForMessageModel:model
                                      maxWidth:[RCMessageCellTool getMessageContentViewMaxWidth]];
            extraHeight += RCQuoteCardTopMargin;
        }
        if ([RCThreadMessageManager shouldShowThreadReplyCountForModel:model]) {
            extraHeight += [RCThreadReplyCountView preferredHeight];
        }
    }
    return extraHeight;
}

- (NSIndexPath *)findDataIndexFromMessageList:(RCMessageModel *)model {
    NSIndexPath *indexPath;
    for (int i = 0; i < self.chatVC.conversationDataRepository.count; i++) {
        RCMessageModel *msg = (self.chatVC.conversationDataRepository)[i];
        if (msg.messageId == model.messageId && ![msg.content isKindOfClass:[RCOldMessageNotificationMessage class]]) {
            indexPath = [NSIndexPath indexPathForItem:i inSection:0];
            break;
        }
    }
    return indexPath;
}

- (RCMessageModel *)modelByMessageID:(NSInteger)messageID {
    for (int i = 0; i < self.chatVC.conversationDataRepository.count; i++) {
        RCMessageModel *msg = (self.chatVC.conversationDataRepository)[i];
        if (msg.messageId == messageID && ![msg.content isKindOfClass:[RCOldMessageNotificationMessage class]]) {
            return msg;
        }
    }
    return nil;
}

- (RCMessageModel *)modelByMessageUId:(NSString *)messageUId {
    for (int i = 0; i < self.chatVC.conversationDataRepository.count; i++) {
        RCMessageModel *msg = (self.chatVC.conversationDataRepository)[i];
        if ([msg.messageUId isEqualToString:messageUId] && ![msg.content isKindOfClass:[RCOldMessageNotificationMessage class]]) {
            return msg;
        }
    }
    return nil;
}

- (BOOL)alertDestructMessageRemind {
    if (![[NSUserDefaults standardUserDefaults] valueForKey:@"FirstTimeBeginBurnMode"]) {
        [[NSUserDefaults standardUserDefaults] setValue:@"YES" forKey:@"FirstTimeBeginBurnMode"];
        [RCAlertView showAlertController:RCLocalizedString(@"BurnAfterReadTitle") message:RCLocalizedString(@"BurnAfterReadMsg") cancelTitle:RCLocalizedString(@"Know") inViewController:self.chatVC];
        return YES;
    }
    return NO;
}

//获取具体消息的阅后即焚倒计时时长
- (NSUInteger)getMessageDestructDuration:(RCMessageContent *)content {
    return [self getMessageDestructDuration:content destructMessageMode:self.chatVC.chatSessionInputBarControl.destructMessageMode];
}

- (NSUInteger)getMessageDestructDuration:(RCMessageContent *)content destructMessageMode:(BOOL)destructMessageMode {
    NSUInteger duration = content.destructDuration;
    if (destructMessageMode) {
        if ([content isKindOfClass:[RCTextMessage class]]) {
            RCTextMessage *msg = (RCTextMessage *)content;
            if (msg.content.length <= 20) {
                duration = 10;
            } else {
                duration = 10 + (int)(msg.content.length - 20) / 2;
            }
        } else if ([content isKindOfClass:[RCVoiceMessage class]] || [content isKindOfClass:[RCHQVoiceMessage class]] ||
                   [content isKindOfClass:[RCSightMessage class]]) {
            duration = 10;
        } else if ([content isKindOfClass:[RCImageMessage class]] || [content isKindOfClass:[RCImageV2Message class]] ||
                   [content isKindOfClass:[RCGIFMessage class]]) {
            duration = 30;
        }
    }
    return duration;
}

- (BOOL)canRecallMessageOfModel:(RCMessageModel *)model {
    long long cTime = [[NSDate date] timeIntervalSince1970] * 1000;
    long long ServerTime = cTime - [[RCCoreClient sharedCoreClient] getDeltaTime];
    long long interval = ServerTime - model.sentTime > 0 ? ServerTime - model.sentTime : model.sentTime - ServerTime;
    return (interval <= RCKitConfigCenter.message.maxRecallDuration * 1000 && model.messageDirection == MessageDirection_SEND &&
            RCKitConfigCenter.message.enableMessageRecall && model.sentStatus != SentStatus_SENDING &&
            model.sentStatus != SentStatus_FAILED && model.sentStatus != SentStatus_CANCELED &&
            (model.conversationType == ConversationType_PRIVATE || model.conversationType == ConversationType_GROUP ||
             model.conversationType == ConversationType_DISCUSSION || model.conversationType == ConversationType_ULTRAGROUP) &&
            ![model.content isKindOfClass:NSClassFromString(@"JrmfRedPacketMessage")] &&
            ![model.content isKindOfClass:NSClassFromString(@"RCCallSummaryMessage")]
            &&
            ![model.content isKindOfClass:NSClassFromString(@"RCRealTimeLocationStartMessage")]);
}


- (BOOL)canReferenceMessage:(RCMessageModel *)message {
    BOOL inputHidden = self.chatVC.chatSessionInputBarControl.hidden;
    if (self.chatVC.editInputBarControl.isVisible) {
        inputHidden = self.chatVC.editInputBarControl.hidden;
    }
    
    if (!RCKitConfigCenter.message.enableMessageReference || !self.chatVC.chatSessionInputBarControl || inputHidden ||
        self.chatVC.chatSessionInputBarControl.destructMessageMode) {
        return NO;
    }
    
    // 客服、系统会话不支持引用
    if (self.chatVC.conversationType == ConversationType_CUSTOMERSERVICE || self.chatVC.conversationType == ConversationType_SYSTEM) {
        return NO;
    }

    BOOL canReferenceByStatus = (message.sentStatus != SentStatus_SENDING &&
                                 message.sentStatus != SentStatus_FAILED &&
                                 message.sentStatus != SentStatus_CANCELED);
    if (!canReferenceByStatus) {
        return NO;
    }

    return [self.chatVC shouldShowReferenceMenuItemForMessageModel:message];
}

- (RCQuoteInfo *)quoteInfoWithMessageUId:(NSString *)messageUId referenceModel:(nullable RCMessageModel *)referModel {
    RCQuoteInfo *quoteInfo = [[RCQuoteInfo alloc] initWithMessageUId:messageUId];
    quoteInfo.senderId = referModel.senderUserId;
    quoteInfo.objectName = [self quoteObjectNameForModel:referModel];
    return quoteInfo;
}

- (BOOL)applyQuoteInfoIfActiveToMessage:(RCMessage *)message {
    if (!RCKitConfigCenter.message.enableQuoteV2) {
        return NO;
    }
    if (message.quoteInfo.messageUId.length > 0) {
        return NO;
    }
    NSString *messageObjectName = [self quoteObjectNameForMessage:message];
    if (![self isQuoteReplySupportedForObjectName:messageObjectName]) {
        return NO;
    }

    // 输入框引用状态是 UI 状态，必须在主线程读取；
    // dispatch_sync 仅读取两个属性，无阻塞性操作，安全可控。
    __block RCReferenceInputBarView *referenceView = nil;
    __block RCMessageModel *referModel = nil;
    void (^readUIState)(void) = ^{
        referenceView = [self.chatVC currentReferenceInputBarView];
        referModel = referenceView.messageModel;
    };
    if ([NSThread isMainThread]) {
        readUIState();
    } else {
        dispatch_sync(dispatch_get_main_queue(), readUIState);
    }

    if (!referModel || referModel.messageUId.length <= 0) {
        return NO;
    }

    message.quoteInfo = [self quoteInfoWithMessageUId:referModel.messageUId referenceModel:referModel];
    dispatch_main_async_safe(^{
        if (referenceView == [self.chatVC currentReferenceInputBarView]) {
            [self.chatVC cancelReference];
        }
    });
    return YES;
}

- (BOOL)prepareOutgoingMessage:(RCMessage *)message {
    BOOL (^prepare)(void) = ^BOOL {
        NSString *threadParentId = self.chatVC.threadParentId;
        if (threadParentId.length == 0) {
            [self.chatVC applyQuoteInfoIfActiveToMessage:message];
            return YES;
        }

        RCMessageModel *referModel = [self.chatVC currentReferenceInputBarView].messageModel;
        if (self.chatVC.isThreadMessageDetail && self.chatVC.threadParentStatus != RCThreadMessageParentStatusNormal &&
            self.chatVC.threadReplyCount <= 0) {
            NSUInteger replyIndex = [self.chatVC.conversationDataRepository indexOfObjectPassingTest:
                ^BOOL(RCMessageModel *model, NSUInteger index, BOOL *stop) {
                    return model.messageUId.length > 0 && [model.parentId isEqualToString:threadParentId];
                }];
            if (replyIndex == NSNotFound) {
                return NO;
            }
        }
        BOOL hasThreadReference = self.chatVC.isThreadMessageDetail && referModel != nil;
        BOOL hasQuoteV2 = hasThreadReference && RCKitConfigCenter.message.enableQuoteV2 && referModel.messageUId.length > 0;
        RCThreadInfo *threadInfo = message.threadInfo ?: [[RCThreadInfo alloc] init];
        threadInfo.parentId = threadParentId;
        threadInfo.hideInConversation = !self.chatVC.threadShowInConversation ||
            (hasThreadReference && referModel.hideInConversation);
        message.threadInfo = threadInfo;

        message.quoteInfo = hasQuoteV2 ?
            [self quoteInfoWithMessageUId:referModel.messageUId referenceModel:referModel] : nil;
        if (hasQuoteV2) {
            [self.chatVC cancelReference];
        }
        return YES;
    };
    // 引用输入条和可见性选项都属于 UI，发送时一次读取并应用。
    if ([NSThread isMainThread]) {
        return prepare();
    }
    __block BOOL prepared;
    dispatch_sync(dispatch_get_main_queue(), ^{
        prepared = prepare();
    });
    return prepared;
}

- (void)doSendMessage:(RCMessageContent *)messageContent pushContent:(NSString *)pushContent {
    messageContent.destructDuration = [self getMessageDestructDuration:messageContent];
    [self doOnlySendMessage:messageContent pushContent:pushContent];
}

// 专属发送, 内部无焚毁逻辑
- (void)doOnlySendMessage:(RCMessageContent *)messageContent pushContent:(NSString *)pushContent {
    if (messageContent.destructDuration > 0) {
        pushContent = RCLocalizedString(@"BurnAfterRead");
    }
    RCMessage *message = [[RCMessage alloc] initWithType:self.chatVC.conversationType targetId:self.chatVC.targetId channelId:self.chatVC.channelId direction:MessageDirection_SEND content:messageContent];
    if (![self prepareOutgoingMessage:message]) {
        return;
    }

    if ([messageContent isKindOfClass:[RCMediaMessageContent class]]) {
        [[RCIM sharedRCIM] sendMediaMessage:message
                                pushContent:pushContent
                                   pushData:nil
                                  attached:nil
                                   progress:nil
                               successBlock:nil
                                 errorBlock:nil
                                     cancel:nil];
    } else {
        [[RCIM sharedRCIM] sendMessage:message
                           pushContent:pushContent
                              pushData:nil
                          successBlock:^(RCMessage *successMessage) {
            
        } errorBlock:^(RCErrorCode nErrorCode, RCMessage *errorMessage) {
            DebugLog(@"error: %@", @(nErrorCode));
        }];
    }
}

- (void)doSendSelectedMediaMessage:(NSArray *)selectedImages fullImageRequired:(BOOL)full {
    //耗时操作异步执行，以免阻塞主线程
    RCConversationViewController *chatVC = self.chatVC;
    BOOL destructMessageMode = self.chatVC.chatSessionInputBarControl.destructMessageMode;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        for (int i = 0; i < selectedImages.count; i++) {
            @autoreleasepool {
                id item = [selectedImages objectAtIndex:i];
                if ([item isKindOfClass:NSData.class]) {
                    NSData *imageData = (NSData *)item;
                    if ([[RCCoreClient sharedCoreClient] getAppSettings].isImageV2Enable) {
                        RCImageV2Config *config = [[RCImageV2Config alloc] init];
                        config.original = full;
                        RCImageV2Message *message = [RCImageV2Message messageWithImageData:imageData config:config];
                        message.destructDuration = [self getMessageDestructDuration:message
                                                                destructMessageMode:destructMessageMode];
                        [chatVC onlySendMessage:message pushContent:nil];
                        continue;
                    }
                    UIImage *image = [UIImage imageWithData:imageData];
                    image = [RCKitUtility fixOrientation:image];
                    // 保留原有逻辑并添加大图缩小的功能
                    [[RCloudMediaManager sharedManager] downsizeImage:image
                        completionBlock:^(UIImage *outimage, BOOL doNothing) {
                            RCImageMessage *imagemsg;
                            if (doNothing || !outimage) {
                                imagemsg = [RCImageMessage messageWithImage:image];
                                imagemsg.full = full;
                            } else if (outimage) {
                                NSData *newImageData = UIImageJPEGRepresentation(outimage, 1);
                                imagemsg = [RCImageMessage messageWithImageData:newImageData];
                                imagemsg.full = full;
                            }
                            imagemsg.destructDuration = [self getMessageDestructDuration:imagemsg destructMessageMode:destructMessageMode];
                            [chatVC onlySendMessage:imagemsg pushContent:nil];
                        }
                        progressBlock:^(UIImage *outimage, BOOL doNothing){

                        }];
                } else if ([item isKindOfClass:NSDictionary.class]) {
                    NSDictionary *assertInfo = item;
                    if ([assertInfo objectForKey:@"avAsset"]) {
                        AVAsset *model = assertInfo[@"avAsset"];
                        UIImage *image = assertInfo[@"thumbnail"];
                        NSString *localPath = assertInfo[@"localPath"];
                        dispatch_sync(dispatch_get_main_queue(), ^{
                            NSUInteger duration = round(CMTimeGetSeconds(model.duration));
                            RCSightMessage *sightMsg =
                                [RCSightMessage messageWithAsset:model thumbnail:image duration:duration];
                            sightMsg.localPath = localPath;
                            sightMsg.destructDuration = [self getMessageDestructDuration:sightMsg destructMessageMode:destructMessageMode];
                            [chatVC onlySendMessage:sightMsg pushContent:nil];
                        });
                    } else {
                        NSData *gifImageData = (NSData *)[assertInfo objectForKey:@"imageData"];
                        RCGIFImage *gifImage = [RCGIFImage animatedImageWithGIFData:gifImageData];
                        if (gifImage) {
                            RCGIFMessage *gifMsg = [RCGIFMessage messageWithGIFImageData:gifImageData
                                                                                   width:gifImage.size.width
                                                                                  height:gifImage.size.height];
                            gifMsg.destructDuration = [self getMessageDestructDuration:gifMsg destructMessageMode:destructMessageMode];
                            [chatVC onlySendMessage:gifMsg pushContent:nil];
                        }
                    }
                }
                [NSThread sleepForTimeInterval:0.5];
            }
        }
    });
}

- (NSString *)getHQVoiceMessageCachePath {
    long long currentTime = [[NSDate date] timeIntervalSince1970] * 1000;
    NSString *path = [RCUtilities rongImageCacheDirectory];
    path = [path
        stringByAppendingFormat:@"/%@/RCHQVoiceCache", [RCCoreClient sharedCoreClient].currentUserInfo.userId];
    if ([[NSFileManager defaultManager] fileExistsAtPath:path] == NO) {
        [[NSFileManager defaultManager] createDirectoryAtPath:path
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:nil];
    }
    NSString *fileName = [NSString stringWithFormat:@"/Voice_%@.aac", @(currentTime)];
    path = [path stringByAppendingPathComponent:fileName];
    return path;
}
- (void)stopVoiceMessageIfNeed:(RCMessageModel *)model {
    NSIndexPath *indexPath = [self findDataIndexFromMessageList:model];
    if (!indexPath) {
        return;
    }
    //如果是语音消息则停止播放
    if ([model.content isMemberOfClass:[RCVoiceMessage class]]) {
        RCVoiceMessageCell *cell =
            (RCVoiceMessageCell *)[self.chatVC.conversationMessageCollectionView cellForItemAtIndexPath:indexPath];
        if ([cell respondsToSelector:@selector(stopPlayingVoice)]) {
            [cell stopPlayingVoice];
        }
    }else if([model.content isMemberOfClass:[RCHQVoiceMessage class]]) {
        RCHQVoiceMessageCell *cell = (RCHQVoiceMessageCell *)[self.chatVC.conversationMessageCollectionView cellForItemAtIndexPath:indexPath];
        if ([cell respondsToSelector:@selector(stopPlayingVoice)]) {
            [cell stopPlayingVoice];
        }
    }
}

//自动回复机器人收到信令消息也会有自动回复，针对这些会话暂时不发 RC:SRSMsg 信令
//包含融云客服/爱客服小助手/测试公众号客服
- (BOOL)isAutoResponseRobot{
    NSString *targetId = self.chatVC.targetId;
    if (self.chatVC.conversationType == ConversationType_APPSERVICE) {
        if ([targetId isEqualToString:@"aikefutest"] || [targetId isEqualToString:@"KEFU144595511648939"] ||
            [targetId isEqualToString:@"testkefu"] || [targetId isEqualToString:@"service"]) {
            return YES;
        }
    }
    return NO;
}

- (void)adaptUnreadButtonSize:(UILabel *)sender {
    UIButton * senderButton;
    NSString *imageNameKey = nil;
    if (sender.tag == 1001) {
        imageNameKey = @"conversation_unread_button_arrow_img";
        senderButton = self.chatVC.unReadButton;
    }else {
        senderButton = self.chatVC.unReadMentionedButton;
        imageNameKey = @"conversation_mention_button_arrow_img";
    }
    CGRect temBut = senderButton.frame;

    CGRect rect = [sender.text boundingRectWithSize:CGSizeMake(2000, senderButton.frame.size.height)
                                            options:(NSStringDrawingUsesLineFragmentOrigin)
                                         attributes:@{
                                             NSFontAttributeName : [[RCKitConfig defaultConfig].font fontOfFourthLevel]
                                         }
                                            context:nil];
    CGFloat arrowLeft = 19;
    CGFloat arrowWidth = 10;
    CGFloat arrowAndTextSpace = 5;
    CGFloat textRight = 4;
    temBut.size.width = arrowLeft + arrowWidth + arrowAndTextSpace + rect.size.width + textRight;
    senderButton.frame = temBut;
    sender.frame = CGRectMake(temBut.size.width - textRight - rect.size.width, 0, rect.size.width, temBut.size.height);
    UIImage *image = [senderButton currentBackgroundImage]; 
    if ([RCKitUtility isRTL]) {
        sender.frame = CGRectMake(4, 0, rect.size.width, temBut.size.height);
        image = [image imageFlippedForRightToLeftLayoutDirection];
    } else {
        sender.frame = CGRectMake(temBut.size.width - 4 - rect.size.width, 0, rect.size.width, temBut.size.height);
    }
    if ([RCKitUtility isTraditionInnerThemes]) {
        image = [image resizableImageWithCapInsets:UIEdgeInsetsMake(image.size.width * 0.2, image.size.width * 0.8,
                                                                    image.size.width * 0.2, image.size.width * 0.2)
                                      resizingMode:UIImageResizingModeStretch];
    } else {
        // 处理动态图片的resizable操作
        if (image.imageAsset) {
            // 对于动态图片，需要先获取当前trait对应的图片再应用resizable
            UIImage *currentTraitImage = [image.imageAsset imageWithTraitCollection:self.chatVC.traitCollection];
            image = [self applyResizableCapInsets:currentTraitImage];
        } else {
            // 对于静态图片，直接应用resizable
            image = [self applyResizableCapInsets:image];
        }
    }
    
    [senderButton setBackgroundImage:image forState:UIControlStateNormal];
    CGRect imageViewFrame = CGRectMake(arrowLeft,(temBut.size.height- 9)/2, arrowWidth, 9);
    if ([RCKitUtility isRTL]) {
        imageViewFrame = CGRectMake(temBut.size.width - arrowLeft - arrowWidth, (temBut.size.height- 9)/2, arrowWidth, 9);
    }

    UIView *view = [senderButton viewWithTag:1010];
    if (view) {
        view.frame = imageViewFrame;
        CGPoint center = view.center;
        center.y = sender.center.y;
        view.center = center;
    }else{
        RCBaseImageView *imageView = [[RCBaseImageView alloc] initWithFrame:imageViewFrame];
        CGPoint center = imageView.center;
        center.y = sender.center.y;
        imageView.center = center;
        imageView.image = RCDynamicImage(imageNameKey, @"arrow");
        imageView.tag = 1010;
        [senderButton addSubview:imageView];
    }
    [self.chatVC.view setNeedsLayout];
}

- (UIImage *)applyResizableCapInsets:(UIImage *)image {
    if (!image) return nil;
    CGFloat halfWidth = image.size.width * 0.5;
    CGFloat halfHeight = image.size.height * 0.5;
    UIEdgeInsets capInsets = UIEdgeInsetsMake(halfHeight, halfWidth, halfHeight, halfWidth);
    
    return [image resizableImageWithCapInsets:capInsets];
}

#pragma mark - 回执请求及响应处理， 同步阅读状态
static long long RCConversationServerMessageTime(long long sentTime, NSString *messageUId, NSString *parentId,
                                                 RCSentStatus sentStatus) {
    if (sentTime <= 0 || !messageUId.length || parentId.length || sentStatus == SentStatus_SENDING ||
        sentStatus == SentStatus_FAILED || sentStatus == SentStatus_CANCELED) {
        return 0;
    }
    return sentTime;
}

- (void)syncReadStatusAfterThreadReturn {
    RCConversationViewController *chatVC = self.chatVC;
    if (!RCKitConfigCenter.message.enableSyncReadStatus || !chatVC.targetId.length) {
        return;
    }
    RCConversationIdentifier *identifier = [[RCConversationIdentifier alloc]
        initWithConversationIdentifier:chatVC.conversationType targetId:chatVC.targetId channelId:chatVC.channelId ?: @""];
    long long loadedTime = 0;
    for (RCMessageModel *model in chatVC.conversationDataRepository) {
        if (model.conversationType == identifier.type && [model.targetId isEqualToString:identifier.targetId] &&
            [(model.channelId ?: @"") isEqualToString:identifier.channelId]) {
            loadedTime = MAX(loadedTime, RCConversationServerMessageTime(model.sentTime, model.messageUId,
                                                                        model.parentId, model.sentStatus));
        }
    }

    void (^syncAtTime)(long long) = ^(long long sentTime) {
        dispatch_main_async_safe(^{
            RCConversationViewController *current = self.chatVC;
            if (sentTime <= 0 || !RCKitConfigCenter.message.enableSyncReadStatus || current.conversationType != identifier.type ||
                ![current.targetId isEqualToString:identifier.targetId] ||
                ![(current.channelId ?: @"") isEqualToString:identifier.channelId]) {
                return;
            }
            if (identifier.type == ConversationType_ULTRAGROUP) {
                [[RCChannelClient sharedChannelManager] syncUltraGroupReadStatus:identifier.targetId
                                                                      channelId:identifier.channelId
                                                                           time:sentTime
                                                                        success:nil
                                                                          error:nil];
            } else {
                [self syncReadStatus:sentTime needDelay:NO];
                if ([self canSendReadReceipt]) {
                    [self sendReadReceiptWithTime:sentTime];
                }
            }
        });
    };

    [[RCChannelClient sharedChannelManager] getConversation:identifier.type
                                                  targetId:identifier.targetId
                                                 channelId:identifier.channelId
                                                completion:^(RCConversation *conversation) {
        long long snapshotTime = RCConversationServerMessageTime(conversation.sentTime, conversation.latestMessageUId,
                                                                 conversation.latestRCMessage.threadInfo.parentId,
                                                                 conversation.sentStatus);
        if (snapshotTime > 0 || conversation.latestMessageId <= 0) {
            syncAtTime(MAX(loadedTime, snapshotTime));
        } else {
            [self findLatestServerMessageTime:identifier beforeMessageId:-1 fallbackTime:loadedTime completion:syncAtTime];
        }
    }];
}

- (void)findLatestServerMessageTime:(RCConversationIdentifier *)identifier
                    beforeMessageId:(long)messageId
                       fallbackTime:(long long)fallbackTime
                         completion:(void (^)(long long))completion {
    const int pageSize = 20;
    [[RCChannelClient sharedChannelManager] getHistoryMessages:identifier.type
                                                     targetId:identifier.targetId
                                                    channelId:identifier.channelId
                                              oldestMessageId:messageId
                                                        count:pageSize
                                                   completion:^(NSArray<RCMessage *> *messages) {
        for (RCMessage *message in messages) {
            long long sentTime = RCConversationServerMessageTime(message.sentTime, message.messageUId,
                                                                 message.threadInfo.parentId, message.sentStatus);
            if (sentTime > 0) {
                completion(MAX(sentTime, fallbackTime));
                return;
            }
        }
        RCMessage *oldest = messages.lastObject;
        if (messages.count == pageSize && oldest.sentTime > fallbackTime && oldest.messageId > 0 &&
            oldest.messageId != messageId) {
            [self findLatestServerMessageTime:identifier
                              beforeMessageId:oldest.messageId
                                 fallbackTime:fallbackTime
                                   completion:completion];
        } else {
            completion(fallbackTime);
        }
    }];
}

- (void)syncReadStatus {
    [self syncReadStatus:0 needDelay:NO];
}

- (void)syncReadStatus:(long long)sentTime needDelay:(BOOL)needDelay{
    if (!RCKitConfigCenter.message.enableSyncReadStatus)
        return;
    if ([self isAutoResponseRobot]) {
        return;
    }
    
    void (^syncBlock)(void) = ^{
        if (0 == sentTime){
            for (long i = self.chatVC.conversationDataRepository.count - 1; i >= 0; i--) {
                RCMessageModel *model = self.chatVC.conversationDataRepository[i];
                if (model.messageDirection == MessageDirection_RECEIVE && model.sentTime > 0) {
                    [self startSyncConversationReadStatus:model.sentTime needDelay:needDelay];
                    break;
                }
            }
        }else{
            [self startSyncConversationReadStatus:sentTime needDelay:needDelay];
        }
    };
        
    // 如果开启已读 v5，单聊不能复用已读回执同步多端阅读状态
    if ([RCRRSUtil isSupportReadReceiptV5]
        && self.chatVC.conversationType == ConversationType_PRIVATE
        && [RCKitConfigCenter.message.enabledReadReceiptConversationTypeList containsObject:@(self.chatVC.conversationType)]) {
        syncBlock();
    }
    
    //单聊如果开启了已读回执，同步阅读状态功能可以复用已读回执，不需要发送同步命令。
    if ((self.chatVC.conversationType == ConversationType_PRIVATE &&
         ![RCKitConfigCenter.message.enabledReadReceiptConversationTypeList containsObject:@(self.chatVC.conversationType)]) ||
        self.chatVC.conversationType == ConversationType_GROUP || self.chatVC.conversationType == ConversationType_DISCUSSION || self.chatVC.conversationType == ConversationType_Encrypted || self.chatVC.conversationType == ConversationType_APPSERVICE ||
        self.chatVC.conversationType == ConversationType_PUBLICSERVICE ||
        self.chatVC.conversationType == ConversationType_SYSTEM) {
        
        syncBlock();
    }
}

- (void)startSyncConversationReadStatus:(long long)sentTime needDelay:(BOOL)needDelay{
    if (sentTime <= 0) {
        return;
    }
    RCConversationType type = self.chatVC.conversationType;
    NSString *targetId = self.chatVC.targetId;
    NSString *channelId = self.chatVC.channelId;
    void (^syncReadStatus)(void) = ^{
        [[RCChannelClient sharedChannelManager] syncConversationReadStatus:type
                                                                 targetId:targetId
                                                                channelId:channelId
                                                                     time:sentTime
                                                                  success:nil
                                                                    error:nil];
    };
    if (needDelay) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), syncReadStatus);
    } else {
        syncReadStatus();
    }
}

- (void)sendReadReceipt {
    if ([self canSendReadReceipt]) {
        long long lastReceiveMessageTime = -1;
        for (long i = self.chatVC.conversationDataRepository.count - 1; i >= 0; i--) {
            RCMessageModel *model = self.chatVC.conversationDataRepository[i];
            if (model.messageDirection == MessageDirection_RECEIVE) {
                lastReceiveMessageTime = model.sentTime;
                break;
            }
        }
        //如果最后一条消息的时间和上次已读回执时间不一样，再进行新的已读回执请求
        //避免没有新接收的消息，但是仍旧不停的用同一个时间戳来做已读回执
        if(self.lastReadReceiptTime != lastReceiveMessageTime) {
            self.lastReadReceiptTime = lastReceiveMessageTime;
            // -1 无需发送已读回执
            if (self.lastReadReceiptTime == -1) {
                return;
            }
            [self sendReadReceiptWithTime:self.lastReadReceiptTime];
        }
    }
}

- (void)sendReadReceiptWithTime:(long long)time {
    if (time <= 0 || [RCRRSUtil isSupportReadReceiptV5]) {
        return;
    }
    [[RCChannelClient sharedChannelManager] sendReadReceiptMessage:self.chatVC.conversationType
                                                          targetId:self.chatVC.targetId
                                                         channelId:self.chatVC.channelId
                                                              time:time
                                                           success:nil
                                                             error:nil];
}

- (BOOL)canSendReadReceipt {
    if((self.chatVC.conversationType == ConversationType_PRIVATE || self.chatVC.conversationType == ConversationType_Encrypted) &&
       [RCKitConfigCenter.message.enabledReadReceiptConversationTypeList containsObject:@(self.chatVC.conversationType)]) {
        return YES;
    }
    return NO;
}

/**
 *  需要发送回执响应
 *
 *  @param array 需要回执响应的消息的列表
 */
- (void)sendReadReceiptResponseForMessages:(NSArray *)array {
    if ([RCKitConfigCenter.message.enabledReadReceiptConversationTypeList containsObject:@(self.chatVC.conversationType)]) {
        NSMutableArray *readReceiptarray = [NSMutableArray array];
        for (int i = 0; i < array.count; i++) {
            RCMessage *rcMsg = [array objectAtIndex:i];
            if (rcMsg.readReceiptInfo && rcMsg.readReceiptInfo.isReceiptRequestMessage &&
                !rcMsg.readReceiptInfo.hasRespond && rcMsg.messageDirection == MessageDirection_RECEIVE) {
                [readReceiptarray addObject:rcMsg];
            }
        }

        if (readReceiptarray && readReceiptarray.count > 0) {
            [[RCCoreClient sharedCoreClient] sendReadReceiptResponse:self.chatVC.conversationType
                                                          targetId:self.chatVC.targetId
                                                       messageList:readReceiptarray
                                                           success:nil
                                                             error:nil];
        }
    }
}

- (BOOL)enabledReadReceiptMessage:(RCMessageModel *)model {
    if ([self.enabledReadReceiptMessageTypeList containsObject:model.objectName]) {
        return YES;
    }
    return NO;
}

- (RCMessageModel *)messageModelByUId:(NSString *)messageUId {
    for (int i = 0; i < self.chatVC.conversationDataRepository.count; i++) {
        RCMessageModel *msg = (self.chatVC.conversationDataRepository)[i];
        if (msg.messageUId == messageUId && ![msg.content isKindOfClass:[RCOldMessageNotificationMessage class]]) {
            return msg;
        }
    }
    return nil;
}

#pragma mark - 编辑状态管理

- (RCEditInputBarConfig *)getCacheEditConfig {
    NSUserDefaults *userDefaults = [NSUserDefaults standardUserDefaults];
    NSDictionary *stateData = [userDefaults objectForKey:[self editingStateDataKey]];
    if (stateData && stateData.count > 0) {
        NSData *data = [NSJSONSerialization dataWithJSONObject:stateData options:kNilOptions error:nil];
        NSString *jsonStr = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        RCEditInputBarConfig *editConfig = [[RCEditInputBarConfig alloc] initWithData:jsonStr];
        return editConfig;
    }
    return nil;
}

- (void)clearEditingState {
    NSUserDefaults *userDefaults = [NSUserDefaults standardUserDefaults];
    [userDefaults removeObjectForKey:[self editingStateDataKey]];
    [userDefaults synchronize];
}

- (NSString *)editingStateDataKey {
    return [NSString stringWithFormat:@"rc_editing_state_%@_%@_%@",
            @(self.chatVC.conversationType), self.chatVC.targetId, self.chatVC.channelId];
}

@end
