//
//  RCConversationVCUtil+internal.h
//  RongIMKit
//
//  Created by Codex.
//

#ifndef RCConversationVCUtil_internal_h
#define RCConversationVCUtil_internal_h

@class RCConversationViewController;

@interface RCConversationVCUtil ()
@property (nonatomic, weak) RCConversationViewController *chatVC;
- (void)syncReadStatusAfterThreadReturn;
@end

#endif /* RCConversationVCUtil_internal_h */
