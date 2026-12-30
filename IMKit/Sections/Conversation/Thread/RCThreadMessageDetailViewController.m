//
//  RCThreadMessageDetailViewController.m
//  RongIMKit
//
//  Created by Codex on 2026/11/16.
//  Copyright © 2026 RongCloud. All rights reserved.
//

#import "RCThreadMessageDetailViewController.h"
#import "RCConversationViewController+internal.h"
#import "RCConversationViewController+RRS.h"
#import "RCConversationVCUtil.h"
#import "RCConversationDataSource+Edit.h"
#import "RCThreadMessageManager.h"
#import "RCThreadParentHeaderView.h"
#import "RCThreadVisibilityView.h"
#import "RCReferenceInputBarView.h"
#import "RCAlertView.h"
#import "RCKitConfig.h"
#import "RCKitCommonDefine.h"
#import "RCKitUtility.h"
#import "RCMBProgressHUD.h"
#import "RCMessageCellTool.h"
#import "RCMessageCell.h"
#import "RCMessageCell+Internal.h"
#import "RCTextMessageCell.h"
#import "RCPluginBoardItem.h"
#import "RCVoicePlayer.h"
#import "../Voice/RCVoicePlayer+Internal.h"
#import "../../STT/Category/RCConversationViewController+STT.h"
#import "../../STT/Category/RCMessageModel+STT.h"
#import "../../Translation/RCMessageModel+Translation.h"
#import "../MessageView/MessageCell/RCTextMessageCell+ThreadParent.h"

@class RCTranslation;

@interface RCConversationViewController (ThreadEmojiInput)

- (void)emojiView:(RCEmojiBoardView *)emojiView didTouchedEmoji:(NSString *)touchedEmoji;

@end

@interface RCConversationViewController (ThreadLayoutScroll)
- (CGFloat)conversationMessageCollectionViewTopOffset;
@end

@interface RCConversationViewController (ThreadTranslationInternal)
- (void)onTranslation:(RCTranslation *)translation
         finishedWith:(NSInteger)code;
@end

@interface RCConversationViewController (ThreadMessageReactionInternal)
- (void)rc_preloadMessageReactionPreviewUserInfosForModel:(RCMessageModel *)model;
- (void)rc_preloadMessageReactionPreviewUserInfosForModels:(NSArray<RCMessageModel *> *)models;
- (void)applyLocalMessageReaction:(NSString *)reactionId
                    operationType:(RCMessageReactionOperationType)operationType
                             model:(RCMessageModel *)model;
- (void)applyMessageReactionEvent:(RCMessageReactionEventData *)eventData
                     operationType:(RCMessageReactionOperationType)operationType
                             model:(RCMessageModel *)model;
- (void)reloadMessageReactionForModel:(RCMessageModel *)model;
- (void)onMessageReactionChanged:(NSArray<RCMessageReactionEventData *> *)reactions;
- (CGSize)sizeByAppendingMessageReactionHeight:(CGSize)size
                                         model:(RCMessageModel *)model
                                collectionView:(UICollectionView *)collectionView;
- (void)rc_onThreadMessageDidDelete:(NSNotification *)notification;
@end

static CGFloat const RCThreadVisibilityBarHeight = 28.0;
static CGFloat const RCThreadHeaderBottomHeight = 38.0;

static CGFloat RCThreadTranslationExtraHeight(RCMessageModel *model) {
    if (model.isTranslated) {
        CGFloat height = RCTranslationTextSpaceBottom + RCTranslationTextSpaceOffset + model.translationSize.height;
        if (model.translationCategory == RCTranslationCategorySpeech) {
            height += model.voiceStringSize.height;
        }
        return height;
    }
    if (model.translating) {
        return RCTranslationTextSpaceBottom + RCTranslationTextSpaceOffset + RCTranslationContentTranslatingSize;
    }
    return 0;
}

static UIColor *RCThreadDetailBackgroundColor(void) {
    return RCDynamicColor(@"thread_detail_background_color", @"0xF3F6F9", @"0x191A1F");
}

@interface RCThreadEmptyStateLabel : UILabel
@property (nonatomic, copy) BOOL (^retryAction)(void);
@end

@implementation RCThreadEmptyStateLabel

- (BOOL)accessibilityActivate {
    if (self.hidden || !self.userInteractionEnabled || !self.retryAction) {
        return NO;
    }
    return self.retryAction();
}

@end

@interface RCThreadMessageDetailViewController () <UIGestureRecognizerDelegate>

@property (nonatomic, strong) RCMessageModel *knownParentModel;
@property (nonatomic, assign) BOOL threadParentDeletionConfirmed;
@property (nonatomic, strong) RCMessageModel *targetReplyModel;
@property (nonatomic, strong) RCMessageModel *renderedParentModel;
@property (nonatomic, strong) RCThreadVisibilityView *visibilityView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) UIImageView *networkFailureImageView;
@property (nonatomic, strong) UILabel *threadInputPlaceholderLabel;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *threadTextExpandedStates;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *threadReplyHeightCache;
@property (nonatomic, assign) CGFloat lastKnownContainerWidth;
@property (nonatomic, assign) BOOL initialThreadLoadFinished;
@property (nonatomic, assign) BOOL initialThreadLoadSucceeded;
@property (nonatomic, assign) BOOL localParentLookupCompleted;
@property (nonatomic, assign) BOOL threadLoadInProgress;
@property (nonatomic, assign) BOOL threadLoadFailed;
@property (nonatomic, assign) BOOL pendingThreadRetryLayoutLog;
@property (nonatomic, assign) BOOL threadPageVisible;
@property (nonatomic, weak) RCMBProgressHUD *threadPaginationFeedback;
@property (nonatomic, assign) BOOL deferringThreadLayoutReload;
@property (nonatomic, assign) BOOL threadNavigationAppearanceApplied;
@property (nonatomic, strong) id previousStandardNavigationAppearance;
@property (nonatomic, strong) id previousScrollEdgeNavigationAppearance;
@property (nonatomic, strong) id previousCompactNavigationAppearance;
@property (nonatomic, strong) UIColor *previousNavigationBarTintColor;
@property (nonatomic, assign) BOOL previousNavigationBarTranslucent;
@property (nonatomic, copy) NSDictionary<NSAttributedStringKey, id> *previousNavigationBarTitleTextAttributes;
@property (nonatomic, strong) UITapGestureRecognizer *dismissInputTapGesture;
#if DEBUG
@property (nonatomic, copy) NSString *lastThreadLayoutDiagnostic;
#endif

- (void)edit_refreshThreadParentMessageWithModel:(RCMessageModel *)model;
- (BOOL)rc_updateThreadParentTranslationModel:(RCMessageModel *)model;
- (void)rc_threadParentQuoteDidUpdate:(RCMessageModel *)model
                            parentId:(NSString *)parentId
                             quoteId:(NSString *)quoteId;

@end

@implementation RCThreadMessageDetailViewController

- (instancetype)initWithConversationType:(RCConversationType)conversationType
                                targetId:(NSString *)targetId
                               channelId:(nullable NSString *)channelId
                                parentId:(NSString *)parentId
                           parentMessage:(nullable RCMessageModel *)parentMessage
                             targetReply:(nullable RCMessageModel *)targetReply {
    self = [super initWithConversationType:conversationType targetId:targetId];
    if (self) {
        self.channelId = channelId;
        self.threadParentId = parentId;
        self.threadShowInConversation = YES;
        self.isThreadMessageDetail = YES;
        self.knownParentModel = parentMessage;
        self.targetReplyModel = targetReply;
        if (targetReply.messageUId.length > 0 && targetReply.sentTime > 0) {
            self.threadLocatedMessageUId = targetReply.messageUId;
            self.locatedMessageSentTime = targetReply.sentTime;
        } else if (targetReply) {
            // UID is the only reliable identity for a requested reply. Do not fall back to time.
            [self rc_failThreadMessageLocation];
        }
        self.threadReplyCount = parentMessage.threadReplyCount;
    }
    return self;
}

- (void)createChatSessionInputBarControl {
    [super createChatSessionInputBarControl];
    if (self.chatSessionInputBarControl || self.conversationType != ConversationType_SYSTEM) {
        return;
    }
    self.chatSessionInputBarControl = [[RCChatSessionInputBarControl alloc]
            initWithFrame:CGRectMake(0,
                                     self.view.bounds.size.height - RC_ChatSessionInputBar_Height -
                                         [self getSafeAreaExtraBottomHeight],
                                     self.view.bounds.size.width, RC_ChatSessionInputBar_Height)
        withContainerView:self.view
              controlType:RCChatSessionInputBarControlDefaultType
             controlStyle:RC_CHAT_INPUT_BAR_STYLE_SWITCH_CONTAINER_EXTENTION
         defaultInputType:self.defaultInputType];
    self.chatSessionInputBarControl.conversationType = self.conversationType;
    self.chatSessionInputBarControl.targetId = self.targetId;
    self.chatSessionInputBarControl.delegate = (id<RCChatSessionInputBarControlDelegate>)self;
    self.chatSessionInputBarControl.dataSource = (id<RCChatSessionInputBarControlDataSource>)self;
    [self.view addSubview:self.chatSessionInputBarControl];
}

- (BOOL)isThreadNetworkUnavailable {
    return [[RCCoreClient sharedCoreClient] getCurrentNetworkStatus] == RC_NotReachable;
}

- (void)showThreadNetworkFailureState {
    self.threadWaitingForRetry = YES;
    self.chatSessionInputBarControl.hidden = YES;
    self.chatSessionInputBarControl.accessibilityElementsHidden = YES;
    self.visibilityView.hidden = YES;
    [self.view endEditing:YES];
    self.conversationMessageCollectionView.hidden = YES;
    if (!self.networkFailureImageView) {
        UIImage *image = RCDynamicImage(@"thread_message_load_failed_img", @"thread_message_load_failed")
            ?: RCResourceImage(@"thread_message_load_failed@2x");
        self.networkFailureImageView = [[UIImageView alloc] initWithImage:image];
        self.networkFailureImageView.contentMode = UIViewContentModeScaleAspectFit;
        self.networkFailureImageView.userInteractionEnabled = YES;
        [self.networkFailureImageView addGestureRecognizer:[[UITapGestureRecognizer alloc]
                                                                 initWithTarget:self
                                                                         action:@selector(didTapEmptyLabel:)]];
        [self.view addSubview:self.networkFailureImageView];
    }
    [self.view setNeedsLayout];
}

- (void)viewDidLoad {
    self.threadWaitingForRetry = [RCThreadMessageManager isThreadMessageEnabled] && [self isThreadNetworkUnavailable];
    [super viewDidLoad];
    [self logThreadLayoutAtStage:@"viewDidLoad.afterSuper"];
    [self configureThreadPluginBoard];
    self.title = RCLocalizedString(@"ThreadDetailTitle");
    self.navigationItem.title = self.title;
    self.navigationItem.rightBarButtonItem = nil;
    UIImage *backImage = RCDynamicImage(@"navigation_bar_btn_back_img", @"navigator_btn_back");
    self.navigationItem.leftBarButtonItems = [RCKitUtility getLeftNavigationItems:backImage
                                                                            title:@""
                                                                           target:self
                                                                           action:@selector(leftBarButtonItemPressed:)];
    UIButton *backButton = (UIButton *)self.navigationItem.leftBarButtonItems.firstObject.customView;
    if ([backButton isKindOfClass:[UIButton class]]) {
        backButton.imageEdgeInsets = UIEdgeInsetsMake(0, -8, 0, 8);
    }
    self.navigationItem.hidesBackButton = YES;
    self.view.backgroundColor = RCThreadDetailBackgroundColor();
    self.conversationMessageCollectionView.backgroundColor = RCThreadDetailBackgroundColor();
    self.conversationMessageCollectionView.contentInset = UIEdgeInsetsZero;
    if (RCKitConfigCenter.message.enableMessageMentioned &&
        (self.conversationType == ConversationType_GROUP || self.conversationType == ConversationType_DISCUSSION ||
         self.conversationType == ConversationType_ULTRAGROUP)) {
        self.chatSessionInputBarControl.isMentionedEnabled = YES;
        self.editInputBarControl.isMentionedEnabled = YES;
    }
    [self.view addSubview:self.visibilityView];
    self.visibilityView.hidden = YES;
    [self.view addSubview:self.emptyLabel];
    self.emptyLabel.hidden = YES;
    if (self.threadWaitingForRetry || ![RCThreadMessageManager isThreadMessageEnabled]) {
        self.chatSessionInputBarControl.hidden = YES;
    }
    if (self.threadWaitingForRetry) {
        [self showThreadNetworkFailureState];
    }
    self.chatSessionInputBarControl.inputContainerView.threadInputBarStyle = YES;
    [self.chatSessionInputBarControl.inputContainerView
        setInputBarStyle:RC_CHAT_INPUT_BAR_STYLE_SWITCH_CONTAINER_EXTENTION];
    [self installThreadInputPlaceholder];
    [self updateThreadReplyCount];
    self.dismissInputTapGesture =
        [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleThreadPageTap:)];
    self.dismissInputTapGesture.cancelsTouchesInView = NO;
    self.dismissInputTapGesture.delegate = self;
    [self.view addGestureRecognizer:self.dismissInputTapGesture];
}

