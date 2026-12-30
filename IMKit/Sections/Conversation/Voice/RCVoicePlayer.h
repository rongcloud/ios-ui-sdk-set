//
//  RCVoicePlayer.h
//  RongIMKit
//
//  Created by xugang on 15/1/22.
//  Copyright (c) 2015年 RongCloud. All rights reserved.
//

#import <Foundation/Foundation.h>
#import <RongIMLibCore/RongIMLibCore.h>
#import "RCMessageModel.h"

/// 语音消息播放停止的Notification
UIKIT_EXTERN NSString *const kNotificationVoiceWillPlayNotification;
/// 语音消息已听状态变化的Notification，object 为消息 ID
UIKIT_EXTERN NSString *const kNotificationVoiceMessageListened;
UIKIT_EXTERN NSString *const kRCContinuousPlayNotification;

@protocol RCVoicePlayerObserver;
@interface RCVoicePlayer : NSObject

@property (nonatomic, readonly) BOOL isPlaying;
@property (nonatomic, assign) long messageId;
@property (nonatomic, assign) RCConversationType conversationType;
@property (nonatomic, copy) NSString *targetId;
/// 发起播放的页面，用于隔离不同页面的播放动画。
@property (nonatomic, weak) id owner;

+ (RCVoicePlayer *)defaultPlayer;

- (void)playAudio:(RCMessageModel *)model;

//- (BOOL)playVoice:(NSString *)messageId voiceData:(NSData *)data observer:(id<RCVoicePlayerObserver>)observer;
- (BOOL)playVoice:(RCConversationType)conversationType
         targetId:(NSString *)targetId
        messageId:(long)messageId
        voiceData:(NSData *)data
         observer:(id<RCVoicePlayerObserver>)observer;

/// 播放语音。成功开始播放后把 messageModel 标记为已听并通知其他页面。
- (BOOL)playVoice:(RCConversationType)conversationType
           targetId:(NSString *)targetId
          messageId:(long)messageId
      voiceData:(NSData *)data
       messageModel:(nullable RCMessageModel *)messageModel
         observer:(id<RCVoicePlayerObserver>)observer;

- (void)stopPlayVoice;

- (void)resetPlayer;

@end

@protocol RCVoicePlayerObserver <NSObject>

- (void)PlayerDidFinishPlaying:(BOOL)isFinish;

- (void)audioPlayerDecodeErrorDidOccur:(NSError *)error;

@end
