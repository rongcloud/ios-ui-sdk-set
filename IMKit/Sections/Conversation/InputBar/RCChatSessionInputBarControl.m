//
//  RCChatSessionInputBarControl.m
//  RongExtensionKit
//
//  Created by xugang on 15/2/12.
//  Copyright (c) 2015年 RongCloud. All rights reserved.
//

#import "RCChatSessionInputBarControl.h"
#import "RCAlumListTableViewController.h"
#import "RCAssetHelper.h"
#import "RCKitCommonDefine.h"
#import "RCExtensionService.h"
#import "RCFileSelectorViewController.h"
#import "RCMentionedStringRangeInfo.h"
#import "RCUserListViewController.h"
#import <CoreText/CoreText.h>
#import "RCCommonPhrasesListView.h"
#import "RCVoiceRecordControl.h"
#import "RCAlertView.h"
#import "RCKitConfig.h"
#import "RCActionSheetView.h"
#import "RCInputContainerView+internal.h"
#import "RCSightViewController+imkit.h"
#import "RCLocationPickerViewController+imkit.h"
#import "RCConversationContainerViewController.h"
#import <CoreLocation/CoreLocation.h>
#import <objc/runtime.h>
#import "RCSemanticContext.h"
#import "RCBaseButton.h"
#import "RCMenuController.h"
#import "RCInputKeyboardManager.h"
#import "RCThreadMessageManager.h"
//单个cell的高度是70（RCPlaginBoardCellSize）*2 + 上下padding的高度14*2 ＋
//上下两个图标之间的padding
#define Height_EmojBoardView 223.5f
#define Height_PluginBoardView 223.5f
#define Height_CommonPhrasesView 223.5f
#define RC_CommonPhrasesView_Height 38

// 标准系统状态栏高度
#define SYS_STATUSBAR_HEIGHT 20
// 热门栏高度
#define HOTSPOT_STATUSBAR_HEIGHT 20
#define APP_STATUSBAR_HEIGHT (CGRectGetHeight([UIApplication sharedApplication].statusBarFrame))
// 根据APP_STATUSBAR_HEIGHT判断是不是存在热门栏
#define IS_HOTSPOT_CONNECTED (APP_STATUSBAR_HEIGHT == (SYS_STATUSBAR_HEIGHT + HOTSPOT_STATUSBAR_HEIGHT) ? YES : NO)

#define SwitchButtonWidth 44

NSString *const RCKitKeyboardWillShowNotification = @"RCKitKeyboardWillShowNotification";

static NSInteger const RCKitDefaultMessageInputLimit = 5000;
static NSInteger const RCKitConfiguredMessageInputLimit = 1500;

static NSInteger RCKitMessageInputLimit(void) {
    return [[RCCoreClient sharedCoreClient] getAppSettings].message_size_limit > 0 ? RCKitConfiguredMessageInputLimit
                                                                                   : RCKitDefaultMessageInputLimit;
}

static BOOL RCKitCanApplyTextChange(UITextView *textView, NSRange range, NSString *replacementText) {
    NSString *currentText = textView.text ?: @"";
    if (range.location > currentText.length || range.length > currentText.length - range.location) {
        return NO;
    }
    NSString *updatedText = [currentText stringByReplacingCharactersInRange:range withString:replacementText ?: @""];
    return updatedText.length <= RCKitMessageInputLimit();
}

@protocol RCInputLocationSelectionReceiver <NSObject>
- (void)locationPicker:(id)picker didSelectLocation:(CLLocationCoordinate2D)location
          locationName:(NSString *)locationName mapScreenShot:(UIImage *)mapScreenShot;
@end

@interface RCInputLocationSelectionDelegate : NSObject
@property (nonatomic, weak) id<RCInputLocationSelectionReceiver> receiver;
@end

@implementation RCInputLocationSelectionDelegate
- (void)locationPickerDidDismiss:(id)picker withSelectedLocation:(CLLocationCoordinate2D)location
                   locationName:(NSString *)locationName mapScreenShot:(UIImage *)mapScreenShot {
    [self.receiver locationPicker:picker didSelectLocation:location locationName:locationName mapScreenShot:mapScreenShot];
}

// 兼容尚未提供关闭完成回调的 LocationKit。
- (void)locationPicker:(id)picker didSelectLocation:(CLLocationCoordinate2D)location
          locationName:(NSString *)locationName mapScreenShot:(UIImage *)mapScreenShot {
    [self.receiver locationPicker:picker didSelectLocation:location locationName:locationName mapScreenShot:mapScreenShot];
}
@end

@interface RCChatSessionInputBarControl () <RCEmojiViewDelegate, RCPluginBoardViewDelegate, UINavigationControllerDelegate,
    UIImagePickerControllerDelegate, RCAlbumListViewControllerDelegate,
    RCFileSelectorViewControllerDelegate, RCSelectingUserDataSource,
    RCCommonPhrasesListViewDelegate, RCVoiceRecordControlDelegate, RCInputContainerViewDelegate,
    RCMenuContainerViewDelegate>

@property (nonatomic) CGRect keyboardFrame;
@property (nonatomic, strong) RCInputLocationSelectionDelegate *locationSelectionDelegate;

@property (nonatomic) BOOL isContainViewAppeared;

@property (nonatomic) int isNew;

@property (nonatomic, strong) RCVoiceRecordControl *voiceRecordControl;

@property (nonatomic, assign, readonly) CGFloat inputBarHeight;

@property (nonatomic, strong) NSMutableArray *mentionedRangeInfoList;

@property (nonatomic, strong) NSMutableDictionary *pluginTapBlockDic;

@property (nonatomic, assign) RCChatSessionInputBarControlType currentControlType;

@property (nonatomic, assign) RCChatSessionInputBarControlStyle currentControlStyle;

@property (nonatomic, strong) NSArray *commonPhrasesSource;

@property (nonatomic, strong) UIView *commonPhrasesView;

@property (nonatomic, strong) RCBaseButton *commonPhrasesButton;

@property (nonatomic, strong) RCCommonPhrasesListView *commonPhrasesListView;

@property (nonatomic, strong) UIView *safeAreaView;

@property (nonatomic, strong) CALayer *topLineLayer;

@end

@implementation RCChatSessionInputBarControl
#pragma mark - Life Cycle
- (instancetype)initWithFrame:(CGRect)frame
            withContainerView:(UIView *)containerView
                  controlType:(RCChatSessionInputBarControlType)controlType
                 controlStyle:(RCChatSessionInputBarControlStyle)controlStyle
             defaultInputType:(RCChatSessionInputBarInputType)defaultInputType {
    self = [super initWithFrame:frame];
    if (self) {
        _containerView = containerView;
        [self rcinit];
        [self setInputBarType:controlType style:controlStyle];
        [self setDefaultInputType:defaultInputType];
    }
    return self;
}

- (void)rcinit {
    self.backgroundColor = RCDynamicColor(@"clear_color", @"0xF5F6F9", @"0x1c1c1c");
    self.keyboardFrame = CGRectZero;
    self.isNew = 0;
    [self addBottomAreaView];
    [self.layer addSublayer:self.topLineLayer];
}

#pragma mark - Super Methods
- (void)setFrame:(CGRect)frame{
    [super setFrame:frame];
    if (!self.isContainViewAppeared) {
        return;
    }
    if ([self.delegate respondsToSelector:@selector(chatInputBar:shouldChangeFrame:)]) {
        [self.delegate chatInputBar:self shouldChangeFrame:frame];
    }
}

- (BOOL)canBecomeFirstResponder {
    return YES;
}

- (BOOL)canPerformAction:(SEL)action withSender:(id)sender {
    if (action == @selector(onSubMenuPushed:)) {
        return YES;
    }
    return NO; //隐藏系统默认的菜单项
}

- (NSInteger)currentCommonPhrasesViewHeight{
    NSInteger height = 0;
    if (self.commonPhrasesSource.count > 0 && (self.conversationType == ConversationType_PRIVATE || self.conversationType == ConversationType_GROUP)) {
        height = RC_CommonPhrasesView_Height;
    }
    return height;
}
#pragma mark - Public Methods
- (void)setInputBarType:(RCChatSessionInputBarControlType)type style:(RCChatSessionInputBarControlStyle)style {
    self.currentControlType = type;
    self.currentControlStyle = style;
    [self resetInputBar];
    if (self.commonPhrasesSource.count > 0 && (self.conversationType == ConversationType_PRIVATE || self.conversationType == ConversationType_GROUP)) {
        [self addSubview:self.commonPhrasesView];
    }

    if (RCChatSessionInputBarControlDefaultType == type) {
        [self addSubview:self.inputContainerView];
    } else if (type == RCChatSessionInputBarControlPubType) {
        self.inputContainerView.hidden = YES;
        self.menuContainerView.hidden = NO;
        [self addSubview:self.inputContainerView];
        [self addSubview:self.menuContainerView];
        [self addSubview:self.pubSwitchButton];
    } else if (type == RCChatSessionInputBarControlCSRobotType) {
        self.inputContainerView.hidden = NO;
        [self addSubview:self.inputContainerView];
        [self addSubview:self.robotSwitchButton];
    } else if (type == RCChatSessionInputBarControlNoAvailableType) {
        [self addSubview:_inputContainerView];
        [self.inputTextView setEditable:NO];
        [self.emojiButton setEnabled:NO];
    }
    [self updateSubviewsLayout];
    [self setDraft:self.inputTextView.text];
}

- (void)addMentionedUser:(RCUserInfo *)userInfo {
    [self insertMentionedUser:userInfo symbolRequset:YES];
}

