//
//  RCVoicePlayer.m
//  RongIMKit
//
//  Created by xugang on 15/1/22.
//  Copyright (c) 2015年 RongCloud. All rights reserved.
//

#import "RCVoicePlayer.h"
#import "RCVoicePlayer+Internal.h"
#import "RCIM.h"
#import <AVFoundation/AVFoundation.h>
#import "RCKitConfig.h"
#import "RCKitCommonDefine.h"
#import "RCHQVoiceMsgDownloadManager.h"
#import "RCHQVoiceMsgDownloadInfo.h"

NSString *const kRCContinuousPlayNotification = @"RCContinuousPlayNotification";
NSString *const kNotificationStopVoicePlayer = @"kNotificationStopVoicePlayer";
NSString *const kNotificationVoiceWillPlayNotification = @"kNotificationVoiceWillPlayNotification";
NSString *const kNotificationVoiceMessageListened = @"kNotificationVoiceMessageListened";
NSString *const kNotificationPlayVoice = @"kNotificationPlayVoice";
static BOOL bSensorStateStart = YES;
static RCVoicePlayer *rcVoicePlayerHandler = nil;

@interface RCVoicePlayer () <AVAudioPlayerDelegate>

@property (nonatomic, strong) RCMessageModel *pendingModel;
@property (nonatomic, assign) NSUInteger playbackRequest;
@property (nonatomic, strong) AVAudioPlayer *audioPlayer;
@property (nonatomic) BOOL isPlaying;
@property (nonatomic, weak) id<RCVoicePlayerObserver> voicePlayerObserver;
@property (nonatomic) NSString *playerCategory;
- (void)enableSystemProperties;
- (void)setDefaultAudioSession:(NSString *)category;
- (void)disableSystemProperties;
- (BOOL)startPlayVoice:(NSData *)data messageModel:(RCMessageModel *)model;
@end

@implementation RCVoicePlayer

+ (RCVoicePlayer *)defaultPlayer {
    @synchronized(self) {
        if (nil == rcVoicePlayerHandler) {
            rcVoicePlayerHandler = [[[self class] alloc] init];
            rcVoicePlayerHandler.playerCategory = AVAudioSessionCategoryPlayback;
            [[NSNotificationCenter defaultCenter] addObserver:rcVoicePlayerHandler
                                                     selector:@selector(hqVoiceDownloadStatusChanged:)
                                                         name:RCHQDownloadStatusChangeNotify
                                                       object:nil];
        }
    }
    return rcVoicePlayerHandler;
}

- (void)setDefaultAudioSession:(NSString *)category {
    AVAudioSession *audioSession = [AVAudioSession sharedInstance];
    DebugLog(@"[RongIMKit]: [audioSession category ] %@", [audioSession category]);
    //    //默认情况下扬声器播放，如果当前audioSession状态是AVAudioSessionCategoryRecord，证明正在录音，不要设置category
    //    if(![[audioSession category ] isEqualToString:AVAudioSessionCategoryRecord])
    [audioSession setCategory:category
                        error:nil]; // 2016-12-05,edit by dulizhao ,设置category，在手机静音的情况下也可播放声音。
    [audioSession setActive:YES error:nil];
}

//处理监听触发事件
- (void)sensorStateChange:(NSNotification *)notification {
    if (bSensorStateStart) {
        bSensorStateStart = NO;

        dispatch_async(dispatch_get_main_queue(), ^{
            if ([[UIDevice currentDevice] proximityState] == YES) {
                self.playerCategory = AVAudioSessionCategoryPlayAndRecord;
                DebugLog(@"[RongIMKit]: Device is close to user");
                [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryPlayAndRecord error:nil];
            } else {
                DebugLog(@"[RongIMKit]: Device is not close to user");
                self.playerCategory = AVAudioSessionCategoryPlayback;
                [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryPlayback error:nil];
            }
            bSensorStateStart = YES;
        });
    }
}

- (void)playAudio:(RCMessageModel *)model {
    [self playAudio:model owner:self.owner];
}

