//
//  RCThreadReplyCountView.h
//  RongIMKit
//
//  Created by Codex on 2026/11/16.
//  Copyright © 2026 RongCloud. All rights reserved.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// 会话消息单元中的“N 条回复”入口。
@interface RCThreadReplyCountView : UIControl

/// 线程直接回复数。
@property (nonatomic, assign) NSInteger replyCount;

/// 展示层回复数文本；回复数超过 99 时返回“99+”，不改变真实计数。
+ (NSString *)formattedReplyCount:(NSInteger)replyCount;

/// 会话消息单元中回复数入口的高度。
+ (CGFloat)preferredHeight;

/// 指定回复数时入口的尺寸；宽度至少保留 44pt 点击区域。
+ (CGSize)preferredSizeForReplyCount:(NSInteger)replyCount;

/// 发送方消息的回复数右对齐到气泡右侧，接收方消息左对齐到气泡左侧。
@property (nonatomic, assign) BOOL alignsRight;

@end

NS_ASSUME_NONNULL_END