- (void)pluginBoardView:(RCPluginBoardView *)pluginBoardView clickedItemWithTag:(NSInteger)tag {
    if ([self.delegate respondsToSelector:@selector(pluginBoardView:clickedItemWithTag:)]) {
        [self.delegate pluginBoardView:pluginBoardView clickedItemWithTag:tag];
    }
}

// 打开相册
- (void)openSystemAlbum {
    RCAlumListTableViewController *albumListVC = [[RCAlumListTableViewController alloc] init];
    albumListVC.delegate = self;
    RCBaseNavigationController *rootVC = [[RCBaseNavigationController alloc] initWithRootViewController:albumListVC];
    [self.delegate presentViewController:rootVC functionTag:PLUGIN_BOARD_ITEM_ALBUM_TAG];
}

// 打开相机
- (void)openSystemCamera {
    if ([AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo] == AVAuthorizationStatusNotDetermined) {
        [self requestCameraAccess:^(BOOL granted) {
            if (granted) {
                [self startCamera];
            } else {
                [self checkAndAlertCameraAccessRight];
            }
        }];
    } else {
        if ([self checkAndAlertCameraAccessRight]) {
            [self startCamera];
        }
    }
}

- (void)requestCameraAccess:(void (^)(BOOL granted))handler {
    [AVCaptureDevice requestAccessForMediaType:AVMediaTypeVideo
                             completionHandler:^(BOOL granted) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (granted) {
                handler(YES);
            } else {
                handler(NO);
            }
        });
    }];
}

- (void)startCamera {
    Class sightType = NSClassFromString(@"RCSightViewController");
    if (sightType) {
        if ([RCKitUtility isAudioHolding] ||
            [RCKitUtility isCameraHolding]) {
            NSString *alertMessage =
            [RCKitUtility isCameraHolding]
            ? RCLocalizedString(@"VoIPVideoCallExistedWarning")
            : RCLocalizedString(@"VoIPAudioCallExistedWarning");
            [RCAlertView showAlertController:alertMessage message:nil hiddenAfterDelay:1 inViewController:nil];
            return;
        }
        RCSightViewController *svc = [[sightType alloc] init];
        svc.delegate = self;
        [self.delegate presentViewController:svc functionTag:PLUGIN_BOARD_ITEM_CAMERA_TAG];
    } else {
        UIImagePickerController *picker = [[UIImagePickerController alloc] init];
        picker.delegate = self;
#if TARGET_IPHONE_SIMULATOR
        picker.sourceType = UIImagePickerControllerSourceTypePhotoLibrary;
#else
        picker.sourceType = UIImagePickerControllerSourceTypeCamera;
#endif
        [self.delegate presentViewController:picker functionTag:PLUGIN_BOARD_ITEM_CAMERA_TAG];
    }
}

//打开地理位置拾取器
- (void)openLocationPicker {
    Class locationPickType = NSClassFromString(@"RCLocationPickerViewController");
    if (locationPickType) {
        RCLocationPickerViewController *picker = [[locationPickType alloc] init];
        picker.conversationType = self.conversationType;
        picker.targetId = self.targetId;
        SEL locationPickerSelector = NSSelectorFromString(@"locationPicker:didSelectLocation:locationName:mapScreenShot:");
        if ([self.delegate respondsToSelector:locationPickerSelector] &&
            [picker respondsToSelector:@selector(setDelegate:)]) {
            id selectionDelegate = self.delegate;
            Class conversationClass = NSClassFromString(@"RCConversationViewController");
            SEL dismissedSelector = NSSelectorFromString(@"locationPickerDidDismiss:withSelectedLocation:locationName:mapScreenShot:");
            // 仅为容器中的默认实现接入新回调，客户重写的旧回调仍保持关闭前执行。
            if ([selectionDelegate isKindOfClass:conversationClass] &&
                [RCConversationContainerViewController containerForViewController:selectionDelegate] &&
                ![selectionDelegate respondsToSelector:dismissedSelector] &&
                class_getMethodImplementation([selectionDelegate class], locationPickerSelector) ==
                    class_getMethodImplementation(conversationClass, locationPickerSelector)) {
                RCInputLocationSelectionDelegate *adapter = [RCInputLocationSelectionDelegate new];
                adapter.receiver = selectionDelegate;
                self.locationSelectionDelegate = adapter;
                selectionDelegate = adapter;
            }
            [(id)picker setDelegate:selectionDelegate];
        } else if ([self.delegate respondsToSelector:NSSelectorFromString(@"locationPickerDidDismiss:withSelectedLocation:locationName:mapScreenShot:")] &&
                   [picker respondsToSelector:@selector(setDelegate:)]) {
            [(id)picker setDelegate:(id)self.delegate];
        }
        RCBaseNavigationController *rootVC = [[RCBaseNavigationController alloc] initWithRootViewController:picker];
        [self.delegate presentViewController:rootVC functionTag:PLUGIN_BOARD_ITEM_LOCATION_TAG];
    }
}

//进入选择文件页面
- (void)openFileSelector {
    RCFileSelectorViewController *picker =
        [[RCFileSelectorViewController alloc] initWithRootPath:[RCCoreClient sharedCoreClient].fileStoragePath];
    picker.delegate = self;
    RCBaseNavigationController *rootVC = [[RCBaseNavigationController alloc] initWithRootViewController:picker];
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.delegate presentViewController:rootVC functionTag:PLUGIN_BOARD_ITEM_FILE_TAG];
    });
}

- (void)openDynamicFunction:(NSInteger)functionTag {
    if (self.pluginTapBlockDic[@(functionTag)]) {
        RCConversationPluginItemTapBlock tapBlock = self.pluginTapBlockDic[@(functionTag)];
        tapBlock(self);
    }
}

- (BOOL)setCommonPhrasesList:(NSArray<NSString *> *)commonPhrasesList {
    if (commonPhrasesList.count <= 0) {
        return NO;
    }
    for (NSString *commonPhrasesStr in commonPhrasesList) {
        if (commonPhrasesStr.length <= 0) {
            RCLogI(@"Common Phrases list Each content can be configured with up to 30 words");
            return NO;
        }
    }
    if (self.conversationType == ConversationType_PRIVATE || self.conversationType == ConversationType_GROUP) {
        self.commonPhrasesSource = commonPhrasesList;
        self.commonPhrasesListView.dataSource = commonPhrasesList;
        [self.commonPhrasesListView reloadCommonPhrasesList];
        CGRect currentFrame = self.frame;
        if (currentFrame.size.height != (RC_CommonPhrasesView_Height + RC_ChatSessionInputBar_Height)) {
            currentFrame.origin.y -= RC_CommonPhrasesView_Height;
        }
        self.frame = CGRectMake(currentFrame.origin.x,
                                currentFrame.origin.y,
                                currentFrame.size.width
                                ,RC_CommonPhrasesView_Height + RC_ChatSessionInputBar_Height);
        KBottomBarStatus status = self.inputContainerView.currentBottomBarStatus;
        [self resetInputContainerView];
        [self layoutBottomBarWithStatus: status];
        return YES;
    } else {
        RCLogI(@"Common Phrases list conversationType must be ConversationType_PRIVATE or ConversationType_GROUP");
    }
    return NO;
}

- (void)containerViewWillAppear {
    self.isContainViewAppeared = YES;
    [self rcInputBar_registerForNotifications];
    if (_isNew == 0) {
        [self animationLayoutBottomBarWithStatus:KBottomBarDefaultStatus animated:NO];
    }
}

- (void)containerViewDidAppear {
    if (self.inputTextView.text && self.inputTextView.text.length > 0 &&
        (self.currentBottomBarStatus == KBottomBarKeyboardStatus ||
         (self.currentBottomBarStatus == KBottomBarDefaultStatus && _isNew == 0) ||
         self.currentBottomBarStatus == KBottomBarDestructStatus)) {
        [self changeTextViewHeight:self.inputTextView.text];
    }
    if (self.currentBottomBarStatus == KBottomBarKeyboardStatus) {
        [self animationLayoutBottomBarWithStatus:KBottomBarKeyboardStatus animated:NO];
    }
    _isNew = 1;
}

- (void)containerViewWillDisappear {
    self.isContainViewAppeared = NO;
    [self rcInputBar_unregisterForNotifications];
}

- (void)containerViewSizeChangedNoAnnimation {
    [self updateSubviewsLayout];
    [self animationLayoutBottomBarWithStatus:self.currentBottomBarStatus animated:NO];
}

- (void)containerViewSizeChanged {
    [self animationLayoutBottomBarWithStatus:self.currentBottomBarStatus animated:YES];
}

- (void)updateStatus:(KBottomBarStatus)inputBarStatus animated:(BOOL)animated {
    [self animationLayoutBottomBarWithStatus:inputBarStatus animated:animated];
}

- (void)resetToDefaultStatus {
    [self dismissPublicServiceMenuPopupView];
    if (self.currentBottomBarStatus != KBottomBarDefaultStatus) {
        [self animationLayoutBottomBarWithStatus:KBottomBarDefaultStatus animated:YES];
    }
}

- (void)setDefaultInputType:(RCChatSessionInputBarInputType)defaultInputType {
    if (defaultInputType == RCChatSessionInputBarInputVoice) {
        [self animationLayoutBottomBarWithStatus:KBottomBarRecordStatus animated:YES];
    } else if (defaultInputType == RCChatSessionInputBarInputExtention) {
        [self animationLayoutBottomBarWithStatus:KBottomBarPluginStatus animated:YES];
    } else if (defaultInputType == RCChatSessionInputBarInputDestructMode) {
        [self resetToDefaultStatus];
        [self animationLayoutBottomBarWithStatus:KBottomBarDestructStatus animated:YES];
    }
}

- (void)cancelVoiceRecord {
    [self.voiceRecordControl onCancelRecordEvent];
}

