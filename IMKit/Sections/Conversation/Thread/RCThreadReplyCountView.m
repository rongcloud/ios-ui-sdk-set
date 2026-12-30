//
//  RCThreadReplyCountView.m
//  RongIMKit
//
//  Created by Codex on 2026/11/16.
//  Copyright © 2026 RongCloud. All rights reserved.
//

#import "RCThreadReplyCountView.h"
#import "RCKitCommonDefine.h"
#import "RCKitConfig.h"

@interface RCThreadReplyCountView ()

@property (nonatomic, strong) UILabel *titleLabel;

@end

@implementation RCThreadReplyCountView

+ (NSString *)formattedReplyCount:(NSInteger)replyCount {
    NSInteger normalizedReplyCount = MAX(replyCount, 0);
    return normalizedReplyCount > 99 ? @"99+" : [NSString stringWithFormat:@"%ld", (long)normalizedReplyCount];
}

+ (CGFloat)preferredHeight {
    return 20.0;
}

+ (CGSize)preferredSizeForReplyCount:(NSInteger)replyCount {
    NSString *text = [NSString stringWithFormat:RCLocalizedString(@"ThreadReplyCount"),
                                                [self formattedReplyCount:replyCount]];
    UIFont *font = [[RCKitConfig defaultConfig].font fontOfAnnotationLevel];
    CGSize textSize = [text sizeWithAttributes:@{NSFontAttributeName : font}];
    return CGSizeMake(MAX(ceil(textSize.width), 44.0), [self preferredHeight]);
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        [self addSubview:self.titleLabel];
    }
    return self;
}

- (void)setReplyCount:(NSInteger)replyCount {
    _replyCount = MAX(replyCount, 0);
    self.hidden = _replyCount <= 0;
    self.titleLabel.text = [NSString stringWithFormat:RCLocalizedString(@"ThreadReplyCount"),
                                                      [RCThreadReplyCountView formattedReplyCount:_replyCount]];
    self.titleLabel.textColor = RCDynamicColor(@"primary_color", @"0x0047FF", @"0x4177FF");
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.titleLabel.frame = self.bounds;
    self.titleLabel.textAlignment = self.alignsRight ? NSTextAlignmentRight : NSTextAlignmentLeft;
}

- (UILabel *)titleLabel {
    if (!_titleLabel) {
        _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _titleLabel.font = [[RCKitConfig defaultConfig].font fontOfAnnotationLevel];
        _titleLabel.textColor = RCDynamicColor(@"primary_color", @"0x0047FF", @"0x4177FF");
        _titleLabel.textAlignment = NSTextAlignmentLeft;
        _titleLabel.userInteractionEnabled = NO;
    }
    return _titleLabel;
}

@end
