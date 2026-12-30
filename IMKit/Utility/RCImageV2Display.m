#import "RCImageV2Display.h"
#import "RCMessageModel.h"
#import <ImageIO/ImageIO.h>
#import <RongIMLibCore/RCWebPImageCoder.h>

static const CGFloat RCImageV2DisplayMaxPixelSize = 2048;

@interface RCImageV2Display ()
+ (nullable UIImage *)imageWithImageIOAtPath:(NSString *)path;
+ (nullable UIImage *)resizedImageIfNeeded:(UIImage *)image;
+ (nullable UIImage *)webPImageAtPath:(NSString *)path;
@end

@implementation RCImageV2Display

+ (RCMessage *)messageForModel:(RCMessageModel *)model {
    if (model.messageId > 0) {
        return [[RCCoreClient sharedCoreClient] getMessage:model.messageId];
    }
    RCMessage *message = [[RCMessage alloc] init];
    message.messageId = model.messageId;
    message.messageUId = model.messageUId;
    message.conversationType = model.conversationType;
    message.targetId = model.targetId;
    message.content = model.content;
    return message;
}

+ (UIImage *)imageWithImageIOAtPath:(NSString *)path {
    CGImageSourceRef source =
        CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], NULL);
    if (!source) {
        return nil;
    }
    NSDictionary *options = @{
        (NSString *)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
        (NSString *)kCGImageSourceCreateThumbnailWithTransform: @YES,
        (NSString *)kCGImageSourceThumbnailMaxPixelSize: @(RCImageV2DisplayMaxPixelSize)
    };
    CGImageRef thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
    CFRelease(source);
    if (!thumbnail) {
        return nil;
    }
    UIImage *image = [UIImage imageWithCGImage:thumbnail];
    CGImageRelease(thumbnail);
    return image;
}

+ (UIImage *)resizedImageIfNeeded:(UIImage *)image {
    if (!image) {
        return nil;
    }
    CGFloat scale = MIN(1, RCImageV2DisplayMaxPixelSize / MAX(image.size.width, image.size.height));
    if (scale >= 1) {
        return image;
    }
    CGSize size = CGSizeMake(MAX(1, floor(image.size.width * scale)),
                             MAX(1, floor(image.size.height * scale)));
    UIGraphicsBeginImageContextWithOptions(size, NO, 1);
    [image drawInRect:(CGRect){CGPointZero, size}];
    UIImage *resized = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return resized;
}

+ (UIImage *)webPImageAtPath:(NSString *)path {
    UIImage *decoded = nil;
    if (@available(iOS 14.0, *)) {
        decoded = [self imageWithImageIOAtPath:path];
    }
    if (!decoded) {
        decoded = [RCWebPImageCoder decodeLocalPath:path error:nil];
        decoded = [self resizedImageIfNeeded:decoded];
    }
    return decoded;
}

+ (RCImageInfo *)imageOfType:(RCImageType)type content:(RCImageV2Message *)content {
    for (RCImageInfo *image in content.images) {
        if (image.type == type) {
            return image;
        }
    }
    return nil;
}
+ (BOOL)hasLocal:(RCImageInfo *)image {
    return image.localPath.length &&
        [[[NSFileManager defaultManager] attributesOfItemAtPath:image.localPath error:nil] fileSize] > 0;
}
+ (UIImage *)localImage:(RCImageInfo *)image {
    if (![self hasLocal:image]) {
        return nil;
    }
    static NSCache<NSString *, UIImage *> *cache;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        cache = [[NSCache alloc] init];
        cache.totalCostLimit = 8 * 1024 * 1024;
    });
    NSString *path = image.localPath;
    UIImage *cached = [cache objectForKey:path];
    if (cached) {
        return cached;
    }
    UIImage *imageValue = nil;
    if ([image.format isEqualToString:RCImageFormatWebP]) {
        imageValue = [self webPImageAtPath:path];
    } else {
        imageValue = [self imageWithImageIOAtPath:path];
    }
    if (imageValue.CGImage) {
        [cache setObject:imageValue forKey:path
                    cost:CGImageGetBytesPerRow(imageValue.CGImage) * CGImageGetHeight(imageValue.CGImage)];
    }
    return imageValue;
}
+ (UIImage *)placeholderForContent:(RCImageV2Message *)content {
    RCImageInfo *image = [self imageOfType:RCImageTypeSmall content:content];
    CGFloat width = MAX(1, image.width), height = MAX(1, image.height);
    CGFloat scale = MIN(1, 240 / MAX(width, height));
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(MAX(1, width * scale), MAX(1, height * scale)), YES, 1);
    [[UIColor colorWithWhite:0.9 alpha:1] setFill];
    UIRectFill(CGRectMake(0, 0, width * scale, height * scale));
    UIImage *result = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return result;
}
@end