- (void)configureThreadPluginBoard {
    RCPluginBoardView *board = self.chatSessionInputBarControl.pluginBoardView;
    // 文件选择和发送由基类处理，线程详情不依赖 SealTalk 普通会话子类添加入口。
    [board removeItemWithTag:PLUGIN_BOARD_ITEM_FILE_TAG];
    [board insertItem:RCDynamicImage(@"conversation_plugin_item_file_img", @"plugin_item_file")
        highlightedImage:RCDynamicImage(@"conversation_plugin_item_file_highlighted_img", @"plugin_item_file_highlighted")
                   title:RCLocalizedString(@"File")
                     tag:PLUGIN_BOARD_ITEM_FILE_TAG];
    NSArray<RCPluginBoardItem *> *items = [board.allItems copy];
    [board removeAllItems];
    for (NSNumber *tag in @[ @(PLUGIN_BOARD_ITEM_ALBUM_TAG), @(PLUGIN_BOARD_ITEM_CAMERA_TAG),
                            @(PLUGIN_BOARD_ITEM_LOCATION_TAG), @(PLUGIN_BOARD_ITEM_FILE_TAG),
                            @(PLUGIN_BOARD_ITEM_VOICE_INPUT_TAG) ]) {
        for (RCPluginBoardItem *item in items) {
            if (item.tag == tag.integerValue) {
                // 保留现有扩展注册的图标和 tag，位置、讯飞继续使用原有回调。
                [board insertItem:item.normalImage highlightedImage:item.highlightedImage title:item.title tag:item.tag];
                break;
            }
        }
    }
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch {
    if (gestureRecognizer != self.dismissInputTapGesture) {
        return YES;
    }
    CGPoint point = [touch locationInView:self.view];
    for (UIView *view = touch.view; view; view = view.superview) {
        if ([view isKindOfClass:[RCEmojiBoardView class]] ||
            [view isKindOfClass:[RCPluginBoardView class]]) {
            return NO;
        }
    }
    NSMutableArray<UIView *> *inputViews = [NSMutableArray array];
    if (self.chatSessionInputBarControl) {
        [inputViews addObject:self.chatSessionInputBarControl];
    }
    if (self.activeReferenceInputBarView) {
        [inputViews addObject:self.activeReferenceInputBarView];
    }
    if (self.editInputBarControl) {
        [inputViews addObject:self.editInputBarControl];
    }
    for (UIView *inputView in inputViews) {
        if (inputView.hidden || inputView.alpha <= 0) {
            continue;
        }
        if ([touch.view isDescendantOfView:inputView] || CGRectContainsPoint(inputView.frame, point)) {
            return NO;
        }
    }
    return YES;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer
    shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    return YES;
}

- (void)handleThreadPageTap:(UITapGestureRecognizer *)gesture {
    [self.view endEditing:YES];
    [self.chatSessionInputBarControl.inputTextView resignFirstResponder];
    if (self.chatSessionInputBarControl.currentBottomBarStatus != KBottomBarDefaultStatus &&
        self.chatSessionInputBarControl.currentBottomBarStatus != KBottomBarRecordStatus) {
        [self.chatSessionInputBarControl resetToDefaultStatus];
    }
}

- (void)didTapReedit:(RCMessageModel *)model {
    RCChatSessionInputBarControl *inputBar = self.chatSessionInputBarControl;
    if (!inputBar.hidden && inputBar.currentBottomBarStatus != KBottomBarKeyboardStatus &&
        inputBar.currentBottomBarStatus != KBottomBarDefaultStatus) {
        [inputBar updateStatus:KBottomBarKeyboardStatus animated:NO];
    }
    [super didTapReedit:model];
}

- (void)installThreadInputPlaceholder {
    UITextView *inputTextView = self.chatSessionInputBarControl.inputTextView;
    if (!inputTextView) {
        return;
    }
    [self applyThreadInputAppearance];
    UIFont *baseFont = [[RCKitConfig defaultConfig].font fontOfSecondLevel];
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectZero];
    label.text = RCLocalizedString(@"ThreadReplyInputPlaceholder");
    label.textColor = RCDynamicColor(@"thread_detail_input_placeholder_color", @"0x9FA4AA", @"0xFFFFFF66");
    label.font = inputTextView.font ?: baseFont;
    label.userInteractionEnabled = NO;
    [self.chatSessionInputBarControl addSubview:label];
    [self.chatSessionInputBarControl bringSubviewToFront:label];
    self.threadInputPlaceholderLabel = label;
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(updateThreadInputPlaceholder)
                                                 name:UITextViewTextDidChangeNotification
                                               object:inputTextView];
    [self updateThreadInputPlaceholder];
}

- (void)applyThreadInputAppearance {
    UITextView *inputTextView = self.chatSessionInputBarControl.inputTextView;
    if (!inputTextView) {
        return;
    }
    UIFont *baseFont = [[RCKitConfig defaultConfig].font fontOfSecondLevel];
    inputTextView.font = [UIFont fontWithDescriptor:baseFont.fontDescriptor size:14.0] ?: baseFont;
    UIColor *backgroundColor =
        RCDynamicColor(@"thread_detail_input_background_color", @"0xF3F6F9", @"0x2D2D32");
    inputTextView.backgroundColor = backgroundColor;
    inputTextView.layer.backgroundColor = backgroundColor.CGColor;
}

- (void)updateThreadInputPlaceholder {
    if (!self.threadInputPlaceholderLabel || !self.chatSessionInputBarControl) {
        return;
    }
    NSString *text = self.chatSessionInputBarControl.inputTextView.text ?: @"";
    NSString *trimmed = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    BOOL isEditingMessage = self.editInputBarControl && !self.editInputBarControl.hidden;
    KBottomBarStatus status = self.chatSessionInputBarControl.currentBottomBarStatus;
    BOOL isTextInputStatus = status == KBottomBarDefaultStatus || status == KBottomBarKeyboardStatus;
    self.threadInputPlaceholderLabel.hidden = !isTextInputStatus || isEditingMessage || trimmed.length > 0;
}

- (void)inputTextViewDidChange:(UITextView *)inputTextView {
    [super inputTextViewDidChange:inputTextView];
    [self updateThreadInputPlaceholder];
}

- (void)inputTextViewDidChangeOnEndVoiceTransfer:(UITextView *)inputTextView {
    [super inputTextViewDidChangeOnEndVoiceTransfer:inputTextView];
    [self updateThreadInputPlaceholder];
}

- (void)emojiView:(RCEmojiBoardView *)emojiView didTouchedEmoji:(NSString *)touchedEmoji {
    [super emojiView:emojiView didTouchedEmoji:touchedEmoji];
    [self updateThreadInputPlaceholder];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [self logThreadLayoutAtStage:@"viewWillAppear.beforeSuper"];
    [super viewWillAppear:animated];
    self.threadPageVisible = YES;
    [self updateThreadInputPlaceholder];
    [self applyThreadNavigationAppearance];
    [self logThreadLayoutAtStage:@"viewWillAppear.afterAppearance"];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self logThreadLayoutAtStage:@"viewDidAppear"];
}

- (void)viewSafeAreaInsetsDidChange {
    [super viewSafeAreaInsetsDidChange];
    [self logThreadLayoutAtStage:@"safeAreaDidChange"];
}

- (void)logThreadRetryLayoutAtStage:(NSString *)stage {
    UICollectionView *list = self.conversationMessageCollectionView;
    RCChatSessionInputBarControl *input = self.chatSessionInputBarControl;
    UIView *view = self.viewIfLoaded;
    if (!view || !list || !input) {
        return;
    }
    CGFloat safeBottom = [self getSafeAreaExtraBottomHeight];
    NSArray<UIView *> *subviews = view.subviews;
    BOOL listAboveInput = [subviews indexOfObjectIdenticalTo:list] > [subviews indexOfObjectIdenticalTo:input];
    NSString *line = [NSString stringWithFormat:
        @"[ThreadRetryLayout] stage=%@ waiting=%d safeBottom=%.1f listBottom=%.1f inputTop=%.1f inputBottom=%.1f "
         "overlap=%.1f listAboveInput=%d listHidden=%d inputHidden=%d status=%ld firstResponder=%d",
        stage, self.threadWaitingForRetry, safeBottom, CGRectGetMaxY(list.frame),
        CGRectGetMinY(input.frame), CGRectGetMaxY(input.frame), CGRectGetHeight(CGRectIntersection(list.frame, input.frame)),
        listAboveInput, list.hidden, input.hidden, (long)input.currentBottomBarStatus, input.inputTextView.isFirstResponder];
    RCThreadScrollLog(self.dataSource, @"%@", line);
    RCLogI(@"%@", line);
}

- (void)logThreadLayoutAtStage:(NSString *)stage {
#if DEBUG
    UIView *view = self.viewIfLoaded;
    UICollectionView *collection = self.conversationMessageCollectionView;
    if (!view || !collection) {
        return;
    }
    UIEdgeInsets safeAreaInsets;
    UIEdgeInsets additionalSafeAreaInsets;
    UIEdgeInsets adjustedContentInset;
    if (@available(iOS 11.0, *)) {
        safeAreaInsets = view.safeAreaInsets;
        additionalSafeAreaInsets = self.additionalSafeAreaInsets;
        adjustedContentInset = collection.adjustedContentInset;
    } else {
        return;
    }
    UINavigationBar *bar = self.navigationController.navigationBar;
    CGRect barInView = bar && view.window ? [bar convertRect:bar.bounds toView:view] : CGRectZero;
    CGRect headerInView = CGRectZero;
    UICollectionReusableView *header = [collection visibleSupplementaryViewsOfKind:UICollectionElementKindSectionHeader].firstObject;
    if (header) {
        headerInView = [header convertRect:header.bounds toView:view];
    }
    NSString *snapshot = [NSString stringWithFormat:
        @"window=%d view=%@ safe=%@ additional=%@ windowSafe=%@ nav=%@ navInView=%@ translucent=%d "
         "collection=%@ offset=%@ inset=%@ adjusted=%@ content=%@ header=%@ expectedTop=%.1f topUnderlap=%.1f",
        view.window != nil, NSStringFromCGRect(view.frame), NSStringFromUIEdgeInsets(safeAreaInsets),
        NSStringFromUIEdgeInsets(additionalSafeAreaInsets),
        NSStringFromUIEdgeInsets([RCKitUtility getWindowSafeAreaInsets]), NSStringFromCGRect(bar.frame),
        NSStringFromCGRect(barInView), bar.translucent, NSStringFromCGRect(collection.frame),
        NSStringFromCGPoint(collection.contentOffset), NSStringFromUIEdgeInsets(collection.contentInset),
        NSStringFromUIEdgeInsets(adjustedContentInset), NSStringFromCGSize(collection.contentSize),
        NSStringFromCGRect(headerInView), [self conversationMessageCollectionViewTopOffset],
        MAX(0, safeAreaInsets.top - CGRectGetMinY(collection.frame))];
    // 布局可能连续回调，仅在几何状态变化时记录，且不输出消息正文或用户标识。
    if ([stage isEqualToString:@"viewDidLayoutSubviews"] &&
        [snapshot isEqualToString:self.lastThreadLayoutDiagnostic]) {
        return;
    }
    self.lastThreadLayoutDiagnostic = snapshot;
    RCThreadScrollLog(self.dataSource, @"layout.%@", stage);
    NSLog(@"[ThreadLayout] vc=%p stage=%@ %@", self, stage, snapshot);
#else
    (void)stage;
#endif
}

- (void)viewWillDisappear:(BOOL)animated {
    self.threadPageVisible = NO;
    [self.threadPaginationFeedback hideAnimated:NO];
    [self restoreThreadNavigationAppearance];
    [super viewWillDisappear:animated];
}

