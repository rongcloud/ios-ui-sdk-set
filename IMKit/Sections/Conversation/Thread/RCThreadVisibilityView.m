//
//  RCThreadVisibilityView.m
//  RongIMKit
//
//  Created by Codex on 2026/11/16.
//  Copyright © 2026 RongCloud. All rights reserved.
//

#import "RCThreadVisibilityView.h"
#import "RCKitCommonDefine.h"
#import "RCKitConfig.h"
#import "RCKitUtility.h"

@interface RCThreadVisibilityCheckboxButton : UIButton
@end

@implementation RCThreadVisibilityCheckboxButton

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    CGFloat horizontalInset = MAX((44.0 - CGRectGetWidth(self.bounds)) / 2.0, 0);
    CGFloat verticalInset = MAX((44.0 - CGRectGetHeight(self.bounds)) / 2.0, 0);
    return CGRectContainsPoint(CGRectInset(self.bounds, -horizontalInset, -verticalInset), point);
}

@end

@interface RCThreadVisibilityView ()

@property (nonatomic, strong) UIButton *checkboxButton;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) CAShapeLayer *checkmarkLayer;

@end

@implementation RCThreadVisibilityView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _showInConversation = YES;
        [self addSubview:self.checkboxButton];
        [self addSubview:self.titleLabel];
        self.isAccessibilityElement = YES;
        self.accessibilityLabel = self.titleLabel.text;
        self.checkboxButton.isAccessibilityElement = NO;
        self.titleLabel.isAccessibilityElement = NO;
        [self.checkboxButton.layer addSublayer:self.checkmarkLayer];
        [self updateCheckboxState];
    }
    return self;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    [self updateColorUI];
}

- (void)setShowInConversation:(BOOL)showInConversation {
    if (_showInConversation == showInConversation) {
        return;
    }
    _showInConversation = showInConversation;
    [self updateCheckboxState];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat checkboxSize = 18.0;
    CGFloat top = MAX((CGRectGetHeight(self.bounds) - checkboxSize) / 2.0, 0);
    BOOL isRTL = [RCKitUtility isRTL];
    CGFloat width = CGRectGetWidth(self.bounds);
    CGFloat checkboxX = isRTL ? width - 16.0 - checkboxSize : 16.0;
    self.checkboxButton.frame = CGRectMake(checkboxX, top, checkboxSize, checkboxSize);
    self.checkboxButton.layer.cornerRadius = 4.0;
    self.checkmarkLayer.frame = self.checkboxButton.bounds;
    UIBezierPath *checkmarkPath = [UIBezierPath bezierPath];
    [checkmarkPath moveToPoint:CGPointMake(4.0, 9.0)];
    [checkmarkPath addLineToPoint:CGPointMake(7.5, 12.5)];
    [checkmarkPath addLineToPoint:CGPointMake(14.0, 5.0)];
    self.checkmarkLayer.path = checkmarkPath.CGPath;
    CGFloat titleX = isRTL ? 16.0 : CGRectGetMaxX(self.checkboxButton.frame) + 8.0;
    CGFloat titleWidth = isRTL ? CGRectGetMinX(self.checkboxButton.frame) - titleX - 8.0
                               : width - titleX - 16.0;
    self.titleLabel.frame = CGRectMake(titleX, 0, MAX(titleWidth, 0), CGRectGetHeight(self.bounds));
    self.titleLabel.textAlignment = isRTL ? NSTextAlignmentRight : NSTextAlignmentLeft;
}

- (void)didTapCheckbox:(id)sender {
    self.showInConversation = !self.showInConversation;
    if (self.valueChangedBlock) {
        self.valueChangedBlock(self.showInConversation);
    }
}

- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = ([super accessibilityTraits] &
        ~(UIAccessibilityTraitSelected | UIAccessibilityTraitNotEnabled)) | UIAccessibilityTraitButton;
    if (self.showInConversation) {
        traits |= UIAccessibilityTraitSelected;
    }
    if (!self.userInteractionEnabled) {
        traits |= UIAccessibilityTraitNotEnabled;
    }
    return traits;
}

- (BOOL)accessibilityActivate {
    if (self.hidden || !self.userInteractionEnabled) {
        return NO;
    }
    [self didTapCheckbox:nil];
    return YES;
}

- (void)updateCheckboxState {
    self.checkboxButton.selected = self.showInConversation;
    self.checkboxButton.layer.borderWidth = self.showInConversation ? 0 : 1.0;
    self.checkmarkLayer.hidden = !self.showInConversation;
    [self updateColorUI];
}

- (void)updateColorUI {
    self.backgroundColor = RCDynamicColor(@"common_background_color", @"0xFFFFFF", @"0x2D2D32");

    UIColor *primaryColor = RCDynamicColor(@"primary_color", @"0x0047FF", @"0x4177FF");
    self.checkboxButton.backgroundColor = self.showInConversation ? primaryColor : UIColor.clearColor;

    UIColor *borderColor = RCDynamicColor(@"line_background_color", @"0xD9DDE3", @"0xFFFFFF33");
    self.checkboxButton.layer.borderColor = [self resolvedColorForCurrentTraitCollection:borderColor].CGColor;

    UIColor *checkmarkColor = RCDynamicColor(@"control_title_white_color", @"0xFFFFFF", @"0xFFFFFF");
    self.checkmarkLayer.strokeColor = [self resolvedColorForCurrentTraitCollection:checkmarkColor].CGColor;

    self.titleLabel.textColor = RCDynamicColor(@"text_primary_color", @"0x262626", @"0xFFFFFFCC");
}

- (UIColor *)resolvedColorForCurrentTraitCollection:(UIColor *)color {
    if (@available(iOS 13.0, *)) {
        return [color resolvedColorWithTraitCollection:self.traitCollection];
    }
    return color;
}

- (UIButton *)checkboxButton {
    if (!_checkboxButton) {
        _checkboxButton = [RCThreadVisibilityCheckboxButton buttonWithType:UIButtonTypeCustom];
        _checkboxButton.layer.masksToBounds = YES;
        [_checkboxButton addTarget:self action:@selector(didTapCheckbox:) forControlEvents:UIControlEventTouchUpInside];
    }
    return _checkboxButton;
}

- (CAShapeLayer *)checkmarkLayer {
    if (!_checkmarkLayer) {
        _checkmarkLayer = [CAShapeLayer layer];
        _checkmarkLayer.fillColor = UIColor.clearColor.CGColor;
        _checkmarkLayer.strokeColor = UIColor.whiteColor.CGColor;
        _checkmarkLayer.lineWidth = 2.0;
        _checkmarkLayer.lineCap = kCALineCapRound;
        _checkmarkLayer.lineJoin = kCALineJoinRound;
    }
    return _checkmarkLayer;
}

- (UILabel *)titleLabel {
    if (!_titleLabel) {
        _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        UIFont *baseFont = [[RCKitConfig defaultConfig].font fontOfAnnotationLevel];
        _titleLabel.font = [UIFont fontWithDescriptor:baseFont.fontDescriptor size:14.0] ?: baseFont;
        _titleLabel.textColor = RCDynamicColor(@"text_primary_color", @"0x262626", @"0xFFFFFFCC");
        _titleLabel.text = RCLocalizedString(@"ThreadShowInConversation");
        _titleLabel.textAlignment = NSTextAlignmentLeft;
        _titleLabel.userInteractionEnabled = YES;
        [_titleLabel addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self
                                                                                  action:@selector(didTapCheckbox:)]];
    }
    return _titleLabel;
}

@end
