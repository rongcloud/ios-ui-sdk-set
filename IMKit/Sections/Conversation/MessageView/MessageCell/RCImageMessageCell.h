//
//  RCImageMessageCell.h
//  RongIMKit
//
//  Created by xugang on 15/2/2.
//  Copyright (c) 2015年 RongCloud. All rights reserved.
//

#import "RCImageMessageProgressView.h"
#import "RCMessageCell.h"

/// 图片消息Cell
@interface RCImageMessageCell : RCMessageCell

/// 显示图片缩略图的View
@property (nonatomic, strong) RCBaseImageView *pictureView;

/// 显示发送进度的View
@property (nonatomic, strong) RCImageMessageProgressView *progressView;

/// ImageV2 小缩略图是否正在下载或生成；加载期间会忽略图片气泡点击。
@property (nonatomic, assign, getter=isThumbnailLoading) BOOL thumbnailLoading;

@end