- (void)applyThreadNavigationAppearance {
    if (self.threadNavigationAppearanceApplied) {
        return;
    }
    UINavigationBar *navigationBar = self.navigationController.navigationBar;
    if (!navigationBar) {
        return;
    }
    self.threadNavigationAppearanceApplied = YES;
    self.previousNavigationBarTintColor = navigationBar.barTintColor;
    self.previousNavigationBarTranslucent = navigationBar.translucent;
    self.previousNavigationBarTitleTextAttributes = navigationBar.titleTextAttributes;
    navigationBar.translucent = NO;
    NSDictionary<NSAttributedStringKey, id> *titleAttributes = @{
        NSFontAttributeName : [UIFont systemFontOfSize:18 weight:UIFontWeightMedium],
        NSForegroundColorAttributeName : RCDynamicColor(@"text_primary_color", @"0x020814", @"0xFFFFFFCC")
    };
    if (@available(iOS 13.0, *)) {
        self.previousStandardNavigationAppearance = navigationBar.standardAppearance;
        self.previousScrollEdgeNavigationAppearance = navigationBar.scrollEdgeAppearance;
        self.previousCompactNavigationAppearance = navigationBar.compactAppearance;
        UINavigationBarAppearance *appearance = [[UINavigationBarAppearance alloc] init];
        [appearance configureWithOpaqueBackground];
        appearance.backgroundColor = RCThreadDetailBackgroundColor();
        appearance.shadowColor = UIColor.clearColor;
        appearance.titleTextAttributes = titleAttributes;
        self.navigationItem.standardAppearance = appearance;
        self.navigationItem.scrollEdgeAppearance = appearance;
        self.navigationItem.compactAppearance = appearance;
        navigationBar.standardAppearance = appearance;
        navigationBar.scrollEdgeAppearance = appearance;
        navigationBar.compactAppearance = appearance;
    } else {
        navigationBar.barTintColor = RCThreadDetailBackgroundColor();
        navigationBar.titleTextAttributes = titleAttributes;
    }
}

- (void)restoreThreadNavigationAppearance {
    if (!self.threadNavigationAppearanceApplied) {
        return;
    }
    UINavigationBar *navigationBar = self.navigationController.navigationBar;
    if (@available(iOS 13.0, *)) {
        navigationBar.standardAppearance = (UINavigationBarAppearance *)self.previousStandardNavigationAppearance;
        navigationBar.scrollEdgeAppearance = (UINavigationBarAppearance *)self.previousScrollEdgeNavigationAppearance;
        navigationBar.compactAppearance = (UINavigationBarAppearance *)self.previousCompactNavigationAppearance;
    }
    navigationBar.barTintColor = self.previousNavigationBarTintColor;
    navigationBar.translucent = self.previousNavigationBarTranslucent;
    navigationBar.titleTextAttributes = self.previousNavigationBarTitleTextAttributes;
    self.previousStandardNavigationAppearance = nil;
    self.previousScrollEdgeNavigationAppearance = nil;
    self.previousCompactNavigationAppearance = nil;
    self.previousNavigationBarTintColor = nil;
    self.previousNavigationBarTitleTextAttributes = nil;
    self.threadNavigationAppearanceApplied = NO;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UICollectionView *collection = self.conversationMessageCollectionView;
    CGFloat containerWidth = CGRectGetWidth(collection.bounds);
    if (containerWidth > 0 && self.lastKnownContainerWidth != containerWidth) {
        self.lastKnownContainerWidth = containerWidth;
        [self.threadReplyHeightCache removeAllObjects];
        [collection.collectionViewLayout invalidateLayout];
    }
    CGRect messageFrame = collection.frame;
    CGFloat messageTop = [self conversationMessageCollectionViewTopOffset];
    if (fabs(CGRectGetMinY(messageFrame) - messageTop) > 0.5) {
        [self logThreadLayoutAtStage:@"beforeTopCorrection"];
        // 单栏分栏容器在 push 时可能隐藏内层导航栏；创建时的顶部位置需在安全区确定后重算。
        CGFloat messageBottom = CGRectGetMaxY(messageFrame);
        messageFrame.origin.y = messageTop;
        messageFrame.size.height = MAX(0, messageBottom - messageTop);
        collection.frame = messageFrame;
    }
    UITextView *inputTextView = self.chatSessionInputBarControl.inputTextView;
    [self applyThreadInputAppearance];
    if (!self.threadInputPlaceholderLabel) {
        [self installThreadInputPlaceholder];
    }
    CGRect placeholderFrame =
        [inputTextView convertRect:inputTextView.bounds toView:self.chatSessionInputBarControl];
    self.threadInputPlaceholderLabel.frame =
        CGRectMake(CGRectGetMinX(placeholderFrame) + 9, CGRectGetMinY(placeholderFrame),
                   MAX(CGRectGetWidth(placeholderFrame) - 18, 0), CGRectGetHeight(placeholderFrame));
    [self updateThreadInputPlaceholder];
    CGRect inputFrame = self.chatSessionInputBarControl.frame;
    CGFloat width = CGRectGetWidth(self.view.bounds);
    CGFloat barBottom = CGRectGetMinY(inputFrame);
    if (self.activeReferenceInputBarView && !self.activeReferenceInputBarView.hidden) {
        barBottom = MIN(barBottom, CGRectGetMinY(self.activeReferenceInputBarView.frame));
    }
    if (self.editInputBarControl && !self.editInputBarControl.hidden) {
        barBottom = MIN(barBottom, CGRectGetMinY(self.editInputBarControl.frame));
    }
    [self layoutThreadVisibilityViewForInputBarTop:barBottom];
    BOOL showsVisibilityView = [self shouldShowThreadVisibilityView];
    CGFloat visibilityInset = showsVisibilityView ? RCThreadVisibilityBarHeight : 0;
    UIEdgeInsets insets = UIEdgeInsetsMake(0, 0, visibilityInset, 0);
    if (!UIEdgeInsetsEqualToEdgeInsets(collection.contentInset, insets)) {
        collection.contentInset = insets;
        collection.scrollIndicatorInsets = insets;
    }
    self.emptyLabel.transform = CGAffineTransformIdentity;
    if (self.pendingThreadRetryLayoutLog) {
        self.pendingThreadRetryLayoutLog = NO;
        [self logThreadRetryLayoutAtStage:@"retry.layout"];
    }
    if (self.threadWaitingForRetry && !self.networkFailureImageView.hidden) {
        [self layoutNetworkFailureViewWithTop:messageTop];
        [self logThreadLayoutAtStage:@"viewDidLayoutSubviews"];
        return;
    }
    CGFloat contentInset = RCThreadDetailContentInset;
    CGFloat emptyHeight = 24.0;
    CGFloat emptyY;
    if (self.threadLoadFailed) {
        CGRect messageFrame = self.conversationMessageCollectionView.frame;
        emptyY = CGRectGetMidY(messageFrame) - emptyHeight / 2.0;
    } else {
        emptyY = CGRectGetMinY(self.conversationMessageCollectionView.frame) +
            MAX([self threadParentHeaderHeight] - 26.0, 0);
    }
    self.emptyLabel.frame = CGRectMake(contentInset, emptyY, MAX(width - contentInset - 16.0, 0), emptyHeight);
    [self updateEmptyLabelOffsetForScrollView:self.conversationMessageCollectionView];
    [self logThreadLayoutAtStage:@"viewDidLayoutSubviews"];
}

- (void)layoutNetworkFailureViewWithTop:(CGFloat)top {
    CGRect messageFrame = self.conversationMessageCollectionView.frame;
    CGFloat centerX = CGRectGetMidX(messageFrame);
    CGFloat width = MIN(320.0, MAX(0, CGRectGetWidth(messageFrame) - 32.0));
    CGFloat textHeight = ceil([self.emptyLabel sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height);
    CGFloat tapHeight = MAX(44.0, textHeight);
    CGFloat availableHeight = CGRectGetHeight(self.view.bounds) - top - [self getSafeAreaExtraBottomHeight];
    CGSize imageSize = CGSizeMake(95.0, 75.0);
    CGFloat spacing = 20.0;
    CGFloat imageY = top + MAX(0, availableHeight / 3.0 - (imageSize.height + spacing + textHeight) / 2.0);
    self.networkFailureImageView.frame = CGRectMake(centerX - imageSize.width / 2.0, imageY,
                                                    imageSize.width, imageSize.height);
    CGFloat labelY = CGRectGetMaxY(self.networkFailureImageView.frame) + spacing - (tapHeight - textHeight) / 2.0;
    self.emptyLabel.frame = CGRectMake(centerX - width / 2.0, labelY, width, tapHeight);
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    [super scrollViewDidScroll:scrollView];
    if (scrollView == self.conversationMessageCollectionView) {
        [self updateEmptyLabelOffsetForScrollView:scrollView];
    }
}

- (void)updateEmptyLabelOffsetForScrollView:(UIScrollView *)scrollView {
    if (!scrollView || self.emptyLabel.hidden || self.threadWaitingForRetry) {
        self.emptyLabel.transform = CGAffineTransformIdentity;
        return;
    }
    // emptyLabel 位于 collectionView 外，必须补偿顶部的负 contentOffset，
    // 否则父消息头部下移时“暂无回复”会停在原处并覆盖消息卡片。
    CGFloat pullDownDistance = MAX(0, -scrollView.contentOffset.y);
    self.emptyLabel.transform = CGAffineTransformMakeTranslation(0, pullDownDistance);
}

- (BOOL)shouldShowThreadVisibilityView {
    return [RCThreadMessageManager isThreadMessageEnabled] && !self.chatSessionInputBarControl.hidden;
}

- (void)layoutThreadVisibilityViewForInputBarTop:(CGFloat)inputBarTop {
    BOOL showsVisibilityView = [self shouldShowThreadVisibilityView];
    CGFloat visibilityInset = showsVisibilityView ? RCThreadVisibilityBarHeight : 0;
    CGRect inputBarFrame = self.chatSessionInputBarControl.frame;
    self.visibilityView.hidden = !showsVisibilityView;
    self.visibilityView.frame =
        CGRectMake(CGRectGetMinX(inputBarFrame), inputBarTop - visibilityInset,
                   CGRectGetWidth(inputBarFrame), visibilityInset);
    self.chatSessionInputBarControl.topLineLayer.hidden = showsVisibilityView;
    [self.view bringSubviewToFront:self.visibilityView];
}

- (void)chatInputBar:(RCChatSessionInputBarControl *)chatInputBar shouldChangeFrame:(CGRect)frame {
    [super chatInputBar:chatInputBar shouldChangeFrame:frame];
    if (self.threadWaitingForRetry) {
        [self logThreadRetryLayoutAtStage:@"offline.inputFrame"];
    }
    [self updateThreadInputPlaceholder];
    CGFloat inputBarTop = CGRectGetMinY(frame);
    if (self.activeReferenceInputBarView && !self.activeReferenceInputBarView.hidden) {
        inputBarTop = MIN(inputBarTop, CGRectGetMinY(self.activeReferenceInputBarView.frame));
    }
    if (self.editInputBarControl && !self.editInputBarControl.hidden) {
        inputBarTop = MIN(inputBarTop, CGRectGetMinY(self.editInputBarControl.frame));
    }
    // 输入栏 frame 在键盘动画事务内更新，附属的可见性设置行同步改 frame，
    // 避免先移动输入栏、下一帧再补位造成的视觉分裂。
    [self layoutThreadVisibilityViewForInputBarTop:inputBarTop];
}

- (RCMessageModel *)rc_threadReplyQuoteParentModel {
    if ([self.knownParentModel.messageUId isEqualToString:self.threadParentId]) {
        return self.knownParentModel;
    }
    return [super rc_threadReplyQuoteParentModel];
}

- (void)updateThreadQuoteVisibility {
    RCMessageModel *referModel = self.activeReferenceInputBarView.messageModel;
    BOOL mustHide = referModel.hideInConversation;
    if (mustHide) {
        self.threadShowInConversation = NO;
    }
    self.visibilityView.showInConversation = self.threadShowInConversation;
    self.visibilityView.userInteractionEnabled = !mustHide;
}

- (void)showReferenceInputBarView:(RCReferenceInputBarView *)referenceView size:(CGSize)size {
    [super showReferenceInputBarView:referenceView size:size];
    [self updateThreadQuoteVisibility];
    [self.view setNeedsLayout];
}

- (void)removeReferencingView {
    [super removeReferencingView];
    [self updateThreadQuoteVisibility];
}

- (void)dismissReferencingView:(RCReferencingView *)referencingView {
    [super dismissReferencingView:referencingView];
    [self.view setNeedsLayout];
}

- (void)registerSectionHeaderView {
    [self.conversationMessageCollectionView registerClass:[RCThreadParentHeaderView class]
                               forSupplementaryViewOfKind:UICollectionElementKindSectionHeader
                                      withReuseIdentifier:@"RefreshHeadView"];
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)collectionView
                  cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    UICollectionViewCell *cell = [super collectionView:collectionView cellForItemAtIndexPath:indexPath];
    if (indexPath.item >= self.conversationDataRepository.count) {
        return cell;
    }
    RCMessageModel *model = self.conversationDataRepository[indexPath.item];
    if (![cell isKindOfClass:[RCTextMessageCell class]] || !model.threadDetailStyle || model.threadParentStyle ||
        ![model.content isKindOfClass:[RCTextMessage class]]) {
        return cell;
    }
    CGFloat width = CGRectGetWidth(collectionView.bounds);
    BOOL showsMore = [RCTextMessageCell rc_threadTextNeedsCollapseForModel:model containerWidth:width];
    BOOL expanded = [self threadTextExpandedForModel:model];
    __weak typeof(self) weakSelf = self;
    [(RCTextMessageCell *)cell rc_configureThreadReplyExpanded:expanded
                                                      showsMore:showsMore
                                                   toggleExpand:^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        [strongSelf toggleThreadTextForModel:model];
    }];
    return cell;
}

