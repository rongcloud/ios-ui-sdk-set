//
//  RCThreadVisibilityView.h
//  RongIMKit
//
//  Created by Codex on 2026/11/16.
//  Copyright © 2026 RongCloud. All rights reserved.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// 线程回复输入区上方“在会话中显示此消息”设置。
@interface RCThreadVisibilityView : UIView

/// 是否在会话中显示线程回复，默认 YES。
@property (nonatomic, assign, getter=isShowInConversation) BOOL showInConversation;

/// 用户切换显示状态后的回调。
@property (nonatomic, copy, nullable) void (^valueChangedBlock)(BOOL showInConversation);

@end

NS_ASSUME_NONNULL_END
