//
//  RCThreadParentHeaderView.m
//  RongIMKit
//
//  Created by Codex on 2026/11/16.
//  Copyright © 2026 RongCloud. All rights reserved.
//

#import "RCThreadParentHeaderView.h"
#import "RCKitCommonDefine.h"
#import "RCKitConfig.h"
#import "RCKitUtility.h"
#import "RCMessageCell.h"
#import "RCTextMessageCell.h"
#import "RCThreadReplyCountView.h"
#import "../MessageView/MessageCell/RCTextMessageCell+ThreadParent.h"

static CGFloat const RCThreadParentHeaderBottomHeight = 38.0;

@interface RCThreadParentMoreButton : UIButton
@end

@implementation RCThreadParentMoreButton

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    CGFloat horizontalInset = MAX((52.0 - CGRectGetWidth(self.bounds)) / 2.0, 16.0);
    CGFloat verticalInset = MAX((52.0 - CGRectGetHeight(self.bounds)) / 2.0, 10.0);
    return CGRectContainsPoint(CGRectInset(self.bounds, -horizontalInset, -verticalInset), point);
}

@end

@interface RCThreadParentHeaderView ()

@property (nonatomic, strong, readwrite, nullable) RCMessageBaseCell *messageCell;
@property (nonatomic, strong) UILabel *stateLabel;
@property (nonatomic, strong) UILabel *replyCountLabel;
@property (nonatomic, strong) UIButton *moreButton;
@property (nonatomic, strong) UIView *separatorView;
@property (nonatomic, assign) NSInteger replyCount;
@property (nonatomic, assign) BOOL showsMore;
@property (nonatomic, copy, nullable) void (^toggleExpandBlock)(void);

@end

@implementation RCThreadParentHeaderView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.clipsToBounds = YES;
        [self addSubview:self.stateLabel];
        [self addSubview:self.replyCountLabel];
        [self addSubview:self.moreButton];
        [self addSubview:self.separatorView];
    }
    return self;
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [self.moreButton removeFromSuperview];
    [self.messageCell removeFromSuperview];
    self.messageCell = nil;
    self.stateLabel.text = nil;
    self.stateLabel.hidden = YES;
    self.replyCountLabel.hidden = YES;
    self.moreButton.hidden = YES;
    self.separatorView.hidden = YES;
    self.toggleExpandBlock = nil;
}

- (void)configureWithMessageModel:(nullable RCMessageModel *)messageModel
                      messageCell:(nullable RCMessageBaseCell *)messageCell
                    displayHeight:(CGFloat)displayHeight
                       replyCount:(NSInteger)replyCount
                         expanded:(BOOL)expanded
                        showsMore:(BOOL)showsMore
                        stateText:(nullable NSString *)stateText
                     toggleExpand:(nullable void (^)(void))toggleExpand {
    [self.moreButton removeFromSuperview];
    [self.messageCell removeFromSuperview];
    self.messageCell = messageCell;
    _expanded = expanded;
    self.showsMore = showsMore;
    self.toggleExpandBlock = toggleExpand;
    self.moreButton.hidden = !showsMore || stateText.length > 0;
    [self.moreButton setTitle:expanded ? RCLocalizedString(@"ThreadCollapse") : RCLocalizedString(@"ThreadMore")
                     forState:UIControlStateNormal];

    BOOL hasState = stateText.length > 0;
    self.stateLabel.hidden = !hasState;
    self.stateLabel.text = stateText;
    self.messageCell.hidden = hasState;
    if (messageCell && !hasState) {
        messageCell.clipsToBounds = YES;
        messageCell.contentView.clipsToBounds = YES;
        [self insertSubview:messageCell atIndex:0];
        self.messageCell.frame = CGRectMake(0, 0, CGRectGetWidth(self.bounds), MAX(displayHeight, 0));
        if ([messageCell isKindOfClass:[RCTextMessageCell class]]) {
            RCTextMessageCell *textCell = (RCTextMessageCell *)messageCell;
            [textCell rc_configureThreadParentExpanded:expanded showsMore:showsMore moreButton:self.moreButton];
        }
    }

    [self updateReplyCount:replyCount];
    self.separatorView.hidden = !messageCell && !hasState;
    [self setNeedsLayout];
}

- (void)updateReplyCount:(NSInteger)replyCount {
    self.replyCount = MAX(replyCount, 0);
    BOOL hasState = !self.stateLabel.hidden;
    self.replyCountLabel.hidden = self.replyCount <= 0 && !hasState;
    NSString *format = hasState ? RCLocalizedString(@"ThreadReplyCount") : RCLocalizedString(@"ThreadReplyCountCompact");
    self.replyCountLabel.text =
        [NSString stringWithFormat:format, [RCThreadReplyCountView formattedReplyCount:self.replyCount]];
    self.replyCountLabel.textColor = RCDynamicColor(@"primary_color", @"0x0047FF", @"0x4177FF");
}