- (void)endVoiceRecord {
    [self.voiceRecordControl onEndRecordEvent];
}

- (void)endVoiceTransfer {
    if ([self.delegate respondsToSelector:@selector(inputTextViewDidChangeOnEndVoiceTransfer:)]) {
        [self.delegate inputTextViewDidChangeOnEndVoiceTransfer:self.inputTextView];
    }
}

- (void)clearInputData {
    self.inputTextView.text = @"";
    [self.mentionedRangeInfoList removeAllObjects];
}

#pragma mark - RCVoiceRecordControlDelegate
- (UIView *)presentationViewForVoiceRecordControl:(RCVoiceRecordControl *)voiceRecordControl {
    for (UIResponder *responder = self.nextResponder; responder; responder = responder.nextResponder) {
        if ([responder isKindOfClass:UIViewController.class]) {
            return ((UIViewController *)responder).view;
        }
    }
    return self.superview;
}

- (BOOL)recordWillBegin{
    if ([self.delegate respondsToSelector:@selector(recordWillBegin)]) {
        RCLogF(@"recordWillBegin:==============> %d", [self.delegate recordWillBegin]);
        return [self.delegate recordWillBegin];
    }
    return YES;
}

- (void)voiceRecordControlDidBegin:(RCVoiceRecordControl *)voiceRecordControl {
    if ([self.delegate respondsToSelector:@selector(recordDidBegin)]) {
        [self.delegate recordDidBegin];
    }
}

- (void)voiceRecordControlDidCancel:(RCVoiceRecordControl *)voiceRecordControl {
    if ([self.delegate respondsToSelector:@selector(recordDidCancel)]) {
        [self.delegate recordDidCancel];
    }
}

- (void)voiceRecordControl:(RCVoiceRecordControl *)voiceRecordControl
                    didEnd:(NSData *)recordData
                  duration:(long)duration
                     error:(NSError *)error {
    if ([self.delegate respondsToSelector:@selector(recordDidEnd:duration:error:)]) {
        [self.delegate recordDidEnd:recordData duration:duration error:nil];
    }
}

#pragma mark - RCInputContainerViewDelegate
- (void)inputContainerViewSwitchButtonClicked:(RCInputContainerView *)inputContainerView {
    if (self.currentBottomBarStatus == KBottomBarRecordStatus) {
        [self animationLayoutBottomBarWithStatus:KBottomBarKeyboardStatus animated:YES];
    } else {
        [self animationLayoutBottomBarWithStatus:KBottomBarRecordStatus animated:YES];
    }
}

- (void)inputContainerViewEmojiButtonClicked:(RCInputContainerView *)inputContainerView {
    if (self.destructMessageMode) {
        [self openDestructAlbum];
        return;
    }
    if (self.currentBottomBarStatus == KBottomBarEmojiStatus) {
        [self animationLayoutBottomBarWithStatus:KBottomBarKeyboardStatus animated:YES];
    } else {
        [self animationLayoutBottomBarWithStatus:KBottomBarEmojiStatus animated:YES];
    }
    [self enableEmojiBoardViewSendButton];
}

- (void)inputContainerViewAdditionalButtonClicked:(RCInputContainerView *)inputContainerView {
    if (self.destructMessageMode) {
        [self animationLayoutBottomBarWithStatus:KBottomBarDefaultStatus animated:YES];
        return;
    }
    if (self.currentBottomBarStatus == KBottomBarPluginStatus) {
        [self animationLayoutBottomBarWithStatus:KBottomBarKeyboardStatus animated:YES];
    } else {
        [self animationLayoutBottomBarWithStatus:KBottomBarPluginStatus animated:YES];
    }
}

- (void)inputContainerView:(RCInputContainerView *)inputContainerView forControlEvents:(UIControlEvents)controlEvents {
    [self didTouchRecordButtonEvent:controlEvents];
}

- (void)inputContainerView:(RCInputContainerView *)inputContainerView didChangeFrame:(CGRect)frame {
    CGRect vRect = self.frame;
    if ((self.conversationType == ConversationType_PRIVATE || self.conversationType == ConversationType_GROUP) && self.commonPhrasesSource.count > 0) {
        vRect.size.height = frame.size.height + RC_CommonPhrasesView_Height;
    } else {
        vRect.size.height = frame.size.height;
    }
    vRect.origin.y += self.frame.size.height - vRect.size.height;
    self.frame = vRect;
}

