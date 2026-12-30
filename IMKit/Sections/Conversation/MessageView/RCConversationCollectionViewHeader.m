//
//  RCConversationTableHeaderView.m
//  RCIM
//
//  Created by xugang on 6/21/14.
//  Copyright (c) 2014 RongCloud. All rights reserved.
//

#import "RCConversationCollectionViewHeader.h"

@interface RCConversationCollectionViewHeader ()
@property (nonatomic, strong) UIActivityIndicatorView *indicatorView;
@end

@implementation RCConversationCollectionViewHeader
#pragma mark - Life Cycle
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        [self addSubview:self.indicatorView];
    }
    return self;
}

#pragma mark - Super Methods
- (void)layoutSubviews {
    self.indicatorView.center = [self indicatorCenterForSize:self.frame.size];
}

- (void)setFrame:(CGRect)frame {
    [super setFrame:frame];
    _indicatorView.center = [self indicatorCenterForSize:frame.size];
}

#pragma mark - Public Methods
- (CGPoint)indicatorCenterForSize:(CGSize)size {
    return CGPointMake(size.width / 2, size.height / 2);
}

- (void)startAnimating {
    [self.indicatorView startAnimating];
}
- (void)stopAnimating {
    if (self.indicatorView.isAnimating == YES) {
        [self.indicatorView stopAnimating];
    }
}

#pragma mark - Getters and Setters
- (UIActivityIndicatorView *)indicatorView {
    if (!_indicatorView) {
        if (@available(iOS 13.0, *)) {
            _indicatorView =
                [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        } else {
            _indicatorView =
                [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
        }
    }
    return _indicatorView;
}
@end