- (CGPoint)indicatorCenterForSize:(CGSize)size {
    return CGPointMake(size.width / 2, RCThreadDetailParentNameTop / 2.0);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = CGRectGetWidth(self.bounds);
    CGFloat height = CGRectGetHeight(self.bounds);
    CGFloat contentInset = RCThreadDetailContentInset;
    CGFloat trailingInset = RCThreadDetailPortraitViewEdgeSpace;
    BOOL isRTL = [RCKitUtility isRTL];
    BOOL hasState = !self.stateLabel.hidden;
    if (hasState) {
        self.stateLabel.frame = CGRectMake(trailingInset, 24.0, MAX(width - trailingInset * 2, 0), 24.0);
    }
    if (self.messageCell && !self.messageCell.hidden) {
        CGFloat cellHeight = MAX(height - RCThreadParentHeaderBottomHeight, 0);
        self.messageCell.frame = CGRectMake(0, 0, width, cellHeight);
    }
    CGFloat hairline = 1.0 / MAX(UIScreen.mainScreen.scale, 1.0);
    self.separatorView.frame =
        CGRectMake(trailingInset, MAX(height - hairline, 0), MAX(width - trailingInset * 2, 0), hairline);
    CGFloat replyY = MAX(height - 33.0, 0);
    CGFloat replyLeadingInset = hasState ? RCThreadDetailReplyPortraitViewEdgeSpace : contentInset;
    CGFloat replyX = isRTL ? trailingInset : replyLeadingInset;
    self.replyCountLabel.frame = CGRectMake(replyX, replyY, MAX(width - replyLeadingInset - trailingInset, 0), 20.0);
    self.replyCountLabel.textAlignment = isRTL ? NSTextAlignmentRight : NSTextAlignmentLeft;
}

- (void)didTapMoreButton:(id)sender {
    if (self.toggleExpandBlock) {
        self.toggleExpandBlock();
    }
}

- (UILabel *)stateLabel {
    if (!_stateLabel) {
        _stateLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _stateLabel.font = [[RCKitConfig defaultConfig].font fontOfAnnotationLevel];
        _stateLabel.textColor = RCDynamicColor(@"text_secondary_color", @"0x7C838E", @"0xFFFFFF99");
        _stateLabel.backgroundColor =
            RCDynamicColor(@"thread_parent_state_background_color", @"0xE5E5E5", @"0x35373B");
        _stateLabel.textAlignment = NSTextAlignmentCenter;
        _stateLabel.numberOfLines = 1;
        _stateLabel.adjustsFontSizeToFitWidth = YES;
        _stateLabel.minimumScaleFactor = 0.75;
        _stateLabel.layer.cornerRadius = 4.0;
        _stateLabel.layer.masksToBounds = YES;
        _stateLabel.hidden = YES;
    }
    return _stateLabel;
}

- (UILabel *)replyCountLabel {
    if (!_replyCountLabel) {
        _replyCountLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _replyCountLabel.textAlignment = NSTextAlignmentLeft;
        _replyCountLabel.font = [[RCKitConfig defaultConfig].font fontOfAnnotationLevel];
        _replyCountLabel.textColor = RCDynamicColor(@"primary_color", @"0x0047FF", @"0x4177FF");
        _replyCountLabel.userInteractionEnabled = NO;
        _replyCountLabel.hidden = YES;
    }
    return _replyCountLabel;
}

- (UIButton *)moreButton {
    if (!_moreButton) {
        _moreButton = [RCThreadParentMoreButton buttonWithType:UIButtonTypeCustom];
        _moreButton.titleLabel.font = [[RCKitConfig defaultConfig].font fontOfThirdLevel];
        _moreButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        [_moreButton setTitleColor:RCDynamicColor(@"primary_color", @"0x0047FF", @"0x4177FF")
                          forState:UIControlStateNormal];
        _moreButton.hidden = YES;
        [_moreButton addTarget:self action:@selector(didTapMoreButton:) forControlEvents:UIControlEventTouchUpInside];
    }
    return _moreButton;
}

- (UIView *)separatorView {
    if (!_separatorView) {
        _separatorView = [[UIView alloc] initWithFrame:CGRectZero];
        _separatorView.backgroundColor =
            RCDynamicColor(@"thread_detail_separator_color", @"0xE3E7EA", @"0xFFFFFF1A");
        _separatorView.hidden = YES;
    }
    return _separatorView;
}

@end