- (BOOL)inputTextView:(UITextView *)inputTextView shouldChangeTextInRange:(NSRange)range replacementText:(NSString *)text{
    if ([self.delegate respondsToSelector:@selector(inputTextView:shouldChangeTextInRange:replacementText:)]) {
        [self.delegate inputTextView:inputTextView shouldChangeTextInRange:range replacementText:text];
    }

    if ([text isEqualToString:@"\n"]) {
        if ([self.delegate respondsToSelector:@selector(inputTextViewDidTouchSendKey:)]) {
            NSString *formatString =
                [inputTextView.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            if (formatString.length > 0) {
                [self.delegate inputTextViewDidTouchSendKey:inputTextView];
                [self.mentionedRangeInfoList removeAllObjects];
            }
        }
        DebugLog(@"Enter key call inputTextViewDidChange");
        return NO;
    }

    if (!RCKitCanApplyTextChange(inputTextView, range, text)) {
        return NO;
    }

    BOOL shouldUseDefaultChangeText = [self willUpdateInputTextMetionedInfo:text range:range];
    return shouldUseDefaultChangeText;
}

- (void)inputTextViewDidChange:(UITextView *)inputTextView {
    if ([self.delegate respondsToSelector:@selector(inputTextViewDidChange:)]) {
        [self.delegate inputTextViewDidChange:inputTextView];
    }
}

#pragma mark - RCMenuContainerViewDelegate
- (void)onPublicServiceMenuItemSelected:(RCPublicServiceMenuItem *)selectedMenuItem {
    if ([self.delegate respondsToSelector:@selector(onPublicServiceMenuItemSelected:)]) {
        [self.delegate onPublicServiceMenuItemSelected:selectedMenuItem];
    }
}

#pragma mark -  RCEmojiViewDelegate
- (void)didTouchEmojiView:(RCEmojiBoardView *)emojiView touchedEmoji:(NSString *)string {
    if (nil == string) {
        NSRange range = NSMakeRange(self.inputTextView.selectedRange.location - 1, 1);
        if (self.delegate &&
            [self.delegate respondsToSelector:@selector(inputTextView:shouldChangeTextInRange:replacementText:)]) {
            [self.delegate inputTextView:self.inputTextView shouldChangeTextInRange:range replacementText:string];
        }
        // 处理 @ 信息
        if ([self.inputTextView.delegate respondsToSelector:@selector(textView:shouldChangeTextInRange:replacementText:)]) {
            BOOL shouldChange = [self.inputTextView.delegate textView:self.inputTextView shouldChangeTextInRange:range replacementText:string];
            if (shouldChange) {
                [self.inputTextView deleteBackward];
            }
        }
    } else {
        NSString *replaceString = string;
        NSInteger cursorPosition;
        if (self.inputTextView.selectedTextRange) {
            cursorPosition = self.inputTextView.selectedRange.location;
        } else {
            cursorPosition = 0;
        }
        if (cursorPosition > self.inputTextView.textStorage.length) {
            cursorPosition = self.inputTextView.textStorage.length;
        }
        if (RCKitCanApplyTextChange(self.inputTextView, NSMakeRange(cursorPosition, 0), replaceString)) {
            NSMutableAttributedString *attStr = [[NSMutableAttributedString alloc] initWithString:replaceString];
            [attStr addAttribute:NSFontAttributeName
                           value:self.inputTextView.font
                           range:NSMakeRange(0, replaceString.length)];
            UIColor *foreColor = RCDynamicColor(@"text_primary_color", @"0x000000", @"0xffffffcc");
            if (foreColor) {
                [attStr addAttribute:NSForegroundColorAttributeName
                               value:foreColor
                               range:NSMakeRange(0, replaceString.length)];
            }
            [self.inputTextView.textStorage insertAttributedString:attStr atIndex:cursorPosition];
            //输入表情触发文本框变化，更新@信息的range
            if ([self.inputTextView.delegate respondsToSelector:@selector(textView:shouldChangeTextInRange:replacementText:)]) {
                [self.inputTextView.delegate textView:self.inputTextView shouldChangeTextInRange:self.inputTextView.selectedRange replacementText:string];
            }
            
            NSRange range;
            range.location = self.inputTextView.selectedRange.location + string.length;
            range.length = 0;
            self.inputTextView.selectedRange = range;
        }
    }
    
    UITextView *textView = self.inputTextView;
    CGRect line = [textView caretRectForPosition:textView.selectedTextRange.start];
    CGFloat overflow =
    line.origin.y + line.size.height - (textView.contentOffset.y + textView.bounds.size.height -
                                        textView.contentInset.bottom - textView.contentInset.top);
    if (overflow > 0) {
        // We are at the bottom of the visible text and introduced a line feed,
        // scroll down (iOS 7 does not do it)
        // Scroll caret to visible area
        CGPoint offset = textView.contentOffset;
        offset.y += overflow + 7; // leave 7 pixels margin
        // Cannot animate with setContentOffset:animated: or caret will not appear
        __weak typeof(textView) weakTextView = textView;
        [UIView animateWithDuration:.2
                         animations:^{
            [weakTextView setContentOffset:offset];
        }];
    }
    [self enableEmojiBoardViewSendButton];
   
    if ([self.delegate respondsToSelector:@selector(emojiView:didTouchedEmoji:)]) {
        [self.delegate emojiView:emojiView didTouchedEmoji:string];
    }
}

- (void)didSendButtonEvent:(RCEmojiBoardView *)emojiView sendButton:(UIButton *)sendButton {
    NSString *_sendText = self.inputTextView.text;

    NSString *_formatString = [_sendText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];

    if (0 == [_formatString length]) {
        [self showAlertController:nil
                          message:RCLocalizedString(@"whiteSpaceMessage")
                      cancelTitle:RCLocalizedString(@"OK")];
        return;
    }
    if ([self.delegate respondsToSelector:@selector(emojiView:didTouchSendButton:)]) {
        [self.delegate emojiView:emojiView didTouchSendButton:sendButton];
    }

    self.inputTextView.text = @"";
    [self.mentionedRangeInfoList removeAllObjects];
    [self enableEmojiBoardViewSendButton];
}

#pragma mark - UIImagePickerControllerDelegate method
//选择相册图片或者拍照回调
- (void)imagePickerController:(UIImagePickerController *)picker
        didFinishPickingImage:(UIImage *)image
                  editingInfo:(NSDictionary *)editingInfo {
    [picker dismissViewControllerAnimated:YES completion:nil];
    if ([self.delegate respondsToSelector:@selector(imageDidCapture:)]) {
        [self.delegate imageDidCapture:image];
    }
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    [picker dismissViewControllerAnimated:YES completion:nil];
}

#pragma mark - RCSightViewControllerDelegate
- (void)sightViewController:(UIViewController *)sightVC didFinishCapturingStillImage:(UIImage *)image {
    if ([self.delegate respondsToSelector:@selector(imageDidCapture:)]) {
        [self.delegate imageDidCapture:image];
    }
    [sightVC dismissViewControllerAnimated:YES completion:nil];
}

- (void)sightViewController:(UIViewController *)sightVC
         didWriteSightAtURL:(NSURL *)url
                  thumbnail:(UIImage *)thumnail
                   duration:(NSUInteger)duration {
    [sightVC
     dismissViewControllerAnimated:YES
     completion:^{
        if ([self.delegate respondsToSelector:@selector(sightDidFinishRecord:thumbnail:duration:)]) {
            [self.delegate sightDidFinishRecord:url.path thumbnail:thumnail duration:duration];
        }
    }];
}

- (void)sightViewController:(RCSightViewController *)sightVC
         didWriteFailedWith:(NSError *)error
                     status:(NSInteger)status {
    if ([self.delegate respondsToSelector:@selector(sightDidRecordFailedWith:status:)]) {
        [self.delegate sightDidRecordFailedWith:error status:status];
    }
}
#pragma mark - RCFileSelectorViewControllerDelegate
- (void)fileDidSelect:(NSArray *)filePathList {
    if ([self.delegate respondsToSelector:@selector(fileDidSelect:)]) {
        [self.delegate fileDidSelect:filePathList];
    }
}

- (BOOL)canBeSelectedAtPath:(NSString *)path {
    if ([self.delegate respondsToSelector:@selector(canBeSelectedAtFilePath:)]) {
        return [self.delegate canBeSelectedAtFilePath:path];
    }
    return YES;
}

#pragma mark - RCAlbumListViewControllerDelegate
- (void)albumListViewController:(RCAlumListTableViewController *)albumListViewController
                 selectedImages:(NSArray *)selectedImageDatas
                isSendFullImage:(BOOL)enable {
    if ([self.delegate respondsToSelector:@selector(imageDataDidSelect:fullImageRequired:)]) {
        [self.delegate imageDataDidSelect:selectedImageDatas fullImageRequired:enable];
    }
}

- (void)onClickEditPhoto:(UIViewController *)rootCtrl previewImage:(UIImage *)previewImage {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    if (self.photoEditorDelegate &&
        [self.photoEditorDelegate respondsToSelector:@selector(onClickEditPicture:originalImage:editCompletion:)]) {
        [self.photoEditorDelegate onClickEditPicture:rootCtrl
                                       originalImage:previewImage
                                      editCompletion:^(UIImage *editedImage) {
                                          [[NSNotificationCenter defaultCenter]
                                              postNotificationName:@"onClickEditPictureCompletion"
                                                            object:editedImage];
                                      }];
    }
#pragma clang diagnostic pop
}

#pragma mark - RCSelectingUserDataSource
- (void)getSelectingUserIdList:(void (^)(NSArray<NSString *> *userIdList))completion {
    if ([self.dataSource respondsToSelector:@selector(getSelectingUserIdList:functionTag:)]) {
        [self.dataSource getSelectingUserIdList:^(NSArray<NSString *> *userIdList) {
            if (completion) {
                completion(userIdList);
            }
        }
                                    functionTag:INPUT_MENTIONED_SELECT_TAG];
    } else {
        if (completion) {
            completion(nil);
        }
    }
}

- (RCUserInfo *)getSelectingUserInfo:(NSString *)userId {
    if ([self.dataSource respondsToSelector:@selector(getSelectingUserInfo:)]) {
        return [self.dataSource getSelectingUserInfo:userId];
    } else {
        return nil;
    }
}

#pragma mark - RCPictureEditDelegate
- (void)setPhotoEditorDelegate:(id<RCPictureEditDelegate>)photoEditorDelegate {
    if (photoEditorDelegate &&
        [photoEditorDelegate respondsToSelector:@selector(onClickEditPicture:originalImage:editCompletion:)]) {
        _photoEditorDelegate = photoEditorDelegate;
    }
}

#pragma mark - Notifications

- (void)rcInputBar_registerForNotifications {
    [self rcInputBar_unregisterForNotifications];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(rcInputBar_didReceiveKeyboardWillShowNotification:)
                                                 name:UIKeyboardWillShowNotification
                                               object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(rcInputBar_didReceiveKeyboardWillShowNotification:)
                                                 name:RCKitKeyboardWillShowNotification
                                               object:nil];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(rcInputBar_didReceiveKeyboardWillChangeFrameNotification:)
                                                 name:UIKeyboardWillChangeFrameNotification
                                               object:nil];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(rcInputBar_didReceiveKeyboardWillHideNotification:)
                                                 name:UIKeyboardWillHideNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(didCreateNewSession)
                                                 name:@"RCCallNewSessionCreation Notification"
                                               object:nil];
}

- (void)rcInputBar_unregisterForNotifications {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)rcInputBar_didReceiveKeyboardWillShowNotification:(NSNotification *)notification {
    DebugLog(@"%s", __FUNCTION__);
    if (self.isHidden) {
        return;
    }
    if (@available(iOS 15.0, *)) {
        UIApplicationState state = [UIApplication sharedApplication].applicationState;
        if (state == UIApplicationStateBackground) {
            return;
        }
    }
    
    //textViewBeginEditing 是在 inputTextView 代理 textViewShouldBeginEditing 中赋值
    //此判断是避免会话页面其他输入框的响应导致会话输入框弹起
    if (self.inputContainerView.textViewBeginEditing) {
        NSDictionary *userInfo = [notification userInfo];
        CGRect keyboardBeginFrame = [userInfo[UIKeyboardFrameBeginUserInfoKey] CGRectValue];
        CGRect keyboardEndFrame = [userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
        if (!CGRectEqualToRect(keyboardBeginFrame, keyboardEndFrame) || self.inputContainerView.currentBottomBarStatus != KBottomBarKeyboardStatus) {
            UIViewAnimationCurve animationCurve = [userInfo[UIKeyboardAnimationCurveUserInfoKey] integerValue];
            NSInteger animationCurveOption = (animationCurve << 16);
            
            double animationDuration = [userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
            [UIView animateWithDuration:animationDuration delay:0.0 options:animationCurveOption animations:^{
                self.keyboardFrame = keyboardEndFrame;
                [self animationLayoutBottomBarWithStatus:KBottomBarKeyboardStatus animated:NO];
            }completion:^(BOOL finished){
                
            }];
        }
    }else {
        /*
         bugFix: PAASIOSDEV-407
         补发 KeyboardWillShow 原因:
         1. 使用系统标准键盘(非表情)情况下, 弹出的alert 隐藏后, 会恢复之前的第一响应这 即 self.inputContainerView.inputTextView, 在这期间, 会调用两次 KeyboardWillShow, 其中, 第二次调用 是在 textViewBeginEditing 变为YES 之后;
         2. 如果是表情键盘后者第三方键盘,如 搜狗, 只会调用一次 KeyboardWillShow,在 textViewBeginEditing 变为YES 之后, 也不会调用KeyboardWillShow(标准情况下要再调一次)
         3. 因此需要使用异步的方式, 重新发送一次 KeyboardWillShow, 即可解决输入框被假盘遮挡的问题, 但也引入两个体验问题:
         (1)  标准模式下输入框动画会执行两次(动画不会穿帮)
         (2) 非标准情况下, 输入框会稍晚与键盘(因为补发是异步处理的)
         (3) 第一次回调中键盘高度是不正确的，所以这里用记录的 keyboardFrame 重新赋值发通知
         */
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.inputContainerView.textViewBeginEditing) {
                NSMutableDictionary *userInfo = notification.userInfo.mutableCopy;
                userInfo[UIKeyboardFrameEndUserInfoKey] = @(self.keyboardFrame);
                [[NSNotificationCenter defaultCenter] postNotificationName:RCKitKeyboardWillShowNotification object:notification.object userInfo:userInfo.copy];
            }
        });
    }
    if (@available(iOS 13.0, *)) {
        [[UIMenuController sharedMenuController] hideMenuFromView:self];
    } else {
        [[UIMenuController sharedMenuController] setMenuItems:nil];
        [UIMenuController sharedMenuController].menuVisible = NO;
    }
    [[RCMenuController sharedMenuController] hideMenuAnimated:NO];

}