- (void)playAudio:(RCMessageModel *)model owner:(id)owner {
    if (self.owner == owner && self.pendingModel && self.pendingModel.messageId == model.messageId) {
        return;
    }
    if (self.isPlaying) {
        [self stopPlayVoice];
    } else {
        [self resetPlayer];
    }
    self.owner = owner;
    self.messageId = model.messageId;
    if ([model.content isKindOfClass:RCVoiceMessage.class]) {
        [self playVoiceModel:model data:((RCVoiceMessage *)model.content).wavAudioData];
    } else if ([model.content isKindOfClass:RCHQVoiceMessage.class]) {
        [self playHQVoiceMessage:model];
    } else {
        [self resetPlayer];
    }
}

- (void)playVoiceModel:(RCMessageModel *)model data:(NSData *)data {
    [self playVoice:model.conversationType targetId:model.targetId messageId:model.messageId
         voiceData:data messageModel:model observer:nil];
}

- (void)playHQVoiceMessage:(RCMessageModel *)model {
    NSString *path = ((RCHQVoiceMessage *)model.content).localPath;
    if (path.length > 0 && ![[NSFileManager defaultManager] fileExistsAtPath:path]) {
        NSRange relativePath = [path rangeOfString:@"Library/Caches/RongCloud"];
        if (relativePath.location != NSNotFound) {
            path = [NSHomeDirectory() stringByAppendingPathComponent:[path substringFromIndex:relativePath.location]];
        }
    }
    if (path.length > 0 && [[NSFileManager defaultManager] fileExistsAtPath:path]) {
        [self playVoiceModel:model data:[NSData dataWithContentsOfFile:path options:NSDataReadingMappedAlways error:NULL]];
        return;
    }
    self.pendingModel = model;
    NSUInteger request = self.playbackRequest;
    [[RCCoreClient sharedCoreClient] getMessage:model.messageId completion:^(RCMessage * _Nullable message) {
        dispatch_main_async_safe(^{
            if (request != self.playbackRequest || self.pendingModel != model || !self.owner) {
                return;
            }
            if (message.messageUId.length == 0 || ![message.content isKindOfClass:RCHQVoiceMessage.class]) {
                self.pendingModel = nil;
                return;
            }
            NSString *localPath = [(RCHQVoiceMessage *)message.content localPath];
            if (localPath.length > 0 && [[NSFileManager defaultManager] fileExistsAtPath:localPath]) {
                ((RCHQVoiceMessage *)model.content).localPath = localPath;
                [self playVoiceModel:model data:[NSData dataWithContentsOfFile:localPath options:NSDataReadingMappedAlways error:NULL]];
            } else {
                [[RCHQVoiceMsgDownloadManager defaultManager] pushVoiceMsgs:@[message] priority:YES];
            }
        });
    }];
}

- (void)hqVoiceDownloadStatusChanged:(NSNotification *)notification {
    RCHQVoiceMsgDownloadInfo *info = notification.object;
    RCMessageModel *model = self.pendingModel;
    if (!self.owner || !model || !info || !info.hqVoiceMsg || model.messageId != info.hqVoiceMsg.messageId ||
        (model.messageUId.length > 0 && ![model.messageUId isEqualToString:info.hqVoiceMsg.messageUId])) {
        return;
    }
    if (info.status == RCHQDownloadStatusFailed) {
        self.pendingModel = nil;
    } else if (info.status == RCHQDownloadStatusSuccess && [model.content isKindOfClass:RCHQVoiceMessage.class]) {
        NSString *path = ((RCHQVoiceMessage *)info.hqVoiceMsg.content).localPath;
        ((RCHQVoiceMessage *)model.content).localPath = path;
        [self playVoiceModel:model data:path.length > 0 ? [NSData dataWithContentsOfFile:path] : nil];
    }
}

- (BOOL)playVoice:(RCConversationType)conversationType
         targetId:(NSString *)targetId
        messageId:(long)messageId
        voiceData:(NSData *)data
         observer:(id<RCVoicePlayerObserver>)observer {
    return [self playVoice:conversationType targetId:targetId messageId:messageId voiceData:data
              messageModel:nil observer:observer];
}

