//
//  RCConversationDataSource+RRS.m
//  RongIMKit
//
//  Created by RobinCui on 2025/6/3.
//  Copyright © 2025 RongCloud. All rights reserved.
//

#import "RCConversationDataSource+RRS.h"
#import "RCMessageModel+RRS.h"
#import "RCConversationViewController+RRS.h"
#import "RCKitCommonDefine.h"

@interface RCConversationDataSource ()

@property (nonatomic, weak) RCConversationViewController *chatVC;
@end
@implementation RCConversationDataSource (RRS)

- (void)rrs_fetchReadReceiptV5Info:(NSArray <RCMessageModel *>*)models {
    if (!models.count) {
        return;
    }
    NSMutableDictionary<NSString *, RCMessageModel *> *dic = [NSMutableDictionary dictionary];
    
    for (RCMessageModel *model in models) {
        if ([model rrs_shouldFetchReadReceiptV5]) {
            dic[model.messageUId] = model;
        }
    }
    if([dic allKeys].count) {
        NSArray *messageUIDs = [dic allKeys];
        NSString *parentId = self.chatVC.threadParentId;
        RCMessageModel *parent = parentId.length ? dic[parentId] : nil;
        RCReadReceiptInfoV5 *previousReceipt = parent.readReceiptInfoV5;
        RCConversationIdentifier *identifier = [RCConversationIdentifier new];
        identifier.type = self.chatVC.conversationType;
        identifier.targetId = self.chatVC.targetId;
        [[RCCoreClient sharedCoreClient] getMessageReadReceiptInfoV5:identifier
                                                         messageUIds:messageUIDs
                                                          completion:^(NSArray<RCReadReceiptInfoV5 *> * _Nullable infoList, RCErrorCode code) {
            if (code != RC_SUCCESS) {
                return;
            }
            dispatch_main_async_safe(^{
                for (RCReadReceiptInfoV5 *info in infoList) {
                    RCMessageModel *model = info.messageUId ? dic[info.messageUId] : nil;
                    if (!model) {
                        continue;
                    }
                    if (model == parent) {
                        NSArray *targets = [self.chatVC rrs_modelsForMessageUId:parentId];
                        if (targets.firstObject == parent && parent.readReceiptInfoV5 == previousReceipt) {
                            [self.chatVC rrs_applyReadReceiptV5Info:info toModels:targets];
                        }
                    } else if (info.readCount > 0) {
                        [self.chatVC rrs_applyReadReceiptV5Info:info toModels:@[model]];
                    }
                }
            });
        }];
    }
}

- (void)rrs_responseReadReceiptV5Info:(NSDictionary *)dic {
    if([dic allKeys].count) {
        NSArray *messageUIDs = [dic allKeys];
        RCConversationIdentifier *identifier = [RCConversationIdentifier new];
        identifier.type = self.chatVC.conversationType;
        identifier.targetId = self.chatVC.targetId;
        [[RCCoreClient sharedCoreClient] sendReadReceiptResponseV5:identifier messageUIds:messageUIDs completion:^(RCErrorCode code) {
            if (code == RC_SUCCESS) {
                NSArray *models = [dic allValues];
                for (RCMessageModel *model in models) {
                    model.sentReceipt = YES;
                }
            }
        }];
    }
}

@end
