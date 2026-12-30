//
//  RCThreadParentHeaderView.h
//  RongIMKit
//
//  Created by Codex on 2026/11/16.
//  Copyright © 2026 RongCloud. All rights reserved.
//

#import <UIKit/UIKit.h>
#import "RCConversationCollectionViewHeader.h"
#import "RCMessageBaseCell.h"
#import "RCMessageModel.h"

NS_ASSUME_NONNULL_BEGIN

/// 线程详情页顶部的父消息区块。
@interface RCThreadParentHeaderView : RCConversationCollectionViewHeader

/// 父消息文本是否处于展开状态。
@property (nonatomic, assign, readonly) BOOL expanded;

@property (nonatomic, strong, readonly, nullable) RCMessageBaseCell *messageCell;

/// 配置父消息区块。
- (void)configureWithMessageModel:(nullable RCMessageModel *)messageModel
                      messageCell:(nullable RCMessageBaseCell *)messageCell
                    displayHeight:(CGFloat)displayHeight
                       replyCount:(NSInteger)replyCount
                         expanded:(BOOL)expanded
                        showsMore:(BOOL)showsMore
                        stateText:(nullable NSString *)stateText
                     toggleExpand:(nullable void (^)(void))toggleExpand;

/// Updates only the reply count label, without rebuilding the parent message cell.
- (void)updateReplyCount:(NSInteger)replyCount;

@end

NS_ASSUME_NONNULL_END