- (CGSize)collectionView:(UICollectionView *)collectionView
                             layout:(UICollectionViewLayout *)collectionViewLayout
             sizeForItemAtIndexPath:(NSIndexPath *)indexPath {
    RCMessageModel *model = indexPath.item < self.conversationDataRepository.count
        ? self.conversationDataRepository[indexPath.item]
        : nil;
    BOOL isThreadTextReply = model.threadDetailStyle && !model.threadParentStyle &&
        [model.content isKindOfClass:[RCTextMessage class]];
    NSString *cacheKey = nil;
    CGFloat width = CGRectGetWidth(collectionView.bounds);
    BOOL showsMore = NO;
    BOOL expanded = NO;
    if (isThreadTextReply && width > 0) {
        expanded = [self threadTextExpandedForModel:model];
        cacheKey = [self threadReplyHeightCacheKeyForModel:model width:width expanded:expanded];
        NSNumber *cachedHeight = self.threadReplyHeightCache[cacheKey];
        if (cachedHeight) {
            return CGSizeMake(width, cachedHeight.doubleValue);
        }
        showsMore = [RCTextMessageCell rc_threadTextNeedsCollapseForModel:model containerWidth:width];
        // The base controller caches the unconstrained message height on the model. Clear it before
        // asking super so rotation, Dynamic Type, and a prior collapsed state cannot reuse stale data.
        model.cellSize = CGSizeZero;
    }

    CGSize size = [super collectionView:collectionView
                                 layout:collectionViewLayout
                 sizeForItemAtIndexPath:indexPath];
    if (isThreadTextReply && width > 0) {
        CGFloat translationExtraHeight = RCThreadTranslationExtraHeight(model);
        if (translationExtraHeight > 0) {
            size.height += translationExtraHeight;
        }
        size.height = [RCTextMessageCell rc_threadTextCellHeightWithDefaultHeight:size.height
                                                                              model:model
                                                                     containerWidth:width
                                                                           expanded:expanded
                                                                          showsMore:showsMore];
        if (cacheKey) {
            self.threadReplyHeightCache[cacheKey] = @(size.height);
        }
    }
    return size;
}

- (CGSize)collectionView:(UICollectionView *)collectionView
                             layout:(UICollectionViewLayout *)collectionViewLayout
    referenceSizeForHeaderInSection:(NSInteger)section {
    CGFloat height = [self threadParentHeaderHeight];
    return CGSizeMake(CGRectGetWidth(collectionView.bounds), height);
}

- (UICollectionReusableView *)collectionView:(UICollectionView *)collectionView
           viewForSupplementaryElementOfKind:(NSString *)kind
                                 atIndexPath:(NSIndexPath *)indexPath {
    UICollectionReusableView *header = [super collectionView:collectionView
                         viewForSupplementaryElementOfKind:kind
                                               atIndexPath:indexPath];
    if ([header isKindOfClass:RCThreadParentHeaderView.class]) {
        [self configureParentHeader:(RCThreadParentHeaderView *)header width:CGRectGetWidth(collectionView.bounds)];
    }
    return header;
}

- (void)didSendMessageModel:(NSInteger)status model:(RCMessageModel *)messageModel {
    dispatch_main_async_safe(^{
        [super didSendMessageModel:status model:messageModel];
    });
}

- (void)onTranslation:(RCTranslation *)translation
         finishedWith:(NSInteger)code {
    dispatch_main_async_safe(^{
        [super onTranslation:translation finishedWith:code];
    });
}

- (BOOL)isThreadParentModel:(RCMessageModel *)model {
    if (!self.isThreadMessageDetail || self.threadParentId.length <= 0 || !model) {
        return NO;
    }
    if (model.messageUId.length > 0) {
        return [model.messageUId isEqualToString:self.threadParentId];
    }
    return self.threadParentMessage.messageId > 0 && model.messageId == self.threadParentMessage.messageId;
}

- (void)edit_applyEditedModel:(RCMessageModel *)source toParentModel:(RCMessageModel *)target {
    RCMessageContent *editedContent = source.modifyInfo.content ?: source.content;
    if (!editedContent || !target) {
        return;
    }

    if ([target.content isKindOfClass:[RCReferenceMessage class]] &&
        [editedContent isKindOfClass:[RCReferenceMessage class]]) {
        RCReferenceMessage *oldReference = (RCReferenceMessage *)target.content;
        RCReferenceMessage *newReference = (RCReferenceMessage *)editedContent;
        if (oldReference.referMsgStatus > newReference.referMsgStatus) {
            newReference.referMsgStatus = oldReference.referMsgStatus;
        }
    }

    target.content = editedContent;
    target.objectName = source.objectName;
    target.modifyInfo = source.modifyInfo;
    target.hasChanged = source.hasChanged;
    if (source.quoteInfo) {
        target.quoteInfo = source.quoteInfo;
    }
    if (source.quoteReferencedMessage) {
        target.quoteReferencedMessage = source.quoteReferencedMessage;
    }
    if (source.quoteReferenceLoadStatus != RCQuoteReferenceLoadStatusUnknown) {
        target.quoteReferenceLoadStatus = source.quoteReferenceLoadStatus;
    }
    target.cellSize = CGSizeZero;
}

- (RCMessage *)edit_messageFromModel:(RCMessageModel *)model content:(RCMessageContent *)content {
    RCMessage *message = [[RCMessage alloc] initWithType:model.conversationType
                                                 targetId:model.targetId
                                                channelId:model.channelId
                                               direction:model.messageDirection
                                                 content:content];
    message.messageId = model.messageId;
    message.messageUId = model.messageUId;
    message.senderUserId = model.senderUserId;
    message.objectName = model.objectName;
    message.sentTime = model.sentTime;
    message.receivedTime = model.receivedTime;
    message.extra = model.extra;
    message.quoteInfo = model.quoteInfo;
    RCThreadInfo *threadInfo = [[RCThreadInfo alloc] init];
    threadInfo.parentId = model.parentId;
    threadInfo.parentStatus = model.threadParentStatus;
    threadInfo.isParent = model.isParent;
    threadInfo.hideInConversation = model.hideInConversation;
    message.threadInfo = threadInfo;
    message.hasChanged = model.hasChanged;
    return message;
}

- (void)edit_refreshThreadParentMessageWithModel:(RCMessageModel *)model {
    if (!self.isThreadMessageDetail || self.threadParentStatus != 0 || self.threadParentId.length == 0 ||
        ![model.messageUId isEqualToString:self.threadParentId] ||
        self.knownParentModel.modifyInfo.timestamp > model.modifyInfo.timestamp ||
        self.threadParentMessage.modifyInfo.timestamp > model.modifyInfo.timestamp) {
        return;
    }

    if (model.modifyInfo && model.modifyInfo.status != RCMessageModifyStatusSuccess) {
        // 仅刷新 Header 的编辑状态；保留已提交的正文和引用，失败的草稿用于重试。
        self.knownParentModel.modifyInfo = model.modifyInfo;
        self.knownParentModel.cellSize = CGSizeZero;
        [self invalidateThreadHeaderLayout];
        return;
    }

    RCMessageContent *editedContent = model.modifyInfo.content ?: model.content;
    if (!editedContent) {
        return;
    }

    RCMessage *parentMessage = self.threadParentMessage;
    if (!parentMessage) {
        parentMessage = [self edit_messageFromModel:model content:editedContent];
        self.threadParentMessage = parentMessage;
    } else {
        if ([parentMessage.content isKindOfClass:[RCReferenceMessage class]] &&
            [editedContent isKindOfClass:[RCReferenceMessage class]]) {
            RCReferenceMessage *oldReference = (RCReferenceMessage *)parentMessage.content;
            RCReferenceMessage *newReference = (RCReferenceMessage *)editedContent;
            if (oldReference.referMsgStatus > newReference.referMsgStatus) {
                newReference.referMsgStatus = oldReference.referMsgStatus;
            }
        }
        parentMessage.content = editedContent;
        parentMessage.objectName = model.objectName;
        parentMessage.senderUserId = model.senderUserId;
        parentMessage.sentTime = model.sentTime;
        parentMessage.receivedTime = model.receivedTime;
        parentMessage.extra = model.extra;
        parentMessage.hasChanged = model.hasChanged;
        if (model.quoteInfo) {
            parentMessage.quoteInfo = model.quoteInfo;
        }
        if (parentMessage.modifyInfo && model.modifyInfo) {
            parentMessage.modifyInfo.timestamp = model.modifyInfo.timestamp;
            parentMessage.modifyInfo.content = model.modifyInfo.content;
            parentMessage.modifyInfo.status = model.modifyInfo.status;
        }
    }

    if (!self.knownParentModel) {
        self.knownParentModel = [RCMessageModel modelWithMessage:parentMessage];
    }
    [self edit_applyEditedModel:model toParentModel:self.knownParentModel];
    if (self.renderedParentModel) {
        [self edit_applyEditedModel:model toParentModel:self.renderedParentModel];
    }

    for (RCMessageModel *replyModel in self.conversationDataRepository) {
        if ([replyModel.quoteInfo.messageUId isEqualToString:model.messageUId] &&
            replyModel.quoteInfo.quoteMessageStatus == RCQuoteMessageStatusDefault &&
            replyModel.quoteReferenceLoadStatus != RCQuoteReferenceLoadStatusDeleted &&
            replyModel.quoteReferenceLoadStatus != RCQuoteReferenceLoadStatusRecalled) {
            replyModel.quoteReferencedMessage = parentMessage;
            replyModel.quoteReferenceLoadStatus = RCQuoteReferenceLoadStatusLoaded;
            replyModel.cellSize = CGSizeZero;
        }
    }

    [self clearThreadReplyHeightCacheForModel:self.knownParentModel];
    self.renderedParentModel = nil;
    [self invalidateThreadHeaderLayout];
}

- (void)markThreadParentDeleted {
    [self markThreadParentDeletedAndNotify:YES];
}

- (void)markThreadParentDeletedAndNotify:(BOOL)shouldNotify {
    dispatch_main_async_safe(^{
        RCMessageModel *deletedParentModel = self.knownParentModel ?: [self parentDisplayModel];
        long deletedMessageId = self.threadParentMessage.messageId > 0
            ? self.threadParentMessage.messageId
            : deletedParentModel.messageId;
        NSString *deletedMessageUId = self.threadParentId.length > 0
            ? self.threadParentId
            : (self.threadParentMessage.messageUId ?: deletedParentModel.messageUId);
        self.threadParentStatus = 2;
        self.threadParentDeletionConfirmed = YES;
        if (self.threadParentId.length > 0) {
            [self.dataSource edit_setUIReferenceMessagesEditStatus:RCReferenceMessageStatusDeleted
                                                    forMessageUIds:@[self.threadParentId]];
            if ([self.activeReferenceInputBarView.messageModel.messageUId isEqualToString:self.threadParentId]) {
                [self cancelReference];
            }
        }
        self.threadParentMessage = nil;
        self.knownParentModel = nil;
        self.renderedParentModel = nil;
        [self refreshThreadEmptyState];
        [self invalidateThreadHeaderLayout];
        if (shouldNotify) {
            [self postThreadMessageDidDeleteNotificationWithMessageId:deletedMessageId
                                                           messageUId:deletedMessageUId
                                                                model:deletedParentModel];
        }
    });
}

- (void)rc_onThreadMessageDidDelete:(NSNotification *)notification {
    if (notification.object == self) {
        return;
    }
    NSDictionary *userInfo = notification.userInfo;
    if ([userInfo[@"conversationType"] integerValue] != self.conversationType ||
        ![userInfo[@"targetId"] isEqualToString:self.targetId] ||
        ![(userInfo[@"channelId"] ?: @"") isEqualToString:(self.channelId ?: @"")]) {
        return;
    }
    long messageId = [userInfo[@"messageId"] longValue];
    NSString *messageUId = userInfo[@"messageUId"];
    BOOL matchesParentByUId = self.threadParentId.length > 0 && [self.threadParentId isEqualToString:messageUId];
    BOOL matchesParentById = messageId > 0 &&
        (self.threadParentMessage.messageId == messageId || self.knownParentModel.messageId == messageId);
    if (matchesParentByUId || matchesParentById) {
        [self markThreadParentDeletedAndNotify:NO];
        return;
    }
    [super rc_onThreadMessageDidDelete:notification];
}

