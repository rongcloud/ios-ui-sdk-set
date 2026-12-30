//
//  RCThreadMessageDetailViewController.h
//  RongIMKit
//
//  Created by Codex on 2026/11/16.
//  Copyright © 2026 RongCloud. All rights reserved.
//

#import "RCConversationViewController.h"

NS_ASSUME_NONNULL_BEGIN

/// 线程消息详情页。
///
/// 页面复用会话页的消息 Cell、输入区、发送状态机和消息操作能力，
/// 数据源切换为指定父消息下的直接回复。
/// - Since: 5.50.0
@interface RCThreadMessageDetailViewController : RCConversationViewController

/// 初始化线程消息详情页。
/// - Parameters:
///   - conversationType: 会话类型
///   - targetId: 会话 ID
///   - channelId: 频道 ID
///   - parentId: 线程父消息 UID
///   - parentMessage: 进入页面时已知的父消息模型，可为空
///   - targetReply: 需要定位的线程回复，可为空
- (instancetype)initWithConversationType:(RCConversationType)conversationType
                                targetId:(NSString *)targetId
                               channelId:(nullable NSString *)channelId
                                parentId:(NSString *)parentId
                           parentMessage:(nullable RCMessageModel *)parentMessage
                             targetReply:(nullable RCMessageModel *)targetReply;

/// 消息内容或引用布局变化时，仅清除此消息的回复高度缓存。
- (void)clearThreadReplyHeightCacheForModel:(RCMessageModel *)model;

@end

NS_ASSUME_NONNULL_END