- (BOOL)playVoice:(RCConversationType)conversationType
           targetId:(NSString *)targetId
          messageId:(long)messageId
      voiceData:(NSData *)data
       messageModel:(nullable RCMessageModel *)messageModel
         observer:(id<RCVoicePlayerObserver>)observer {
    if (self.audioPlayer || self.pendingModel) {
        id owner = self.owner;
        [self resetPlayer];
        self.owner = owner;
    }

    self.voicePlayerObserver = observer;
    self.messageId = messageId;
    self.conversationType = conversationType;
    self.targetId = targetId;
    if (data.length == 0) {
        [self resetPlayer];
        return NO;
    }
    BOOL ready = [self startPlayVoice:data messageModel:messageModel];
    if (!ready) {
        [self stopPlayVoice];
    }
    return ready;
}

//停止播放
- (void)audioPlayerDidFinishPlaying:(AVAudioPlayer *)player successfully:(BOOL)flag {
    if (player != self.audioPlayer) {
        return;
    }
    DebugLog(@"%s", __FUNCTION__);

    self.isPlaying = self.audioPlayer.playing;
    [self disableSystemProperties];

    // notify at the end
    if ([self.voicePlayerObserver respondsToSelector:@selector(PlayerDidFinishPlaying:)]) {
        [self.voicePlayerObserver PlayerDidFinishPlaying:flag];
    }

    // set the observer to nil
    self.voicePlayerObserver = nil;
    self.audioPlayer = nil;
    if (!RCKitConfigCenter.message.isExclusiveSoundPlayer) {
        [[AVAudioSession sharedInstance] setActive:NO
                                       withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation
                                             error:nil];
    } else {
        AVAudioSession *audioSession = [AVAudioSession sharedInstance];
        [audioSession setCategory:AVAudioSessionCategoryAmbient error:nil];
        [audioSession setActive:YES error:nil];
    }
    [self sendPlayFinishNotification];
    if (flag) {
        [self sendContinuousPlayNotification];
    }
}

- (void)sendContinuousPlayNotification {
    [[NSNotificationCenter defaultCenter] postNotificationName:kRCContinuousPlayNotification
                                                        object:@(self.messageId)
                                                      userInfo:@{
        @"conversationType" : @(self.conversationType),
        @"targetId" : self.targetId ?: @"",
        @"owner" : self.owner ?: NSNull.null
    }];
}

- (void)sendVoiceWillPlayNotification:(RCMessageModel *)model {
    if (!model) {
        return;
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:kNotificationVoiceWillPlayNotification
                                                        object:@(model.messageId)
                                                      userInfo:@{
                                                          @"conversationType" : @(model.conversationType),
                                                          @"targetId" : model.targetId ?: @"",
                                                          @"owner" : self.owner ?: NSNull.null
                                                      }];
}

- (void)sendPlayStartNotification {
    [[NSNotificationCenter defaultCenter] postNotificationName:kNotificationPlayVoice
                                                        object:@(self.messageId)
                                                      userInfo:@{
                                                          @"conversationType" : @(self.conversationType),
                                                          @"targetId" : self.targetId ?: @"",
                                                          @"owner" : self.owner ?: NSNull.null
                                                      }];
}

- (void)sendPlayFinishNotification {
    [[NSNotificationCenter defaultCenter] postNotificationName:kNotificationStopVoicePlayer
                                                        object:@(self.messageId)
                                                      userInfo:@{
                                                          @"conversationType" : @(self.conversationType),
                                                          @"targetId" : self.targetId ?: @"",
                                                          @"owner" : self.owner ?: NSNull.null
                                                      }];
}
//播放错误
- (void)audioPlayerDecodeErrorDidOccur:(AVAudioPlayer *)player error:(NSError *)error {
    if (player != self.audioPlayer) {
        return;
    }
    DebugLog(@"%s", __FUNCTION__);
    // do something
    self.isPlaying = self.audioPlayer.playing;
    [self disableSystemProperties];

    // notify at the end
    if ([self.voicePlayerObserver respondsToSelector:@selector(audioPlayerDecodeErrorDidOccur:)]) {
        [self.voicePlayerObserver audioPlayerDecodeErrorDidOccur:error];
    }
    self.voicePlayerObserver = nil;
    self.audioPlayer = nil;
    if (!RCKitConfigCenter.message.isExclusiveSoundPlayer) {
        [[AVAudioSession sharedInstance] setActive:NO
                                       withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation
                                             error:nil];
    } else {
        AVAudioSession *audioSession = [AVAudioSession sharedInstance];
        [audioSession setCategory:AVAudioSessionCategoryAmbient error:nil];
        [audioSession setActive:YES error:nil];
    }
    [self sendPlayFinishNotification];
}