- (void)postThreadMessageDidDeleteNotificationWithMessageId:(long)messageId
                                                 messageUId:(nullable NSString *)messageUId
                                                      model:(nullable RCMessageModel *)model {
    if (messageId <= 0 && messageUId.length == 0) {
        return;
    }
    NSMutableDictionary *userInfo = [@{
        @"conversationType" : @(self.conversationType),
        @"targetId" : self.targetId ?: @"",
        @"channelId" : self.channelId ?: @"",
        @"messageId" : @(messageId)
    } mutableCopy];
    if (messageUId.length > 0) {
        userInfo[@"messageUId"] = messageUId;
    }
    if (model) {
        userInfo[@"messageModel"] = model;
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:RCKitThreadMessageDidDeleteNotification
                                                        object:self
                                                      userInfo:userInfo.copy];
}

- (void)showThreadParentDeleteFailure {
    dispatch_main_async_safe(^{
        [RCAlertView showAlertController:nil
                                 message:RCLocalizedString(@"ThreadParentDeleteFailed")
                         hiddenAfterDelay:1
                        inViewController:self];
    });
}

- (RCMessage *)threadParentDeletionMessageFromModel:(RCMessageModel *)model {
    RCMessage *message = self.threadParentMessage;
    if (![message.messageUId isEqualToString:self.threadParentId]) {
        message = nil;
    }
    if (!message) {
        message = [self edit_messageFromModel:model content:model.content];
    }
    if (message.messageUId.length == 0) {
        message.messageUId = self.threadParentId;
    }
    if (message.sentTime <= 0) {
        message.sentTime = model.sentTime;
    }
    return message;
}

- (void)deleteMessage:(RCMessageModel *)model memoryOnly:(BOOL)memoryOnly {
    if (![self isThreadParentModel:model]) {
        BOOL isDisplayedReply = [model.parentId isEqualToString:self.threadParentId] &&
            [self.util findDataIndexFromMessageList:model] != nil;
        [super deleteMessage:model memoryOnly:memoryOnly];
        if (!memoryOnly && isDisplayedReply) {
            [self postThreadMessageDidDeleteNotificationWithMessageId:model.messageId
                                                           messageUId:model.messageUId
                                                                model:model];
        }
        [self refreshThreadEmptyState];
        return;
    }

    [self.util stopVoiceMessageIfNeed:model];
    if (memoryOnly) {
        [self markThreadParentDeletedAndNotify:NO];
        return;
    }

    __weak typeof(self) weakSelf = self;
    void (^markDeleted)(void) = ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        [strongSelf markThreadParentDeleted];
    };
    long msgId = model.messageId;
    if (self.needDeleteRemoteMessage && self.threadParentId.length > 0) {
        [[RCCoreClient sharedCoreClient] getMessageByUId:self.threadParentId
                                              completion:^(RCMessage *_Nullable message) {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) {
                return;
            }
            RCMessage *delMsg = message;
            if (!delMsg || ![delMsg.messageUId isEqualToString:strongSelf.threadParentId]) {
                delMsg = [strongSelf threadParentDeletionMessageFromModel:model];
            }
            if (delMsg.messageUId.length == 0 || delMsg.sentTime <= 0) {
                [strongSelf showThreadParentDeleteFailure];
                return;
            }
            [[RCCoreClient sharedCoreClient] deleteRemoteMessage:strongSelf.conversationType
                                                        targetId:strongSelf.targetId
                                                        messages:@[ delMsg ]
                                                         success:markDeleted
                                                           error:^(RCErrorCode status) {
                __strong typeof(weakSelf) errorSelf = weakSelf;
                [errorSelf showThreadParentDeleteFailure];
            }];
        }];
        return;
    }
    [[RCCoreClient sharedCoreClient] deleteMessages:@[ @(msgId) ]
                                        completion:^(BOOL ret) {
        if (ret) {
            markDeleted();
        } else {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            [strongSelf showThreadParentDeleteFailure];
        }
    }];
}

- (void)rc_threadMessageResultDidLoad:(RCThreadMessageResult *)result {
    self.initialThreadLoadFinished = YES;
    self.initialThreadLoadSucceeded = YES;
    self.localParentLookupCompleted = YES;
    self.threadLoadInProgress = NO;
    self.threadLoadFailed = NO;
    if (self.threadWaitingForRetry) {
        self.threadWaitingForRetry = NO;
        [self.networkFailureImageView removeFromSuperview];
        self.networkFailureImageView = nil;
        self.emptyLabel.attributedText = nil;
        self.emptyLabel.textAlignment = NSTextAlignmentLeft;
        self.emptyLabel.font = [[RCKitConfig defaultConfig].font fontOfAnnotationLevel];
        self.chatSessionInputBarControl.hidden = ![RCThreadMessageManager isThreadMessageEnabled];
        self.chatSessionInputBarControl.accessibilityElementsHidden = self.chatSessionInputBarControl.hidden;
        if (!self.chatSessionInputBarControl.hidden) {
            [self.chatSessionInputBarControl containerViewSizeChangedNoAnnimation];
        }
        self.conversationMessageCollectionView.hidden = NO;
        [self logThreadRetryLayoutAtStage:@"retry.revealed"];
        self.pendingThreadRetryLayoutLog = YES;
        [self updateThreadReplyCount];
        [self.view setNeedsLayout];
    }
    [self rc_updateThreadParentWithResult:result];
}

- (void)rc_updateThreadParentWithResult:(RCThreadMessageResult *)result {
    self.deferringThreadLayoutReload = YES;
    RCMessage *parentMessage = result.parentMessage;
    BOOL hasRecallContent = [parentMessage.content isKindOfClass:[RCRecallNotificationMessage class]];
    BOOL explicitDelete = result.parentStatus == 2 && parentMessage != nil &&
        (!hasRecallContent || ((RCRecallNotificationMessage *)parentMessage.content).isDelete);
    // 查询中的“正常”或“找不到父消息”可能早于撤回通知，不能覆盖已显示的撤回状态。
    BOOL keepRecall = self.threadParentStatus == 1 && result.parentStatus != 1 && !explicitDelete;
    BOOL keepDelete = self.threadParentDeletionConfirmed && result.parentStatus != RCThreadMessageParentStatusDeleted;
    if ((!parentMessage || [parentMessage.messageUId isEqualToString:self.threadParentId]) && !keepRecall && !keepDelete) {
        self.threadParentStatus = result.parentStatus;
        if (result.parentStatus == 1) {
            [self.threadTextExpandedStates removeObjectForKey:self.threadParentId];
            if (hasRecallContent) {
                self.threadParentMessage = parentMessage;
            } else if (![self.threadParentMessage.content isKindOfClass:[RCRecallNotificationMessage class]]) {
                self.threadParentMessage = [self recallPlaceholderForParent:parentMessage ?: self.threadParentMessage];
            }
            self.knownParentModel = nil;
        } else if (result.parentStatus == 2) {
            self.threadParentDeletionConfirmed = self.threadParentDeletionConfirmed || explicitDelete;
            self.threadParentMessage = nil;
            self.knownParentModel = nil;
        } else {
            BOOL sameParent = [self.threadParentMessage.messageUId isEqualToString:parentMessage.messageUId];
            if (parentMessage.messageDirection == MessageDirection_RECEIVE && sameParent &&
                (self.threadParentMessage.receivedStatusInfo.isListened ||
                 self.knownParentModel.receivedStatusInfo.isListened ||
                 self.renderedParentModel.receivedStatusInfo.isListened)) {
                [parentMessage.receivedStatusInfo markAsListened];
            }
            self.threadParentMessage = parentMessage;
            if (parentMessage) {
                RCMessageModel *parentModel = [RCMessageModel modelWithMessage:parentMessage];
                [self restoreThreadParentReadReceiptForModel:parentModel];
                // 线程结果只带表情标记，保留同一父消息已显示的摘要，随后由现有摘要查询刷新。
                if (parentModel.hasReactions && [self rc_isThreadParentReactionModel:parentModel] &&
                    [parentModel.messageUId isEqualToString:self.knownParentModel.messageUId]) {
                    parentModel.messageReactions = self.knownParentModel.messageReactions;
                    parentModel.messageReactionNextPageToken = self.knownParentModel.messageReactionNextPageToken;
                }
                self.knownParentModel = parentModel;
                if (parentModel.quoteInfo.messageUId.length > 0) {
                    NSString *parentId = parentModel.messageUId;
                    NSString *quoteId = parentModel.quoteInfo.messageUId;
                    __weak typeof(self) weakSelf = self;
                    [RCConversationVCUtil loadQuotedMessagesForModels:@[ parentModel ]
                                                              completion:^(NSArray<RCMessageModel *> *reloadModels) {
                        __strong typeof(weakSelf) strongSelf = weakSelf;
                        if (!strongSelf || ![reloadModels containsObject:parentModel]) {
                            return;
                        }
                        [strongSelf rc_threadParentQuoteDidUpdate:parentModel
                                                          parentId:parentId
                                                           quoteId:quoteId];
                    }];
                }
            }
        }
    }
    self.renderedParentModel = nil;
    [self refreshThreadEmptyState];
    [self invalidateThreadHeaderLayout];
    self.deferringThreadLayoutReload = NO;
    if (self.threadParentStatus == RCThreadMessageParentStatusRecalled) {
        UICollectionView *collection = self.conversationMessageCollectionView;
        for (RCThreadParentHeaderView *header in [collection visibleSupplementaryViewsOfKind:UICollectionElementKindSectionHeader]) {
            [self configureParentHeader:header width:CGRectGetWidth(collection.bounds)];
        }
    }
}

- (void)rc_threadParentQuoteDidUpdate:(RCMessageModel *)model
                            parentId:(NSString *)parentId
                             quoteId:(NSString *)quoteId {
    if (self.threadParentStatus != 0 ||
        ![self.threadParentId isEqualToString:parentId] ||
        self.knownParentModel != model ||
        ![model.messageUId isEqualToString:parentId] ||
        ![model.quoteInfo.messageUId isEqualToString:quoteId]) {
        return;
    }
    model.cellSize = CGSizeZero;
    [self clearThreadReplyHeightCacheForModel:model];
    [self invalidateThreadHeaderLayout];
}

- (void)rc_threadMessageLoadDidFail:(RCErrorCode)errorCode isInitial:(BOOL)isInitial {
    [super rc_threadMessageLoadDidFail:errorCode isInitial:isInitial];
    if (!isInitial) {
        // 分页失败不刷新列表或调整位置；在原处再次拖动即可重试。
        if (self.threadPageVisible && self.viewIfLoaded.window && !self.presentedViewController) {
            [self.threadPaginationFeedback hideAnimated:NO];
            RCMBProgressHUD *feedback = [RCMBProgressHUD showHUDAddedTo:self.view animated:YES];
            feedback.mode = RCMBProgressHUDModeText;
            feedback.label.text = RCLocalizedString(@"ThreadLoadMoreFailed");
            feedback.userInteractionEnabled = NO;
            [feedback hideAnimated:YES afterDelay:1.5];
            self.threadPaginationFeedback = feedback;
        }
        return;
    }
    self.initialThreadLoadFinished = YES;
    self.threadLoadInProgress = NO;
    self.threadLoadFailed = self.conversationDataRepository.count <= 0;
    if ([self isThreadNetworkUnavailable] || errorCode == RC_NETWORK_UNAVAILABLE) {
        [self showThreadNetworkFailureState];
    }
    if (self.threadWaitingForRetry) {
        [self logThreadRetryLayoutAtStage:[NSString stringWithFormat:@"retry.failed code=%ld", (long)errorCode]];
    }
    [self refreshThreadEmptyState];
    [self invalidateThreadHeaderLayout];
}

- (void)rc_threadMessageReplyDidUpdate:(RCMessage *)reply {
    [super rc_threadMessageReplyDidUpdate:reply];
    dispatch_main_async_safe(^{
        if (![reply.threadInfo.parentId isEqualToString:self.threadParentId]) {
            return;
        }
        [self refreshThreadEmptyState];
    });
}

- (void)voiceMessageListened:(NSNotification *)notification {
    [super voiceMessageListened:notification];
    RCMessage *message = self.threadParentMessage;
    if (message.messageDirection == MessageDirection_RECEIVE &&
        RCVoiceListenedNotificationMatchesMessage(notification, message.messageId, message.messageUId)) {
        [message.receivedStatusInfo markAsListened];
    }
    RCMessageModel * __strong models[] = { self.knownParentModel, self.renderedParentModel, self.targetReplyModel };
    for (NSUInteger index = 0; index < sizeof(models) / sizeof(models[0]); index++) {
        RCMessageModel *model = models[index];
        if (model.messageDirection == MessageDirection_RECEIVE &&
            RCVoiceListenedNotificationMatchesMessage(notification, model.messageId, model.messageUId)) {
            [model.receivedStatusInfo markAsListened];
        }
    }
}