- (void)rcInputBar_didReceiveKeyboardWillChangeFrameNotification:(NSNotification *)notification {
    if (self.isHidden || !self.inputTextView.isFirstResponder ||
        !self.inputContainerView.textViewBeginEditing || self.currentBottomBarStatus != KBottomBarKeyboardStatus) {
        return;
    }
    CGRect frame = [notification.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    if (CGRectEqualToRect(self.keyboardFrame, frame)) {
        return;
    }
    self.keyboardFrame = frame;
    UIViewAnimationCurve curve = [notification.userInfo[UIKeyboardAnimationCurveUserInfoKey] integerValue];
    NSTimeInterval duration = [notification.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    [UIView animateWithDuration:duration delay:0 options:(curve << 16) animations:^{
        [self animationLayoutBottomBarWithStatus:KBottomBarKeyboardStatus animated:NO];
    } completion:nil];
}

- (void)rcInputBar_didReceiveKeyboardWillHideNotification:(NSNotification *)notification {
    DebugLog(@"%s", __FUNCTION__);
    if (self.isHidden) {
        return;
    }
    if (self.currentBottomBarStatus == KBottomBarKeyboardStatus) {
        [self animationLayoutBottomBarWithStatus:KBottomBarDefaultStatus animated:NO];
    }
}

- (void)didCreateNewSession {
    [self endVoiceRecord];
}

#pragma mark - Public Service
- (void)dismissPublicServiceMenuPopupView {
    [self.menuContainerView dismissPublicServiceMenuPopupView];
}

- (void)setPublicServiceMenu:(RCPublicServiceMenu *)publicServiceMenu {
    self.menuContainerView.publicServiceMenu = publicServiceMenu;
}

#pragma mark -  Custom Service
- (void)onRobotSwitch:(id)sender {
    if ([self.delegate respondsToSelector:@selector(robotSwitchButtonDidTouch)]) {
        [self.delegate robotSwitchButtonDidTouch];
    }
}

#pragma mark - CommonPhrasesView
- (NSArray *)commonPhrasesSource {
    if (!_commonPhrasesSource) {
        _commonPhrasesSource = [[NSArray alloc] init];
    }
    return _commonPhrasesSource;
}

- (UIView *)commonPhrasesView {
    if (!_commonPhrasesView) {
        _commonPhrasesView =
            [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.bounds.size.width, RC_CommonPhrasesView_Height)];
        _commonPhrasesView.backgroundColor = RCDynamicColor(@"clear_color", @"0xf5f5f5", @"0x1c1c1c");
        [_commonPhrasesView addSubview:self.commonPhrasesButton];
    }
    return _commonPhrasesView;
}

- (RCBaseButton *)commonPhrasesButton {
    if (!_commonPhrasesButton) {
        CGRect rect = CGRectMake(16, 5, 66, 30);
        if ([RCKitUtility isRTL]) {
            rect = CGRectMake(self.bounds.size.width-16-66, 5, 66, 30);
        }
        _commonPhrasesButton = [[RCBaseButton alloc] initWithFrame:rect];
        _commonPhrasesButton.backgroundColor = RCDynamicColor(@"common_background_color", @"0xffffff", @"0x1a1a1a");
        [_commonPhrasesButton.titleLabel setFont:[[RCKitConfig defaultConfig].font fontOfAnnotationLevel]];
        [_commonPhrasesButton setTitle:RCLocalizedString(@"common_phrases")
                              forState:UIControlStateNormal];
        _commonPhrasesButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentCenter;
        [_commonPhrasesButton addTarget:self
                                 action:@selector(commonPhrasesButtonAction:)
                       forControlEvents:UIControlEventTouchUpInside];
        _commonPhrasesButton.layer.cornerRadius = 6;
        UIColor *borderColor = RCDynamicColor(@"clear_color", @"0x979797", @"0x8080804c");
        _commonPhrasesButton.layer.borderColor = borderColor.CGColor;
        _commonPhrasesButton.layer.borderWidth = 0.5f; //设置边框颜色
        [_commonPhrasesButton setTitleColor:RCDynamicColor(@"text_primary_color", @"0x000000", @"0xffffff") forState:(UIControlStateNormal)];
    }
    return _commonPhrasesButton;
}

- (RCCommonPhrasesListView *)commonPhrasesListView {
    if (!_commonPhrasesListView) {
        _commonPhrasesListView = [[RCCommonPhrasesListView alloc]
            initWithFrame:CGRectMake(0, [self getBoardViewBottomOriginY], self.containerView.bounds.size.width,
                                     Height_CommonPhrasesView)
               dataSource:self.commonPhrasesSource];
        _commonPhrasesListView.delegate = self;
        [self.containerView addSubview:_commonPhrasesListView];
    }
    return _commonPhrasesListView;
}

- (void)didTouchCommonPhrasesView:(NSString *)commonPhrase {
    if ([self.delegate respondsToSelector:@selector(commonPhrasesViewDidTouch:)]) {
        [self.delegate commonPhrasesViewDidTouch:commonPhrase];
    }
    self.commonPhrasesListView.hidden = YES;
    [self animationLayoutBottomBarWithStatus:KBottomBarKeyboardStatus animated:NO];
}

#pragma mark - Mentioned
//遍历@列表，根据修改字符的范围更新@信息的range
- (void)updateAllMentionedRangeInfo:(NSInteger)changedLocation length:(NSInteger)changedLength {
    for (RCMentionedStringRangeInfo *mentionedInfo in self.mentionedRangeInfoList) {
        if (mentionedInfo.range.location >= changedLocation) {
            mentionedInfo.range = NSMakeRange(mentionedInfo.range.location + changedLength, mentionedInfo.range.length);
        }
    }
}

- (void)showChooseUserViewController:(void (^)(RCUserInfo *selectedUserInfo))selectedBlock
                              cancel:(void (^)(void))cancelBlock {
    //接口向后兼容[[++
    if ([self.delegate respondsToSelector:@selector(showChooseUserViewController:cancel:)]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self.delegate performSelector:@selector(showChooseUserViewController:cancel:)
                                withObject:selectedBlock
                                withObject:cancelBlock];
        });

        return;
    }
}

- (BOOL)willUpdateInputTextMetionedInfo:(NSString *)text range:(NSRange)range{
    BOOL shouldUseDefaultChangeText = YES;
    if (self.isMentionedEnabled) {
        //记录变化的范围
        NSInteger changedLocation = 0;
        NSInteger changedLength = 0;

        //当长度是0 说明是删除字符
        if (text.length == 0) {
            for (RCMentionedStringRangeInfo *mentionedInfo in [self.mentionedRangeInfoList copy]) {
                NSRange mentionedRange = mentionedInfo.range;
                //如果删除的光标在@信息的最后，删除这个@信息
                if (range.length == 1 && (mentionedRange.location + mentionedRange.length == range.location + 1)) {
                    shouldUseDefaultChangeText = NO;
                    [self.inputTextView.textStorage deleteCharactersInRange:mentionedRange];
                    // 修改 textStorage 不会触发 inputTextViewDidChange, 需要手动调用
                    [self inputTextViewDidChange:self.inputTextView];
                    range.location = range.location - mentionedRange.length + 1;
                    range.length = 0;
                    self.inputTextView.selectedRange = NSMakeRange(mentionedRange.location, 0);

                    changedLocation = mentionedInfo.range.location;
                    changedLength = -(NSInteger)mentionedInfo.range.length;

                    [self.mentionedRangeInfoList removeObject:mentionedInfo];
                    break;
                } else if (mentionedRange.location <= range.location &&
                           range.location < mentionedRange.location + mentionedRange.length) {
                    [self.mentionedRangeInfoList removeObject:mentionedInfo];
                    //不能break，否则整块删除会遗漏
                }
            }

            if (changedLength == 0) {
                //如果删除的字符不在@信息 字符中，记录变化的位置和长度
                changedLocation = range.location + 1;
                changedLength = -(NSInteger)range.length;
            }
        } else {
            if ([text isEqualToString:@"@"]) {
                if ([self shouldTriggerMentionedChoose:self.inputTextView range:range]) {
                    __weak typeof(self) weakSelf = self;
                    [self showChooseUserViewController:^(RCUserInfo *selectedUserInfo) {
                        [weakSelf insertMentionedUser:selectedUserInfo symbolRequset:NO];
                        dispatch_async(dispatch_get_main_queue(), ^{
                            [weakSelf animationLayoutBottomBarWithStatus:(KBottomBarKeyboardStatus) animated:YES];
                        });
                    }
                        cancel:^{
                            dispatch_async(dispatch_get_main_queue(), ^{
                                [weakSelf animationLayoutBottomBarWithStatus:(KBottomBarKeyboardStatus) animated:YES];
                            });
                        }];
                }
            }

            //输入内容变化，遍历所有@信息，如果输入的字符起始位置在@信息中，移除这个@信息，否则根据变化情况更新@信息中的range
            for (RCMentionedStringRangeInfo *mentionedInfo in [self.mentionedRangeInfoList copy]) {
                NSRange strRange = mentionedInfo.range;
                if ((range.location > strRange.location) && (range.location < (strRange.location + strRange.length))) {
                    [self.mentionedRangeInfoList removeObject:mentionedInfo];
                    break;
                }
            }
            changedLocation = range.location;
            changedLength = text.length - range.length;
        }

        [self updateAllMentionedRangeInfo:changedLocation length:changedLength];
    }
    return shouldUseDefaultChangeText;
}

- (BOOL)shouldTriggerMentionedChoose:(UITextView *)textView range:(NSRange)range {
    if (range.location == 0) {
        return YES;
    } else if (!isalnum([textView.text characterAtIndex:range.location - 1])) {
        //@前是数字和字母才不弹出
        return YES;
    }
    return NO;
}

