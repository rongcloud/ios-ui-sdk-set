//
//  RCThreadMessageManager.m
//  RongIMKit
//
//  Created by Codex on 2026/11/16.
//  Copyright © 2026 RongCloud. All rights reserved.
//

#import "RCThreadMessageManager.h"
#import "RCKitConfig.h"
#import "RCKitCommonDefine.h"

NSNotificationName const RCKitThreadMessageCountDidUpdateNotification =
    @"RCKitThreadMessageCountDidUpdateNotification";
NSNotificationName const RCKitThreadMessageDidDeleteNotification =
    @"RCKitThreadMessageDidDeleteNotification";
NSString *const RCKitThreadMessageParentIdKey = @"threadParentId";

static NSUInteger const RCThreadMessageCountBatchSize = 20;
static NSTimeInterval const RCThreadMessageCountRefreshInterval = 0.3;

@interface RCThreadCountRequests : NSObject
@property (nonatomic, strong) NSMutableSet<NSString *> *inFlight;
@property (nonatomic, strong) NSMutableOrderedSet<NSString *> *pending;
@property (nonatomic, assign) BOOL scheduled;
@end

@implementation RCThreadCountRequests
@end

@interface RCThreadMessageManager ()

@property (nonatomic, strong) NSMutableDictionary<NSArray *, RCThreadCountRequests *> *countRequests;

@end

@implementation RCThreadMessageManager

+ (instancetype)sharedManager {
    static RCThreadMessageManager *manager = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        manager = [[RCThreadMessageManager alloc] init];
    });
    return manager;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _countRequests = [NSMutableDictionary dictionary];
    }
    return self;
}

+ (BOOL)isThreadMessageEnabled {
    return RCKitConfigCenter.message.enableThreadMessage;
}

+ (BOOL)usesThreadStyleForMessageModel:(RCMessageModel *)model {
    return [self isThreadMessageEnabled] && model.threadDetailStyle;
}

+ (BOOL)canAccessThreadForModel:(RCMessageModel *)model {
    if (![self isThreadMessageEnabled] || model.messageUId.length == 0) {
        return NO;
    }
    if (model.conversationType != ConversationType_PRIVATE &&
        model.conversationType != ConversationType_GROUP &&
        model.conversationType != ConversationType_ULTRAGROUP) {
        return NO;
    }
    return model.sentStatus != SentStatus_SENDING && model.sentStatus != SentStatus_FAILED &&
        model.sentStatus != SentStatus_CANCELED && model.sentStatus != SentStatus_DESTROYED &&
        model.sentStatus != SentStatus_INVALID;
}

+ (BOOL)shouldShowThreadReplyCountForModel:(RCMessageModel *)model {
    return model.isParent && model.parentId.length == 0 && model.threadReplyCount > 0 &&
        !model.threadDetailStyle && [self canAccessThreadForModel:model];
}

- (void)loadCountsForModels:(NSArray<RCMessageModel *> *)models
    conversationIdentifier:(RCConversationIdentifier *)conversationIdentifier {
    if (![RCThreadMessageManager isThreadMessageEnabled] || models.count == 0) {
        return;
    }
    dispatch_main_async_safe(^{
        NSMutableOrderedSet<NSString *> *parentIds = [NSMutableOrderedSet orderedSet];
        for (RCMessageModel *model in models) {
            if (model.parentId.length == 0 &&
                [RCThreadMessageManager canAccessThreadForModel:model]) {
                [parentIds addObject:model.messageUId];
            }
        }
        [self requestCountsForParentIds:parentIds.array conversationIdentifier:conversationIdentifier immediate:YES];
    });
}

- (void)loadCountForParentId:(NSString *)parentId
      conversationIdentifier:(RCConversationIdentifier *)conversationIdentifier {
    if (parentId.length == 0) {
        return;
    }
    dispatch_main_async_safe(^{
        [self requestCountsForParentIds:@[ parentId ] conversationIdentifier:conversationIdentifier immediate:YES];
    });
}

- (void)scheduleCountForReply:(RCMessage *)replyMessage {
    NSString *parentId = [replyMessage.threadInfo.parentId copy];
    if (parentId.length == 0) {
        return;
    }
    RCConversationIdentifier *identifier = [[RCConversationIdentifier alloc]
        initWithConversationIdentifier:replyMessage.conversationType
                             targetId:replyMessage.targetId
                            channelId:replyMessage.channelId];
    dispatch_main_async_safe(^{
        [self requestCountsForParentIds:@[ parentId ] conversationIdentifier:identifier immediate:NO];
    });
}

#pragma mark - Private