- (NSArray<RCMessageModel *> *)rrs_modelsForMessageUId:(NSString *)messageUId {
    if (![messageUId isEqualToString:self.threadParentId]) {
        return [super rrs_modelsForMessageUId:messageUId];
    }
    if (self.threadParentStatus != 0) {
        return @[];
    }
    if (!self.knownParentModel && self.threadParentMessage) {
        self.knownParentModel = [RCMessageModel modelWithMessage:self.threadParentMessage];
    }
    RCMessageModel *parent = self.knownParentModel;
    if (![parent.messageUId isEqualToString:messageUId] || parent.conversationType != self.conversationType ||
        ![parent.targetId isEqualToString:self.targetId] || parent.messageDirection != MessageDirection_SEND) {
        return @[];
    }
    RCMessageModel *rendered = self.renderedParentModel;
    return [rendered.messageUId isEqualToString:messageUId] ? @[parent, rendered] : @[parent];
}

- (void)restoreThreadParentReadReceiptForModel:(RCMessageModel *)model {
    RCMessageModel *known = self.knownParentModel;
    if (![model.messageUId isEqualToString:known.messageUId]) {
        return;
    }
    model.readReceiptInfoV5 = known.readReceiptInfoV5;
    if (known.readReceiptInfo.isReceiptRequestMessage &&
        (!model.readReceiptInfo.isReceiptRequestMessage || known.readReceiptCount > model.readReceiptCount)) {
        model.readReceiptInfo = known.readReceiptInfo;
        model.readReceiptCount = known.readReceiptCount;
    }
}

- (RCMessageModel *)rc_threadParentReactionModel {
    if (self.threadParentStatus != 0) {
        return nil;
    }
    RCMessageModel *model = self.knownParentModel ?: self.renderedParentModel;
    if (!model && self.threadParentMessage) {
        model = [RCMessageModel modelWithMessage:self.threadParentMessage];
        self.knownParentModel = model;
    }
    return model;
}

- (BOOL)rc_isThreadParentReactionModel:(RCMessageModel *)model {
    return model && self.threadParentId.length > 0 &&
        [model.messageUId isEqualToString:self.threadParentId];
}

- (void)rc_syncThreadParentReactionModelsFromModel:(RCMessageModel *)model {
    if (self.threadParentStatus != 0 || ![self rc_isThreadParentReactionModel:model]) {
        return;
    }

    RCMessageModel *knownModel = self.knownParentModel ?: model;
    self.knownParentModel = knownModel;
    NSArray<RCMessageReaction *> *reactions = model.messageReactions ?: @[];
    NSArray<RCMessageModel *> *parentModels = @[ knownModel ];
    if (self.renderedParentModel && self.renderedParentModel != knownModel) {
        parentModels = @[ knownModel, self.renderedParentModel ];
    }
    if (model != knownModel && model != self.renderedParentModel) {
        parentModels = [parentModels arrayByAddingObject:model];
    }
    for (RCMessageModel *parentModel in parentModels) {
        parentModel.messageReactions = reactions;
        parentModel.messageReactionNextPageToken = model.messageReactionNextPageToken;
        parentModel.hasReactions = reactions.count > 0;
        parentModel.cellSize = CGSizeZero;
    }
    [self clearThreadReplyHeightCacheForModel:knownModel];
    UICollectionView *collection = self.conversationMessageCollectionView;
    RCThreadParentHeaderView *header = (RCThreadParentHeaderView *)[collection
        visibleSupplementaryViewsOfKind:UICollectionElementKindSectionHeader].firstObject;
    RCMessageCell *cell = (RCMessageCell *)header.messageCell;
    if (self.deferringThreadLayoutReload || ![cell isKindOfClass:RCTextMessageCell.class] ||
        cell.model != self.renderedParentModel) {
        [self invalidateThreadHeaderLayout];
        return;
    }
    [UIView performWithoutAnimation:^{
        CGFloat oldHeight = CGRectGetHeight(cell.messageContentView.bounds);
        [cell rc_refreshMessageReactionView];
        if (CGRectGetHeight(cell.messageContentView.bounds) != oldHeight) {
            [collection.collectionViewLayout invalidateLayout];
            [collection layoutIfNeeded];
            [self.view setNeedsLayout];
        }
    }];
}

- (void)reloadMessageReactionForModel:(RCMessageModel *)model {
    [self clearThreadReplyHeightCacheForModel:model];
    if ([self rc_isThreadParentReactionModel:model]) {
        [self rc_syncThreadParentReactionModelsFromModel:model];
        return;
    }
    [super reloadMessageReactionForModel:model];
}

- (void)onMessageReactionChanged:(NSArray<RCMessageReactionEventData *> *)reactions {
    if (!RCKitConfigCenter.message.enableMessageReaction || reactions.count == 0) {
        return;
    }
    NSMutableArray<RCMessageReactionEventData *> *parentReactions = [NSMutableArray array];
    NSMutableArray<RCMessageReactionEventData *> *replyReactions = [NSMutableArray array];
    for (RCMessageReactionEventData *eventData in reactions) {
        if ([eventData.messageUId isEqualToString:self.threadParentId]) {
            [parentReactions addObject:eventData];
        } else {
            [replyReactions addObject:eventData];
        }
    }
    if (replyReactions.count > 0) {
        [super onMessageReactionChanged:replyReactions];
    }
    if (parentReactions.count > 0) {
        dispatch_main_async_safe(^{
            RCMessageModel *parentModel = [self rc_threadParentReactionModel];
            for (RCMessageReactionEventData *eventData in parentReactions) {
                if (!parentModel) {
                    break;
                }
                [self applyMessageReactionEvent:eventData
                                    operationType:eventData.operationType
                                            model:parentModel];
            }
        });
    }
}

- (void)updateMessageReactionSummaries:(NSDictionary<NSString *, NSArray<RCMessageReaction *> *> *)reactionsMap {
    for (RCMessageModel *model in self.conversationDataRepository) {
        if (reactionsMap[model.messageUId]) {
            [self clearThreadReplyHeightCacheForModel:model];
        }
    }
    [super updateMessageReactionSummaries:reactionsMap];
    NSArray<RCMessageReaction *> *parentReactions = reactionsMap[self.threadParentId];
    if (!parentReactions && ![reactionsMap.allKeys containsObject:self.threadParentId]) {
        return;
    }
    RCMessageModel *parentModel = [self rc_threadParentReactionModel];
    if (!parentModel) {
        return;
    }
    parentModel.messageReactions = parentReactions ?: @[];
    parentModel.hasReactions = parentReactions.count > 0;
    [self rc_preloadMessageReactionPreviewUserInfosForModel:parentModel];
    [self rc_syncThreadParentReactionModelsFromModel:parentModel];
}

- (RCMessageModel *)translationModelForMessageID:(NSInteger)messageId {
    RCMessageModel *model = [super translationModelForMessageID:messageId];
    if (model) {
        return model;
    }

    RCMessageModel *parentModel = self.knownParentModel;
    if (parentModel.messageId == messageId && messageId > 0) {
        return parentModel;
    }
    if (self.renderedParentModel.messageId == messageId && messageId > 0) {
        return self.renderedParentModel;
    }
    if (self.threadParentMessage.messageId == messageId && messageId > 0) {
        return parentModel ?: self.renderedParentModel ?: [self parentDisplayModel];
    }
    return nil;
}

- (void)uploadTranslationByModel:(RCMessageModel *)model {
    [self clearThreadReplyHeightCacheForModel:model];
    if (![self rc_updateThreadParentTranslationModel:model]) {
        [super uploadTranslationByModel:model];
    }
}

- (BOOL)rc_updateThreadParentTranslationModel:(RCMessageModel *)model {
    if (![self isThreadParentModel:model]) {
        return NO;
    }
    if (self.threadParentStatus != 0) {
        return YES;
    }

    RCMessageModel *knownModel = self.knownParentModel;
    if (!knownModel) {
        knownModel = model;
        self.knownParentModel = knownModel;
    }

    NSMutableArray<RCMessageModel *> *models = [NSMutableArray arrayWithObject:knownModel];
    if (self.renderedParentModel && self.renderedParentModel != knownModel) {
        [models addObject:self.renderedParentModel];
    }
    if (model && ![models containsObject:model]) {
        [models addObject:model];
    }

    for (RCMessageModel *targetModel in models) {
        targetModel.translating = model.translating;
        targetModel.translationCategory = model.translationCategory;
        if (model.isTranslated) {
            targetModel.translationString = model.translationString;
        }
        targetModel.cellSize = CGSizeZero;
        targetModel.translationSize = CGSizeZero;
        targetModel.translatingSize = CGSizeZero;
        targetModel.finalSize = CGSizeZero;
    }

    [self clearThreadReplyHeightCacheForModel:knownModel];
    [self invalidateThreadHeaderLayout];
    return YES;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (!previousTraitCollection ||
        [self.traitCollection.preferredContentSizeCategory isEqualToString:
            previousTraitCollection.preferredContentSizeCategory]) {
        return;
    }
    [self.threadReplyHeightCache removeAllObjects];
    [self.conversationMessageCollectionView.collectionViewLayout invalidateLayout];
    [self.conversationMessageCollectionView reloadData];
}

- (void)setAllowsMessageCellSelection:(BOOL)allowsMessageCellSelection {
    (void)allowsMessageCellSelection;
}

- (BOOL)allowsMessageCellSelection {
    return NO;
}

- (BOOL)shouldShowReferenceMenuItemForMessageModel:(RCMessageModel *)model {
    if ([self isThreadParentModel:model]) {
        return NO;
    }
    return [super shouldShowReferenceMenuItemForMessageModel:model];
}

- (NSArray<UIMenuItem *> *)getLongTouchMessageCellMenuList:(RCMessageModel *)model {
    return [self rc_filterThreadLongTouchMenuItems:[super getLongTouchMessageCellMenuList:model] forModel:model];
}

- (NSArray<UIMenuItem *> *)getLongTouchSTTInfoMenuList:(RCMessageModel *)model {
    return [self rc_filterThreadLongTouchMenuItems:[super getLongTouchSTTInfoMenuList:model] forModel:model];
}

- (NSArray<UIMenuItem *> *)rc_filterThreadLongTouchMenuItems:(NSArray<UIMenuItem *> *)items
                                                 forModel:(RCMessageModel *)model {
    static NSDictionary<NSString *, NSNumber *> *actionOrderMap = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSArray<NSString *> *orderedActions = @[
            NSStringFromSelector(@selector(onCopyMessage:)),
            NSStringFromSelector(@selector(stt_onCopyMessage:)),
            NSStringFromSelector(@selector(stt_onShowSTTInfo:)),
            NSStringFromSelector(@selector(stt_onHideSTTInfo:)),
            NSStringFromSelector(@selector(onDeleteMessage:)),
            NSStringFromSelector(@selector(onRecallMessage:)),
            NSStringFromSelector(@selector(onEditMessage:)),
            NSStringFromSelector(@selector(onTranslateMessageCell:)),
            NSStringFromSelector(@selector(onReferenceMessageCell:)),
            NSStringFromSelector(@selector(onMessageReactionMenuItem:))
        ];
        NSMutableDictionary<NSString *, NSNumber *> *map = [NSMutableDictionary dictionaryWithCapacity:orderedActions.count];
        [orderedActions enumerateObjectsUsingBlock:^(NSString *actionName, NSUInteger idx, BOOL *stop) {
            map[actionName] = @(idx);
        }];
        actionOrderMap = map.copy;
    });
    NSMutableArray<UIMenuItem *> *filtered = [NSMutableArray array];
    for (UIMenuItem *item in items) {
        SEL action = item.action;
        if (action == @selector(onReferenceMessageCell:) &&
            (!RCKitConfigCenter.message.enableMessageReference || [self isThreadParentModel:model])) {
            continue;
        }
        if (action && actionOrderMap[NSStringFromSelector(action)]) {
            [filtered addObject:item];
        }
    }
    return [filtered sortedArrayWithOptions:NSSortStable
                            usingComparator:^NSComparisonResult(UIMenuItem *first, UIMenuItem *second) {
        NSNumber *firstOrder = first.action ? actionOrderMap[NSStringFromSelector(first.action)] : nil;
        NSNumber *secondOrder = second.action ? actionOrderMap[NSStringFromSelector(second.action)] : nil;
        NSUInteger firstIndex = firstOrder ? firstOrder.unsignedIntegerValue : NSUIntegerMax;
        NSUInteger secondIndex = secondOrder ? secondOrder.unsignedIntegerValue : NSUIntegerMax;
        if (firstIndex < secondIndex) {
            return NSOrderedAscending;
        }
        if (firstIndex > secondIndex) {
            return NSOrderedDescending;
        }
        return NSOrderedSame;
    }];
}