- (void)insertMentionedUser:(RCUserInfo *)userInfo symbolRequset:(BOOL)symbolRequset {
    if (!self.isMentionedEnabled || userInfo.userId == nil) {
        return;
    }

    dispatch_async(dispatch_get_main_queue(), ^{
        //获取光标位置
        NSUInteger cursorPosition = self.inputTextView.selectedRange.location;
        if (cursorPosition > self.inputTextView.textStorage.length) {
            cursorPosition = self.inputTextView.textStorage.length;
        }
        //@位置
        NSUInteger mentionedPosition;

        //@的内容
        NSString *insertContent = nil;
        NSInteger changeRangeLength;
        if (symbolRequset) {
            if (userInfo.name.length > 0) {
                insertContent = [NSString stringWithFormat:@"@%@ ", userInfo.name];
            } else {
                insertContent = [NSString stringWithFormat:@"@%@ ", userInfo.userId];
            }
            mentionedPosition = cursorPosition;
            changeRangeLength = [insertContent length];
        } else {
            if (userInfo.name.length > 0) {
                insertContent = [NSString stringWithFormat:@"%@ ", userInfo.name];
            } else {
                insertContent = [NSString stringWithFormat:@"%@ ", userInfo.userId];
            }
            mentionedPosition = (cursorPosition >= 1) ? (cursorPosition - 1) : 0;
            changeRangeLength = [insertContent length] + 1;
        }

        if (!RCKitCanApplyTextChange(self.inputTextView, NSMakeRange(cursorPosition, 0), insertContent)) {
            return;
        }

        NSMutableAttributedString *attStr = [[NSMutableAttributedString alloc] initWithString:insertContent];
        [attStr addAttribute:NSFontAttributeName
                       value:self.inputTextView.font
                       range:NSMakeRange(0, insertContent.length)];
        UIColor *foreColor = RCDynamicColor(@"text_primary_color", @"0x000000", @"0xffffffcc");
        if (foreColor) {
            [attStr addAttribute:NSForegroundColorAttributeName
                           value:foreColor
                           range:NSMakeRange(0, insertContent.length)];
        }
     
        [self.inputTextView.textStorage insertAttributedString:attStr atIndex:cursorPosition];
        // 修改 textStorage 不会触发 inputTextViewDidChange, 需要手动调用
        [self inputTextViewDidChange:self.inputTextView];
        self.inputTextView.selectedRange = NSMakeRange(cursorPosition + insertContent.length, 0);
        [self updateAllMentionedRangeInfo:cursorPosition length:insertContent.length];

        RCMentionedStringRangeInfo *mentionedStrInfo = [[RCMentionedStringRangeInfo alloc] init];
        mentionedStrInfo.content = insertContent;
        mentionedStrInfo.userId = userInfo.userId;
        mentionedStrInfo.range = NSMakeRange(mentionedPosition, changeRangeLength);
        [self.mentionedRangeInfoList addObject:mentionedStrInfo];

        if ([self.inputTextView.delegate respondsToSelector:@selector(textView:shouldChangeTextInRange:replacementText:)]) {
            [self.inputTextView.delegate textView:self.inputTextView shouldChangeTextInRange: self.inputTextView.selectedRange replacementText:insertContent];
        }
    });
}

#pragma mark - Target Action
- (void)pubSwitchValueChanged {
    if (self.menuContainerView.hidden) {
        self.menuContainerView.hidden = NO;
        self.inputContainerView.hidden = YES;
        self.inputTextView.text = @"";
    } else {
        self.menuContainerView.hidden = YES;
        self.inputContainerView.hidden = NO;
    }
    NSString *iconName = @"inputbar_keyboard";
    NSString *iconKey = @"conversation_input_bar_keyboard_img";
    if (self.menuContainerView.hidden) {
        iconName = @"pub_menu";
        iconKey = @"conversation_input_bar_pub_menu_img";
    }
    [self.pubSwitchButton setImage:RCDynamicImage(iconKey, iconName)
                          forState:UIControlStateNormal];
    [self didTouchPubSwitchButton:_inputContainerView.hidden];
    [self dismissPublicServiceMenuPopupView];
}

- (void)commonPhrasesButtonAction:(UIButton *)button {
    // 如果 commonPhrasesButtonDidTouch 返回 YES，表示拦截内部已有逻辑，客户自行实现逻辑
    if ([self.delegate respondsToSelector:@selector(commonPhrasesButtonDidTouch)]
        && [self.delegate commonPhrasesButtonDidTouch]) {
        return;
    }
    [self didTouchCommonPhrasesButton:button];
    [self.commonPhrasesListView reloadCommonPhrasesList];
}

- (float)getBoardViewBottomOriginY {
    UIView *containerView = self.containerView ?: self.superview;
    return CGRectGetMaxY(containerView.bounds) - [self getSafeAreaExtraBottomHeight];
}

- (float)getSafeAreaExtraBottomHeight {
    if (@available(iOS 11.0, *)) {
        UIView *containerView = self.containerView ?: self.superview;
        return containerView.safeAreaInsets.bottom;
    }
    return 0;
}

- (void)openDestructAlbum {
    [RCActionSheetView showActionSheetView:nil cellArray:@[RCLocalizedString(@"Camera"), RCLocalizedString(@"Photos")] cancelTitle:RCLocalizedString(@"Cancel") selectedBlock:^(NSInteger index) {
        if (index == 0) {
            [self openSystemCamera];
        }else{
            [self openSystemAlbum];
        }
    } cancelBlock:^{
            
    }];
}

- (BOOL)checkAndAlertCameraAccessRight {
    AVAuthorizationStatus authStatus = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo];
    if (authStatus == AVAuthorizationStatusDenied || authStatus == AVAuthorizationStatusRestricted) {
        [self showAlertController:RCLocalizedString(@"AccessRightTitle")
                          message:RCLocalizedString(@"cameraAccessRight")
                      cancelTitle:RCLocalizedString(@"OK")];
        return NO;
    }
    return YES;
}


- (void)resetInputContainerView {
    [self setInputBarType:self.currentControlType style:self.currentControlStyle];
}

- (void)animationLayoutBottomBarWithStatus:(KBottomBarStatus)bottomBarStatus animated:(BOOL)animated {
    [self.pluginBoardView.extensionView setHidden:YES];
    if (animated == YES) {
        [UIView beginAnimations:@"Move_bar" context:nil];
        [UIView setAnimationCurve:UIViewAnimationCurveEaseOut];
        [UIView setAnimationDuration:0.25f];
        [UIView setAnimationDelegate:self];
        [self layoutBottomBarWithStatus:bottomBarStatus];
        [UIView commitAnimations];
    } else {
        [self layoutBottomBarWithStatus:bottomBarStatus];
    }
}

- (void)layoutBottomBarWithStatus:(KBottomBarStatus)bottomBarStatus {
    [self.inputContainerView setBottomBarWithStatus:bottomBarStatus];
    CGRect chatInputBarRect = self.frame;
    float bottomY = [self getBoardViewBottomOriginY];
    switch (bottomBarStatus) {
        case KBottomBarDestructStatus:
        case KBottomBarDefaultStatus: {
            [self hiddenEmojiBoardView:YES pluginBoardView:YES commonPhrasesListView:YES];
            chatInputBarRect.origin.y = bottomY - self.bounds.size.height;
        } break;
        case KBottomBarKeyboardStatus: {
            [self hiddenEmojiBoardView:YES pluginBoardView:YES commonPhrasesListView:YES];
            CGFloat occlusion = [RCInputKeyboardManager bottomOcclusionForKeyboardFrame:self.keyboardFrame
                                                                                inView:self.containerView];
            CGFloat displacement = MAX(0, occlusion - [self getSafeAreaExtraBottomHeight]);
            chatInputBarRect.origin.y = bottomY - self.bounds.size.height - displacement;
        } break;
        case KBottomBarPluginStatus: {
            [self pluginBoardView];
            [self hiddenEmojiBoardView:YES pluginBoardView:NO commonPhrasesListView:YES];
            chatInputBarRect.origin.y = bottomY - self.bounds.size.height - self.pluginBoardView.bounds.size.height;
        } break;
        case KBottomBarEmojiStatus: {
            [self emojiBoardView];
            [self hiddenEmojiBoardView:NO pluginBoardView:YES commonPhrasesListView:YES];
            chatInputBarRect.origin.y = bottomY - self.bounds.size.height - self.emojiBoardView.bounds.size.height;
        } break;
        case KBottomBarRecordStatus: {
            [self hiddenEmojiBoardView:YES pluginBoardView:YES commonPhrasesListView:YES];
            chatInputBarRect.origin.y = bottomY - self.bounds.size.height;
        } break;
            
        case KBottomBarCommonPhrasesStatus: {
            if (self.commonPhrasesSource.count <= 0 || (self.conversationType != ConversationType_PRIVATE && self.conversationType != ConversationType_GROUP)) {
                RCLogI(@"Common Phrases Donot Support");
                return;
            }
            [self commonPhrasesListView];
            [self hiddenEmojiBoardView:YES pluginBoardView:YES commonPhrasesListView:NO];
            chatInputBarRect.origin.y = bottomY - self.bounds.size.height - self.commonPhrasesListView.bounds.size.height;
        } break;
        default:
            break;
    }
    [self setFrame:chatInputBarRect];
    
    [[RCExtensionService sharedService] inputBarStatusDidChange:bottomBarStatus inInputBar:self];
}

