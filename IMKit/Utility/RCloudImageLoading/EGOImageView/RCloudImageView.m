//
//  EGOImageView.m
//  EGOImageLoading
//
//  Created by Shaun Harrison on 9/15/09.
//  Copyright (c) 2009-2010 enormego
//
//  Permission is hereby granted, free of charge, to any person obtaining a copy
//  of this software and associated documentation files (the "Software"), to deal
//  in the Software without restriction, including without limitation the rights
//  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
//  copies of the Software, and to permit persons to whom the Software is
//  furnished to do so, subject to the following conditions:
//
//  The above copyright notice and this permission notice shall be included in
//  all copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
//  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
//  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
//  THE SOFTWARE.
//

#import "RCloudImageView.h"
#import <RongIMLibCore/RongIMLibCore.h>
#import "RCloudImageLoader.h"

@interface RCloudImageView ()
@property (nonatomic, assign) NSUInteger imageRequestID;
@end

@implementation RCloudImageView
@synthesize imageURL, placeholderImage, delegate;

- (instancetype)initWithPlaceholderImage:(UIImage *)anImage {
    return [self initWithPlaceholderImage:anImage delegate:nil];
}

- (instancetype)initWithPlaceholderImage:(UIImage *)anImage delegate:(id<RCloudImageViewDelegate>)aDelegate {
    if ((self = [super initWithImage:anImage])) {
        self.placeholderImage = anImage;
        self.delegate = aDelegate;
    }

    return self;
}
- (void)setPlaceholderImage:(UIImage *)__placeholderImage {
    if (placeholderImage) {
        placeholderImage = nil;
    }
    placeholderImage = __placeholderImage;

    self.image = placeholderImage;
}
- (void)setImageURL:(NSURL *)aURL {
    //    self.contentMode = UIViewContentModeScaleAspectFill;
    self.imageRequestID++;
    if (imageURL) {
        [[RCloudImageLoader sharedImageLoader] removeObserver:self forURL:imageURL];
        imageURL = nil;
    }

    if (!aURL) {
        self.image = self.placeholderImage;
        return;
    } else {
        imageURL = aURL;
    }
    [self p_downloadImage];
}

- (void)p_downloadImage {
    NSURL *requestURL = self.imageURL;
    NSUInteger requestID = self.imageRequestID;
    if (!requestURL.scheme || requestURL.isFileURL) {
        NSString *path = [RCUtilities getCorrectedFilePath:requestURL.absoluteString];
        [self displayImage:nil sourceData:nil sourcePath:path requestURL:requestURL requestID:requestID];
        return;
    }
    [[RCloudImageLoader sharedImageLoader] removeObserver:self];
    UIImage *image = [[RCloudImageLoader sharedImageLoader] imageForURL:requestURL shouldLoadWithObserver:self];
    if (image) {
        NSString *path = [[RCloudImageLoader sharedImageLoader] cachePathForURL:requestURL];
        [self displayImage:image sourceData:nil sourcePath:path requestURL:requestURL requestID:requestID];
    } else {
        self.image = self.placeholderImage;
    }
}

- (void)displayImage:(UIImage *)image sourceData:(NSData *)data sourcePath:(NSString *)path
         requestURL:(NSURL *)URL requestID:(NSUInteger)requestID {
    [[RCloudImageLoader sharedImageLoader] loadDisplayImage:image sourceData:data sourcePath:path completion:^(UIImage *result) {
        if (![self p_isCurrentImageRequest:requestID URL:URL]) return;
        self.image = result ?: self.placeholderImage;
        if (result && [self.delegate respondsToSelector:@selector(imageViewLoadedImage:)]) {
            [self.delegate imageViewLoadedImage:self];
        }
        [self setNeedsDisplay];
    }];
}

- (NSData *)originalImageData {
    NSData *imageData = [[RCloudImageLoader sharedImageLoader] getImageDataForURL:imageURL];
    if (!imageData) {
        imageData = UIImageJPEGRepresentation(self.placeholderImage, 1.0);
    }
    return imageData;
}

#pragma mark -
#pragma mark Image loading

- (void)cancelImageLoad {
    self.imageRequestID++;
    [[RCloudImageLoader sharedImageLoader] cancelLoadForURL:self.imageURL];
    [[RCloudImageLoader sharedImageLoader] removeObserver:self forURL:self.imageURL];
}

- (void)imageLoaderDidLoad:(NSNotification *)notification {
    NSURL *notifyURL = [notification userInfo][@"imageURL"];
    if (![notifyURL isKindOfClass:[NSURL class]]) return;
    if (![self.imageURL isEqual:notifyURL]) return;
    UIImage *anImage = [notification userInfo][@"image"];
    if (!anImage || ![anImage isKindOfClass:[UIImage class]]) return;
    NSData *data = [notification userInfo][@"originalImageData"];
    NSString *path = data ? nil : [[RCloudImageLoader sharedImageLoader] cachePathForURL:notifyURL];
    [self displayImage:anImage sourceData:data sourcePath:path requestURL:notifyURL requestID:self.imageRequestID];
}

- (BOOL)p_isCurrentImageRequest:(NSUInteger)requestID URL:(NSURL *)requestURL {
    return self.imageRequestID == requestID && [self.imageURL isEqual:requestURL];
}

- (void)imageLoaderDidFailToLoad:(NSNotification *)notification {
    if (![[notification userInfo][@"imageURL"] isEqual:self.imageURL])
        return;

    if ([self.delegate respondsToSelector:@selector(imageViewFailedToLoadImage:error:)]) {
        [self.delegate imageViewFailedToLoadImage:self error:[notification userInfo][@"error"]];
    }
}

#pragma mark -
- (void)dealloc {
    [[RCloudImageLoader sharedImageLoader] removeObserver:self];
    delegate = nil;
#if !__has_feature(objc_arc)
    [imageURL release];
    imageURL = nil;
    [placeholderImage release];
    placeholderImage = nil;
    [super dealloc];
#else
    imageURL = nil;
    placeholderImage = nil;
#endif
}

@end