- (void)didTapCellPortrait:(NSString *)userId {
    NSArray<UIViewController *> *viewControllers = self.navigationController.viewControllers;
    NSUInteger index = [viewControllers indexOfObject:self];
    if (index != NSNotFound && index > 0) {
        UIViewController *previous = viewControllers[index - 1];
        if ([previous isKindOfClass:[RCConversationViewController class]]) {
            [(RCConversationViewController *)previous didTapCellPortrait:userId];
            return;
        }
    }
    UIViewController *presenting = self.presentingViewController;
    if ([presenting isKindOfClass:[UINavigationController class]]) {
        presenting = ((UINavigationController *)presenting).viewControllers.lastObject;
    }
    if ([presenting isKindOfClass:[RCConversationViewController class]]) {
        [(RCConversationViewController *)presenting didTapCellPortrait:userId];
    }
}

- (void)rc_threadMessageCountDidUpdateWithUserInfo:(NSDictionary *)userInfo {
    if (self.threadParentId.length == 0) {
        return;
    }
    NSDictionary *countInfo = userInfo[@"countsByParentId"][self.threadParentId];
    if (!countInfo && [userInfo[@"parentId"] isEqualToString:self.threadParentId]) {
        countInfo = userInfo;
    }
    if (countInfo[@"replyCount"]) {
        [self applyThreadReplyCount:[countInfo[@"replyCount"] integerValue]];
    }
}

- (void)rc_threadMessageDataSourceDidUpdate {
    if (!self.isThreadMessageDetail) {
        return;
    }
    [self refreshThreadEmptyState];
}

- (void)rc_reloadThreadMessages {
    if (self.threadWaitingForRetry) {
        return;
    }
    self.threadLoadInProgress = YES;
    self.threadLoadFailed = NO;
    self.localParentLookupCompleted = NO;
    [self refreshThreadEmptyState];
    [super rc_reloadThreadMessages];
    [self updateThreadReplyCount];
}

- (void)stt_didUpdateMessage:(NSNotification *)notification {
    [super stt_didUpdateMessage:notification];

    RCMessageModel *sourceModel = notification.object;
    if (![sourceModel isKindOfClass:[RCMessageModel class]] ||
        sourceModel.messageUId.length == 0) {
        return;
    }

    NSArray *parentModels = @[
        self.knownParentModel ?: [NSNull null],
        self.renderedParentModel ?: [NSNull null]
    ];
    RCSpeechToTextInfo *sourceInfo = [sourceModel stt_speechToTextInfo];
    if (!sourceInfo) {
        return;
    }
    if ([self.threadParentMessage.messageUId isEqualToString:sourceModel.messageUId]) {
        RCSpeechToTextInfo *threadParentInfo = nil;
        if ([self.threadParentMessage.content isKindOfClass:[RCHQVoiceMessage class]]) {
            threadParentInfo = ((RCHQVoiceMessage *)self.threadParentMessage.content).sttInfo;
        } else if ([self.threadParentMessage.content isKindOfClass:[RCVoiceMessage class]]) {
            threadParentInfo = ((RCVoiceMessage *)self.threadParentMessage.content).sttInfo;
        }
        threadParentInfo.text = sourceInfo.text;
        threadParentInfo.status = sourceInfo.status;
        threadParentInfo.isVisible = sourceInfo.isVisible;
    }
    for (id candidate in parentModels) {
        if (![candidate isKindOfClass:[RCMessageModel class]]) {
            continue;
        }
        RCMessageModel *model = candidate;
        if ([model.messageUId isEqualToString:sourceModel.messageUId]) {
            [model stt_refreshSpeechToTextInfo:sourceInfo];
            [model stt_resetSTTViewModel];
            model.cellSize = CGSizeZero;
        }
    }
    [self invalidateThreadHeaderLayout];
}

#pragma mark - Parent Header

- (RCMessage *)recallPlaceholderForParent:(nullable RCMessage *)parentMessage {
    RCMessage *quote = self.targetReplyModel.quoteReferencedMessage;
    if ([quote.messageUId isEqualToString:self.threadParentId] && quote.conversationType == self.conversationType &&
        [quote.targetId isEqualToString:self.targetId] && [(quote.channelId ?: @"") isEqualToString:(self.channelId ?: @"")] &&
        [quote.content isKindOfClass:RCRecallNotificationMessage.class] && !((RCRecallNotificationMessage *)quote.content).isDelete) {
        return quote;
    }
    RCMessageModel *parent = parentMessage ? [RCMessageModel modelWithMessage:parentMessage] : self.knownParentModel;
    if (![parent.messageUId isEqualToString:self.threadParentId]) {
        parent = nil;
    }
    RCMessage *placeholder = [[RCMessage alloc] initWithType:self.conversationType
                                                  targetId:self.targetId
                                                 channelId:self.channelId
                                                 direction:parent ? parent.messageDirection : MessageDirection_RECEIVE
                                                   content:[RCRecallNotificationMessage new]];
    placeholder.messageId = parent.messageId;
    placeholder.messageUId = self.threadParentId;
    placeholder.senderUserId = parent.senderUserId;
    placeholder.sentTime = parent.sentTime;
    return placeholder;
}

- (BOOL)hasEarlierThreadReplies {
    return self.initialThreadLoadSucceeded && !self.dataSource.allMessagesAreLoaded && self.conversationDataRepository.count > 0;
}

- (void)configureParentHeader:(RCThreadParentHeaderView *)header width:(CGFloat)width {
    if ([self hasEarlierThreadReplies]) {
        [header configureWithMessageModel:nil messageCell:nil displayHeight:0 replyCount:0
                                 expanded:NO showsMore:NO stateText:nil toggleExpand:nil];
        return;
    }
    RCMessageModel *parentModel = [self parentDisplayModel];
    BOOL showsMore = [self parentMessageNeedsCollapse:parentModel width:width];
    CGFloat displayHeight = MAX([self threadParentHeaderHeight] - RCThreadHeaderBottomHeight, 0);
    __weak typeof(self) weakSelf = self;
    RCMessageBaseCell *cell = [self rc_messageCellForModel:parentModel width:width];
    [header configureWithMessageModel:parentModel
                         messageCell:cell
                       displayHeight:displayHeight
                          replyCount:self.threadReplyCount
                            expanded:[self threadTextExpandedForModel:parentModel]
                           showsMore:showsMore
                           stateText:[self parentStateText]
                        toggleExpand:^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        [strongSelf setThreadTextExpanded:![strongSelf threadTextExpandedForModel:parentModel]
                                  forModel:parentModel];
        [strongSelf invalidateThreadHeaderLayout];
    }];
}

- (nullable RCMessageModel *)parentDisplayModel {
    if (self.renderedParentModel) {
        return self.renderedParentModel;
    }
    RCMessage *message = self.threadParentMessage;
    BOOL recalled = self.threadParentStatus == 1;
    if (self.threadParentStatus == 2 ||
        (recalled && ![message.content isKindOfClass:[RCRecallNotificationMessage class]])) {
        return nil;
    }
    if (!message && self.knownParentModel) {
        message = [[RCMessage alloc] initWithType:self.knownParentModel.conversationType
                                        targetId:self.knownParentModel.targetId
                                       channelId:self.knownParentModel.channelId
                                       direction:self.knownParentModel.messageDirection
                                         content:self.knownParentModel.content];
        message.messageId = self.knownParentModel.messageId;
        message.messageUId = self.knownParentModel.messageUId;
        message.senderUserId = self.knownParentModel.senderUserId;
        message.sentTime = self.knownParentModel.sentTime;
        message.sentStatus = self.knownParentModel.sentStatus;
        message.needReceipt = self.knownParentModel.needReceipt;
        message.sentReceipt = self.knownParentModel.sentReceipt;
        if (self.knownParentModel.receivedStatusInfo.isListened) {
            [message.receivedStatusInfo markAsListened];
        }
    }
    if (!message && !recalled && !self.localParentLookupCompleted && self.threadParentId.length > 0) {
        self.localParentLookupCompleted = YES;
        RCMessage *localParent = [[RCCoreClient sharedCoreClient] getMessageByUId:self.threadParentId];
        BOOL sameConversation = localParent.conversationType == self.conversationType &&
            [localParent.targetId isEqualToString:self.targetId] &&
            [(localParent.channelId ?: @"") isEqualToString:(self.channelId ?: @"")];
        if (localParent && sameConversation &&
            ![localParent.content isKindOfClass:[RCRecallNotificationMessage class]]) {
            self.threadParentMessage = localParent;
            message = localParent;
        }
    }
    if (!message) {
        return nil;
    }
    // 详情页必须使用独立模型。knownParentModel 通常就是消息列表中的对象，
    // 不能直接把它改成 threadDetailStyle，否则返回列表后父消息仍会按详情页布局渲染。
    RCMessageModel *model = [RCMessageModel modelWithMessage:message];
    BOOL matchesKnownParent = self.knownParentModel &&
        ((self.knownParentModel.messageUId.length > 0 &&
          [self.knownParentModel.messageUId isEqualToString:message.messageUId]) ||
         self.knownParentModel.messageId == message.messageId);
    if (recalled) {
        model.objectName = [RCRecallNotificationMessage getObjectName];
        model.quoteInfo = nil;
        model.quoteReferenceLoadStatus = RCQuoteReferenceLoadStatusUnknown;
        model.hasReactions = NO;
        model.modifyInfo = nil;
        model.hasChanged = NO;
    } else if (matchesKnownParent) {
        if (self.knownParentModel.receivedStatusInfo.isListened) {
            [model.receivedStatusInfo markAsListened];
        }
        [self restoreThreadParentReadReceiptForModel:model];
        NSString *currentUserId = [RCCoreClient sharedCoreClient].currentUserInfo.userId;
        if (self.knownParentModel.senderUserId.length > 0 && currentUserId.length > 0) {
            model.messageDirection = [self.knownParentModel.senderUserId isEqualToString:currentUserId]
                ? MessageDirection_SEND
                : MessageDirection_RECEIVE;
        } else {
            model.messageDirection = self.knownParentModel.messageDirection;
        }
        model.senderUserId = self.knownParentModel.senderUserId;
        model.userInfo = self.knownParentModel.userInfo;
        model.extra = self.knownParentModel.extra;
        model.expansionDic = self.knownParentModel.expansionDic;
        model.messageReactions = self.knownParentModel.messageReactions;
        model.messageReactionNextPageToken = self.knownParentModel.messageReactionNextPageToken;
        model.hasReactions = self.knownParentModel.hasReactions;
        model.modifyInfo = self.knownParentModel.modifyInfo;
        model.hasChanged = self.knownParentModel.hasChanged;
        if (self.knownParentModel.quoteInfo) {
            model.quoteInfo = self.knownParentModel.quoteInfo;
        }
        model.quoteReferencedMessage = self.knownParentModel.quoteReferencedMessage;
        model.quoteReferenceLoadStatus = self.knownParentModel.quoteReferenceLoadStatus;
        model.translating = self.knownParentModel.translating;
        model.translationCategory = self.knownParentModel.translationCategory;
        if (self.knownParentModel.isTranslated) {
            model.translationString = self.knownParentModel.translationString;
        }
    }
    model.threadDetailStyle = YES;
    model.threadParentStyle = YES;
    model.isDisplayNickname = YES;
    model.isDisplayMessageTime = NO;
    model.threadReplyCount = self.threadReplyCount;
    self.renderedParentModel = model;
    return model;
}

- (NSString *)threadTextStateKeyForModel:(RCMessageModel *)model {
    if (model.messageUId.length > 0) {
        return model.messageUId;
    }
    if (model.messageId > 0) {
        return [NSString stringWithFormat:@"message-id:%ld", model.messageId];
    }
    return nil;
}

- (BOOL)threadTextExpandedForModel:(RCMessageModel *)model {
    NSString *key = [self threadTextStateKeyForModel:model];
    return key.length > 0 && self.threadTextExpandedStates[key].boolValue;
}

- (void)setThreadTextExpanded:(BOOL)expanded forModel:(RCMessageModel *)model {
    NSString *key = [self threadTextStateKeyForModel:model];
    if (key.length > 0) {
        self.threadTextExpandedStates[key] = @(expanded);
    }
}

- (NSString *)threadReplyHeightCacheKeyForModel:(RCMessageModel *)model
                                           width:(CGFloat)width
                                        expanded:(BOOL)expanded {
    NSString *stateKey = [self threadTextStateKeyForModel:model] ?: @"unidentified";
    NSString *content = [model.content isKindOfClass:[RCTextMessage class]]
        ? ((RCTextMessage *)model.content).content
        : @"";
    return [NSString stringWithFormat:@"%@|%.2f|%@|%@|%d|%d|%lu|%lu", stateKey, width,
                                      expanded ? @"expanded" : @"collapsed",
                                      self.traitCollection.preferredContentSizeCategory ?: @"",
                                      model.isDisplayMessageTime ? 1 : 0,
                                      model.isDisplayNickname ? 1 : 0,
                                      (unsigned long)content.hash,
                                      (unsigned long)model.messageReactions.count];
}