- (void)requestCountsForParentIds:(NSArray<NSString *> *)parentIds
           conversationIdentifier:(RCConversationIdentifier *)identifier
                        immediate:(BOOL)immediate {
    if (![RCThreadMessageManager isThreadMessageEnabled] || parentIds.count == 0 || identifier.targetId.length == 0) {
        return;
    }
    NSArray *key = @[ @(identifier.type), identifier.targetId, identifier.channelId ?: @"" ];
    RCThreadCountRequests *requests = self.countRequests[key];
    if (!requests) {
        requests = [RCThreadCountRequests new];
        requests.inFlight = [NSMutableSet set];
        requests.pending = [NSMutableOrderedSet orderedSet];
        self.countRequests[key] = requests;
    }
    if (!immediate) {
        [requests.pending addObjectsFromArray:parentIds];
        [self schedulePendingRequests:requests conversationIdentifier:identifier key:key];
        return;
    }

    NSMutableOrderedSet<NSString *> *ready = [NSMutableOrderedSet orderedSetWithArray:parentIds];
    [ready minusSet:requests.inFlight];
    [requests.pending minusOrderedSet:ready];
    [requests.inFlight unionSet:ready.set];
    NSArray<NSString *> *readyIds = ready.array;
    for (NSUInteger index = 0; index < readyIds.count; index += RCThreadMessageCountBatchSize) {
        NSRange range = NSMakeRange(index, MIN(RCThreadMessageCountBatchSize, readyIds.count - index));
        NSArray<NSString *> *batch = [readyIds subarrayWithRange:range];
        void (^finish)(NSArray<RCThreadMessageCountInfo *> *) = ^(NSArray<RCThreadMessageCountInfo *> *infos) {
            dispatch_main_async_safe(^{
                [requests.inFlight minusSet:[NSSet setWithArray:batch]];
                if (requests.pending.count > 0) {
                    [self schedulePendingRequests:requests conversationIdentifier:identifier key:key];
                } else if (requests.inFlight.count == 0 && !requests.scheduled) {
                    [self.countRequests removeObjectForKey:key];
                }
                [self notifyCounts:infos parentIds:batch conversationIdentifier:identifier];
            });
        };
        [[RCChannelClient sharedChannelManager] batchGetThreadMessageCounts:identifier
                                                                  parentIds:batch
                                                                    success:finish
                                                                      error:^(RCErrorCode status) {
            finish(@[]);
        }];
    }
}

- (void)schedulePendingRequests:(RCThreadCountRequests *)requests
         conversationIdentifier:(RCConversationIdentifier *)identifier
                            key:(NSArray *)key {
    if (requests.scheduled || [requests.pending.set isSubsetOfSet:requests.inFlight]) {
        return;
    }
    requests.scheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(RCThreadMessageCountRefreshInterval * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        requests.scheduled = NO;
        if (![RCThreadMessageManager isThreadMessageEnabled]) {
            [requests.pending removeAllObjects];
        }
        if (requests.pending.count == 0 && requests.inFlight.count == 0) {
            [self.countRequests removeObjectForKey:key];
            return;
        }
        [self requestCountsForParentIds:requests.pending.array conversationIdentifier:identifier immediate:YES];
    });
}

- (void)notifyCounts:(NSArray<RCThreadMessageCountInfo *> *)infos
           parentIds:(NSArray<NSString *> *)parentIds
    conversationIdentifier:(RCConversationIdentifier *)identifier {
    if (![RCThreadMessageManager isThreadMessageEnabled] || infos.count == 0) {
        return;
    }
    NSMutableDictionary<NSString *, NSDictionary *> *counts = [NSMutableDictionary dictionary];
    for (RCThreadMessageCountInfo *info in infos) {
        if (info.messageUid.length > 0 && [parentIds containsObject:info.messageUid]) {
            counts[info.messageUid] = @{
                @"messageUid" : info.messageUid,
                @"parentId" : info.messageUid,
                @"replyCount" : @(info.replyCount),
                @"lastReplyTime" : @(info.lastReplyTime)
            };
        }
    }
    if (counts.count == 0) {
        return;
    }
    NSMutableDictionary *userInfo = [@{
        @"conversationType" : @(identifier.type),
        @"targetId" : identifier.targetId,
        @"channelId" : identifier.channelId ?: @"",
        @"countsByParentId" : counts.copy
    } mutableCopy];
    if (counts.count == 1) {
        [userInfo addEntriesFromDictionary:counts.allValues.firstObject];
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:RCKitThreadMessageCountDidUpdateNotification
                                                        object:nil
                                                      userInfo:userInfo.copy];
}

@end