- (void)hiddenEmojiBoardView:(BOOL)hiddenEmojiBoardView
             pluginBoardView:(BOOL)hiddenPluginBoardView
       commonPhrasesListView:(BOOL)hiddenCommonPhrasesListView{
        if (self.emojiBoardView) {
        [self.emojiBoardView setHidden:hiddenEmojiBoardView];
        if (!hiddenEmojiBoardView) {
            self.emojiBoardView.frame = CGRectMake(CGRectGetMinX(self.frame), [self getBoardViewBottomOriginY] - Height_EmojBoardView, CGRectGetWidth(self.bounds), Height_EmojBoardView);
        }
    }
    if (self.commonPhrasesListView) {
        [self.commonPhrasesListView setHidden:hiddenCommonPhrasesListView];
        if (!hiddenCommonPhrasesListView) {
            self.commonPhrasesListView.frame = CGRectMake(CGRectGetMinX(self.frame), [self getBoardViewBottomOriginY] - Height_CommonPhrasesView,
                                                          CGRectGetWidth(self.bounds), Height_CommonPhrasesView);
        }
    }
    if (self.pluginBoardView) {
        [self.pluginBoardView setHidden:hiddenPluginBoardView];
        if (!hiddenPluginBoardView) {
            self.pluginBoardView.frame = CGRectMake(CGRectGetMinX(self.frame), [self getBoardViewBottomOriginY] - Height_PluginBoardView,
                                                    CGRectGetWidth(self.bounds), Height_PluginBoardView);
        }
    }

}

- (void)didTouchPubSwitchButton:(BOOL)switched {
    if (self.currentBottomBarStatus != KBottomBarDefaultStatus) {
        [self animationLayoutBottomBarWithStatus:KBottomBarDefaultStatus animated:YES];
    }
}

- (void)didTouchCommonPhrasesButton:(UIButton *)button {
    if (self.currentBottomBarStatus == KBottomBarCommonPhrasesStatus) {
        [self animationLayoutBottomBarWithStatus:KBottomBarDefaultStatus animated:YES];
    } else {
        [self animationLayoutBottomBarWithStatus:KBottomBarCommonPhrasesStatus animated:YES];
    }
}

#pragma mark - Private Methods
- (void)didTouchRecordButtonEvent:(UIControlEvents)event {
    switch (event) {
    case UIControlEventTouchDown: {
        [self.voiceRecordControl onBeginRecordEvent];
    } break;
    case UIControlEventTouchUpInside: {
        [self.voiceRecordControl onEndRecordEvent];
    } break;
    case UIControlEventTouchDragExit: {
        [self.voiceRecordControl dragExitRecordEvent];
    } break;
    case UIControlEventTouchUpOutside: {
        [self.voiceRecordControl onCancelRecordEvent];

    } break;
    case UIControlEventTouchDragEnter: {
        [self.voiceRecordControl dragEnterRecordEvent];
    } break;
    case UIControlEventTouchCancel: {
        [self.voiceRecordControl onEndRecordEvent];
    } break;
    default:
        break;
    }
}

- (void)enableEmojiBoardViewSendButton{
    if (self.inputTextView.text && self.inputTextView.text.length > 0) {
           [self.emojiBoardView enableSendButton:YES];
       } else {
           [self.emojiBoardView enableSendButton:NO];
       }
}

- (void)updateSubviewsLayout{
    CGFloat bottom = [self getSafeAreaExtraBottomHeight];
    self.safeAreaView.frame = CGRectMake(0, CGRectGetMaxY(self.containerView.bounds) - bottom,
                                        CGRectGetWidth(self.containerView.bounds), bottom);
    CGRect containerViewFrame;
    if (self.commonPhrasesSource.count > 0 && (self.conversationType == ConversationType_PRIVATE || self.conversationType == ConversationType_GROUP)) {
        containerViewFrame = CGRectMake(0, RC_CommonPhrasesView_Height, self.bounds.size.width,
                                        self.bounds.size.height - RC_CommonPhrasesView_Height);
    } else {
        containerViewFrame = self.bounds;
    }
    if (RCChatSessionInputBarControlDefaultType == self.currentControlType) {
        self.inputContainerView.frame = containerViewFrame;
    } else if (self.currentControlType == RCChatSessionInputBarControlPubType) {
        containerViewFrame.size.width = containerViewFrame.size.width - SwitchButtonWidth;
        containerViewFrame.origin.x = SwitchButtonWidth;
        self.inputContainerView.frame = containerViewFrame;
        self.menuContainerView.frame = containerViewFrame;
    } else if (self.currentControlType == RCChatSessionInputBarControlCSRobotType) {
        containerViewFrame.size.width = containerViewFrame.size.width - SwitchButtonWidth;
        containerViewFrame.origin.x = SwitchButtonWidth;
        self.inputContainerView.frame = containerViewFrame;
    } else if (self.currentControlType == RCChatSessionInputBarControlNoAvailableType) {
        self.inputContainerView.frame = containerViewFrame;
    }
    [self.inputContainerView setInputBarStyle:self.currentControlStyle];
    if (!self.menuContainerView.hidden) {
        [self.menuContainerView setPublicServiceMenu:self.publicServiceMenu];
    }
}

- (void)resetInputBar {
    if (self.pubSwitchButton) {
        [self.pubSwitchButton removeFromSuperview];
        self.pubSwitchButton = nil;
    }

    if (self.robotSwitchButton) {
        [self.robotSwitchButton removeFromSuperview];
        self.robotSwitchButton = nil;
    }

    if (self.inputContainerView) {
        NSString *text = self.inputTextView.text;
        [self.inputContainerView removeFromSuperview];
        self.inputContainerView = nil;
        self.inputTextView.text = text;
    }
    if (self.menuContainerView) {
        [self.menuContainerView removeFromSuperview];
        self.menuContainerView = nil;
    }
}

- (void)onSubMenuPushed:(id)sender {
}

- (void)changeTextViewHeight:(NSString *)text {
    if (self.menuContainerView == nil || self.menuContainerView.hidden == YES) {
        if (text.length != 0) {
            [self animationLayoutBottomBarWithStatus:(KBottomBarKeyboardStatus) animated:YES];
        }
    }
}

- (void)showAlertController:(NSString *)title message:(NSString *)message cancelTitle:(NSString *)cancelTitle {
    dispatch_async(dispatch_get_main_queue(), ^{
        [RCAlertView showAlertController:title message:message cancelTitle:cancelTitle inViewController:nil];
    });
}

#pragma mark - Getters and Setters

- (RCInputContainerView *)inputContainerView {
    if (!_inputContainerView) {
        _inputContainerView = [[RCInputContainerView alloc] initWithFrame:self.bounds];
        _inputContainerView.delegate = self;
        _inputContainerView.backgroundColor = RCDynamicColor(@"common_background_color", @"0x00000000", @"0x00000000");
    }
    return _inputContainerView;
}

- (RCButton *)switchButton {
    return self.inputContainerView.switchButton;
}

- (RCTextView *)inputTextView {
    return self.inputContainerView.inputTextView;
}

- (RCButton *)recordButton {
    return self.inputContainerView.recordButton;
}

- (RCButton *)emojiButton {
    return self.inputContainerView.emojiButton;
}

- (RCButton *)additionalButton {
    return self.inputContainerView.additionalButton;
}

- (UIView *)newLine {
    UIView *line = [UIView new];
    line.backgroundColor = RCDynamicColor(@"line_background_color", @"0xe3e5e6", @"0x2f2f2f");
    return line;
}

- (NSMutableDictionary *)pluginTapBlockDic {
    if (!_pluginTapBlockDic) {
        _pluginTapBlockDic = [[NSMutableDictionary alloc] init];
    }
    return _pluginTapBlockDic;
}

- (RCEmojiBoardView *)emojiBoardView {
    if (!_emojiBoardView) {
        _emojiBoardView = [[RCEmojiBoardView alloc]
            initWithFrame:CGRectMake(0, [self getBoardViewBottomOriginY], self.frame.size.width, Height_EmojBoardView)
                 delegate:self];
        for (id<RCEmoticonTabSource> source in
             [[RCExtensionService sharedService] getEmoticonTabList:self.conversationType targetId:self.targetId]) {
            [_emojiBoardView addExtensionEmojiTab:source];
        };
        _emojiBoardView.hidden = YES;
        _emojiBoardView.delegate = self;
        _emojiBoardView.conversationType = self.conversationType;
        _emojiBoardView.targetId = self.targetId;
        [self.containerView addSubview:_emojiBoardView];
    }
    return _emojiBoardView;
}