- (void)clearThreadReplyHeightCacheForModel:(RCMessageModel *)model {
    NSString *stateKey = [self threadTextStateKeyForModel:model];
    if (stateKey.length == 0) {
        return;
    }
    NSString *prefix = [stateKey stringByAppendingString:@"|"];
    for (NSString *key in self.threadReplyHeightCache.allKeys.copy) {
        if ([key hasPrefix:prefix]) {
            [self.threadReplyHeightCache removeObjectForKey:key];
        }
    }
}

- (void)toggleThreadTextForModel:(RCMessageModel *)model {
    if (!model) {
        return;
    }
    [self setThreadTextExpanded:![self threadTextExpandedForModel:model] forModel:model];
    [self clearThreadReplyHeightCacheForModel:model];
    model.cellSize = CGSizeZero;

    NSUInteger index = [self.conversationDataRepository indexOfObjectIdenticalTo:model];
    if (index == NSNotFound && model.messageUId.length > 0) {
        for (NSUInteger candidate = 0; candidate < self.conversationDataRepository.count; candidate++) {
            RCMessageModel *candidateModel = self.conversationDataRepository[candidate];
            if ([candidateModel.messageUId isEqualToString:model.messageUId]) {
                index = candidate;
                break;
            }
        }
    }
    [self.conversationMessageCollectionView.collectionViewLayout invalidateLayout];
    if (index != NSNotFound && index < self.conversationDataRepository.count) {
        NSIndexPath *indexPath = [NSIndexPath indexPathForItem:index inSection:0];
        [self.conversationMessageCollectionView performBatchUpdates:^{
            [self.conversationMessageCollectionView reloadItemsAtIndexPaths:@[ indexPath ]];
        }
                                             completion:nil];
    } else {
        [self.conversationMessageCollectionView reloadData];
    }
}

- (nullable NSString *)parentStateText {
    if (self.threadParentStatus == 2) {
        return RCLocalizedString(@"ThreadParentDeleted");
    }
    if (![self parentDisplayModel]) {
        return self.initialThreadLoadSucceeded ? RCLocalizedString(@"ThreadParentDeleted") : nil;
    }
    return nil;
}

- (CGFloat)threadParentHeaderHeight {
    if (self.threadWaitingForRetry || ![RCThreadMessageManager isThreadMessageEnabled]) {
        return 0.0;
    }
    if (!self.initialThreadLoadFinished) {
        return 1.0;
    }
    if ([self hasEarlierThreadReplies]) {
        return RCThreadDetailParentNameTop;
    }
    if ([self parentStateText].length > 0) {
        return 88.0;
    }
    RCMessageModel *parentModel = [self parentDisplayModel];
    if (!parentModel) {
        return 1.0;
    }
    CGFloat width = CGRectGetWidth(self.conversationMessageCollectionView.bounds);
    BOOL showsMore = [self parentMessageNeedsCollapse:parentModel width:width];
    CGFloat fullHeight = [self parentCellHeight:parentModel
                                          width:width
                                       expanded:[self threadTextExpandedForModel:parentModel]
                                      showsMore:showsMore];
    return MAX(fullHeight + RCThreadHeaderBottomHeight, 1.0);
}

- (CGFloat)parentCellHeight:(RCMessageModel *)model
                      width:(CGFloat)width
                   expanded:(BOOL)expanded
                  showsMore:(BOOL)showsMore {
    if (width <= 0) {
        return 1.0;
    }
    Class cellClass = [self rc_registeredMessageCellClassForModel:model];
    if (!cellClass) {
        return 80.0;
    }
    CGFloat extraHeight = [self.util referenceExtraHeight:cellClass messageModel:model];
    CGSize size = [cellClass sizeForMessageModel:model withCollectionViewWidth:width referenceExtraHeight:extraHeight];
    CGFloat height = MAX(size.height, 44.0);
    if ([cellClass isSubclassOfClass:[RCTextMessageCell class]]) {
        height = [RCTextMessageCell rc_threadParentCellHeightWithDefaultHeight:height
                                                                        model:model
                                                               containerWidth:width
                                                                     expanded:expanded
                                                                    showsMore:showsMore];
    }
    size.height = height;
    return [self sizeByAppendingMessageReactionHeight:size
                                                model:model
                                       collectionView:self.conversationMessageCollectionView].height;
}

- (BOOL)parentMessageNeedsCollapse:(RCMessageModel *)model width:(CGFloat)width {
    if (![model.content isKindOfClass:[RCTextMessage class]] || width <= 0) {
        return NO;
    }
    return [RCTextMessageCell rc_threadParentTextNeedsCollapseForModel:model containerWidth:width];
}

- (void)invalidateThreadHeaderLayout {
    id scrollPosition = [self captureConversationScrollPosition];
    self.renderedParentModel = nil;
    [self.conversationMessageCollectionView.collectionViewLayout invalidateLayout];
    if (self.deferringThreadLayoutReload) {
        [self.view setNeedsLayout];
        return;
    }
    [self.conversationMessageCollectionView reloadData];
    [self.conversationMessageCollectionView layoutIfNeeded];
    [self restoreConversationScrollPosition:scrollPosition];
    [self.view setNeedsLayout];
    [self setNeedsStatusBarAppearanceUpdate];
}

- (void)applyThreadReplyCount:(NSInteger)count {
    count = MAX(count, 0);
    if (self.threadReplyCount == count) {
        return;
    }
    self.threadReplyCount = count;
    self.renderedParentModel.threadReplyCount = count;
    [self refreshThreadEmptyState];
    if ([self hasEarlierThreadReplies]) {
        return;
    }
    // The count uses a fixed slot in the header; neither the reply cells nor the layout change.
    for (RCThreadParentHeaderView *header in [self.conversationMessageCollectionView
        visibleSupplementaryViewsOfKind:UICollectionElementKindSectionHeader]) {
        [header updateReplyCount:count];
    }
}

- (void)updateThreadReplyCount {
    [self refreshThreadEmptyState];
    NSString *parentId = [self.threadParentId copy];
    if (self.threadWaitingForRetry || ![RCThreadMessageManager isThreadMessageEnabled] || parentId.length == 0) {
        return;
    }
    RCConversationIdentifier *identifier = [[RCConversationIdentifier alloc]
        initWithConversationIdentifier:self.conversationType targetId:self.targetId channelId:self.channelId];
    [[RCThreadMessageManager sharedManager] loadCountForParentId:parentId conversationIdentifier:identifier];
}

- (BOOL)canRetryThreadMessages {
    return [RCThreadMessageManager isThreadMessageEnabled] && !self.threadLoadInProgress &&
        (self.threadWaitingForRetry || (self.conversationDataRepository.count == 0 && self.threadLoadFailed));
}

- (NSAttributedString *)networkFailurePrompt:(NSString *)text {
    UIFont *font = [UIFont systemFontOfSize:14.0];
    NSMutableAttributedString *prompt = [[NSMutableAttributedString alloc] initWithString:[text stringByAppendingString:@"\u00a0"]];
    NSTextAttachment *retry = [[NSTextAttachment alloc] init];
    retry.image = RCDynamicImage(@"thread_message_retry_img", @"thread_message_retry")
        ?: RCResourceImage(@"thread_message_retry@2x");
    retry.bounds = CGRectMake(0, round((font.capHeight - 16.0) / 2.0), 16.0, 16.0);
    [prompt appendAttributedString:[NSAttributedString attributedStringWithAttachment:retry]];
    NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
    style.alignment = NSTextAlignmentCenter;
    style.lineSpacing = 4.0;
    [prompt addAttributes:@{NSFontAttributeName: font, NSParagraphStyleAttributeName: style}
                    range:NSMakeRange(0, prompt.length)];
    return prompt;
}

- (void)refreshThreadEmptyState {
    UILabel *emptyLabel = self.emptyLabel;
    emptyLabel.textColor = RCDynamicColor(@"text_secondary_color", @"0x7C838E", @"0xFFFFFF99");
    emptyLabel.userInteractionEnabled = [self canRetryThreadMessages];
    emptyLabel.accessibilityTraits = emptyLabel.userInteractionEnabled
        ? UIAccessibilityTraitButton : UIAccessibilityTraitStaticText;
    BOOL enabled = [RCThreadMessageManager isThreadMessageEnabled];
    self.networkFailureImageView.hidden = !enabled;
    if (!enabled) {
        emptyLabel.hidden = NO;
        emptyLabel.text = RCLocalizedString(@"ThreadFeatureDisabled");
    } else if (self.threadWaitingForRetry) {
        emptyLabel.hidden = NO;
        emptyLabel.textAlignment = NSTextAlignmentCenter;
        emptyLabel.attributedText = [self networkFailurePrompt:RCLocalizedString(@"ThreadNetworkLoadFailed")];
    } else if (self.conversationDataRepository.count > 0) {
        emptyLabel.hidden = YES;
    } else if (self.threadLoadFailed) {
        emptyLabel.hidden = NO;
        emptyLabel.text = RCLocalizedString(@"ThreadLoadFailed");
    } else if (self.threadLoadInProgress) {
        emptyLabel.hidden = NO;
        emptyLabel.text = RCLocalizedString(@"ReferencedMessageLoading");
    } else if (!self.initialThreadLoadFinished || self.threadReplyCount > 0) {
        emptyLabel.hidden = YES;
    } else {
        emptyLabel.hidden = NO;
        emptyLabel.text = [NSString stringWithFormat:RCLocalizedString(@"ThreadReplyCount"), @"0"];
        emptyLabel.textColor = RCDynamicColor(@"primary_color", @"0x0047FF", @"0x4177FF");
    }
    emptyLabel.isAccessibilityElement = !emptyLabel.hidden;
    emptyLabel.accessibilityLabel = self.threadWaitingForRetry && enabled
        ? RCLocalizedString(@"ThreadNetworkLoadFailed") : emptyLabel.text;
    self.networkFailureImageView.isAccessibilityElement = self.threadWaitingForRetry && enabled;
    self.networkFailureImageView.accessibilityTraits = UIAccessibilityTraitButton;
    self.networkFailureImageView.accessibilityLabel = self.threadWaitingForRetry && enabled
        ? RCLocalizedString(@"ThreadNetworkLoadFailed") : nil;
}

#pragma mark - Empty State

- (void)didTapEmptyLabel:(UITapGestureRecognizer *)gesture {
    if (![self canRetryThreadMessages]) {
        return;
    }
    if (self.threadWaitingForRetry) {
        if ([self isThreadNetworkUnavailable]) {
            [self logThreadRetryLayoutAtStage:@"retry.offline"];
            return;
        }
        [self logThreadRetryLayoutAtStage:@"retry.tap"];
        self.threadLoadInProgress = YES;
        [self refreshThreadEmptyState];
        [super rc_reloadThreadMessages];
        return;
    }
    [self rc_reloadThreadMessages];
}

- (NSMutableDictionary<NSString *, NSNumber *> *)threadTextExpandedStates {
    if (!_threadTextExpandedStates) {
        _threadTextExpandedStates = [NSMutableDictionary dictionary];
    }
    return _threadTextExpandedStates;
}

- (NSMutableDictionary<NSString *, NSNumber *> *)threadReplyHeightCache {
    if (!_threadReplyHeightCache) {
        _threadReplyHeightCache = [NSMutableDictionary dictionary];
    }
    return _threadReplyHeightCache;
}

- (UILabel *)emptyLabel {
    if (!_emptyLabel) {
        RCThreadEmptyStateLabel *label = [[RCThreadEmptyStateLabel alloc] initWithFrame:CGRectZero];
        __weak typeof(self) weakSelf = self;
        label.retryAction = ^BOOL {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (![strongSelf canRetryThreadMessages]) {
                return NO;
            }
            [strongSelf didTapEmptyLabel:nil];
            return YES;
        };
        _emptyLabel = label;
        _emptyLabel.textColor = RCDynamicColor(@"text_secondary_color", @"0x7C838E", @"0xFFFFFF99");
        _emptyLabel.font = [[RCKitConfig defaultConfig].font fontOfAnnotationLevel];
        _emptyLabel.textAlignment = NSTextAlignmentLeft;
        _emptyLabel.numberOfLines = 0;
        _emptyLabel.userInteractionEnabled = NO;
        [_emptyLabel addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self
                                                                                  action:@selector(didTapEmptyLabel:)]];
    }
    return _emptyLabel;
}

- (RCThreadVisibilityView *)visibilityView {
    if (!_visibilityView) {
        _visibilityView = [[RCThreadVisibilityView alloc] initWithFrame:CGRectZero];
        _visibilityView.showInConversation = self.threadShowInConversation;
        __weak typeof(self) weakSelf = self;
        _visibilityView.valueChangedBlock = ^(BOOL showInConversation) {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            strongSelf.threadShowInConversation = showInConversation;
        };
    }
    return _visibilityView;
}

@end
