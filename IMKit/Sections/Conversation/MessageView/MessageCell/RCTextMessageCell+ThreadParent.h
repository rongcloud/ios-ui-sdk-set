//
//  RCTextMessageCell+ThreadParent.h
//  RongIMKit
//

#import "RCTextMessageCell.h"

NS_ASSUME_NONNULL_BEGIN

@interface RCTextMessageCell (ThreadParent)

+ (NSInteger)rc_threadTextLineCountForModel:(RCMessageModel *)model
                             containerWidth:(CGFloat)containerWidth;

+ (BOOL)rc_threadTextNeedsCollapseForModel:(RCMessageModel *)model
                             containerWidth:(CGFloat)containerWidth;

+ (CGFloat)rc_threadTextCellHeightWithDefaultHeight:(CGFloat)defaultHeight
                                               model:(RCMessageModel *)model
                                      containerWidth:(CGFloat)containerWidth
                                            expanded:(BOOL)expanded
                                           showsMore:(BOOL)showsMore;

+ (CGFloat)rc_threadParentCellHeightWithDefaultHeight:(CGFloat)defaultHeight
                                                model:(RCMessageModel *)model
                                       containerWidth:(CGFloat)containerWidth
                                             expanded:(BOOL)expanded
                                            showsMore:(BOOL)showsMore;

+ (BOOL)rc_threadParentTextNeedsCollapseForModel:(RCMessageModel *)model
                                  containerWidth:(CGFloat)containerWidth;

- (void)rc_configureThreadParentExpanded:(BOOL)expanded
                               showsMore:(BOOL)showsMore
                               moreButton:(UIButton *)moreButton;

- (void)rc_configureThreadReplyExpanded:(BOOL)expanded
                              showsMore:(BOOL)showsMore
                           toggleExpand:(nullable void (^)(void))toggleExpand;

@end

NS_ASSUME_NONNULL_END
