//
//  RCThreadMessageManager.h
//  RongIMKit
//
//  Created by Codex on 2026/11/16.
//  Copyright © 2026 RongCloud. All rights reserved.
//

#import <Foundation/Foundation.h>
#import <RongIMLibCore/RongIMLibCore.h>
#import "RCMessageModel.h"

NS_ASSUME_NONNULL_BEGIN

/// 线程父消息回复数查询结果通知。
///
/// userInfo 包含 conversationType、targetId、channelId 和 countsByParentId。
/// countsByParentId 中每项包含 messageUid、parentId、replyCount 和 lastReplyTime；
/// 只有一个父消息时，userInfo 也保留这四个顶层字段。
FOUNDATION_EXPORT NSNotificationName const RCKitThreadMessageCountDidUpdateNotification;

/// 线程消息在当前会话中完成删除的通知。
///
/// object 为触发删除的会话控制器；userInfo 包含 conversationType、targetId、channelId、
/// messageId、messageUId（可选）与 messageModel（可选）。
FOUNDATION_EXPORT NSNotificationName const RCKitThreadMessageDidDeleteNotification;

/// 旧线程草稿中的父消息 UID 字段，用于识别已保存的线程草稿。
FOUNDATION_EXPORT NSString *const RCKitThreadMessageParentIdKey;

/// 线程消息配置与批量计数管理。
@interface RCThreadMessageManager : NSObject

+ (instancetype)sharedManager;

/// 线程消息能力总开关，仅由 enableThreadMessage 控制。
+ (BOOL)isThreadMessageEnabled;

/// 是否为当前消息使用线程专用样式。
+ (BOOL)usesThreadStyleForMessageModel:(RCMessageModel *)model;

/// 话题入口和计数共用的开关、会话类型、UID 和发送状态条件。
+ (BOOL)canAccessThreadForModel:(nullable RCMessageModel *)model;

/// 是否在普通会话的父消息下显示回复数。
+ (BOOL)shouldShowThreadReplyCountForModel:(RCMessageModel *)model;

/// 批量查询线程父消息的直接回复数。
///
/// 提交符合基础条件的根消息，由 IMLib 判断是否需要查询；每批最多 20 条，通过主线程通知返回有效结果。
- (void)loadCountsForModels:(NSArray<RCMessageModel *> *)models
    conversationIdentifier:(RCConversationIdentifier *)conversationIdentifier;

/// 查询单个父消息的直接回复数。
- (void)loadCountForParentId:(NSString *)parentId
      conversationIdentifier:(RCConversationIdentifier *)conversationIdentifier;

/// 合并回复收发及删除型撤回触发的查询。
- (void)scheduleCountForReply:(RCMessage *)replyMessage;

@end

NS_ASSUME_NONNULL_END