- (BOOL)startPlayVoice:(NSData *)data messageModel:(RCMessageModel *)model {
    if (data.length == 0) {
        return NO;
    }
    NSError *error = nil;
    self.audioPlayer = [[AVAudioPlayer alloc] initWithData:data error:&error];
    if (!self.audioPlayer) {
        DebugLog(@"[RongIMKit]: init AudioPlayer %@", error);
        return NO;
    }
    self.audioPlayer.delegate = self;
    self.audioPlayer.volume = 1.0;
    [self enableSystemProperties];
    [self setDefaultAudioSession:_playerCategory];
    BOOL ready = [self.audioPlayer prepareToPlay] && [self.audioPlayer play];
    self.isPlaying = ready;
    if (ready) {
        self.pendingModel = nil;
        [self sendVoiceWillPlayNotification:model];
        [self sendPlayStartNotification];
        [self markVoiceMessageListened:model];
    }
    return ready;
}

- (void)markVoiceMessageListened:(RCMessageModel *)model {
    if (!model || model.messageDirection != MessageDirection_RECEIVE) {
        return;
    }
    if (!model.receivedStatusInfo.isListened) {
        [model.receivedStatusInfo markAsListened];
        [[RCCoreClient sharedCoreClient] setMessageReceivedStatus:model.messageId
                                             receivedStatusInfo:model.receivedStatusInfo
                                                     completion:nil];
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:kNotificationVoiceMessageListened
                                                        object:@(model.messageId)
                                                      userInfo:model.messageUId.length > 0 ? @{ @"messageUId": model.messageUId } : nil];
}

- (void)stopPlayVoice {
    BOOL hadPlayer = self.audioPlayer != nil;
    [self resetPlayer];
    if (!hadPlayer) {
        return;
    }
    if (!RCKitConfigCenter.message.isExclusiveSoundPlayer) {
        [[AVAudioSession sharedInstance] setActive:NO
                                       withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation
                                             error:nil];
    } else {
        AVAudioSession *audioSession = [AVAudioSession sharedInstance];
        [audioSession setCategory:AVAudioSessionCategoryAmbient error:nil];
        [audioSession setActive:YES error:nil];
    }
}

- (void)resetPlayer {
    self.playbackRequest++;
    self.pendingModel = nil;
    BOOL wasPlaying = self.isPlaying;
    self.isPlaying = NO;
    if (self.audioPlayer) {
        self.audioPlayer.delegate = nil;
        [self.audioPlayer stop];
        self.audioPlayer = nil;
        [self disableSystemProperties];
    }
    if (wasPlaying) {
        [self sendPlayFinishNotification];
    }
    self.owner = nil;
    self.voicePlayerObserver = nil;
}

- (void)enableSystemProperties {
    [[UIDevice currentDevice]
        setProximityMonitoringEnabled:YES]; //建议在播放之前设置yes，播放结束设置NO，这个功能是开启红外感应
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:UIDeviceProximityStateDidChangeNotification
                                                  object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(sensorStateChange:)
                                                 name:UIDeviceProximityStateDidChangeNotification
                                               object:nil];
    [[UIApplication sharedApplication] setIdleTimerDisabled:YES];
}
- (void)disableSystemProperties {
    dispatch_time_t time = dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC));
    dispatch_after(time, dispatch_get_main_queue(), ^(void) {
        if (!self.isPlaying) {
            self.playerCategory = AVAudioSessionCategoryPlayback;
            [[UIDevice currentDevice] setProximityMonitoringEnabled:NO];
            [[NSNotificationCenter defaultCenter] removeObserver:self
                                                            name:UIDeviceProximityStateDidChangeNotification
                                                          object:nil];
        }
    });
    [[UIApplication sharedApplication] setIdleTimerDisabled:NO];
}

@end
