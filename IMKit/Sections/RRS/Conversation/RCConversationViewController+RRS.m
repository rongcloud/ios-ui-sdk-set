//
//  RCConversationViewController+RRS.m
//  RongIMKit
//
//  Created by RobinCui on 2025/6/3.
//  Copyright © 2025 RongCloud. All rights reserved.
//

#import "RCConversationViewController+RRS.h"
#import "RCConversationVCUtil.h"
#import "RCMessageModel+RRS.h"
#import "RCKitCommonDefine.h"
#import "RCRRSUtil.h"

@interface RCConversationViewController ()
@property (nonatomic, strong) RCConversationVCUtil *util;

@end

@implementation RCConversationViewController (RRS)

- (void)rrs_observeReadReceiptV5 {
    [[RCCoreClient sharedCoreClient] addReadReceiptV5Delegate:self];
}

- (NSArray<RCMessageModel *> *)rrs_modelsForMessageUId:(NSString *)messageUId {
    NSMutableArray<RCMessageModel *> *matches = [NSMutableArray array];
    for (RCMessageModel *model in self.conversationDataRepository) {
        if ([model.messageUId isEqualToString:messageUId]) {
            [matches addObject:model];
        }
    }
    return matches;
}

- (void)rrs_applyReadReceiptV5Info:(RCReadReceiptInfoV5 *)info toModels:(NSArray<RCMessageModel *> *)models {
    RCMessageModel *model = models.firstObject;
    if (!model) {
        return;
    }
    for (RCMessageModel *target in models) {
        target.readReceiptInfoV5 = info;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self.util sendMessageReadReceiptV5Notification:model];
    });
}

- (void)rrs_didReceiveMessageReadReceiptResponses:(NSArray<RCReadReceiptResponseV5 *> *)responses {
    dispatch_main_async_safe(^{
        for (RCReadReceiptResponseV5 *response in responses) {
            if ([response.identifier.targetId isEqualToString:self.targetId] &&
                self.conversationType == response.identifier.type) {
                NSArray *models = [self rrs_modelsForMessageUId:response.messageUId];
                [self rrs_applyReadReceiptV5Info:[RCRRSUtil infoFromResponse:response] toModels:models];
            }
        }
    });
}
@end
