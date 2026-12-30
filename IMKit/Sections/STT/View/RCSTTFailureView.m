//
//  RCSTTFailureView.m
//  RongIMKit
//
//  Created by RobinCui on 2025/5/27.
//  Copyright © 2025 RongCloud. All rights reserved.
//

#import "RCSTTFailureView.h"
#import "RCKitUtility.h"
#import "RCKitCommonDefine.h"
#import "RCMessageCellTool.h"

@interface RCSTTFailureView()
@property (nonatomic, strong) UILabel *labContent;
@property (nonatomic, strong) UIImageView *imgView;
@end
@implementation RCSTTFailureView

- (void)setupView {
    [super setupView];
    [self.imgView sizeToFit];
    [self.labContent sizeToFit];
    [self addSubview:self.imgView];
    [self addSubview:self.labContent];
    self.backgroundColor = RCDynamicColor(@"common_background_color", @"0xffffff", @"0x1c1c1e");
    CGFloat contentWidth = 24 + CGRectGetWidth(self.imgView.bounds) + 8 +
                           CGRectGetWidth(self.labContent.bounds);
    CGFloat maxWidth = [RCMessageCellTool getMessageContentViewMaxWidth];
    self.bounds = CGRectMake(0, 0, MIN(contentWidth, maxWidth), 40);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.imgView.center = CGPointMake(12 + CGRectGetMidX(self.imgView.bounds), CGRectGetMidY(self.bounds));
    CGFloat labelX = CGRectGetMaxX(self.imgView.frame) + 8;
    CGFloat labelWidth = MAX(0, CGRectGetWidth(self.bounds) - labelX - 8);
    self.labContent.frame = CGRectMake(labelX, 0, labelWidth, CGRectGetHeight(self.bounds));
}

- (void)showText:(NSString *)text {
    self.labContent.text = text;
}

- (UILabel *)labContent {
    if (!_labContent) {
        UILabel *lab  = [UILabel new];
        lab.textColor = RCDynamicColor(@"text_secondary_color", @"0xA0A5Ab", @"0x878787");
        lab.font = [UIFont systemFontOfSize:16];
        lab.text = RCLocalizedString(@"STTOperationFailed");
        lab.adjustsFontSizeToFitWidth = YES;
        lab.minimumScaleFactor = 0.7;
        _labContent = lab;
    }
    return _labContent;
}

- (UIImageView *)imgView {
    if (!_imgView) {
        UIImageView *view = [UIImageView new];
        view.image = RCDynamicImage(@"conversation_msg_cell_msg_fail_img",@"sendMsg_failed_tip");
        _imgView = view;
    }
    return _imgView;;
}
@end
