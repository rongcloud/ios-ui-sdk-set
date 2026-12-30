//
//  RCVoicePlayer+Internal.h
//  RongIMKit
//

#ifndef RCVoicePlayer_Internal_h
#define RCVoicePlayer_Internal_h

#import "RCVoicePlayer.h"

@interface RCVoicePlayer (VoicePlaybackInternal)

- (void)playAudio:(RCMessageModel *)model owner:(id)owner;

@end

static inline BOOL RCVoiceListenedNotificationMatchesMessage(NSNotification *notification,
                                                             long messageId,
                                                             NSString *messageUId) {
    NSString *notifiedUId = notification.userInfo[@"messageUId"];
    if (notifiedUId.length > 0 && messageUId.length > 0) {
        return [notifiedUId isEqualToString:messageUId];
    }
    return messageId > 0 && [notification.object longValue] == messageId;
}

#endif