- (RCPluginBoardView *)pluginBoardView {
    if (!_pluginBoardView) {
        _pluginBoardView = [[RCPluginBoardView alloc]
            initWithFrame:CGRectMake(0, [self getBoardViewBottomOriginY], self.containerView.bounds.size.width,
                                     Height_PluginBoardView)];

        //添加底部多功能栏功能，可以根据需求自定义
        [_pluginBoardView insertItem:RCDynamicImage(@"conversation_plugin_item_picture_img",@"plugin_item_picture")
                    highlightedImage:RCDynamicImage(@"conversation_plugin_item_picture_highlighted_img",@"plugin_item_picture_highlighted")
                               title:RCLocalizedString(@"Photos")
                             atIndex:0
                                 tag:PLUGIN_BOARD_ITEM_ALBUM_TAG];
        
        [_pluginBoardView insertItem:RCDynamicImage(@"conversation_plugin_item_camera_img",@"plugin_item_camera")
                    highlightedImage:RCDynamicImage(@"conversation_plugin_item_camera_highlighted_img",@"plugin_item_camera_highlighted")
                               title:RCLocalizedString(@"Camera")
                             atIndex:1
                                 tag:PLUGIN_BOARD_ITEM_CAMERA_TAG];

        if (self.conversationType == ConversationType_PRIVATE) {
            [_pluginBoardView insertItem:RCDynamicImage(@"conversation_plugin_item_destruct_img",@"plugin_item_burn")
                        highlightedImage:RCDynamicImage(@"conversation_plugin_item_destruct_highlighted_img",@"plugin_item_burn_highlighted")
                                   title:RCLocalizedString(@"Burn_After_Read")
                                 atIndex:3
                                     tag:PLUGIN_BOARD_ITEM_DESTRUCT_TAG];
        }

        NSInteger index = 100;
        NSArray *pluginItemInfoList =
            [[RCExtensionService sharedService] getPluginBoardItemInfoList:self.conversationType
                                                                  targetId:self.targetId];
        for (RCExtensionPluginItemInfo *itemInfo in pluginItemInfoList) {
            NSInteger tag;
            if (itemInfo.tag > 0) {
                tag = itemInfo.tag;
            } else {
                tag = PLUGIN_BOARD_ITEM_RED_PACKET_TAG;
            }
            [self.pluginBoardView insertItem:itemInfo.normalImage highlightedImage:itemInfo.highlightedImage title:itemInfo.title atIndex:index tag:tag];
            [self.pluginTapBlockDic setObject:itemInfo.tapBlock forKey:@(tag)];
            index++;
        }
        RCLogF(@"pluginItemInfoList count:==============> %ld", (long)pluginItemInfoList.count);
        _pluginBoardView.hidden = YES;
        _pluginBoardView.pluginBoardDelegate = self;
        [self.containerView addSubview:_pluginBoardView];
    }
    return _pluginBoardView;
}

- (NSMutableArray *)mentionedRangeInfoList {
    if (!_mentionedRangeInfoList) {
        _mentionedRangeInfoList = [[NSMutableArray alloc] init];
    }
    return _mentionedRangeInfoList;
}

- (void)setDraft:(NSString *)draft {
    if (draft && draft.length > 0) {
        __autoreleasing NSError *error = nil;
        NSData *draftData = [draft dataUsingEncoding:NSUTF8StringEncoding];
        if (draftData) {
            NSDictionary *draftDict =
                [NSJSONSerialization JSONObjectWithData:draftData options:kNilOptions error:&error];
            if (!error && [draftDict isKindOfClass:[NSDictionary class]] && draftDict.count > 0) {
                if (draftDict[RCKitThreadMessageParentIdKey]) {
                    return;
                }
                if ([draftDict.allKeys containsObject:@"draftContent"]) {
                    draft = [draftDict objectForKey:@"draftContent"];
                }
                NSArray *mentionedRangeInfoList = [draftDict objectForKey:@"mentionedRangeInfoList"];
                for (NSString *mentionedInfoString in mentionedRangeInfoList) {
                    RCMentionedStringRangeInfo *mentionedInfo =
                        [[RCMentionedStringRangeInfo alloc] initWithDecodeString:mentionedInfoString];
                    if (mentionedInfo) {
                        [self.mentionedRangeInfoList addObject:mentionedInfo];
                    }
                }
                if ([self.delegate respondsToSelector:@selector(didSetDraft:)]) {
                    [self.delegate didSetDraft:draftDict];
                }
            }
        }

        self.inputTextView.text = draft;
    }
}

- (NSString *)draft {
    NSString *draft = self.inputTextView.text;
    if (draft.length > 0) {
        NSMutableDictionary *dataDict = [NSMutableDictionary new];
        [dataDict setObject:draft forKey:@"draftContent"];

        if ([self.dataSource respondsToSelector:@selector(getDraftExtraInfo)]) {
            NSDictionary *dict = [self.dataSource getDraftExtraInfo];
            if ([dict isKindOfClass:[NSDictionary class]]) {
                [dataDict addEntriesFromDictionary:dict];
            }
        }

        NSMutableArray *mentionedRangeInfoList = [NSMutableArray new];
        for (RCMentionedStringRangeInfo *mentionedInfo in self.mentionedRangeInfoList) {
            NSString *mentionedInfoString = [mentionedInfo encodeToString];
            if (mentionedInfoString) {
                [mentionedRangeInfoList addObject:mentionedInfoString];
            }
        }

        //存储@用户列表
        if (mentionedRangeInfoList.count > 0) {
            [dataDict setObject:mentionedRangeInfoList forKey:@"mentionedRangeInfoList"];
        }
        NSData *data = [NSJSONSerialization dataWithJSONObject:dataDict options:kNilOptions error:nil];
        draft = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        return draft;
    }
    return draft;
}

- (RCMentionedInfo *)mentionedInfo {
    if (self.mentionedRangeInfoList.count > 0) {
        NSMutableArray *mentionedUserIdList = [[NSMutableArray alloc] init];
        for (RCMentionedStringRangeInfo *mentionedInfo in self.mentionedRangeInfoList) {
            [mentionedUserIdList addObject:mentionedInfo.userId];
        }
        RCMentionedInfo *mentionedInfo = [[RCMentionedInfo alloc] initWithMentionedType:RC_Mentioned_Users
                                                                             userIdList:mentionedUserIdList
                                                                       mentionedContent:nil];
        //    [self.mentionedRangeInfoList removeAllObjects];
        return mentionedInfo;
    }
    return nil;
}

- (CGFloat)inputBarHeight {
    if ((self.conversationType == ConversationType_PRIVATE || self.conversationType == ConversationType_GROUP)  && self.commonPhrasesSource.count > 0) {
        return RC_ChatSessionInputBar_Height + RC_CommonPhrasesView_Height;
    } else {
        return RC_ChatSessionInputBar_Height;
    }
}

- (RCVoiceRecordControl *)voiceRecordControl {
    if (!_voiceRecordControl) {
        _voiceRecordControl = [[RCVoiceRecordControl alloc] initWithConversationType:self.conversationType];
        _voiceRecordControl.delegate = self;
    }
    return _voiceRecordControl;
}

- (RCButton *)pubSwitchButton {
    if (!_pubSwitchButton) {
        _pubSwitchButton = [[RCButton alloc] initWithFrame:CGRectZero];
        [_pubSwitchButton setFrame:CGRectMake(0, 0, SwitchButtonWidth, self.inputBarHeight)];
        [_pubSwitchButton setImage:RCDynamicImage(@"conversation_input_bar_keyboard_img",@"inputbar_keyboard") forState:UIControlStateNormal];
        _pubSwitchButton.contentEdgeInsets = UIEdgeInsetsMake(8, 5, 8, 5);
        [_pubSwitchButton addTarget:self
                             action:@selector(pubSwitchValueChanged)
                   forControlEvents:UIControlEventTouchUpInside];
        [_pubSwitchButton setExclusiveTouch:YES];
        UIView *lineRight = [self newLine];
        lineRight.frame =
            CGRectMake(_pubSwitchButton.frame.size.width - 0.5, 0, 0.3, _pubSwitchButton.frame.size.height);
        [_pubSwitchButton addSubview:lineRight];
    }
    return _pubSwitchButton;
}

- (RCButton *)robotSwitchButton {
    if (!_robotSwitchButton) {
        _robotSwitchButton = [[RCButton alloc] initWithFrame:CGRectZero];
        [_robotSwitchButton setFrame:CGRectMake(0, 0, SwitchButtonWidth, self.inputBarHeight)];
        [_robotSwitchButton setImage:RCDynamicImage(@"conversation_input_bar_cs_switch_img", @"custom_service_switch_to_admin")
                            forState:UIControlStateNormal];
        [_robotSwitchButton addTarget:self
                               action:@selector(onRobotSwitch:)
                     forControlEvents:UIControlEventTouchUpInside];
        [_robotSwitchButton setExclusiveTouch:YES];
    }
    return _robotSwitchButton;
}

- (RCMenuContainerView *)menuContainerView {
    if (!_menuContainerView) {
        _menuContainerView = [[RCMenuContainerView alloc] initWithFrame:CGRectZero containerView:self.containerView];
        _menuContainerView.delegate = self;
        _menuContainerView.hidden = YES;
    }
    return _menuContainerView;
}

- (CALayer *)topLineLayer {
    if (!_topLineLayer) {
        CALayer *layer = [CALayer layer];
        layer.frame = CGRectMake(0, 0, self.frame.size.width, 0.5);
        layer.backgroundColor = RCDynamicColor(@"clear_color", @"0xe3e5e6", @"0x2f2f2f").CGColor;
        _topLineLayer = layer;
    }
    return _topLineLayer;
}

- (void)addBottomAreaView {
    CGFloat bottom = [RCKitUtility getWindowSafeAreaInsets].bottom;
    if (bottom > 0) {
        UIView * bottomAreaView= [[UIView alloc] initWithFrame:CGRectMake(0, self.containerView.bounds.size.height - bottom,
                                                                          self.containerView.bounds.size.width, bottom)];
        bottomAreaView.backgroundColor = RCDynamicColor(@"auxiliary_background_1_color", @"0xF8F8F8", @"0x0b0b0c");
        self.safeAreaView = bottomAreaView;
        [self.containerView addSubview:bottomAreaView];
    }
}

- (RCPublicServiceMenu *)publicServiceMenu {
    return self.menuContainerView.publicServiceMenu;
}

- (BOOL)destructMessageMode {
    return self.inputContainerView.destructMessageMode;
}

- (void)setCurrentBottomBarStatus:(KBottomBarStatus)currentBottomBarStatus {
    self.inputContainerView.currentBottomBarStatus = currentBottomBarStatus;
}

- (KBottomBarStatus)currentBottomBarStatus {
    return self.inputContainerView.currentBottomBarStatus;
}

- (NSInteger)maxInputLines {
    return self.inputContainerView.maxInputLines;
}

- (void)setMaxInputLines:(NSInteger)maxInputLines {
    self.inputContainerView.maxInputLines = maxInputLines;
}
@end
