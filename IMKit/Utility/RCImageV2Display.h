#import <RongIMLibCore/RongIMLibCore.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
@class RCMessageModel;
@interface RCImageV2Display : NSObject
+ (nullable RCMessage *)messageForModel:(RCMessageModel *)model;
+ (nullable RCImageInfo *)imageOfType:(RCImageType)type content:(RCImageV2Message *)content;
+ (nullable UIImage *)localImage:(nullable RCImageInfo *)image;
+ (UIImage *)placeholderForContent:(RCImageV2Message *)content;
@end
NS_ASSUME_NONNULL_END
