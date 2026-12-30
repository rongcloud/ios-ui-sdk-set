//
//  RCConversationViewController.m
//  RongIMKit
//
//  Created by xugang on 15/1/22.
//  Copyright (c) 2015年 RongCloud. All AVrights reserved.
//

#import "RCImageV2Display.h"
#import "RCConversationViewController.h"
#import "RCConversationContainerViewController+Internal.h"
#import "RCConversationListViewController.h"
#import "RCCSPullLeaveMessageCell.h"
#import "RCConversationCollectionViewHeader.h"
#import "RCFilePreviewViewController.h"
#import "RCDestructImageBrowseController.h"
#import "RCKitCommonDefine.h"
#import "RCOldMessageNotificationMessage.h"
#import "RCOldMessageNotificationMessageCell.h"
#import "RCPublicServiceImgTxtMsgCell.h"
#import "RCPublicServiceMultiImgTxtCell.h"
#import "RCRecallMessageImageView.h"
#import "RCSightMessageCell.h"
#import "RCHQVoiceMessageCell.h"
#import "RCSightSlideViewController.h"
#import "RCImageSlideController.h"
#import "RCDestructSightViewController.h"
#import "RCSystemSoundPlayer.h"
#import "RCUserInfoCacheManager.h"
#import "RCVoicePlayer.h"
#import "Voice/RCVoicePlayer+Internal.h"
#import "RongIMKitExtensionManager.h"
#import <AVFoundation/AVFoundation.h>
#import <SafariServices/SafariServices.h>
#import "RCMessageSelectionUtility.h"
#import "RCConversationViewLayout.h"
#import "RCHQVoiceMsgDownloadManager.h"
#import "RCHQVoiceMsgDownloadInfo.h"
#import "RCGIFPreviewViewController.h"
#import "RCDestructGIFPreviewViewController.h"
#import "RCCombineMessagePreviewViewController.h"
#import "RCCombineMessageUtility.h"
#import "RCActionSheetView.h"
#import "RCSelectConversationViewController.h"
#import "RCForwardManager.h"
#import "RCCombineMessageCell.h"
#import "RCReeditMessageManager.h"
#import "RCResendManager.h"
#import "RCReferenceInputBarView.h"
#import "RCReferencingView.h"
#import "RCReferenceMessageCell.h"
#import "RCConversationDataSource.h"
#import "RCConversationVCUtil.h"
#import "RCConversationVCUtil+internal.h"
#import "RCConversationVCUtil+Scroll.h"
#import "RCConversationCSUtil.h"
#import "RCKitConfig.h"
#import <RongPublicService/RongPublicService.h>
#import <RongDiscussion/RongDiscussion.h>
#import <RongCustomerService/RongCustomerService.h>
#import "RCButton.h"
#import "RCTranslationClient+Internal.h"
#import "RCMessageModel+Translation.h"
#import "RCTextTranslationMessageCell.h"
#import "RCVoiceTranslationMessageCell.h"
#import "RCTextMessageTranslatingCell.h"
#import "RCVoiceMessageTranslatingCell.h"
#import "RCLocationViewController+imkit.h"
#import "RCLocationMessage+imkit.h"
#import "RCReferencedContentView.h"
#import "RCMessageCellReferenceContentView.h"
#import "RCMessageCellReferenceContentViewRegistry.h"
#import "RCSemanticContext.h"
#import "RCIMThreadLock.h"
#import "RCStreamMessageCell.h"
#import "RCStreamUtilities.h"
#import "RCThreadMessageManager.h"
#import "RCThreadMessageDetailViewController.h"

#import "RCConversationViewController+STT.h"

#import "RCEditInputBarControl.h"
#import "RCUserListViewController.h"
#import "RCConversationViewController+Edit.h"
#import "RCConversationDataSource+Edit.h"
#import "RCMessageModel+Edit.h"
#import "RCTextPreviewView+Edit.h"
#import "RCMessageModel+RRS.h"
#import "RCBatchSubmitManager.h"
#import "RCConversationViewController+RRS.h"

#import "RCMessageReadDetailViewController.h"

#import "RCMenuItem.h"
#import "RCMenuController.h"
#import "RCMessageReactionManager.h"
#import "RCMessageReactionDetailView.h"
#import "RCMessageReactionDetailViewModel.h"
#import "RCMessageReactionPanelView.h"
#import "RCMessageModel+MessageReaction.h"
#import "RCMessageReactionEventProcessor.h"
#import "RCMessageReactionView.h"
#import <RongIMLibCore/RCMessageReactionEventData.h>
#import "RCMessageCellTool.h"

#import "RCConversationTitleView.h"
#import "RCUserOnlineStatusManager.h"
#import "RCUserOnlineStatusUtil.h"
#import "RCGroupMentionViewController.h"
#import "RCIM.h"
#define UNREAD_MESSAGE_MAX_COUNT 99
#define COLLECTION_VIEW_REFRESH_CONTROL_HEIGHT 30

extern NSString *const RCKitDispatchDownloadMediaNotification;

NSString *const RCConversationViewScrollNotification = @"RCConversationViewScrollNotification";
NSString *const RCKitReferencedMessageUId = @"referenceMessageUId";
NSUInteger const RCStreamMessageTextLimit = 10000;

static NSInteger const RCKitDefaultMessageInputLimit = 5000;
static NSInteger const RCKitConfiguredMessageInputLimit = 1500;
static NSUInteger const RCConversationMessageReactionPreviewUserLimit = 10;

static NSInteger RCKitMessageInputLimit(void) {
    return [[RCCoreClient sharedCoreClient] getAppSettings].message_size_limit > 0 ? RCKitConfiguredMessageInputLimit
                                                                                   : RCKitDefaultMessageInputLimit;
}

static BOOL RCKitIsTextWithinMessageInputLimit(NSString *text) {
    return (text ?: @"").length <= RCKitMessageInputLimit();
}

@interface RCConversationDataSource (ThreadLocationLayout)
- (BOOL)isAtLoadedThreadBottom;
- (BOOL)isAtTheBottomOfTableViewForLayout;
@end

@interface RCConversationLayoutScrollPosition : NSObject
@property (nonatomic, assign) BOOL followsBottom;
@property (nonatomic, strong) RCMessageModel *anchorMessage;
@property (nonatomic, assign) CGFloat visibleOffset;
@end

@implementation RCConversationLayoutScrollPosition
@end

@interface RCEditInputBarControl (RCConversationLayout)
- (void)containerViewSizeChanged;
@end

@interface RCTextPreviewView (RCConversationLayout)
+ (instancetype)previewForDelegate:(id<RCTextPreviewViewDelegate>)delegate inView:(UIView *)view;
@end

@interface RCConversationViewController () <
    UICollectionViewDelegate, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout, RCMessageCellDelegate,
    RCChatSessionInputBarControlDelegate, UIGestureRecognizerDelegate, UIScrollViewDelegate,
    UINavigationControllerDelegate, RCPublicServiceMessageCellDelegate, RCTypingStatusDelegate,
RCChatSessionInputBarControlDataSource, RCMessagesMultiSelectedProtocol, RCReferencingViewDelegate, RCTextPreviewViewDelegate, RCMessagesLoadProtocol, RCReadReceiptV5Delegate, RCSelectingUserDataSource, RCMessageReactionPanelViewDelegate, RCMessageReactionDetailViewDelegate, RCMessageReactionDelegate> {
    int _defaultLocalHistoryMessageCount;
    int _defaultMessageCount;
    int _defaultRemoteHistoryMessageCount;
}

@property (nonatomic, strong) RCConversationDataSource *dataSource;
@property (nonatomic, strong) RCConversationVCUtil *util;
@property (nonatomic, strong) RCConversationCSUtil *csUtil;
@property (nonatomic, copy) NSString *threadParentId;
@property (nonatomic, copy) NSString *threadLocatedMessageUId;
@property (nonatomic, assign) BOOL threadShowInConversation;
@property (nonatomic, assign) BOOL isThreadMessageDetail;
@property (atomic, assign) BOOL threadWaitingForRetry;
@property (nonatomic, strong) RCMessage *threadParentMessage;
@property (nonatomic, assign) int32_t threadParentStatus;
@property (nonatomic, assign) NSInteger threadReplyCount;
@property (nonatomic, assign) BOOL needsThreadParentLayoutRefresh;
@property (nonatomic, assign) BOOL suppressUnreadClearOnce;
@property (nonatomic, assign) BOOL threadMessageLocationCompleted;
@property (nonatomic, assign) BOOL threadShouldFollowNewIncomingMessages;
@property (nonatomic, weak) RCConversationViewController *threadSourceConversation;
@property (nonatomic, weak) RCThreadMessageDetailViewController *openedThreadDetail;

#pragma mark flag
@property (nonatomic, assign) BOOL isConversationAppear;
@property (nonatomic, assign) BOOL isTakeNewPhoto;//发送的图片是否是刚拍摄的，是拍摄的则决定是否写入相册
@property (nonatomic, assign) BOOL isContinuousPlaying;     //是否正在连续播放语音消息
@property (nonatomic, assign) NSUInteger voicePlaybackGeneration;
@property (nonatomic, assign) BOOL isTouchScrolled; /// 表示是否是触摸滚动
@property (nonatomic, assign) BOOL sendMsgAndNeedScrollToBottom;
@property (nonatomic, assign) BOOL threadShouldScrollToBottomAfterSend;
@property (nonatomic, assign) BOOL needsInputBarSafeAreaLayout;
@property (nonatomic, assign) CGSize lastConversationLayoutSize;
@property (nonatomic, assign) BOOL applyingConversationSizeLayout;
@property (nonatomic, strong) RCConversationLayoutScrollPosition *transitionScrollPosition;

#pragma mark data
@property (nonatomic, strong) NSMutableArray *typingMessageArray;
@property (nonatomic, strong) NSArray<RCExtensionMessageCellInfo *> *extensionMessageCellInfoList;
@property (nonatomic, strong) NSMutableDictionary *cellMsgDict;
@property (nonatomic, strong) RCMessageModel *currentSelectedModel;
@property (nonatomic, strong) NSMutableSet *downloadingThumbnailKeys;
@property (nonatomic, strong) NSMutableArray *needReadResponseArray;
// 正在编辑中的配置
@property (nonatomic, strong) RCEditInputBarConfig *editingInputBarConfig;
// 输入框底部最后的状态，主要用来在界面恢复显示时，处理底部键盘的弹出
@property (nonatomic, assign) KBottomBarStatus latestInputBottomBarStatus;

#pragma mark view
@property (nonatomic, strong) UITapGestureRecognizer *resetBottomTapGesture;
@property (nonatomic, strong) RCConversationCollectionViewHeader *collectionViewHeader;
@property (nonatomic, strong) RCConversationTitleView *conversationTitleView;
@property (nonatomic, strong) RCReferenceInputBarView *activeReferenceInputBarView;

#pragma mark 通用
@property (nonatomic, copy) NSString *navigationTitle;
@property (nonatomic, strong) NSArray<UIBarButtonItem *> *leftItemsBeforeMultiSelect;
@property (nonatomic, assign) BOOL hasMultiSelectNavigationItems;
@property (nonatomic, strong) NSArray<UIBarButtonItem *> *splitConversationBackItems;
@property (nonatomic, assign) BOOL splitConversationHidesBackButton;
@property (nonatomic, assign) BOOL previousConversationHidesBackButton;
@property (nonatomic, strong) NSArray<UIBarButtonItem *> *rightBarButtonItems;
@property (nonatomic, strong) RCIMThreadLock *threadLock;
@property (nonatomic, strong) RCBatchSubmitManager *readReceiptBatchManager; // 已读回执批量提交管理器
@property (nonatomic, strong) RCMessageReactionPanelView *messageReactionPanelView;
@property (nonatomic, strong) RCMessageReactionDetailView *messageReactionDetailView;
@property (nonatomic, strong) RCMessageReactionDetailViewModel *messageReactionDetailViewModel;
@property (nonatomic, strong) RCMessageModel *messageReactionDetailModel;
@property (nonatomic, strong) RCMessageReactionEventProcessor *messageReactionEventProcessor;
@property (nonatomic, weak) UINavigationController *observedPopNavigationController;
@end

static NSString *const rcUnknownMessageCellIndentifier = @"rcUnknownMessageCellIndentifier";
static NSString *const rcMessageBaseCellIndentifier = @"rcMessageBaseCellIndentifier";

#pragma clang diagnostic ignored "-Wincomplete-implementation"
@implementation RCConversationViewController
#pragma mark - LifeCycle
- (id)initWithConversationType:(RCConversationType)conversationType targetId:(NSString *)targetId {
    self = [super init];
    if (self) {
        self.conversationType = conversationType;
        self.targetId = targetId;
    }
    return self;
}

- (id)initWithCoder:(NSCoder *)aDecoder {
    self = [super initWithCoder:aDecoder];
    if (self) {
        [self rcinit];
    }
    return self;
}

- (id)initWithNibName:(NSString *)nibNameOrNil bundle:(NSBundle *)nibBundleOrNil {
    self = [super initWithNibName:nibNameOrNil bundle:nibBundleOrNil];
    if (self) {
        [self rcinit];
    }
    return self;
}

- (void)rcinit {
    self.threadLock = [RCIMThreadLock new];
    self.isConversationAppear = NO;
    /* 先假设所有消息都已加载完，Header 的 Size.height 为 0，
            如果服务返回还有消息，修改 Header 的 Size.height 为 30*/
    self.conversationDataRepository = [[NSMutableArray alloc] init];
    self.conversationMessageCollectionView = nil;

    self.displayUserNameInCell = YES;
    self.defaultHistoryMessageCountOfChatRoom = 10;
    self.enableContinuousReadUnreadVoice = YES;
    self.typingMessageArray = [[NSMutableArray alloc] init];
    self.cellMsgDict = [[NSMutableDictionary alloc] init];
    self.needReadResponseArray = [NSMutableArray array];
    self.csEvaInterval = 60;
    self.isContinuousPlaying = NO;
    [[RCMessageSelectionUtility sharedManager] setMultiSelect:NO];
    
    self.dataSource = [[RCConversationDataSource alloc] init:self];
    self.dataSource.loadDelegate = self;
    self.util = [[RCConversationVCUtil alloc] init:self];
    self.csUtil = [[RCConversationCSUtil alloc] init:self];
    self.enableUnreadMentionedIcon = YES;
    self.defaultMessageCount = 10;
    self.threadShowInConversation = YES;
    self.threadParentStatus = 0;
    // 5.6.3 修改为默认删除服务端消息
    self.needDeleteRemoteMessage = YES;
    
    // 初始化已读回执批量提交管理器
    [self setupReadReceiptBatchManager];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    //-----
    // Do any additional setup after loading the view.
    // self.edgesForExtendedLayout = UIRectEdgeBottom | UIRectEdgeTop;
    if (RC_IOS_SYSTEM_VERSION_GREATER_THAN_OR_EQUAL_TO(@"7.0")) {
        // 左滑返回 和 按住事件冲突
        self.extendedLayoutIncludesOpaqueBars = YES;
        self.automaticallyAdjustsScrollViewInsets = NO;
    }
    [self initializedSubViews];
    [self registerAllInternalClass];
    [self registerCustomCellsAndMessages];
    [self registerNotification];

    [RCMessageSelectionUtility sharedManager].delegate = self;

#if __IPHONE_OS_VERSION_MAX_ALLOWED > __IPHONE_10_3
    if (@available(iOS 11.0, *)) {
        self.additionalSafeAreaInsets = UIEdgeInsetsMake(-[self getSafeAreaExtraBottomHeight], 0, 0, 0);
    }
#endif
    [[RCSystemSoundPlayer defaultPlayer] setIgnoreConversationType:self.conversationType targetId:self.targetId];
    [self updateDraftBeforeViewAppear];
    [self setNavigationItem];
    
    [self registerSectionHeaderView];
    [[RCCoreClient sharedCoreClient] addMessageReactionDelegate:self];
    if (!RCKitConfigCenter.message.enableDestructMessage) {
        [self.chatSessionInputBarControl.pluginBoardView removeItemWithTag:PLUGIN_BOARD_ITEM_DESTRUCT_TAG];
    }
    [self.chatSessionInputBarControl.pluginBoardView removeItemWithTag:PLUGIN_BOARD_ITEM_TRANSFER_TAG];
    
    Class cls = NSClassFromString(@"RCTranslationClient");
    if (cls && [cls respondsToSelector:@selector(sharedInstance)]) {// 添加翻译监听
        id obj = [[cls class] sharedInstance];
        if ([obj respondsToSelector:@selector(addTranslationDelegate:)]) {
            [obj addTranslationDelegate:self];
        }
    }
    if (self.disableSystemEmoji) {
        [self disableSystemDefaultEmoji];
    }
    
    // 更新导航栏标题的在线状态
    [self updateNavigationTitleOnlineStatus];
}

- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    UIEdgeInsets insets = [self conversationSafeAreaInsets];
    self.messageSelectionToolbar.frame =
        CGRectMake(insets.left,
                   self.view.bounds.size.height - RC_ChatSessionInputBar_Height - insets.bottom,
                   MAX(0, self.view.bounds.size.width - insets.left - insets.right),
                   RC_ChatSessionInputBar_Height);
}

- (void)viewSafeAreaInsetsDidChange {
    if (@available(iOS 11.0, *)) {
        [super viewSafeAreaInsetsDidChange];
    }
    self.needsInputBarSafeAreaLayout = YES;
    [self.view setNeedsLayout];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self updateSplitConversationBackButton];
    [self updateConversationSafeAreaLayout];
    [self updateUnreadMessageIndicatorFrames];
    RCTextPreviewView *textPreview = [RCTextPreviewView previewForDelegate:self inView:self.view.window];
    [textPreview setNeedsLayout];
    [textPreview layoutIfNeeded];
    if (self.messageReactionPanelView.superview) {
        self.messageReactionPanelView.topLimitInset =
            [self messageReactionTopLimitInsetInView:self.messageReactionPanelView.superview];
    }
}

- (void)updateSplitConversationBackButton {
    RCConversationContainerViewController *container = [RCConversationContainerViewController containerForViewController:self];
    if (self.observedPopNavigationController) {
        [self updatePopGestureObservationForContainer:container];
    }
    BOOL hideBack = container.isExpanded && container.currentConversationViewController == self &&
        self.navigationController.viewControllers.firstObject == self;
    if (!hideBack && !self.splitConversationHidesBackButton) {
        return;
    }
    NSArray<UIBarButtonItem *> *items = [self conversationLeftItems];
    NSIndexSet *backIndexes = [self conversationBackButtonIndexesInItems:items];
    if (hideBack) {
        if (!self.splitConversationHidesBackButton) {
            self.previousConversationHidesBackButton = self.navigationItem.hidesBackButton;
            self.splitConversationHidesBackButton = YES;
        }
        self.navigationItem.hidesBackButton = YES;
        if (!backIndexes.count) {
            return;
        }
        self.splitConversationBackItems = [items objectsAtIndexes:backIndexes];
        NSMutableArray *remaining = [items mutableCopy];
        [remaining removeObjectsAtIndexes:backIndexes];
        items = remaining;
    } else {
        self.splitConversationHidesBackButton = NO;
        self.navigationItem.hidesBackButton = self.previousConversationHidesBackButton;
        NSArray *hiddenItems = self.splitConversationBackItems;
        self.splitConversationBackItems = nil;
        if (backIndexes.count || !hiddenItems.count) {
            return;
        }
        items = [hiddenItems arrayByAddingObjectsFromArray:items ?: @[]];
    }
    if (self.hasMultiSelectNavigationItems) {
        self.leftItemsBeforeMultiSelect = items;
    } else {
        self.navigationItem.leftBarButtonItems = items;
    }
}

- (NSArray<UIBarButtonItem *> *)conversationLeftItems {
    return self.hasMultiSelectNavigationItems ? self.leftItemsBeforeMultiSelect : self.navigationItem.leftBarButtonItems;
}

- (NSIndexSet *)conversationBackButtonIndexesInItems:(NSArray<UIBarButtonItem *> *)items {
    return [items indexesOfObjectsPassingTest:^BOOL(UIBarButtonItem *item, NSUInteger index, BOOL *stop) {
        if (item.target == self && (item.action == @selector(leftBarButtonItemPressed:) ||
                                   item.action == @selector(customerServiceLeftCurrentViewController))) {
            return YES;
        }
        if (![item.customView isKindOfClass:UIControl.class]) {
            return NO;
        }
        NSArray *actions = [(UIControl *)item.customView actionsForTarget:self forControlEvent:UIControlEventTouchUpInside];
        return [actions containsObject:NSStringFromSelector(@selector(leftBarButtonItemPressed:))] ||
            [actions containsObject:NSStringFromSelector(@selector(customerServiceLeftCurrentViewController))];
    }];
}

- (void)refreshConversationBackItems {
    NSArray *backItems = [self getLeftBackButton];
    RCConversationContainerViewController *container = [RCConversationContainerViewController containerForViewController:self];
    if (container.currentConversationViewController != self || self.navigationController.viewControllers.firstObject != self) {
        self.navigationItem.leftBarButtonItems = backItems;
        return;
    }
    NSMutableArray *items = [[self conversationLeftItems] mutableCopy];
    [items removeObjectsAtIndexes:[self conversationBackButtonIndexesInItems:items]];
    if (self.splitConversationHidesBackButton) {
        self.splitConversationBackItems = backItems;
        self.navigationItem.leftBarButtonItems = items;
    } else {
        self.navigationItem.leftBarButtonItems = [backItems arrayByAddingObjectsFromArray:items ?: @[]];
    }
}

- (void)viewWillTransitionToSize:(CGSize)size
       withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator {

    // 系统改变消息区尺寸后，原来的贴底状态和阅读锚点可能已无法恢复。
    self.transitionScrollPosition = [self captureConversationScrollPosition];
    [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];

    [coordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> context) {
    }
        completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
            [self layoutSubview:self.view.bounds.size];
            self.transitionScrollPosition = nil;
        }];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self applyThreadConversationChromeIfNeeded];
    [self refreshThreadParentLayoutsIfNeeded];
    [self edit_viewWillAppear:animated];
    [self.dataSource refreshQuoteReferences];
    
    //系统会话，没有输入框,无法根据输入框回调滚动，查看消息没有滚动到最底部
    if (!self.chatSessionInputBarControl && [self.dataSource isAtTheBottomOfTableView] &&
        self.locatedMessageSentTime == 0 && ![self rc_isThreadMessageLocationProtected]) {
        [self.conversationMessageCollectionView performBatchUpdates:^{
            [self.conversationMessageCollectionView reloadData];
        } completion:^(BOOL finished) {
            [self scrollToBottomAnimated:NO];
        }];
    }
    
    self.navigationController.interactivePopGestureRecognizer.delaysTouchesBegan = NO;
    [self updatePopGestureObservationForContainer:[RCConversationContainerViewController containerForViewController:self]];

    [self.conversationMessageCollectionView addGestureRecognizer:self.resetBottomTapGesture];
    
    // 如果正在编辑模式，不调用正常输入框的生命周期，避免状态冲突
    if (![self edit_isMessageEditing]) {
        [self.chatSessionInputBarControl containerViewWillAppear];
    }
    
    [[RCSystemSoundPlayer defaultPlayer] setIgnoreConversationType:self.conversationType targetId:self.targetId];
    
    [[RongIMKitExtensionManager sharedManager] extensionViewWillAppear:self.conversationType
                                                              targetId:self.targetId
                                                         extensionView:self.extensionView];
    if(self.placeholderLabel) {
        [self.placeholderLabel removeFromSuperview];
        [self.chatSessionInputBarControl.inputTextView addSubview:self.placeholderLabel];
        self.placeholderLabel.hidden = self.chatSessionInputBarControl.draft.length > 0;
    }
}

- (void)applyThreadConversationChromeIfNeeded {
    if (![RCThreadMessageManager isThreadMessageEnabled] || !self.isThreadMessageDetail) {
        return;
    }
    UIColor *backgroundColor = RCDynamicColor(@"thread_detail_background_color", @"0xF3F6F9", @"0x191A1F");
    self.view.backgroundColor = backgroundColor;
    self.conversationMessageCollectionView.backgroundColor = backgroundColor;
    if (@available(iOS 13.0, *)) {
        UINavigationBarAppearance *appearance = [[UINavigationBarAppearance alloc] init];
        [appearance configureWithOpaqueBackground];
        appearance.backgroundColor = backgroundColor;
        appearance.shadowColor = UIColor.clearColor;
        self.navigationItem.standardAppearance = appearance;
        self.navigationItem.scrollEdgeAppearance = appearance;
        self.navigationItem.compactAppearance = appearance;
    }
    UIButton *backButton = (UIButton *)self.navigationItem.leftBarButtonItems.firstObject.customView;
    if ([backButton isKindOfClass:[UIButton class]]) {
        backButton.imageEdgeInsets = UIEdgeInsetsMake(0, -8, 0, 8);
    }
    if (self.chatSessionInputBarControl.inputContainerView.threadInputBarStyle != YES) {
        self.chatSessionInputBarControl.inputContainerView.threadInputBarStyle = YES;
        [self.chatSessionInputBarControl.inputContainerView
            setInputBarStyle:RC_CHAT_INPUT_BAR_STYLE_SWITCH_CONTAINER_EXTENTION];
    }
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    DebugLog(@"%s======%@", __func__, self);
    self.isConversationAppear = YES;
    [self refreshThreadParentLayoutsIfNeeded];
    [self edit_viewDidAppear:animated];
    
    [self sendGroupReadReceiptResponseForCache];
   
    // 如果正在编辑模式，不调用正常输入框的生命周期，避免状态冲突
    if (![self edit_isMessageEditing]) {
        [self.chatSessionInputBarControl containerViewDidAppear];
    }
    if (!self.openedThreadDetail) {
        [self updateDraftAfterViewAppear];
    }
    
    self.navigationTitle = [self currentNavigationTitle];
    
    [[RCCoreClient sharedCoreClient] setRCTypingStatusDelegate:self];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.isMovingFromParentViewController || self.isBeingDismissed || self.navigationController.isBeingDismissed) {
        [[RCTextPreviewView previewForDelegate:self inView:self.view.window] removeFromSuperview];
    }
    [self dismissMessageReactionPanelsIfNeeded];
    BOOL shouldClearUnread = !self.isThreadMessageDetail && !self.suppressUnreadClearOnce && !self.openedThreadDetail;
    if (shouldClearUnread) {
        [self.util syncReadStatus];
    }
    self.observedPopNavigationController = nil;
    
    [self.conversationMessageCollectionView removeGestureRecognizer:self.resetBottomTapGesture];
    [[RCSystemSoundPlayer defaultPlayer] resetIgnoreConversation];
    [self stopPlayingVoiceMessage];
    self.isConversationAppear = NO;
    self.suppressUnreadClearOnce = NO;
    if (shouldClearUnread) {
        [self clearConversationUnreadStatus];
    }

    [self.chatSessionInputBarControl cancelVoiceRecord];
    [[RCCoreClient sharedCoreClient] setRCTypingStatusDelegate:nil];
    
    // 恢复标题
    [self setNavigationTitle:self.navigationTitle];
    
    // 如果正在编辑模式，不调用正常输入框的生命周期，避免状态冲突
    if (![self edit_isMessageEditing]) {
        // 非编辑模式，才需处理普通输入框的草稿
        [self.util saveDraftIfNeed];
        
        [self.chatSessionInputBarControl containerViewWillDisappear];
    }
    [[RongIMKitExtensionManager sharedManager] extensionViewWillDisappear:self.conversationType targetId:self.targetId];
    
    // 保存编辑状态（被动离开场景）
    [self edit_saveCurrentEditStateIfNeeded];
    [self edit_viewWillDisappear:animated];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (!self.navigationController || ![self.navigationController.viewControllers containsObject:self]) {
        [self.dataSource cancelAppendMessageQueue];
    }
    RCConversationViewController *sourceConversation = self.threadSourceConversation;
    if (sourceConversation) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [sourceConversation handleReturnFromThreadDetail:self];
        });
    }
}

- (BOOL)isConversationAppear {
    return _isConversationAppear && !self.openedThreadDetail;
}

- (void)didReceiveMemoryWarning {
    [super didReceiveMemoryWarning];
    
    // 保存编辑状态（内存警告场景）
    [self edit_saveCurrentEditStateIfNeeded];
}

- (void)didMoveToParentViewController:(UIViewController *)parent{
    [super didMoveToParentViewController:parent];
    if (!parent){
        [self quitConversationViewAndClear];
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [[RCCoreClient sharedCoreClient] removeMessageReactionDelegate:self];
    [self quitConversationViewAndClear];
    [[RCReeditMessageManager defaultManager] resetAndInvalidateTimer];
    [self.csUtil stopCSTimer];
    DebugLog(@"%s======%@", __func__, self);
}

#pragma mark - Register Message
- (void)registerCustomCellsAndMessages {
    
}
- (void)registerAllInternalClass {
    //常见消息
    [self registerClass:[RCTextMessageCell class] forMessageClass:[RCTextMessage class]];
    [self registerClass:[RCImageMessageCell class] forMessageClass:[RCImageMessage class]];
    [self registerClass:[RCImageMessageCell class] forMessageClass:RCImageV2Message.class];
    [self registerClass:[RCGIFMessageCell class] forMessageClass:[RCGIFMessage class]];
    [self registerClass:[RCCombineMessageCell class] forMessageClass:[RCCombineMessage class]];
    [self registerClass:[RCVoiceMessageCell class] forMessageClass:[RCVoiceMessage class]];
    [self registerClass:[RCHQVoiceMessageCell class] forMessageClass:[RCHQVoiceMessage class]];
    [self registerClass:[RCRichContentMessageCell class] forMessageClass:[RCRichContentMessage class]];
    [self registerClass:[RCFileMessageCell class] forMessageClass:[RCFileMessage class]];
    [self registerClass:[RCReferenceMessageCell class] forMessageClass:[RCReferenceMessage class]];
    [self registerClass:[RCSightMessageCell class] forMessageClass:[RCSightMessage class]];
    [self registerClass:[RCTipMessageCell class] forMessageClass:[RCInformationNotificationMessage class]];
    [self registerClass:[RCTipMessageCell class] forMessageClass:[RCDiscussionNotificationMessage class]];
    [self registerClass:[RCTipMessageCell class] forMessageClass:[RCGroupNotificationMessage class]];
    [self registerClass:[RCTipMessageCell class] forMessageClass:[RCRecallNotificationMessage class]];
    [self registerClass:[RCStreamMessageCell class] forMessageClass:[RCStreamMessage class]];

    [self registerClass:[RCCSPullLeaveMessageCell class] forMessageClass:[RCCSPullLeaveMessage class]];

    [self registerClass:[RCPublicServiceMultiImgTxtCell class]
        forMessageClass:[RCPublicServiceMultiRichContentMessage class]];
    [self registerClass:[RCPublicServiceImgTxtMsgCell class] forMessageClass:[RCPublicServiceRichContentMessage class]];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    [self registerClass:[RCUnknownMessageCell class] forCellWithReuseIdentifier:rcUnknownMessageCellIndentifier];
#pragma clang diagnostic pop
    [self registerClass:[RCOldMessageNotificationMessageCell class]
        forMessageClass:[RCOldMessageNotificationMessage class]];
    [self registerClass:[RCMessageBaseCell class] forCellWithReuseIdentifier:rcMessageBaseCellIndentifier];
    //注册 Extention 消息，如 callkit 的
    self.extensionMessageCellInfoList =
        [[RongIMKitExtensionManager sharedManager] getMessageCellInfoList:self.conversationType targetId:self.targetId];
    for (RCExtensionMessageCellInfo *cellInfo in self.extensionMessageCellInfoList) {
        [self registerClass:cellInfo.messageCellClass forMessageClass:cellInfo.messageContentClass];
    }
    
    [self customRegisterClass:[RCTextTranslationMessageCell class]
                      withKey:RCTextTranslationMessageCellIdentifier];
  
    [self customRegisterClass:[RCTextMessageTranslatingCell class]
                      withKey:RCTextTranslatingMessageCellIdentifier];
    [self customRegisterClass:[RCVoiceMessageTranslatingCell class]
                      withKey:RCVoiceTranslatingMessageCellIdentifier];
    [self customRegisterClass:[RCVoiceTranslationMessageCell class]
                      withKey:RCVoiceTranslationMessageCellIdentifier];
}

- (void)registerClass:(Class)cellClass forMessageClass:(Class)messageClass {
    [self.conversationMessageCollectionView registerClass:cellClass
                               forCellWithReuseIdentifier:[messageClass getObjectName]];
    [self.cellMsgDict setObject:cellClass forKey:[messageClass getObjectName]];
}

- (void)registerMessageCellReferenceContentViewClass:(Class)viewClass forMessageClass:(Class)messageClass {
    [RCMessageCellReferenceContentViewRegistry registerContentViewClass:viewClass forMessageClass:messageClass];
}

- (BOOL)shouldShowReferenceMenuItemForMessageModel:(RCMessageModel *)messageModel {
    NSString *objectName = messageModel.objectName;
    if (objectName.length <= 0) {
        objectName = [[messageModel.content class] getObjectName];
    }
    if (objectName.length <= 0) {
        return NO;
    }
    NSArray<NSString *> *defaultReferenceableTypes = @[
        [RCTextMessage getObjectName], [RCImageMessage getObjectName], [RCImageV2Message getObjectName],
        [RCFileMessage getObjectName], [RCRichContentMessage getObjectName], [RCReferenceMessage getObjectName]
    ];
    return [defaultReferenceableTypes containsObject:objectName];
}

- (nullable RCReferenceInputBarView *)referenceInputBarViewForMessageModel:(RCMessageModel *)messageModel {
    return nil;
}

- (void)cancelReference {
    if (self.activeReferenceInputBarView) {
        [self dismissReferencingView:self.referencingView];
    }
}

- (void)messageCellReferenceContentView:(RCMessageCellReferenceContentView *)referenceContentView
                       didPerformAction:(NSString *)action
                                  extra:(nullable NSDictionary *)extra {
}

- (void)customRegisterClass:(Class)cellClass withKey:(NSString *)key {
    if (!cellClass || !key) {
        return;
    }
    [self.conversationMessageCollectionView registerClass:cellClass
                               forCellWithReuseIdentifier:key];
    [self.cellMsgDict setObject:cellClass forKey:key];
}

- (void)registerClass:(Class)cellClass forCellWithReuseIdentifier:(NSString *)identifier {
    [self.conversationMessageCollectionView registerClass:cellClass forCellWithReuseIdentifier:identifier];
}

#pragma mark - UI 显示
- (void)initializedSubViews {
    // 初始化控件
    [self createChatSessionInputBarControl];
    [self createConversationMessageCollectionView];
    
    self.view.backgroundColor = RCDynamicColor(@"auxiliary_background_1_color", @"0xf5f6f9", @"0x1c1c1c");
    [self.view addSubview:self.conversationMessageCollectionView];
}

- (void)createChatSessionInputBarControl {
    if (!self.chatSessionInputBarControl && self.conversationType != ConversationType_SYSTEM) {
        self.chatSessionInputBarControl = [[RCChatSessionInputBarControl alloc]
                                       initWithFrame:CGRectMake(0, self.view.bounds.size.height - RC_ChatSessionInputBar_Height -
                                                                       [self getSafeAreaExtraBottomHeight],
                                                                self.view.bounds.size.width, RC_ChatSessionInputBar_Height)
                                   withContainerView:self.view
                                         controlType:RCChatSessionInputBarControlDefaultType
                                        controlStyle:RC_CHAT_INPUT_BAR_STYLE_SWITCH_CONTAINER_EXTENTION
                                    defaultInputType:self.defaultInputType];

        self.chatSessionInputBarControl.conversationType = self.conversationType;
        self.chatSessionInputBarControl.targetId = self.targetId;
        self.chatSessionInputBarControl.delegate = self;
        self.chatSessionInputBarControl.dataSource = self;
        [self.view addSubview:self.chatSessionInputBarControl];
        
        // 初始化编辑控件
        [self edit_createEditBarControl];
    }
}



- (void)createConversationMessageCollectionView {
    if (!self.conversationMessageCollectionView) {
        CGRect _conversationViewFrame = self.view.bounds;
        CGFloat _conversationViewFrameY = [self conversationMessageCollectionViewTopOffset];
        CGFloat _conversationViewFrameBottom = self.chatSessionInputBarControl
                                                   ? CGRectGetMinY(self.chatSessionInputBarControl.frame)
                                                   : CGRectGetHeight(self.view.bounds);
        if (!isfinite(_conversationViewFrameBottom)) {
            _conversationViewFrameBottom = CGRectGetHeight(self.view.bounds);
        }
        _conversationViewFrame.origin.y = _conversationViewFrameY;
        _conversationViewFrame.size.height = MAX(_conversationViewFrameBottom - _conversationViewFrameY, 0);
        self.dataSource.customFlowLayout.sectionInset = UIEdgeInsetsMake(20, 0, 0, 0);
        self.conversationMessageCollectionView =
            [[RCBaseCollectionView alloc] initWithFrame:_conversationViewFrame collectionViewLayout:self.dataSource.customFlowLayout];
        UIColor *color = RCDynamicColor(@"auxiliary_background_1_color", @"0xf5f6f9", @"0x111111");
        [self.conversationMessageCollectionView setBackgroundColor:color];
        self.conversationMessageCollectionView.showsHorizontalScrollIndicator = NO;
        self.conversationMessageCollectionView.alwaysBounceVertical = YES;

        self.conversationMessageCollectionView.dataSource = self;
        self.conversationMessageCollectionView.delegate = self;
    }
}

- (CGFloat)conversationMessageCollectionViewTopOffset {
    if (RC_IOS_SYSTEM_VERSION_LESS_THAN(@"7.0")) {
        return 0;
    }

    CGFloat topOffset = 0;
#if __IPHONE_OS_VERSION_MAX_ALLOWED > __IPHONE_10_3
    if (@available(iOS 11.0, *)) {
        UIWindow *window = self.view.window;
        topOffset = self.view.safeAreaInsets.top;
        UINavigationBar *navigationBar = self.navigationController.navigationBar;
        BOOL showsNavigationBar = navigationBar && !self.navigationController.navigationBarHidden && !navigationBar.hidden;
        if (showsNavigationBar && (!window || navigationBar.window == window)) {
            CGRect barFrame = window ? [navigationBar convertRect:navigationBar.bounds toView:self.view] : navigationBar.frame;
            CGFloat navigationBarBottom = CGRectGetMaxY(barFrame);
            if (isfinite(navigationBarBottom)) {
                topOffset = MAX(topOffset, navigationBarBottom);
            }
        }
        if (!window) {
            CGFloat estimatedTop = [RCKitUtility getWindowSafeAreaInsets].top;
            if (showsNavigationBar) {
                estimatedTop += CGRectGetHeight(navigationBar.bounds);
            }
            if (isfinite(estimatedTop)) {
                topOffset = MAX(topOffset, estimatedTop);
            }
        }
    } else
#endif
    {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        CGRect statusBarFrame = [UIApplication sharedApplication].statusBarFrame;
#pragma clang diagnostic pop
        if (!CGRectIsNull(statusBarFrame) && !CGRectIsInfinite(statusBarFrame)) {
            topOffset = CGRectGetMaxY(statusBarFrame) + CGRectGetHeight(self.navigationController.navigationBar.bounds);
        }
    }

    if (!isfinite(topOffset)) {
        return 0;
    }
    return MIN(MAX(topOffset, 0), CGRectGetHeight(self.view.bounds));
}

// 更新会话容器布局
- (void)layoutSubview:(CGSize)size {
    self.needsInputBarSafeAreaLayout = YES;
    [self updateConversationSafeAreaLayout];
}

- (UIEdgeInsets)conversationSafeAreaInsets {
    if (@available(iOS 11.0, *)) {
        return self.view.safeAreaInsets;
    }
    return UIEdgeInsetsZero;
}

- (void)updateConversationSafeAreaLayout {
    // 输入栏 frame 回调会调整消息区；整轮更新期间需防止重入及回调中的自动贴底。
    if (self.applyingConversationSizeLayout) {
        return;
    }
    CGSize size = self.view.bounds.size;
    BOOL sizeChanged = !CGSizeEqualToSize(size, self.lastConversationLayoutSize);
    UIEdgeInsets insets = [self conversationSafeAreaInsets];
    CGFloat effectiveMessageWidth = MAX(0, size.width - insets.left - insets.right);
    CGFloat widthMagnitude = MAX(1.0, MAX(fabs(effectiveMessageWidth),
                                           CGRectGetWidth(self.conversationMessageCollectionView.bounds)));
    CGFloat widthTolerance = 8.0 * CGFLOAT_EPSILON * widthMagnitude;
    BOOL messageWidthChanged =
        fabs(CGRectGetWidth(self.conversationMessageCollectionView.bounds) - effectiveMessageWidth) > widthTolerance;
    self.lastConversationLayoutSize = size;
    // 转场期间复用变化前的快照，直到输入栏和消息区的最终尺寸都已应用。
    RCConversationLayoutScrollPosition *scrollPosition = self.transitionScrollPosition;
    if (!scrollPosition && (sizeChanged || messageWidthChanged)) {
        scrollPosition = [self captureConversationScrollPosition];
    }

    self.applyingConversationSizeLayout = YES;
    // 避免消息重排和位置恢复继承转场动画，在转场结束后再次移动消息。
    [UIView performWithoutAnimation:^{
        [self updateConversationContentLayoutForSizeChange:sizeChanged];
        if (scrollPosition) {
            [self restoreConversationScrollPosition:scrollPosition];
        }
    }];
    self.applyingConversationSizeLayout = NO;
}

- (RCConversationLayoutScrollPosition *)captureConversationScrollPosition {
    // 宽度变化会重排消息，必须在布局失效前记录贴底状态和锚点在视口中的偏移。
    UICollectionView *collection = self.conversationMessageCollectionView;
    CGFloat maximumOffset = MAX(-collection.contentInset.top,
        collection.contentSize.height - collection.bounds.size.height + collection.contentInset.bottom);
    BOOL followsBottom = collection.contentOffset.y >= maximumOffset - 1.0;
    NSIndexPath *anchorPath = [[collection indexPathsForVisibleItems] sortedArrayUsingSelector:@selector(compare:)].firstObject;
    RCMessageModel *anchor = anchorPath && anchorPath.item < self.conversationDataRepository.count ?
        self.conversationDataRepository[anchorPath.item] : nil;
    UICollectionViewLayoutAttributes *anchorAttributes = anchorPath ?
        [collection.collectionViewLayout layoutAttributesForItemAtIndexPath:anchorPath] : nil;
    CGFloat anchorOffset = anchorAttributes.frame.origin.y - collection.contentOffset.y;
    RCConversationLayoutScrollPosition *position = [RCConversationLayoutScrollPosition new];
    position.followsBottom = followsBottom;
    position.anchorMessage = anchorAttributes ? anchor : nil;
    position.visibleOffset = anchorOffset;
    return position;
}

- (void)updateConversationContentLayoutForSizeChange:(BOOL)sizeChanged {
    UIEdgeInsets insets = [self conversationSafeAreaInsets];
    CGFloat left = CGRectGetMinX(self.view.bounds) + insets.left;
    CGFloat width = MAX(0, CGRectGetWidth(self.view.bounds) - insets.left - insets.right);
    // frame、bounds 和 center 转换会产生舍入误差，坐标接近零时也需考虑布局数值的量级。
    // 按量级缩放的少量浮点容差只忽略运算误差，保留真实的亚像素变化。
    CGFloat layoutMagnitude = MAX(1.0, MAX(fabs(left), fabs(width)));
    CGFloat layoutTolerance = 8.0 * CGFLOAT_EPSILON * layoutMagnitude;
    [self updateConversationMessageLayoutWithLeft:left width:width tolerance:layoutTolerance];

    // 底部安全区或容器高度变化时，横向 frame 不变也需要重算输入栏和面板的纵向位置。
    BOOL needsLayout = self.needsInputBarSafeAreaLayout || sizeChanged;
    self.needsInputBarSafeAreaLayout = NO;
    [self updateConversationInputBarLayoutWithLeft:left width:width tolerance:layoutTolerance needsLayout:needsLayout];

    CGRect headerFrame = self.collectionViewHeader.frame;
    headerFrame.size.width = width;
    self.collectionViewHeader.frame = headerFrame;
}

- (void)updateConversationMessageLayoutWithLeft:(CGFloat)left
                                         width:(CGFloat)width
                                     tolerance:(CGFloat)tolerance {
    CGRect messageFrame = self.conversationMessageCollectionView.frame;
    BOOL widthChanged = fabs(messageFrame.size.width - width) > tolerance;
    BOOL frameChanged = fabs(messageFrame.origin.x - left) > tolerance || widthChanged;
    if (frameChanged) {
        messageFrame.origin.x = left;
        messageFrame.size.width = width;
        self.conversationMessageCollectionView.frame = messageFrame;
        if (widthChanged) {
            // 消息和翻译内容的换行依赖可用宽度，不能沿用旧布局的尺寸缓存。
            for (RCMessageModel *model in self.conversationDataRepository) {
                model.cellSize = CGSizeZero;
                model.translationSize = CGSizeZero;
                model.translatingSize = CGSizeZero;
                model.finalSize = CGSizeZero;
            }
            [self.conversationMessageCollectionView.collectionViewLayout invalidateLayout];
            // invalidateLayout 只更新 cell 外框；内部布局在 setDataModel: 中计算，需要重新配置。
            [self.conversationMessageCollectionView reloadData];
        }
    }
}

- (void)updateConversationInputBarLayoutWithLeft:(CGFloat)left
                                          width:(CGFloat)width
                                      tolerance:(CGFloat)tolerance
                                    needsLayout:(BOOL)needsLayout {
    CGRect inputFrame = self.chatSessionInputBarControl.frame;
    BOOL inputFrameChanged = fabs(inputFrame.origin.x - left) > tolerance || fabs(inputFrame.size.width - width) > tolerance;
    if (self.chatSessionInputBarControl && (inputFrameChanged || needsLayout)) {
        inputFrame.origin.x = left;
        inputFrame.size.width = width;
        self.chatSessionInputBarControl.frame = inputFrame;
        [self.chatSessionInputBarControl containerViewSizeChangedNoAnnimation];
    }

    CGRect editFrame = self.editInputBarControl.frame;
    BOOL editFrameChanged = fabs(editFrame.origin.x - left) > tolerance || fabs(editFrame.size.width - width) > tolerance;
    if (self.editInputBarControl && (editFrameChanged || needsLayout)) {
        editFrame.origin.x = left;
        editFrame.size.width = width;
        self.editInputBarControl.frame = editFrame;
        [self.editInputBarControl containerViewSizeChanged];
    }
}

- (void)restoreConversationScrollPosition:(RCConversationLayoutScrollPosition *)position {
    UICollectionView *collection = self.conversationMessageCollectionView;
    // 先完成消息重排，才能用新布局恢复原来的阅读位置。
    [collection layoutIfNeeded];
    CGFloat targetOffset = collection.contentOffset.y;
    if (position.followsBottom) {
        targetOffset = collection.contentSize.height - collection.bounds.size.height + collection.contentInset.bottom;
    } else if (position.anchorMessage) {
        // 消息可能在重布局期间插入或删除，按对象重新定位，避免沿用过期的 indexPath。
        NSUInteger index = [self.conversationDataRepository indexOfObjectIdenticalTo:position.anchorMessage];
        if (index != NSNotFound && index < [collection numberOfItemsInSection:0]) {
            UICollectionViewLayoutAttributes *attributes = [collection.collectionViewLayout
                layoutAttributesForItemAtIndexPath:[NSIndexPath indexPathForItem:index inSection:0]];
            if (attributes) {
                targetOffset = attributes.frame.origin.y - position.visibleOffset;
            }
        }
    }
    // 内容变短或锚点消失时，原偏移可能越界，需限制在新布局的可滚动范围内。
    CGFloat minimumOffset = -collection.contentInset.top;
    CGFloat newMaximumOffset = MAX(minimumOffset,
        collection.contentSize.height - collection.bounds.size.height + collection.contentInset.bottom);
    RCThreadScrollLog(self.dataSource, @"layout.restore follow=%d target=%.2f", position.followsBottom, targetOffset);
    collection.contentOffset = CGPointMake(collection.contentOffset.x,
        MIN(newMaximumOffset, MAX(minimumOffset, targetOffset)));
}

- (void)setNavigationItem{
#if defined(__IPHONE_27_2)
    if (@available(iOS 27.2, *)) {
        // 自动对齐在部分导航形态下会靠左，会话标题需保持居中。
        self.navigationItem.titleAlignment = UINavigationItemTitleAlignmentCenter;
    }
#endif
    if (ConversationType_APPSERVICE == self.conversationType ||
        ConversationType_PUBLICSERVICE == self.conversationType){
        self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithImage:RCDynamicImage(@"conversation_setting_img",@"rc_setting")
                                                                                  style:UIBarButtonItemStylePlain
                                                                                 target:self
                                                                                 action:@selector(rightBarButtonItemClicked:)];
    }
    
    self.navigationItem.leftBarButtonItems = [self getLeftBackButton];
    
    // 对于单聊会话，使用自定义标题视图以显示在线状态
    if ([self isDisplayOnlineStatus]) {
        self.conversationTitleView = [[RCConversationTitleView alloc] init];
        self.navigationItem.titleView = self.conversationTitleView;
        
        // 如果之前已经设置了标题（通过 self.title 或 navigationItem.title），将其迁移到自定义标题视图
        NSString *existingTitle = self.title ?: self.navigationItem.title;
        if (existingTitle.length > 0) {
            [self updateNavigationTitle:existingTitle];
        }
    }
}

- (void)updateUnreadMsgCountLabel {
    if (self.conversationDataRepository.count > 0) {
        if (self.dataSource.unreadNewMsgArr.count > 0) {
            if ([self.dataSource isAtTheBottomOfTableView]) {
                [self.dataSource.unreadNewMsgArr removeAllObjects];
                self.unreadRightBottomIcon.hidden = YES;
            } else {
                self.unreadRightBottomIcon.hidden = NO;
                self.unReadNewMessageLabel.text =
                    (self.dataSource.unreadNewMsgArr.count > 99)
                        ? @"99+"
                        : [NSString stringWithFormat:@"%li", (long)self.dataSource.unreadNewMsgArr.count];
            }
        } else {
            self.unreadRightBottomIcon.hidden = YES;
        }
    } else {
        self.unreadRightBottomIcon.hidden = YES;
    }
    [self updateUnreadMsgCountLabelFrame];
}

- (CGRect)unreadMessageIndicatorLayoutFrame {
    CGRect messageFrame = [self.conversationMessageCollectionView.superview
        convertRect:self.conversationMessageCollectionView.frame toView:self.view];
    CGRect layoutFrame = self.view.bounds;
    if (@available(iOS 11.0, *)) {
        layoutFrame = self.view.safeAreaLayoutGuide.layoutFrame;
    }
    return CGRectIntersection(messageFrame, layoutFrame);
}

- (void)updateUnreadMessageIndicatorFrames {
    CGRect layoutFrame = [self unreadMessageIndicatorLayoutFrame];
    if (CGRectIsNull(layoutFrame) || CGRectIsEmpty(layoutFrame)) {
        return;
    }
    BOOL isRTL = [RCKitUtility isRTL];
    CGFloat top = CGRectGetMinY(layoutFrame) + 14;
    if (_unReadButton.superview == self.view) {
        CGRect frame = _unReadButton.frame;
        frame.origin.x = isRTL ? CGRectGetMinX(layoutFrame) : CGRectGetMaxX(layoutFrame) - CGRectGetWidth(frame);
        frame.origin.y = top;
        _unReadButton.frame = frame;
        if (!_unReadButton.hidden) {
            top = CGRectGetMaxY(frame) + 15;
        }
    }
    if (_unReadMentionedButton.superview == self.view) {
        CGRect frame = _unReadMentionedButton.frame;
        frame.origin.x = isRTL ? CGRectGetMinX(layoutFrame) : CGRectGetMaxX(layoutFrame) - CGRectGetWidth(frame);
        frame.origin.y = top;
        _unReadMentionedButton.frame = frame;
    }
    [self updateUnreadMsgCountLabelFrame];
}

- (void)updateUnreadMsgCountLabelFrame {
    if (!_unreadRightBottomIcon || _unreadRightBottomIcon.hidden) {
        return;
    }
    CGRect layoutFrame = [self unreadMessageIndicatorLayoutFrame];
    if (CGRectIsNull(layoutFrame) || CGRectIsEmpty(layoutFrame)) {
        return;
    }
    CGFloat bottom = CGRectGetMaxY(layoutFrame);
    if ([self edit_isMessageEditing]) {
        bottom = MIN(bottom, CGRectGetMinY(self.editInputBarControl.frame));
    } else {
        if (self.chatSessionInputBarControl && !self.chatSessionInputBarControl.hidden) {
            bottom = MIN(bottom, CGRectGetMinY(self.chatSessionInputBarControl.frame));
        }
        if (self.activeReferenceInputBarView) {
            bottom = MIN(bottom, CGRectGetMinY(self.activeReferenceInputBarView.frame));
        }
    }
    CGRect frame = _unreadRightBottomIcon.frame;
    frame.origin.x = [RCKitUtility isRTL] ? CGRectGetMinX(layoutFrame) + 5.5
                                        : CGRectGetMaxX(layoutFrame) - 5.5 - CGRectGetWidth(frame);
    frame.origin.y = bottom - 12 - CGRectGetHeight(frame);
    _unreadRightBottomIcon.frame = frame;
}

- (void)setupUnReadMessageView {
    if (self.unReadButton != nil) {
        [self.unReadButton removeFromSuperview];
    }
    [self.view addSubview:self.unReadButton];
    [self.util adaptUnreadButtonSize:self.unReadMessageLabel];
}

- (void)tapRightTopUnReadMentionedButton:(UIButton *)sender {
    if (self.dataSource.unreadMentionedMessages.count <= 0) {
        return;
    }
    [self.dataSource tapRightTopUnReadMentionedButton:sender];
}

- (void)loadRemainMessageAndScrollToBottom:(BOOL)animated {
    if (self.threadWaitingForRetry || [self rc_isThreadMessageLocationProtected]) {
        RCThreadScrollLog(self.dataSource, @"loadRemain.skip retry=%d", self.threadWaitingForRetry);
        return;
    }
    self.locatedMessageSentTime = 0;
    self.conversationDataRepository = [[NSMutableArray alloc] init];
    [self.dataSource loadLatestHistoryMessage];
    [self.conversationMessageCollectionView reloadData];
    [self scrollToBottomAnimated:animated];
}

// 当从搜索进来时，如果设置了草稿，会弹起键盘，导致列表滚动到底部
// 需要判断是否需要定位消息，如果不定位消息可以直接设置
- (void)updateDraftBeforeViewAppear {
    if (self.locatedMessageSentTime == 0) {
        [self setupDraft:^(BOOL editValid) {
            if (!self.isConversationAppear) {
                return;
            }
            if (editValid) {
                BOOL isFirstResponder = [self.editInputBarControl.editInputContainer.inputTextView isFirstResponder];
                if (!isFirstResponder) {
                    [self.editInputBarControl restoreFocus];
                }
            } else {
                BOOL isFirstResponder = [self.chatSessionInputBarControl.inputContainerView.inputTextView isFirstResponder];
                if (!isFirstResponder) {
                    [self.chatSessionInputBarControl.inputContainerView becomeFirstResponder];
                }
            }
        }];
    }
}

// 当从搜索进来时，如果设置了草稿，会弹起键盘，导致列表滚动到底部
// 需要判断是否需要定位消息，如果定位消息需要在 containerViewDidAppear 之后设置
- (void)updateDraftAfterViewAppear {
    if (self.locatedMessageSentTime) {
        [self setupDraft:nil];
    }
}

- (void)setupDraft:(void (^ _Nullable)(BOOL editValid))completion {
    if (self.isThreadMessageDetail) {
        if (!self.threadWaitingForRetry) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self.dataSource getInitialMessage:nil];
                if (completion) {
                    completion(NO);
                }
            });
        }
        return;
    }
    [[RCChannelClient sharedChannelManager] getConversation:self.conversationType targetId:self.targetId channelId:self.channelId completion:^(RCConversation * _Nullable conversation) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self.dataSource getInitialMessage:conversation];
            [self.util sendReadReceiptWithTime:conversation.sentTime];
            RCEditedMessageDraft *editedMessageDraft = conversation.editedMessageDraft;
            BOOL editValid = editedMessageDraft && editedMessageDraft.content.length > 0;
            if (editValid) {
                [self edit_showEditingMessage:editedMessageDraft];
            } else {
                self.chatSessionInputBarControl.draft = conversation.draft;
                if (self.chatSessionInputBarControl && conversation.draft.length > 0) {
                    NSDictionary *userInfo = @{
                        @"conversationType": @(self.conversationType),
                        @"targetId": self.targetId ?: @"",
                        @"channelId": self.channelId ?: @"",
                        @"draft": @"",
                    };
                    [[RCChannelClient sharedChannelManager] clearTextMessageDraft:self.conversationType
                                                                       targetId:self.targetId
                                                                      channelId:self.channelId
                                                                     completion:^(BOOL result) {
                        if (result) {
                            [[NSNotificationCenter defaultCenter] postNotificationName:RCKitDispatchConversationDraftUpdateNotification
                                                                                object:nil userInfo:userInfo];
                        }
                    }];
                }
            }
            if (completion) {
                completion(editValid);
            }
        });
    }];
}

- (void)setupReadReceiptBatchManager {
    self.readReceiptBatchManager = [[RCBatchSubmitManager alloc] init];
    __weak typeof(self) weakSelf = self;
    [self.readReceiptBatchManager setupSubmitCallback:^(NSArray *items, RCBatchSubmitResultCallback resultCallback) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            if (resultCallback) {
                resultCallback(ERRORCODE_UNKNOWN, YES);
            }
            return;
        }
        
        // items 中包含的是 messageUId 字符串
        NSArray *messageUIds = items;
        if (messageUIds.count == 0) {
            if (resultCallback) {
                resultCallback(INVALID_PARAMETER_MESSAGEUID, NO);
            }
            return;
        }
        
        RCConversationIdentifier *identifier = [RCConversationIdentifier new];
        identifier.type = strongSelf.conversationType;
        identifier.targetId = strongSelf.targetId;
        identifier.channelId = strongSelf.channelId;
        
        [[RCCoreClient sharedCoreClient] sendReadReceiptResponseV5:identifier
                                                       messageUIds:messageUIds
                                                        completion:^(RCErrorCode code) {
            
            if (resultCallback) {
                BOOL refillData = NO;
                if (code != RC_SUCCESS
                    && code != RC_SERVICE_RRSV5_UNAVAILABLE
                    && code != RC_SERVICE_RRSV5_READ_RECEIPT_NOT_SUPPORT
                    && code != MESSAGE_READ_RECEIPT_NOT_SUPPORT) {
                    refillData = YES;
                }
                resultCallback(code, refillData);
            }
        }];
    }];
}

#pragma mark - Notification selector

- (void)registerNotification {

    [self stt_registerNotification];

    //注册接收消息
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(didReceiveMessageNotification:)
                                                 name:RCKitDispatchMessageNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(didSendingMessageNotification:)
                                                 name:@"RCKitSendingMessageNotification"
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(receiveMessageHasReadNotification:)
                                                 name:RCLibDispatchReadReceiptNotification
                                               object:nil];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(handleAppResumeNotification)
                                                 name:UIApplicationWillEnterForegroundNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(handleWillResignActiveNotification)
                                                 name:UIApplicationDidEnterBackgroundNotification
                                               object:nil];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(didReceiveRecallMessageNotification:)
                                                 name:RCKitDispatchRecallMessageDetailNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onReceiveMessageReadReceiptResponse:)
                                                 name:RCKitDispatchMessageReceiptResponseNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onReceiveMessageReadReceiptRequest:)
                                                 name:RCKitDispatchMessageReceiptRequestNotification
                                               object:nil];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(stopPlayingVoiceMessage)
                                                 name:UIWindowDidResignKeyNotification
                                               object:nil];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onConnectionStatusChangedNotification:)
                                                 name:RCKitDispatchConnectionStatusChangedNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onMessageDestructing:)
                                                 name:RCKitMessageDestructingNotification
                                               object:nil];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(updateDownloadStatus:)
                                                 name:RCHQDownloadStatusChangeNotify
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(downloadMediaNotification:)
                                                 name:RCKitDispatchDownloadMediaNotification
                                               object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(receiveContinuousPlayNotification:)
                                                 name:kRCContinuousPlayNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(voiceMessageListened:)
                                                 name:kNotificationVoiceMessageListened
                                               object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(currentViewFrameChange:)
                                                 name:UIApplicationWillChangeStatusBarFrameNotification
                                               object:nil];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onMessagesModifiedNotification:)
                                                 name:RCKitDispatchMessagesModifiedNotification
                                               object:nil];
     
    // 注册在线状态变化通知
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onUserOnlineStatusChanged:)
                                                 name:RCKitUserOnlineStatusChangedNotification
                                               object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(rc_onThreadMessageCountDidUpdate:)
                                                 name:RCKitThreadMessageCountDidUpdateNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(rc_onThreadMessageDidDelete:)
                                                 name:RCKitThreadMessageDidDeleteNotification
                                               object:nil];
    [self rrs_observeReadReceiptV5];
}

- (void)didReceiveMessageNotification:(NSNotification *)notification {
    RCMessage *rcMessage = notification.object;
    NSDictionary *leftDic = notification.userInfo;
    [self.dataSource didReceiveMessageNotification:rcMessage leftDic:leftDic];
}

- (void)didSendingMessageNotification:(NSNotification *)notification {
    RCMessage *rcMessage = notification.object;
    NSDictionary *statusDic = notification.userInfo;
    if (rcMessage) {
        dispatch_main_async_safe(^{
            [self appendSendingMessage:rcMessage];
        });
    } else if (statusDic) {
        // 更新消息状态
        NSNumber *conversationType = statusDic[@"conversationType"];
        NSString *targetId = statusDic[@"targetId"];
        NSNumber *messageId = statusDic[@"messageId"];
        if (conversationType.intValue == self.conversationType && [targetId isEqual:self.targetId]) {
            NSNumber *sentStatus = statusDic[@"sentStatus"];
            if (sentStatus.intValue == SentStatus_SENDING) {
                NSNumber *progress = statusDic[@"progress"];
                [self updateForMessageSendProgress:progress.intValue messageId:messageId.longValue];
            } else if (sentStatus.intValue == SentStatus_SENT) {
                RCMessage *message = [[RCCoreClient sharedCoreClient] getMessage:messageId.longValue];
                [self updateForMessageSendSuccess:message];
            } else if (sentStatus.intValue == SentStatus_FAILED) {
                NSNumber *errorCode = statusDic[@"error"];
                RCMessage *message = [[RCCoreClient sharedCoreClient] getMessage:messageId.longValue];
                bool ifResendNotification = [statusDic.allKeys containsObject:@"resend"];
                [self updateForMessageSendError:errorCode.intValue message:message ifResendNotification:ifResendNotification];
            } else if (sentStatus.intValue == SentStatus_CANCELED) {
                RCMessageContent *content = statusDic[@"content"];
                [self updateForMessageSendCanceled:messageId.longValue content:content];
            }
        }
    }
}

- (void)appendSendingMessage:(RCMessage *)message {
    if (message.conversationType != self.conversationType || ![message.targetId isEqual:self.targetId]) {
        return;
    }
    if ([RCThreadMessageManager isThreadMessageEnabled] && !self.isThreadMessageDetail &&
        message.threadInfo.parentId.length > 0 && message.threadInfo.hideInConversation) {
        return;
    }
    if (self.isThreadMessageDetail && ![message.threadInfo.parentId isEqualToString:self.threadParentId]) {
        return;
    }
    BOOL isReplySentFromOpenedThread = !self.isThreadMessageDetail && self.openedThreadDetail &&
        message.messageDirection == MessageDirection_SEND && message.threadInfo.parentId.length > 0 &&
        [message.threadInfo.parentId isEqualToString:self.openedThreadDetail.threadParentId] &&
        [(message.channelId ?: @"") isEqualToString:(self.openedThreadDetail.channelId ?: @"")];
    if (!isReplySentFromOpenedThread) {
        self.sendMsgAndNeedScrollToBottom = YES;
    }
    if (self.isThreadMessageDetail && message.messageDirection == MessageDirection_SEND &&
        [(message.channelId ?: @"") isEqualToString:(self.channelId ?: @"")]) {
        self.threadShouldScrollToBottomAfterSend = YES;
        self.threadShouldFollowNewIncomingMessages = YES;
    }
    RCThreadScrollLog(self.dataSource, @"send.notification");
    [self updateForMessageSendOut:message];
    if (message.sentStatus == SentStatus_SENDING) {
        [self updateForMessageSendProgress:0 messageId:message.messageId];
    }
}

- (void)receiveMessageHasReadNotification:(NSNotification *)notification {
    NSNumber *ctype = [notification.userInfo objectForKey:@"cType"];
    NSNumber *time = [notification.userInfo objectForKey:@"messageTime"];
    NSString *targetId = [notification.userInfo objectForKey:@"tId"];

    if (ctype.intValue == (int)self.conversationType && [targetId isEqualToString:self.targetId]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSArray *conversationDataRepository = self.conversationDataRepository.copy;
            for (RCMessageModel *model in conversationDataRepository) {
                if (model.messageDirection == MessageDirection_SEND && model.sentTime <= time.longLongValue &&
                    model.sentStatus == SentStatus_SENT) {
                    model.sentStatus = SentStatus_READ;
                    [self.util sendMessageStatusNotification:CONVERSATION_CELL_STATUS_SEND_HASREAD messageId:model.messageId progress:0];
                }
            }
            NSArray *cacheArray = self.dataSource.cachedReloadMessages.copy;
            for (RCMessageModel *model in cacheArray){
                if (model.messageDirection == MessageDirection_SEND && model.sentTime <= time.longLongValue &&
                    model.sentStatus == SentStatus_SENT) {
                    model.sentStatus = SentStatus_READ;
                    [self.util sendMessageStatusNotification:CONVERSATION_CELL_STATUS_SEND_HASREAD messageId:model.messageId progress:0];
                }
            }
        });
    }
}

- (void)handleAppResumeNotification {
    self.isConversationAppear = YES;
    [self.conversationMessageCollectionView reloadData];
    BOOL shouldUpdateReadStatus = !self.isThreadMessageDetail && !self.openedThreadDetail;
    if ([[RCCoreClient sharedCoreClient] getConnectionStatus] == ConnectionStatus_Connected) {
        if (shouldUpdateReadStatus) {
            [self.util syncReadStatus];
            [self.util sendReadReceipt];
        }
        [self sendGroupReadReceiptResponseForCache];
    }
    BOOL isTopViewController = self.navigationController.topViewController == self;
    if (shouldUpdateReadStatus && isTopViewController) {
        [self clearConversationUnreadStatus];
    }
}

- (void)sendGroupReadReceiptResponseForCache{
    [self.threadLock performReadLockBlock:^{
        [self.util sendReadReceiptResponseForMessages:[self.needReadResponseArray copy]];
    }];
    [self.threadLock performWriteLockBlock:^{
        [self.needReadResponseArray removeAllObjects];
    }];
}

- (void)handleWillResignActiveNotification {
    self.isConversationAppear = NO;
    [self stopPlayingVoiceMessage];
    [self.chatSessionInputBarControl endVoiceRecord];
    
    // 保存编辑状态（应用进入后台场景）
    [self edit_saveCurrentEditStateIfNeeded];
    
    if (![self edit_isMessageEditing]) {
        // 非编辑模式，才需处理普通输入框的草稿
        //直接从会话页面杀死 app，保存或者清除草稿
        [self.util saveDraftIfNeed];
    }
}

- (void)didReceiveRecallMessageNotification:(NSNotification *)notification {
    __weak typeof(self) __blockSelf = self;
    dispatch_main_async_safe(^{
        __strong typeof(__blockSelf) strongSelf = __blockSelf;
        RCMessage *recalledMsg = notification.object;
        if (![recalledMsg isKindOfClass:[RCMessage class]]) {
            return;
        }
        BOOL isDelete = ![recalledMsg.content isKindOfClass:[RCRecallNotificationMessage class]] ||
            ((RCRecallNotificationMessage *)recalledMsg.content).isDelete;
        long recalledMsgId = recalledMsg.messageId;
        [strongSelf p_invalidateMessageMenuForUId:recalledMsg.messageUId messageId:recalledMsgId];
        if (recalledMsgId > 0 && [RCVoicePlayer defaultPlayer].messageId == recalledMsgId) {
            [self stopPlayingVoiceMessage];
        }
        [[RCMessageSelectionUtility sharedManager] removeMessageModelByMessage:recalledMsg];
        if (isDelete && recalledMsg.threadInfo.parentId.length > 0) {
            [strongSelf rc_threadMessageReplyDidUpdate:recalledMsg];
        }
        if (strongSelf.isThreadMessageDetail && strongSelf.threadParentId.length > 0 &&
            [recalledMsg.messageUId isEqualToString:strongSelf.threadParentId]) {
            RCThreadMessageResult *parentResult = [[RCThreadMessageResult alloc] init];
            parentResult.parentStatus = isDelete ? 2 : 1;
            parentResult.parentMessage = recalledMsg;
            [strongSelf rc_updateThreadParentWithResult:parentResult];
        }
        
        [strongSelf.dataSource didRecallMessage:recalledMsg];
        if (strongSelf.enableUnreadMentionedIcon && recalledMsg.conversationType == strongSelf.conversationType &&
            [recalledMsg.targetId isEqual:strongSelf.targetId] &&
            ![strongSelf isRemainMessageExisted] && strongSelf.dataSource.unreadMentionedMessages.count != 0) {
            //遍历删除对应的@消息
            [strongSelf.dataSource removeMentionedMessage:recalledMsgId];
        }
        RCMessageModel *referenceModel = [strongSelf currentReferenceInputBarMessageModel];
        if (referenceModel &&
            ((recalledMsg.messageUId.length > 0 && [referenceModel.messageUId isEqualToString:recalledMsg.messageUId]) ||
             (recalledMsgId > 0 && referenceModel.messageId == recalledMsgId))) {
            [strongSelf.chatSessionInputBarControl resetToDefaultStatus];
            [strongSelf dismissReferencingView:strongSelf.referencingView];
            [RCAlertView showAlertController:nil message:RCLocalizedString(@"MessageRecallAlert") cancelTitle:RCLocalizedString(@"Confirm") inViewController:strongSelf];
        }
        [strongSelf updateLeftBarUnreadMessageCount:recalledMsg];
        
        if ([self edit_isMessageEditing]) {
            // 刷新编辑输入框的引用消息状态
            RCMessageModel *model = [RCMessageModel modelWithMessage:recalledMsg];
            if (model) {
                RCReferenceMessageStatus refStatus = isDelete ? RCReferenceMessageStatusDeleted : RCReferenceMessageStatusRecalled;
                [strongSelf edit_refreshEditInputReferenceViewIfNeeded:@[model] status:refStatus];
            }
        }
    });
}

- (void)updateLeftBarUnreadMessageCount:(RCMessage *)recalledMsg{
    if (recalledMsg.conversationType != self.conversationType || recalledMsg.targetId != self.targetId) {
        [self notifyUpdateUnreadMessageCount];
    }
}

/**
 *  收到回执消息的响应，更新这条消息的已读数
 *
 *  @param notification notification description
 */
- (void)onReceiveMessageReadReceiptResponse:(NSNotification *)notification {
    NSDictionary *dic = notification.object;
    if ([self.targetId isEqualToString:dic[@"targetId"]] &&
        self.conversationType == [dic[@"conversationType"] intValue]) {
        NSArray<RCMessageModel *> *models = [self rrs_modelsForMessageUId:dic[@"messageUId"]];
        RCMessageModel *model = models.firstObject;
        if (!model) {
            return;
        }
        NSDictionary *readerList = dic[@"readerList"];
        RCReadReceiptInfo *info = [[RCReadReceiptInfo alloc] init];
        info.isReceiptRequestMessage = YES;
        info.userIdList = [NSMutableDictionary dictionaryWithDictionary:readerList];
        for (RCMessageModel *target in models) {
            target.readReceiptCount = readerList.count;
            target.readReceiptInfo = info;
        }
        //onReceiveMessageReadReceiptRequest 方法里面发送通知延时处理，response 不延时，会导致时序错乱
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self.util sendMessageStatusNotification:CONVERSATION_CELL_STATUS_SEND_READCOUNT messageId:model.messageId progress:model.readReceiptCount];
        });
    }
}

/**
 *  收到消息请求回执，如果当前列表中包含需要回执的messageUId，发送回执响应
 *
 *  @param notification notification description
 *
 *  @discussion 消息展示做了节流优化，部分消息在 cachedReloadMessages 中，另外，由于线程切换需要延时处理
 */
- (void)onReceiveMessageReadReceiptRequest:(NSNotification *)notification {
    NSDictionary *dic = notification.object;
    if (![self.targetId isEqualToString:dic[@"targetId"]]) return;
    if (self.conversationType != [dic[@"conversationType"] intValue]) return;
    
    NSString *messageUId = dic[@"messageUId"];
    if (messageUId.length == 0) return;
    
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [[RCCoreClient sharedCoreClient] getMessageByUId:messageUId completion:^(RCMessage * _Nullable message) {
            if (message.messageId <= 0) return;
            NSMutableArray *messages = [NSMutableArray array];
            [messages addObjectsFromArray:self.conversationDataRepository];
            [messages addObjectsFromArray:self.dataSource.cachedReloadMessages];
            [messages enumerateObjectsWithOptions:NSEnumerationReverse usingBlock:^(id  _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
                RCMessageModel *model = (RCMessageModel *)obj;
                if (model.receivedTime < message.receivedTime) {
                    *stop = YES;
                    return;
                }
                if (model.messageId != message.messageId) return;
                [self responseReceipt:model message:message];
                *stop = YES;
            }];
        }];
    });
}

- (void)responseReceipt:(RCMessageModel *)model message:(RCMessage *)message {
    if (model.messageDirection == MessageDirection_RECEIVE) {
        if(self.isConversationAppear){
            [[RCCoreClient sharedCoreClient] sendReadReceiptResponse:self.conversationType
                                                          targetId:self.targetId
                                                       messageList:@[message]
                                                           success:^{}
                                                             error:^(RCErrorCode nErrorCode){}];
            if (!model.readReceiptInfo) {
                model.readReceiptInfo = [[RCReadReceiptInfo alloc] init];
            }
            model.readReceiptInfo.isReceiptRequestMessage = YES;
            model.readReceiptInfo.hasRespond = YES;
        }else{
            [self.threadLock performWriteLockBlock:^{
                [self.needReadResponseArray addObject:message];
            }];
        }
    } else {
        model.readReceiptInfo = [[RCReadReceiptInfo alloc] init];
        model.readReceiptInfo.isReceiptRequestMessage = YES;
        model.isCanSendReadReceipt = NO;
        model.readReceiptCount = 0;
        [self.util sendMessageStatusNotification:CONVERSATION_CELL_STATUS_SEND_READCOUNT messageId:model.messageId progress:message.readReceiptInfo.userIdList.count];
    }
}

- (void)stopPlayingVoiceMessage {
    self.voicePlaybackGeneration++;
    self.isContinuousPlaying = NO;
    RCVoicePlayer *player = [RCVoicePlayer defaultPlayer];
    if (player.owner == self) {
        [player stopPlayVoice];
    }
}

- (void)onConnectionStatusChangedNotification:(NSNotification *)status {
    if (ConnectionStatus_Connected == [status.object integerValue]) {
        dispatch_main_async_safe(^{
            [self updateThreadReplyCount];
        });
        if (!self.isThreadMessageDetail && !self.openedThreadDetail) {
            [self.util syncReadStatus];
            [self.util sendReadReceipt];
        }
        [self sendGroupReadReceiptResponseForCache];
    }
}

- (void)currentViewFrameChange:(NSNotification *)notification {
    if(!self.isConversationAppear) {
        return;
    }
    if (![RCKitUtility currentDeviceIsIPad]) {
        return;
    }
    [self.chatSessionInputBarControl containerViewSizeChanged];
}

- (void)onMessagesModifiedNotification:(NSNotification *)notification {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self onMessagesModifiedNotification:notification];
        });
        return;
    }
    NSArray<RCMessage *> *messages = notification.object;
    NSMutableArray<RCMessageModel *> *models = [NSMutableArray array];
    for (RCMessage *message in messages) {
        if (message.conversationType == self.conversationType && [message.targetId isEqual:self.targetId] &&
            [(message.channelId ?: @"") isEqualToString:(self.channelId ?: @"")]) {
            RCMessageModel *model = [RCMessageModel modelWithMessage:message];
            if (model) {
                [models addObject:model];
            }
        }
    }

    __weak typeof(self) weakSelf = self;
    [self.dataSource edit_reconcileAndRefreshEditedModels:models completion:^(NSArray<RCMessageModel *> *reconciled) {
        [weakSelf edit_refreshReferenceViewContentIfNeeded:reconciled status:RCReferenceMessageStatusModified];
    }];
}

/**
 * 在线状态变化通知处理
 * 
 * @param notification 通知对象，userInfo 中包含 RCUserOnlineStatusChangedUserIdsKey
 */
- (void)onUserOnlineStatusChanged:(NSNotification *)notification {
    if (![self isDisplayOnlineStatus]) {
        return;
    }
    
    NSArray<NSString *> *changedUserIds = notification.userInfo[RCKitUserOnlineStatusChangedUserIdsKey];
    if (!changedUserIds || ![changedUserIds containsObject:self.targetId]) {
        return;
    }
    
    // 更新标题视图的在线状态
    [self updateNavigationTitleOnlineStatus];
}

#pragma mark 语音连续播放
- (void)receiveContinuousPlayNotification:(NSNotification *)notification {
    if (!self.enableContinuousReadUnreadVoice) {
        return;
    }
    RCConversationType conversationType = [notification.userInfo[@"conversationType"] longValue];
    NSString *targetId = notification.userInfo[@"targetId"];
    if (conversationType != self.conversationType || ![targetId isEqualToString:self.targetId]) {
        return;
    }
    // 连续播放只由发起播放的页面推进。
    if (!self.isContinuousPlaying || notification.userInfo[@"owner"] != self) {
        return;
    }
    NSUInteger generation = self.voicePlaybackGeneration;
    NSNumber *messageId = notification.object;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        RCVoicePlayer *player = [RCVoicePlayer defaultPlayer];
        if (self && self.isContinuousPlaying && generation == self.voicePlaybackGeneration &&
            player.owner == self && !player.isPlaying && player.messageId == messageId.longValue) {
            [self playNextVoiceMesage:messageId];
        }
    });
}

#pragma mark - 已读回执 v5
- (void)didReceiveMessageReadReceiptResponses:(NSArray<RCReadReceiptResponseV5 *> *)responses {
    [self rrs_didReceiveMessageReadReceiptResponses:responses];
}


#pragma mark -  输入框内输入了 @ 符号
- (void)showChooseUserViewController:(void (^)(RCUserInfo *selectedUserInfo))selectedBlock
                              cancel:(void (^)(void))cancelBlock {
    RCBaseNavigationController *rootVC = nil;
    if ([RCIM sharedRCIM].currentDataSourceType == RCDataSourceTypeInfoManagement) {
        RCGroupMentionViewModel *vm = [RCGroupMentionViewModel viewModelWithGroupId:self.targetId
                                                                      selectedBlock:selectedBlock
                                                                             cancel:cancelBlock];
        RCGroupMentionViewController *vc = [[RCGroupMentionViewController alloc] initWithViewModel:vm];
        rootVC = [[RCBaseNavigationController alloc] initWithRootViewController:vc];
    }else {
        RCUserListViewController *userListVC = [[RCUserListViewController alloc] init];
        userListVC.selectedBlock = selectedBlock;
        userListVC.cancelBlock = cancelBlock;
        userListVC.dataSource = self;
        userListVC.navigationTitle = RCLocalizedString(@"SelectMentionedUser");
        userListVC.maxSelectedUserNumber = 1;
        rootVC = [[RCBaseNavigationController alloc] initWithRootViewController:userListVC];
    }
    //接口向后兼容--]]
    dispatch_async(dispatch_get_main_queue(), ^{
        [self presentViewController:rootVC functionTag:INPUT_MENTIONED_SELECT_TAG];
    });
}

#pragma mark RCSelectingUserDataSource

- (void)getSelectingUserIdList:(void (^)(NSArray<NSString *> *userIdList))completion {
    [self getSelectingUserIdList:completion functionTag:INPUT_MENTIONED_SELECT_TAG];
}

- (RCUserInfo *)getSelectingUserInfo:(NSString *)userId {
    if (self.conversationType == ConversationType_GROUP) {
        return [[RCUserInfoCacheManager sharedManager] getUserInfo:userId inGroupId:self.targetId];
    } else {
        return [[RCUserInfoCacheManager sharedManager] getUserInfo:userId];
    }
}

#pragma mark - UIScrollViewDelegate
- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
    self.isTouchScrolled = YES;
    RCThreadScrollLog(self.dataSource, @"drag.begin");
    if (self.edit_isMessageEditing) {
        [self edit_hideEditBottomPanels];
        return;
    }
    if (self.chatSessionInputBarControl.currentBottomBarStatus != KBottomBarDefaultStatus &&
        self.chatSessionInputBarControl.currentBottomBarStatus != KBottomBarRecordStatus &&
        self.chatSessionInputBarControl.currentBottomBarStatus != KBottomBarDestructStatus) {
        [self.chatSessionInputBarControl resetToDefaultStatus];
    }
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    // isTouchScrolled 只有人为滑动页面才需要加载更新或者更旧的消息
    // 其他的时机如 reloadData 和弹出键盘等不需要加载消息
    if (scrollView.contentOffset.y <= 0 && !self.dataSource.isIndicatorLoading && !self.dataSource.allMessagesAreLoaded &&
        self.isTouchScrolled) {
        [self.collectionViewHeader startAnimating];
        [self.dataSource scrollToLoadMoreHistoryMessage];
    } else if (scrollView.contentOffset.y + scrollView.frame.size.height >= scrollView.contentSize.height &&
               !self.dataSource.isIndicatorLoading && self.isTouchScrolled) {
        [self.dataSource scrollToLoadMoreNewerMessage];
    }
}

/// 调用scrollToItemAtIndexPath方法，滚动动画执行完时调用
- (void)scrollViewDidEndScrollingAnimation:(UIScrollView *)scrollView {
    [self.dataSource scrollDidEnd];
    RCThreadScrollLog(self.dataSource, @"scroll.animationEnd");
    /// 请在停止滚动时、滚动动画执行完时更新右下角未读数气泡 或者在collectionview未处于底部时更新
    /// 又或者在撤回未读消息时更新，不要在其他时机更新，或者进行不必要的更新，浪费资源。
    [self updateUnreadMsgCountLabel];
}

/// 停止滚动时调用
- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView {
    [self.dataSource scrollDidEnd];
    [self updateUnreadMsgCountLabel];
    self.isTouchScrolled = NO;
    [self updateThreadLocationBottomFollowAfterUserScroll:scrollView];
    RCThreadScrollLog(self.dataSource, @"drag.decelerationEnd");
}

- (void)updateThreadLocationBottomFollowAfterUserScroll:(UIScrollView *)scrollView {
    if (scrollView != self.conversationMessageCollectionView || ![self rc_isThreadMessageLocationProtected] ||
        self.threadLocatedMessageUId.length > 0) {
        return;
    }
    BOOL shouldFollow = [self.dataSource isAtLoadedThreadBottom];
    if (self.threadShouldFollowNewIncomingMessages != shouldFollow) {
        self.threadShouldFollowNewIncomingMessages = shouldFollow;
        [self updateUnreadMsgCountLabel];
    }
}

- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate {
    if (!decelerate) {
        self.isTouchScrolled = NO;
    }
    [self.dataSource scrollDidEnd];
    if (!decelerate) {
        [self updateThreadLocationBottomFollowAfterUserScroll:scrollView];
    }
    RCThreadScrollLog(self.dataSource, @"drag.end willDecelerate=%d", decelerate);
}

//点击状态栏屏蔽系统动作手动滚动到顶部并加载历史消息
- (BOOL)scrollViewShouldScrollToTop:(UIScrollView *)scrollView {
    if ([self.conversationMessageCollectionView numberOfItemsInSection:0] > 0) {
        [self.conversationMessageCollectionView scrollToItemAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]
                                                       atScrollPosition:(UICollectionViewScrollPositionTop)
                                                               animated:YES];
    }
    [self.dataSource loadMoreHistoryMessageIfNeed];
    return NO;
}

- (void)scrollToBottomAnimated:(BOOL)animated {
    if ([self.conversationMessageCollectionView numberOfSections] == 0) {
        RCThreadScrollLog(self.dataSource, @"scroll.skip noSection");
        return;
    }
    NSInteger count = [self.conversationMessageCollectionView numberOfItemsInSection:0];
    if (count <= 0) {
        RCThreadScrollLog(self.dataSource, @"scroll.skip noItems");
        return;
    }
    UICollectionView *collection = self.conversationMessageCollectionView;
    if (self.isThreadMessageDetail) {
        [collection layoutIfNeeded];
        // 与会话滚动快照的贴底判定一致，给详情页底部的可见性设置行留出空间。
        CGFloat bottomOffset = MAX(-collection.contentInset.top,
            collection.contentSize.height - collection.bounds.size.height + collection.contentInset.bottom);
        RCThreadScrollLog(self.dataSource, @"scroll.before animated=%d target=%.2f", animated, bottomOffset);
        [collection setContentOffset:CGPointMake(collection.contentOffset.x, bottomOffset) animated:animated];
        RCThreadScrollLog(self.dataSource, @"scroll.after animated=%d", animated);
    } else {
        NSIndexPath *finalIndexPath = [NSIndexPath indexPathForItem:count - 1 inSection:0];
        [collection scrollToItemAtIndexPath:finalIndexPath
                          atScrollPosition:UICollectionViewScrollPositionBottom
                                  animated:animated];
    }
    //页面滚动到最新处，右下方气泡消失
    [self.dataSource.unreadNewMsgArr removeAllObjects];
    [self updateUnreadMsgCountLabel];
}

#pragma mark - UICollectionViewDataSource
- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section {
    return self.conversationDataRepository.count;
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)collectionView
                  cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    // 数据越界保护，开发者可以拿到 conversationDataRepository 并做任何处理
    if (indexPath.row >= self.conversationDataRepository.count) {
        RCMessageBaseCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:rcMessageBaseCellIndentifier forIndexPath:indexPath];
        DebugLog(@"indexPath row out of conversationDataRepository range ");
        return cell;
    }

    RCMessageModel *model = [self.conversationDataRepository objectAtIndex:indexPath.row];

    model = [self.dataSource setModelIsDisplayNickName:model];

    RCMessageContent *messageContent = model.content;
    RCMessageBaseCell *cell = nil;
    NSString *objName = [[messageContent class] getObjectName];
    if ([model isTranslated]||[model translating]) {
        objName = [model translationCellIdentifier];
    }

    if (self.cellMsgDict[objName]) {
        cell = [collectionView dequeueReusableCellWithReuseIdentifier:objName forIndexPath:indexPath];

        if ([messageContent isMemberOfClass:[RCPublicServiceMultiRichContentMessage class]]) {
            [(RCPublicServiceMultiImgTxtCell *)cell
                setPublicServiceDelegate:(id<RCPublicServiceMessageCellDelegate>)self];
        } else if ([messageContent isMemberOfClass:[RCPublicServiceRichContentMessage class]]) {
            [(RCPublicServiceImgTxtMsgCell *)cell
                setPublicServiceDelegate:(id<RCPublicServiceMessageCellDelegate>)self];
        }
        [cell setDelegate:self];
        [cell setDataModel:model];
    } else if ((!messageContent || [messageContent isKindOfClass:[RCUnknownMessage class]]) && RCKitConfigCenter.message.showUnkownMessage) {
        cell = [self rcUnkownConversationCollectionView:collectionView cellForItemAtIndexPath:indexPath];
        [cell setDataModel:model];
        [cell setDelegate:self];
    } else {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        cell = [self rcConversationCollectionView:collectionView cellForItemAtIndexPath:indexPath];
#pragma clang diagnostic pop
    }

    if ([cell isKindOfClass:RCImageMessageCell.class] &&
        [self.downloadingThumbnailKeys containsObject:[self thumbnailKeyForModel:model]]) {
        ((RCImageMessageCell *)cell).thumbnailLoading = YES;
    }

    if ((self.conversationType == ConversationType_PRIVATE || self.conversationType == ConversationType_Encrypted) &&
        [RCKitConfigCenter.message.enabledReadReceiptConversationTypeList containsObject:@(model.conversationType)] && ![self.targetId isEqualToString:[RCIM sharedRCIM].currentUserInfo.userId]) {
        cell.isDisplayReadStatus = YES;
    }
    //接口向后兼容 [[++
    [self performSelector:@selector(willDisplayConversationTableCell:atIndexPath:)
               withObject:cell
               withObject:indexPath];
    //接口向后兼容 --]]
    [self willDisplayMessageCell:cell atIndexPath:indexPath];
    [self.dataSource removeMentionedMessage:model.messageId];
    if ([cell isKindOfClass:RCStreamMessageCell.class]) {
        ((RCStreamMessageCell *)cell).hostView = collectionView;
    }
    return cell;
}

- (UICollectionReusableView *)collectionView:(UICollectionView *)collectionView
           viewForSupplementaryElementOfKind:(NSString *)kind
                                 atIndexPath:(NSIndexPath *)indexPath {
    if ([kind isEqualToString:UICollectionElementKindSectionHeader]) {
        RCConversationCollectionViewHeader *headerView =
            [collectionView dequeueReusableSupplementaryViewOfKind:kind
                                               withReuseIdentifier:@"RefreshHeadView"
                                                      forIndexPath:indexPath];
        self.collectionViewHeader = headerView;
        return headerView;
    }
    return nil;
}

//修复ios7下不断下拉加载历史消息偶尔崩溃的bug
- (BOOL)collectionView:(UICollectionView *)collectionView shouldHighlightItemAtIndexPath:(NSIndexPath *)indexPath {
    return NO;
}

#pragma mark - UICollectionViewDelegateFlowLayout
- (CGSize)collectionView:(UICollectionView *)collectionView
                  layout:(UICollectionViewLayout *)collectionViewLayout
  sizeForItemAtIndexPath:(NSIndexPath *)indexPath {
    // 数据越界保护，开发者可以拿到 conversationDataRepository 并做任何处理
    if (indexPath.row >= self.conversationDataRepository.count) {
        return CGSizeZero;
    }

    RCMessageModel *model = [self.conversationDataRepository objectAtIndex:indexPath.row];
    model = [self.dataSource setModelIsDisplayNickName:model];
    // isDisplayMessageTime 可能在异步加载/计数刷新后变化。若缓存高度仍是无时间标签的高度，
    // 继续复用会让气泡和时间标签溢出到下一 cell，因此强制重新计算。
    if (model.isDisplayMessageTime && model.cellSize.height > 0) {
        CGFloat minimumTimeCellHeight =
            TIME_LABEL_TOP + TIME_LABEL_HEIGHT + TIME_LABEL_AND_BASE_CONTENT_VIEW_SPACE +
            RCKitConfigCenter.ui.globalMessagePortraitSize.height + BASE_CONTENT_VIEW_BOTTOM;
        if (model.cellSize.height < minimumTimeCellHeight) {
            model.cellSize = CGSizeZero;
        }
    }
    // 线程文本的字号、引用和回复数会随开关变化，重载时须按当前配置测量。
    BOOL hasThreadText = (model.isParent || model.parentId.length > 0) &&
        [model.content isKindOfClass:[RCTextMessage class]];
    if (!hasThreadText && model.cellSize.height > 0 &&
        !(model.conversationType == ConversationType_CUSTOMERSERVICE &&
          [model.content isKindOfClass:[RCTextMessage class]])) {
        if (model.isTranslated) { // 如果是翻译过的消息
            return model.finalSize; // 返回最终大小: 文本size + 翻译size
        } else if (model.translating) { // 如果是翻译中的消息
            return model.translatingSize;
        } else {
            return model.cellSize; // 只返回文本size
        }
    }
    
    RCMessageContent *messageContent = model.content;
    NSString *objectName = [[messageContent class] getObjectName];
    Class cellClass = self.cellMsgDict[objectName];
    if([cellClass respondsToSelector:@selector(sizeForMessageModel:withCollectionViewWidth:referenceExtraHeight:)]) {
        CGFloat extraHeight = [self.util referenceExtraHeight:cellClass messageModel:model];
        CGSize size = [cellClass sizeForMessageModel:model
                             withCollectionViewWidth:collectionView.frame.size.width
                                referenceExtraHeight:extraHeight];

        if (size.width != 0 && size.height != 0) {
            size = [self sizeByAppendingMessageReactionHeight:size model:model collectionView:collectionView];
            if (hasThreadText && model.cellSize.height > 0 && (model.isTranslated || model.translating)) {
                // Preserve the translation row while replacing its cached base text height.
                CGSize translatedSize = model.isTranslated ? model.finalSize : model.translatingSize;
                translatedSize.height += size.height - model.cellSize.height;
                if (model.isTranslated) {
                    model.finalSize = translatedSize;
                } else {
                    model.translatingSize = translatedSize;
                }
                model.cellSize = size;
                return translatedSize;
            }
            model.cellSize = size;
            return size;
        }
    }

    if ((!messageContent || [messageContent isKindOfClass:[RCUnknownMessage class]])&& RCKitConfigCenter.message.showUnkownMessage) {
        CGSize _size = [self rcUnkownConversationCollectionView:collectionView
                                                         layout:collectionViewLayout
                                         sizeForItemAtIndexPath:indexPath];
        _size.height += [self.util referenceExtraHeight:RCUnknownMessageCell.class messageModel:model];
        model.cellSize = [self sizeByAppendingMessageReactionHeight:_size model:model collectionView:collectionView];
    } else {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        CGSize _size = [self rcConversationCollectionView:collectionView
                                                   layout:collectionViewLayout
                                   sizeForItemAtIndexPath:indexPath];
#pragma clang diagnostic pop
        DebugLog(@"%@", NSStringFromCGSize(_size));
        _size.height += [self.util referenceExtraHeight:RCUnknownMessageCell.class messageModel:model];
        model.cellSize = [self sizeByAppendingMessageReactionHeight:_size model:model collectionView:collectionView];
    }

    return model.cellSize;
}

- (CGSize)sizeByAppendingMessageReactionHeight:(CGSize)size model:(RCMessageModel *)model collectionView:(UICollectionView *)collectionView {
    if (!RCKitConfigCenter.message.enableMessageReaction || model.messageReactions.count == 0) {
        return size;
    }
    CGFloat maxWidth = MIN([RCMessageCellTool getMessageContentViewMaxWidthWithContainerWidth:collectionView.bounds.size.width], collectionView.bounds.size.width - 80);
    CGFloat reactionHeight = [RCMessageReactionView heightForMessageModel:model maxWidth:maxWidth];
    if (reactionHeight > 0) {
        size.height += reactionHeight;
    }
    return size;
}

- (RCMessageBaseCell *)rcUnkownConversationCollectionView:(UICollectionView *)collectionView
                                   cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    RCMessageModel *model = [self.conversationDataRepository objectAtIndex:indexPath.row];
    RCMessageCell *__cell =
        [collectionView dequeueReusableCellWithReuseIdentifier:rcUnknownMessageCellIndentifier forIndexPath:indexPath];
    [__cell setDataModel:model];
    return __cell;
}

- (CGSize)rcUnkownConversationCollectionView:(UICollectionView *)collectionView
                                      layout:(UICollectionViewLayout *)collectionViewLayout
                      sizeForItemAtIndexPath:(NSIndexPath *)indexPath {

    CGFloat __width = CGRectGetWidth(collectionView.frame);
    CGFloat maxMessageLabelWidth = __width - 30 * 2;
    NSString *localizedMessage = RCLocalizedString(@"unknown_message_cell_tip");
    CGSize __textSize = [RCKitUtility getTextDrawingSize:localizedMessage
                                                    font:[[RCKitConfig defaultConfig].font fontOfFourthLevel]
                                         constrainedSize:CGSizeMake(maxMessageLabelWidth, 2000)];
    __textSize = CGSizeMake(ceilf(__textSize.width), ceilf(__textSize.height));
    CGSize __labelSize = CGSizeMake(__textSize.width + 5, __textSize.height + 6);
    return CGSizeMake(collectionView.bounds.size.width, __labelSize.height);
}

- (CGSize)collectionView:(UICollectionView *)collectionView
                             layout:(UICollectionViewLayout *)collectionViewLayout
    referenceSizeForHeaderInSection:(NSInteger)section {
    CGFloat width = self.conversationMessageCollectionView.frame.size.width;
    CGFloat height = 0;
    // 当加载本地历史消息小于 10 时，allMessagesAreLoaded 为 NO，此时高度设置为 0，否则会向下偏移 COLLECTION_VIEW_REFRESH_CONTROL_HEIGHT 的高度
    if(!self.dataSource.allMessagesAreLoaded) {
        if (self.conversationDataRepository.count < self.defaultMessageCount) {
            height = 1;
        } else {
            height = COLLECTION_VIEW_REFRESH_CONTROL_HEIGHT;
        }
    }
    return (CGSize){width, height};
}

#pragma mark <UICollectionViewDelegate>
- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
}

- (void)collectionView:(UICollectionView *)collectionView willDisplayCell:(UICollectionViewCell *)cell forItemAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.row >= self.conversationDataRepository.count) {
        return;
    }
    
    RCMessageModel *model = [self.conversationDataRepository objectAtIndex:indexPath.row];
    if (model.messageId <= 0 && [model.content isKindOfClass:RCImageV2Message.class] &&
        model.content.destructDuration <= 0 && [cell isKindOfClass:RCImageMessageCell.class] &&
        !((RCImageMessageCell *)cell).isThumbnailLoading) {
        RCImageInfo *small = [RCImageV2Display imageOfType:RCImageTypeSmall content:(RCImageV2Message *)model.content];
        if (small && ![RCImageV2Display localImage:small]) {
            ((RCImageMessageCell *)cell).thumbnailLoading = YES;
            [self downloadImageV2ThumbnailForModel:model];
        }
    }
    if ([model rrs_shouldResponseReadReceiptV5] && model.messageUId) {
        // 使用批量管理器处理已读回执 V5 响应
        [self.readReceiptBatchManager addSubmitTask:model.messageUId];
    }
}

- (RCMessageBaseCell *)rcConversationCollectionView:(UICollectionView *)collectionView
                             cellForItemAtIndexPath:(NSIndexPath *)indexPath {

    RCMessageModel *model = [self.conversationDataRepository objectAtIndex:indexPath.row];
    // RCMessageContent *messageContent = model.content;
    RCMessageCell *__cell =
        [collectionView dequeueReusableCellWithReuseIdentifier:rcUnknownMessageCellIndentifier forIndexPath:indexPath];
    [__cell setDataModel:model];
    return __cell;
}

- (CGSize)rcConversationCollectionView:(UICollectionView *)collectionView
                                layout:(UICollectionViewLayout *)collectionViewLayout
                sizeForItemAtIndexPath:(NSIndexPath *)indexPath {
    CGFloat __width = CGRectGetWidth(collectionView.frame);
    CGFloat __height = 0;
    CGFloat maxMessageLabelWidth = __width - 30 * 2;
    NSString *localizedMessage = RCLocalizedString(@"unknown_message_cell_tip");
    CGSize __textSize = [RCKitUtility getTextDrawingSize:localizedMessage
                                                    font:[[RCKitConfig defaultConfig].font fontOfFourthLevel]
                                         constrainedSize:CGSizeMake(maxMessageLabelWidth, 2000)];
    __textSize = CGSizeMake(ceilf(__textSize.width), ceilf(__textSize.height));
    CGSize __labelSize = CGSizeMake(__textSize.width + 5, __textSize.height + 6);
    __height = __labelSize.height;
    return CGSizeMake(collectionView.bounds.size.width, __height);
}




#pragma mark - 进入其他的子页面
/**
 *  打开大图。开发者可以重写，自己下载并且展示图片。默认使用内置controller
 *
 *  @param imageMessageContent 图片消息内容
 */
- (void)presentImagePreviewController:(RCMessageModel *)model {
    [self presentImagePreviewController:model onlyPreviewCurrentMessage:self.isThreadMessageDetail];
}

- (void)presentImagePreviewController:(RCMessageModel *)model
            onlyPreviewCurrentMessage:(BOOL)onlyPreviewCurrentMessage {
    RCImageSlideController *_imagePreviewVC = [[RCImageSlideController alloc] init];
    _imagePreviewVC.messageModel = model;
    _imagePreviewVC.onlyPreviewCurrentMessage = onlyPreviewCurrentMessage;
    RCBaseNavigationController *nav = [[RCBaseNavigationController alloc] initWithRootViewController:_imagePreviewVC];
    if (self.navigationController) {
        //导航和原有的配色保持一直
        UIImage *image = [self.navigationController.navigationBar backgroundImageForBarMetrics:UIBarMetricsDefault];
        [nav.navigationBar setBackgroundImage:image forBarMetrics:UIBarMetricsDefault];
    }
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)presentDestructImagePreviewController:(RCMessageModel *)model {
    RCDestructImageBrowseController *_imagePreviewVC = [[RCDestructImageBrowseController alloc] init];
    _imagePreviewVC.messageModel = model;
    RCBaseNavigationController *nav = [[RCBaseNavigationController alloc] initWithRootViewController:_imagePreviewVC];
    if (self.navigationController) {
        //导航和原有的配色保持一直
        UIImage *image = [self.navigationController.navigationBar backgroundImageForBarMetrics:UIBarMetricsDefault];
        [nav.navigationBar setBackgroundImage:image forBarMetrics:UIBarMetricsDefault];
    }
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:nav
                       animated:YES
                     completion:^{

                     }];
}

- (void)pushGIFPreviewViewController:(RCMessageModel *)model {
    RCGIFPreviewViewController *gifPreviewVC = [[RCGIFPreviewViewController alloc] init];
    gifPreviewVC.messageModel = model;
    [self.navigationController pushViewController:gifPreviewVC animated:NO];
}

- (void)pushDestructGIFPreviewViewController:(RCMessageModel *)model {
    RCDestructGIFPreviewViewController *gifPreviewVC = [[RCDestructGIFPreviewViewController alloc] init];
    gifPreviewVC.messageModel = model;
    [self.navigationController pushViewController:gifPreviewVC animated:NO];
}

- (void)pushCombinePreviewViewController:(RCMessageModel *)model {
    NSString *navTitle = [RCCombineMessageUtility getCombineMessagePreviewVCTitle:(RCCombineMessage *)(model.content)];
    RCCombineMessagePreviewViewController *combinePreviewVC =
        [[RCCombineMessagePreviewViewController alloc] initWithMessageModel:model navTitle:navTitle];
    [self.navigationController pushViewController:combinePreviewVC animated:YES];
}

- (void)presentSightViewPreviewViewController:(RCMessageModel *)model {
    RCSightSlideViewController *svc = [[RCSightSlideViewController alloc] init];
    svc.messageModel = model;
    RCBaseNavigationController *navc = [[RCBaseNavigationController alloc] initWithRootViewController:svc];
    navc.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:navc animated:YES completion:nil];
}

- (void)presentDestructSightViewPreviewViewController:(RCMessageModel *)model {
    RCDestructSightViewController *svc = [[RCDestructSightViewController alloc] init];
    svc.messageModel = model;
    RCBaseNavigationController *navc = [[RCBaseNavigationController alloc] initWithRootViewController:svc];
    navc.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:navc
                       animated:YES
                     completion:^{

                     }];
}

/**
 *  打开地理位置。开发者可以重写，自己根据经纬度打开地图显示位置。默认使用内置地图
 *
 *  @param locationMessageContent 位置消息
 */
- (void)presentLocationViewController:(RCLocationMessage *)locationMessageContent {
    Class type = NSClassFromString(@"RCLocationViewController");
    if (type) {
        RCLocationViewController *locationViewController = [[type alloc] initWithLocationMessage:locationMessageContent];
        RCBaseNavigationController *navc = [[RCBaseNavigationController alloc] initWithRootViewController:locationViewController];
        if (self.navigationController) {
            //导航和原有的配色保持一直
            UIImage *image = [self.navigationController.navigationBar backgroundImageForBarMetrics:UIBarMetricsDefault];
            [navc.navigationBar setBackgroundImage:image forBarMetrics:UIBarMetricsDefault];
        }
        navc.modalPresentationStyle = UIModalPresentationFullScreen;
        [self presentViewController:navc animated:YES completion:NULL];
    }
}

- (void)locationPicker:(id)locationPicker
     didSelectLocation:(CLLocationCoordinate2D)location
          locationName:(NSString *)locationName
         mapScreenShot:(UIImage *)mapScreenShot {
    Class locationMessageClass = NSClassFromString(@"RCLocationMessage");
    SEL selector = NSSelectorFromString(@"messageWithLocationImage:location:locationName:");
    if (!locationMessageClass || ![locationMessageClass respondsToSelector:selector]) {
        return;
    }

    NSMethodSignature *signature = [locationMessageClass methodSignatureForSelector:selector];
    if (!signature) {
        return;
    }

    NSInvocation *invocation = [NSInvocation invocationWithMethodSignature:signature];
    invocation.target = locationMessageClass;
    invocation.selector = selector;
    UIImage *locationImage = mapScreenShot;
    NSString *safeLocationName = locationName ?: @"";
    [invocation setArgument:&locationImage atIndex:2];
    [invocation setArgument:&location atIndex:3];
    [invocation setArgument:&safeLocationName atIndex:4];
    [invocation invoke];

    __unsafe_unretained RCMessageContent *tmpMessage = nil;
    [invocation getReturnValue:&tmpMessage];
    RCMessageContent *locationMessage = tmpMessage;
    if (locationMessage) {
        [self sendMessage:locationMessage pushContent:nil];
    }
}

- (void)presentFilePreviewViewController:(RCMessageModel *)model {
    RCFilePreviewViewController *fileViewController = [[RCFilePreviewViewController alloc] init];
    fileViewController.messageModel = model;
    [self.navigationController pushViewController:fileViewController animated:YES];
}

#pragma mark - 消息发送
- (void)sendMessage:(RCMessageContent *)messageContent pushContent:(NSString *)pushContent {
    messageContent = [self willSendMessage:messageContent];
    if (messageContent == nil) {
        return;
    }
    [self.util doSendMessage:messageContent pushContent:pushContent];
}

- (void)onlySendMessage:(RCMessageContent *)messageContent pushContent:(NSString *)pushContent {
    messageContent = [self willSendMessage:messageContent];
    if (messageContent == nil) {
        return;
    }
    [self.util doOnlySendMessage:messageContent pushContent:pushContent];
}

- (void)sendMediaMessage:(RCMessageContent *)messageContent pushContent:(NSString *)pushContent {
    messageContent = [self willSendMessage:messageContent];
    if (messageContent == nil) {
        return;
    }
    [self.util doSendMessage:messageContent pushContent:pushContent];
}

- (BOOL)applyQuoteInfoIfActiveToMessage:(RCMessage *)message {
    return [self.util applyQuoteInfoIfActiveToMessage:message];
}

- (void)sendMediaMessage:(RCMessageContent *)messageContent
             pushContent:(NSString *)pushContent
               appUpload:(BOOL)appUpload {
    if (!appUpload) {
        [self sendMessage:messageContent pushContent:pushContent];
        return;
    }
    messageContent = [self willSendMessage:messageContent];
    if (messageContent == nil) {
        return;
    }
    __weak typeof(self) ws = self;
    RCConversationType conversationType = self.conversationType;
    NSString *targetId = [self.targetId copy];
    RCMessage *message = [[RCMessage alloc] initWithType:conversationType
                                                targetId:targetId
                                               channelId:self.channelId
                                               direction:MessageDirection_SEND
                                                 content:messageContent];
    if (![self.util prepareOutgoingMessage:message]) {
        return;
    }
    [[RCCoreClient sharedCoreClient] sendMediaMessage:message
                                          pushContent:pushContent
                                             pushData:@""
                                             attached:^(RCMessage * _Nullable attachedMessage) {
        [[NSNotificationCenter defaultCenter] postNotificationName:@"RCKitSendingMessageNotification"
                                                            object:attachedMessage
                                                          userInfo:nil];
    }uploadPrepare:^(RCUploadMediaStatusListener *uploadListener) {
        [ws uploadMedia:uploadListener.currentMessage uploadListener:uploadListener];
    }
                                             progress:^(int progress, long messageId) {
        NSDictionary *statusDic = @{
            @"targetId" : targetId,
            @"conversationType" : @(conversationType),
            @"messageId" : @(messageId),
            @"sentStatus" : @(SentStatus_SENDING),
            @"progress" : @(progress)
        };
        [[NSNotificationCenter defaultCenter] postNotificationName:@"RCKitSendingMessageNotification"
                                                            object:nil
                                                          userInfo:statusDic];
    }
                                              success:^(long messageId) {
        NSDictionary *statusDic = @{
            @"targetId" : targetId,
            @"conversationType" : @(conversationType),
            @"messageId" : @(messageId),
            @"sentStatus" : @(SentStatus_SENT),
            @"content" : messageContent
        };
        [[NSNotificationCenter defaultCenter] postNotificationName:@"RCKitSendingMessageNotification"
                                                            object:nil
                                                          userInfo:statusDic];
    }
                                                error:^(RCErrorCode errorCode, long messageId) {
        NSDictionary *statusDic = @{
            @"targetId" : targetId,
            @"conversationType" : @(conversationType),
            @"messageId" : @(messageId),
            @"sentStatus" : @(SentStatus_FAILED),
            @"error" : @(errorCode),
            @"content" : messageContent
        };
        [[NSNotificationCenter defaultCenter] postNotificationName:@"RCKitSendingMessageNotification"
                                                            object:nil
                                                          userInfo:statusDic];
    }
                                               cancel:^(long messageId) {
        NSDictionary *statusDic = @{
            @"targetId" : targetId,
            @"conversationType" : @(conversationType),
            @"messageId" : @(messageId),
            @"sentStatus" : @(SentStatus_CANCELED),
            @"content" : messageContent
        };
        [[NSNotificationCenter defaultCenter] postNotificationName:@"RCKitSendingMessageNotification"
                                                            object:nil
                                                          userInfo:statusDic];
    }];

}

- (void)uploadMedia:(RCMessage *)message uploadListener:(RCUploadMediaStatusListener *)uploadListener {
    uploadListener.errorBlock(-1);
    NSLog(@"error, App应该实现uploadMedia:uploadListener:函数用来上传媒体");
    //        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
    //            int i = 0;
    //            for (i = 0; i < 100; i++) {
    //                uploadListener.updateBlock(i);
    //                [NSThread sleepForTimeInterval:0.2];
    //            }
    //            RCImageMessage *imageMsg = (RCImageMessage*)message.content;
    //            imageMsg.remoteUrl = @"http://www.rongcloud.cn/images/newVersion/bannerInner.png?0717";
    //            uploadListener.successBlock(imageMsg);
    //        });
}

//接口向后兼容 [[++
- (void)sendImageMessage:(RCImageMessage *)imageMessage pushContent:(NSString *)pushContent {
    [self sendMessage:imageMessage pushContent:pushContent];
}

- (void)sendImageMessage:(RCImageMessage *)imageMessage pushContent:(NSString *)pushContent appUpload:(BOOL)appUpload {
    if (!appUpload) {
        [self sendMessage:imageMessage pushContent:pushContent];
        return;
    }
    [self sendMediaMessage:imageMessage pushContent:pushContent appUpload:appUpload];
}

- (void)resendMessageWithModel:(RCMessageModel *)model {
    RCMessage *message = [[RCCoreClient sharedCoreClient] getMessage:model.messageId];
    BOOL needUploadMedia = NO;
    if ([message.content isKindOfClass:[RCMediaMessageContent class]]) {
        RCMediaMessageContent *mediaMessage = (RCMediaMessageContent *)message.content;
        if ([mediaMessage isKindOfClass:RCImageV2Message.class] || mediaMessage.remoteUrl.length <= 0) {
            needUploadMedia = YES;
            [[RCIM sharedRCIM] sendMediaMessage:message pushContent:nil pushData:nil attached:nil progress:nil successBlock:^(RCMessage *successMessage) {
                
            } errorBlock:^(RCErrorCode nErrorCode, RCMessage *errorMessage) {
                
            } cancel:^(RCMessage *cancelMessage) {
                
            }];
        }
    }
    if (!needUploadMedia) {
        [[RCIM sharedRCIM] sendMessage:message pushContent:nil pushData:nil successBlock:^(RCMessage *successMessage) {
            
        } errorBlock:^(RCErrorCode nErrorCode, RCMessage *errorMessage) {
            
        }];
    }
}

- (void)resendMessage:(RCMessageContent *)messageContent {
    if ([messageContent isMemberOfClass:RCImageMessage.class]) {
        RCImageMessage *imageMessage = (RCImageMessage *)messageContent;
        if (imageMessage.imageUrl) {
            imageMessage.originalImage = [UIImage imageWithContentsOfFile:imageMessage.imageUrl];
        } else {
            imageMessage.originalImage = [UIImage imageWithContentsOfFile:imageMessage.localPath];
        }
        [self sendMessage:imageMessage pushContent:nil];
    } else if ([messageContent isMemberOfClass:RCFileMessage.class]) {
        RCFileMessage *fileMessage = (RCFileMessage *)messageContent;
        [self sendMessage:fileMessage pushContent:nil];
    } else {
        [self sendMessage:messageContent pushContent:nil];
    }
}

- (void)uploadImage:(RCMessage *)message uploadListener:(RCUploadImageStatusListener *)uploadListener {
    if (!uploadListener) {
        NSLog(@"error, App应该实现uploadImage函数用来上传图片");
        return;
    }
    uploadListener.errorBlock(-1);
    NSLog(@"error, App应该实现uploadImage函数用来上传图片");
    //    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
    //        int i = 0;
    //        for (i = 0; i < 100; i++) {
    //            uploadListener.updateBlock(i);
    //            [NSThread sleepForTimeInterval:0.2];
    //        }
    //        uploadListener.successBlock(@"http://www.rongcloud.cn/images/newVersion/bannerInner.png?0717");
    //    });
}
//接口向后兼容 --]]

- (void)cancelUploadMedia:(RCMessageModel *)model {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[RCIM sharedRCIM] cancelSendMediaMessage:model.messageId];
    });
}

- (void)cancelResendMessageIfNeed:(RCMessageModel *)model {
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([[RCResendManager sharedManager] needResend:model.messageId]) {
            [[RCResendManager sharedManager] removeResendMessage:model.messageId];
        }
    });
}

#pragma mark - 消息编辑




#pragma mark - RCChatSessionInputBarControlDelegate 输入工具栏回调

- (BOOL)shouldFollowBottomOnInputBarChange {
    return !self.applyingConversationSizeLayout &&
        (![self rc_isThreadMessageLocationProtected] || [self.dataSource isAtTheBottomOfTableViewForLayout]);
}

- (void)chatInputBar:(RCChatSessionInputBarControl *)chatInputBar shouldChangeFrame:(CGRect)frame {
    if ([self updateReferenceViewFrame]) {
        return;
    }
    BOOL shouldFollowBottom = [self shouldFollowBottomOnInputBarChange];
    RCThreadScrollLog(self.dataSource, @"input.before top=%.2f follow=%d layout=%d appeared=%d located=%d status=%ld hidden=%d",
                      CGRectGetMinY(frame), shouldFollowBottom, self.applyingConversationSizeLayout, self.isConversationAppear,
                      self.locatedMessageSentTime != 0, (long)chatInputBar.currentBottomBarStatus, chatInputBar.hidden);
    CGRect collectionViewRect = self.conversationMessageCollectionView.frame;
    collectionViewRect.size.height = CGRectGetMinY(frame) - collectionViewRect.origin.y;
    if (!chatInputBar.hidden) {
        [self.conversationMessageCollectionView setFrame:collectionViewRect];
    }
    [self updateUnreadMsgCountLabelFrame];
    
    if (shouldFollowBottom && (self.locatedMessageSentTime == 0 || self.isConversationAppear)) {
        //在viewwillapear和viewdidload之前，如果强制定位，则不滑动到底部
        if (self.dataSource.isLoadingHistoryMessage || [self isRemainMessageExisted]) {
            [self loadRemainMessageAndScrollToBottom:YES];
        } else if (self.isConversationAppear || self.chatSessionInputBarControl.currentBottomBarStatus == KBottomBarKeyboardStatus) {
            [self scrollToBottomAnimated:NO];
        }
    }
    RCThreadScrollLog(self.dataSource, @"input.after");
}

- (void)inputTextViewDidTouchSendKey:(UITextView *)inputTextView {
    RCThreadScrollLog(self.dataSource, @"send.tap");
    if (!RCKitIsTextWithinMessageInputLimit(inputTextView.text)) {
        return;
    }
    if ([self sendReferenceMessage:inputTextView.text]) {
        return;
    }
    RCTextMessage *rcTextMessage = [RCTextMessage messageWithContent:inputTextView.text];
    rcTextMessage.mentionedInfo = self.chatSessionInputBarControl.mentionedInfo;
    [self sendMessage:rcTextMessage pushContent:nil];
}

- (void)inputTextView:(UITextView *)inputTextView
    shouldChangeTextInRange:(NSRange)range
            replacementText:(NSString *)text {
    [self p_sendTypingStatusIfNeedWithText:text];
    
    //接收 10 条以上消息,进入到聊天页面点击键盘使弹起,再次点击右上角 x 条未读消息,键盘输入文本，页面没有滚动到底部
    if (![self rc_isThreadMessageLocationProtected] &&
        (self.dataSource.isLoadingHistoryMessage || [self isRemainMessageExisted])) {
        [self loadRemainMessageAndScrollToBottom:YES];
    }
}

- (void)inputTextViewDidChange:(UITextView *)textView {
    [self p_hideMessageLongPressMenuForTextView:textView];
    if (!self.placeholderLabel) {
        return;
    }
    if (textView.text.length > 0) {
        self.placeholderLabel.hidden = YES;
    } else {
        self.placeholderLabel.hidden = NO;
    }
}

- (void)p_hideMessageLongPressMenuForTextView:(UITextView *)textView {
    if ([textView isKindOfClass:[RCTextView class]]) {
        ((RCTextView *)textView).disableActionMenu = NO;
    }

    UIMenuController *menu = [UIMenuController sharedMenuController];
    if (menu.menuItems.count > 0 || menu.isMenuVisible) {
        if (@available(iOS 13.0, *)) {
            [menu hideMenuFromView:self.view];
        } else {
            [menu setMenuVisible:NO animated:NO];
        }
        [menu setMenuItems:nil];
    }
    [[RCMenuController sharedMenuController] hideMenuAnimated:NO];
}

- (void)p_invalidateMessageMenuForUId:(NSString *)messageUId messageId:(long)messageId {
    RCMessageModel *selected = self.currentSelectedModel;
    BOOL matchesSelection = (messageUId.length > 0 && [selected.messageUId isEqualToString:messageUId]) ||
        (messageId > 0 && selected.messageId == messageId);
    if (!matchesSelection) {
        return;
    }
    self.currentSelectedModel = nil;
    if (self.isConversationAppear) {
        RCTextView *inputTextView = [self edit_isMessageEditing]
            ? self.editInputBarControl.editInputContainer.inputTextView
            : self.chatSessionInputBarControl.inputTextView;
        [self p_hideMessageLongPressMenuForTextView:inputTextView];
    }
}

- (void)inputTextViewDidChangeOnEndVoiceTransfer:(UITextView *)inputTextView {
    // 讯飞语音输入的文字结束时，也要发送“正在输入”消息
    [self p_sendTypingStatusIfNeedWithText:inputTextView.text];
}

- (void)p_sendTypingStatusIfNeedWithText:(NSString *)text {
    if (RCKitConfigCenter.message.enableTypingStatus && ![text isEqualToString:@"\n"]) {
        [[RCCoreClient sharedCoreClient] sendTypingStatus:self.conversationType
                                               targetId:self.targetId
                                            contentType:[RCTextMessage getObjectName]];
    }
}

- (void)robotSwitchButtonDidTouch{
    [self.csUtil robotSwitchButtonDidTouch];
}

- (void)pluginBoardView:(RCPluginBoardView *)pluginBoardView clickedItemWithTag:(NSInteger)tag {
    switch (tag) {
    case PLUGIN_BOARD_ITEM_ALBUM_TAG: {
        [self openSystemAlbum];
    } break;
    case PLUGIN_BOARD_ITEM_CAMERA_TAG: {
        [self openSystemCamera];
    } break;
    case PLUGIN_BOARD_ITEM_LOCATION_TAG: {
        [self openLocationPicker];
    } break;
    case PLUGIN_BOARD_ITEM_DESTRUCT_TAG: {
        [self switchDestructMessageMode];
    } break;
    case PLUGIN_BOARD_ITEM_FILE_TAG: {
        [self openFileSelector];
    } break;
    case PLUGIN_BOARD_ITEM_EVA_TAG: {
        [self commentCustomerServiceWithStatus:self.csUtil.currentServiceStatus commentId:nil quitAfterComment:NO];
    } break;
    case PLUGIN_BOARD_ITEM_VOICE_INPUT_TAG: {
        if ([RCKitUtility isAudioHolding]) {
            NSString *alertMessage = RCLocalizedString(@"AudioHoldingWarning");
            [RCAlertView showAlertController:alertMessage message:nil hiddenAfterDelay:1 inViewController:self];
        } else {
            [self openDynamicFunction:tag];
        }
    } break;
    default: { [self openDynamicFunction:tag]; } break;
    }
}

- (void)presentViewController:(UIViewController *)viewController functionTag:(NSInteger)functionTag {
    switch (functionTag) {
    case PLUGIN_BOARD_ITEM_ALBUM_TAG:
    case PLUGIN_BOARD_ITEM_CAMERA_TAG:
    case PLUGIN_BOARD_ITEM_LOCATION_TAG:
    case PLUGIN_BOARD_ITEM_FILE_TAG:
    case INPUT_MENTIONED_SELECT_TAG: {
        viewController.modalPresentationStyle = UIModalPresentationFullScreen;
        [self.navigationController presentViewController:viewController animated:YES completion:nil];
    } break;
    default: { } break; }
}

#pragma mark 输入工具栏各种扩展功能点击事件
//打开系统相册
- (void)openSystemAlbum {
    [self.chatSessionInputBarControl openSystemAlbum];
}
//打开相机
- (void)openSystemCamera {
    [self.chatSessionInputBarControl openSystemCamera];
}

//开关阅后即焚功能
- (void)switchDestructMessageMode {
    if (self.chatSessionInputBarControl.destructMessageMode) {
        [self.chatSessionInputBarControl resetToDefaultStatus];
    } else {
        [self.util alertDestructMessageRemind];
        [self.chatSessionInputBarControl setDefaultInputType:RCChatSessionInputBarInputDestructMode];
    }
}

//打开位置
- (void)openLocationPicker {
    [self.chatSessionInputBarControl openLocationPicker];
}

//打开文件选择
- (void)openFileSelector {
    [self.chatSessionInputBarControl openFileSelector];
}
//打开其他的 Extention 功能，如音视频功能
- (void)openDynamicFunction:(NSInteger)functionTag {
    [self.chatSessionInputBarControl openDynamicFunction:functionTag];
}

- (void)emojiView:(RCEmojiBoardView *)emojiView didTouchedEmoji:(NSString *)touchedEmoji {

    if (RCKitConfigCenter.message.enableTypingStatus) {
        [[RCCoreClient sharedCoreClient] sendTypingStatus:self.conversationType
                                               targetId:self.targetId
                                            contentType:[RCTextMessage getObjectName]];
    }
    self.placeholderLabel.hidden = self.chatSessionInputBarControl.inputTextView.text.length > 0;
}

- (void)emojiView:(RCEmojiBoardView *)emojiView didTouchSendButton:(UIButton *)sendButton {
    NSString *inputText = self.chatSessionInputBarControl.inputTextView.text;
    if (!RCKitIsTextWithinMessageInputLimit(inputText)) {
        return;
    }
    if ([self sendReferenceMessage:inputText]) {
        return;
    }
    RCTextMessage *rcTextMessage = [RCTextMessage messageWithContent:inputText];
    rcTextMessage.mentionedInfo = self.chatSessionInputBarControl.mentionedInfo;

    [self sendMessage:rcTextMessage pushContent:nil];
    
    self.placeholderLabel.hidden = NO;
}

- (BOOL)commonPhrasesButtonDidTouch {
    return [self didTapCommonPhrasesButton];
}

//点击常用语的回调
- (void)commonPhrasesViewDidTouch:(NSString *)commonPhrases {
    RCTextMessage *rcTextMessage = [RCTextMessage messageWithContent:commonPhrases];
    [self sendMessage:rcTextMessage pushContent:nil];
}
#pragma mark 录音
//语音消息开始录音
- (void)recordDidBegin {
    if (RCKitConfigCenter.message.enableTypingStatus) {
        [[RCCoreClient sharedCoreClient] sendTypingStatus:self.conversationType
                                               targetId:self.targetId
                                            contentType:[RCVoiceMessage getObjectName]];
    }

    [self onBeginRecordEvent];
}

//语音消息录音结束
- (void)recordDidEnd:(NSData *)recordData duration:(long)duration error:(NSError *)error {
    if (error == nil) {
        if (self.conversationType == ConversationType_CUSTOMERSERVICE ||
            [RCCoreClient sharedCoreClient].voiceMsgType == RCVoiceMessageTypeOrdinary) {
            RCVoiceMessage *voiceMessage = [RCVoiceMessage messageWithAudio:recordData duration:duration];
            [self sendMessage:voiceMessage pushContent:nil];
        } else if ([RCCoreClient sharedCoreClient].voiceMsgType == RCVoiceMessageTypeHighQuality) {
            NSString *path = [self.util getHQVoiceMessageCachePath];
            [recordData writeToFile:path atomically:YES];
            RCHQVoiceMessage *hqVoiceMsg = [RCHQVoiceMessage messageWithPath:path duration:duration];
            [self sendMessage:hqVoiceMsg pushContent:nil];
        }
    }

    [self onEndRecordEvent];
}

//语音消息开始录音
- (void)recordDidCancel {
    [self onCancelRecordEvent];
}

//接口向后兼容[[++
- (void)onBeginRecordEvent {
}

- (void)onEndRecordEvent {
}

- (void)onCancelRecordEvent {
}
//接口向后兼容--]]

#pragma mark 事件回调
//图片选择回调
- (void)imageDataDidSelect:(NSArray *)selectedImages fullImageRequired:(BOOL)full {
    [self becomeFirstResponder];
    self.isTakeNewPhoto = NO;
    [self.util doSendSelectedMediaMessage:selectedImages fullImageRequired:full];
}

//选择相册图片或者拍照回调
- (void)imageDidCapture:(UIImage *)image {
    [self becomeFirstResponder];
    if ([[RCCoreClient sharedCoreClient] getAppSettings].isImageV2Enable) {
        RCImageV2Config *config = [[RCImageV2Config alloc] init];
        config.original = YES;
        RCImageV2Message *message = [RCImageV2Message messageWithImage:image config:config];
        self.isTakeNewPhoto = YES;
        [self sendMessage:message pushContent:nil];
        return;
    }
    image = [RCKitUtility fixOrientation:image];
    RCImageMessage *imageMessage = [RCImageMessage messageWithImage:image];
    self.isTakeNewPhoto = YES;
    [self sendMessage:imageMessage pushContent:nil];
}
//视频完成录制
- (void)sightDidFinishRecord:(NSString *)url thumbnail:(UIImage *)image duration:(NSUInteger)duration {
    RCSightMessage *sightMessage = [RCSightMessage messageWithLocalPath:url thumbnail:image duration:duration];
    [self sendMessage:sightMessage pushContent:nil];
}

- (void)sightDidRecordFailedWith:(NSError *)error status:(NSInteger)status {
    NSLog(@"sightDidRecordFailedWith: error %ld status %ld", error.code,status);
}

//文件列表被选中
- (void)fileDidSelect:(NSArray *)filePathList {
    [self becomeFirstResponder];
    NSArray *filePaths = [filePathList copy];
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        for (NSString *filePath in filePaths) {
            RCFileMessage *fileMessage = [RCFileMessage messageWithFile:filePath];
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (strongSelf) {
                    [strongSelf sendMessage:fileMessage pushContent:nil];
                }
            });
            [NSThread sleepForTimeInterval:0.5];
        }
    });
}

#pragma mark <RCChatSessionInputBarControlDataSource>
- (void)getSelectingUserIdList:(void (^)(NSArray<NSString *> *userIdList))completion
                   functionTag:(NSInteger)functionTag {
    switch (functionTag) {
    case INPUT_MENTIONED_SELECT_TAG: {
        if (self.conversationType == ConversationType_DISCUSSION) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
            [[RCDiscussionClient sharedDiscussionClient] getDiscussion:self.targetId
                success:^(RCDiscussion *discussion) {
                    if (completion) {
                        completion(discussion.memberIdList);
                    }
                }
                error:^(RCErrorCode status) {
                    if (completion) {
                        completion(nil);
                    }
                }];
#pragma clang diagnostic pop
        } else if (self.conversationType == ConversationType_GROUP) {
            if ([[RCIM sharedRCIM].groupMemberDataSource respondsToSelector:@selector(getAllMembersOfGroup:result:)]) {
                [[RCIM sharedRCIM]
                        .groupMemberDataSource getAllMembersOfGroup:self.targetId
                                                             result:^(NSArray<NSString *> *userIdList) {
                                                                 if (completion) {
                                                                     completion(userIdList);
                                                                 }
                                                             }];
            } else {
                if (completion) {
                    completion(nil);
                }
            }
        }
    } break;
    default: {
        if (completion) {
            completion(nil);
        }

    } break;
    }
}


- (NSDictionary *)getDraftExtraInfo {
    RCMessageModel *referenceModel = [self currentReferenceInputBarMessageModel];
    NSString *messageUId = [referenceModel.messageUId copy];
    return messageUId.length > 0 ? @{ RCKitReferencedMessageUId: messageUId } : @{};
}

- (void)didSetDraft:(NSDictionary *)info {
    NSString *referencedMessageUId = info[RCKitReferencedMessageUId];
    if (referencedMessageUId.length) {
        [RCCoreClient.sharedCoreClient getMessageByUId:referencedMessageUId completion:^(RCMessage * _Nullable message) {
            if (message.messageId == 0 || [message.content isKindOfClass:[RCRecallNotificationMessage class]]) {
                return;
            }
            for (RCMessageModel *model in self.conversationDataRepository) {
                if ([model.messageUId isEqualToString:referencedMessageUId]) {
                    self.currentSelectedModel = model;
                    break;
                }
            }
            if (!self.currentSelectedModel) {
                self.currentSelectedModel = [RCMessageModel modelWithMessage:message];
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                [self onReferenceMessageCellAndEditing:NO];
            });
        }];
    }
}

#pragma mark - RCMessagesLoadProtocol
- (void)noMoreMessageToFetch {}

#pragma mark - 单条消息处理
//复制消息内容
- (void)onCopyMessage:(id)sender {
    // self.msgInputBar.msgColumnTextView.disableActionMenu = NO;
    self.chatSessionInputBarControl.inputTextView.disableActionMenu = NO;
    UIPasteboard *pasteboard = [UIPasteboard generalPasteboard];
    // RCMessageCell* cell = _RCMessageCell;
    //判断是否文本消息
    if ([self.currentSelectedModel.content isKindOfClass:[RCTextMessage class]]) {
        RCTextMessage *text = (RCTextMessage *)self.currentSelectedModel.content;
        [pasteboard setString:text.content];
    } else if ([self.currentSelectedModel.content isKindOfClass:[RCReferenceMessage class]]) {
        RCReferenceMessage *refer = (RCReferenceMessage *)self.currentSelectedModel.content;
        [pasteboard setString:refer.content];
    } else if ([self.currentSelectedModel.content isKindOfClass:RCStreamMessage.class]) {
        RCStreamMessage *stream = (RCStreamMessage *)self.currentSelectedModel.content;
        if (stream.isSync) {
            NSString *content = stream.content;
            if (stream.content.length > RCStreamMessageTextLimit) {
                content = [content substringToIndex:RCStreamMessageTextLimit];
            }
            [pasteboard setString:content];
            return;
        }
        RCStreamSummaryModel *summary = [RCStreamUtilities parserStreamSummary:self.currentSelectedModel];
        [pasteboard setString:summary.summary];
    }
}
//删除消息内容
- (void)onThreadMessageMenuItem:(id)sender {
    NSString *messageUId = self.currentSelectedModel.messageUId;
    if (messageUId.length == 0) {
        return;
    }
    RCMessageModel *model = [self.util modelByMessageUId:messageUId];
    if (![self shouldShowThreadMessageMenuItemForModel:model]) {
        return;
    }
    [self openThreadMessageDetailWithParentModel:model targetReplyModel:nil];
}

- (void)onDeleteMessage:(id)sender {
    self.chatSessionInputBarControl.inputTextView.disableActionMenu = NO;
    RCMessageModel *model = self.currentSelectedModel;

    //删除消息时如果是当前播放的消息就停止播放
    if ([RCVoicePlayer defaultPlayer].messageId == model.messageId) {
        [self stopPlayingVoiceMessage];
    }
    RCNetworkStatus currentStatus = [[RCCoreClient sharedCoreClient] getCurrentNetworkStatus];
    if (model.messageUId.length > 0 && currentStatus == RC_NotReachable) {
        [RCAlertView showAlertController:nil message:RCLocalizedString(@"ConnectionDisconnect") cancelTitle:RCLocalizedString(@"Confirm") inViewController:self];
        return;
    }
    [self deleteMessage:model];
}

- (BOOL)isTranslationEnable {
    Class cls = NSClassFromString(@"RCTranslationClient");
    if (!cls
        || ![cls respondsToSelector:@selector(sharedInstance)]) {
        return NO;
    }
    id instance = [[cls class] sharedInstance];
    if ([instance respondsToSelector:@selector(isTextTranslationSupported)]) {
        return [instance isTextTranslationSupported];
    }
    return NO;
}
/// 翻译消息
/// @param sender sender
- (void)onTranslateMessageCell:(id)sender {
    RCMessageModel *model = self.currentSelectedModel;
    Class cls = NSClassFromString(@"RCTranslationClient");
    if (!cls
        || ![model.content isKindOfClass:[RCTextMessage class]]
        || ![cls respondsToSelector:@selector(sharedInstance)]) {
        return;
    }
    NSString *srcLanguage = [RCKitConfig defaultConfig].message.translationConfig.srcLanguage;
    NSString *targetLanguage = [RCKitConfig defaultConfig].message.translationConfig.targetLanguage;
    RCTextMessage *txtMessage = (RCTextMessage *)(model.content);
    model.translating = YES;
    model.translationCategory = RCTranslationCategoryText;
    [self uploadTranslationByModel:model];
    id instance = [[cls class] sharedInstance];
    if ([instance respondsToSelector:@selector(translate:text:srcLanguage:targetLanguage:)]) {
        // 验证是否可以翻译
        [instance translate:model.messageId
                       text:txtMessage.content
                srcLanguage:srcLanguage
             targetLanguage:targetLanguage];
    }
}

- (void)uploadTranslationByModel:(RCMessageModel *)model {
    NSIndexPath *indexPath = [self.util findDataIndexFromMessageList:model];
    if (indexPath) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self.conversationMessageCollectionView reloadItemsAtIndexPaths:@[indexPath]];
            [self scrollToShowCellAt:indexPath];
        });
    }
}

- (RCMessageModel *)translationModelForMessageID:(NSInteger)messageId {
    return [self.util modelByMessageID:messageId];
}
- (void)scrollToShowCellAt:(NSIndexPath *)indexPath {
   
    [self.conversationMessageCollectionView scrollToItemAtIndexPath:indexPath
                                                   atScrollPosition:UICollectionViewScrollPositionCenteredVertically
                                                           animated:YES];
}
//撤回消息动作
- (void)onRecallMessage:(id)sender {
    if ([self.util canRecallMessageOfModel:self.currentSelectedModel]) {
        self.chatSessionInputBarControl.inputTextView.disableActionMenu = NO;
        RCMessageModel *model = self.currentSelectedModel;
        [self recallMessage:model.messageId];
    } else {
        [RCAlertView showAlertController:nil message:RCLocalizedString(@"CanNotRecall") cancelTitle:RCLocalizedString(@"OK") inViewController:self];
    }
}
//撤回消息事件
- (void)recallMessage:(long)messageId {
    [[RCCoreClient sharedCoreClient] getMessage:messageId completion:^(RCMessage * _Nullable msg) {
        if (msg.messageDirection != MessageDirection_SEND && msg.sentStatus != SentStatus_SENT) {
            NSLog(@"Error，only successfully sent messages can be recalled！！！");
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            __block RCRecallMessageImageView *recallMessageImageView =
                [[RCRecallMessageImageView alloc] initWithFrame:CGRectMake(0, 0, 135, 135)];
            //将 recallMessageImageView 添加到优先级最高的 window 上,避免键盘被遮挡
            [[RCKitUtility getKeyWindow] addSubview:recallMessageImageView];
            [recallMessageImageView setCenter:CGPointMake(self.view.bounds.size.width / 2, self.view.bounds.size.height / 2)];
            [recallMessageImageView startAnimating];
            // 为兼容原有逻辑，此处从原消息配置中读取一次。
            RCRecallMessageOption *option = [[RCRecallMessageOption alloc] init];
            option.disableNotification = msg.messageConfig.disableNotification;
            [[RCCoreClient sharedCoreClient] recallMessage:msg
                                                    option:option
                                               pushContent:nil
                                                   success:^(RCMessage * _Nonnull recalledMessage) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if ([RCVoicePlayer defaultPlayer].messageId == msg.messageId) {
                        [self stopPlayingVoiceMessage];
                    }
                    
                    [recallMessageImageView stopAnimating];
                    [recallMessageImageView removeFromSuperview];
                    // private method
                    [[NSNotificationCenter defaultCenter] postNotificationName:@"RCEConversationUpdateNotification"
                                                                        object:nil];
                    // 本地主动撤回不会触发接收回调，复用远端撤回的完整消息通知路径。
                    [[NSNotificationCenter defaultCenter] postNotificationName:RCKitDispatchRecallMessageDetailNotification
                                                                        object:recalledMessage
                                                                      userInfo:nil];
                    // 同时通知会话列表同步摘要。
                    [[NSNotificationCenter defaultCenter] postNotificationName:RCKitDispatchRecallMessageNotification
                                                                        object:@(recalledMessage.messageId)];
                });
            } error:^(RCErrorCode errorCode) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    
                    [recallMessageImageView stopAnimating];
                    [recallMessageImageView removeFromSuperview];
                    [RCAlertView showAlertController:nil message:RCLocalizedString(@"MessageRecallFailed") cancelTitle:RCLocalizedString(@"OK") inViewController:self];
                });
            }];
        });
    }];
}

// 新增传入 message 的刷新方法
- (void)reloadRecalledMessageWithMessage:(RCMessage *)recalledMessage {
    [self.dataSource didReloadRecalledMessageWithMessage:recalledMessage];
    
    if ([self edit_isMessageEditing]) {
        RCMessageModel *model = [RCMessageModel modelWithMessage:recalledMessage];
        if (model) {
            [self edit_refreshEditInputReferenceViewIfNeeded:@[model] status:RCReferenceMessageStatusRecalled];
        }
    }
}

//重新加载撤回消息
- (void)reloadRecalledMessage:(long)recalledMsgId {
    [self p_invalidateMessageMenuForUId:nil messageId:recalledMsgId];
    if ([self edit_isMessageEditing]) {
        [[RCCoreClient sharedCoreClient] getMessage:recalledMsgId completion:^(RCMessage * _Nullable message) {
            [self reloadRecalledMessageWithMessage:message];
        }];
    } else {
        [self reloadRecalledMessageAndReferenceView:recalledMsgId];
    }
}

- (void)reloadRecalledMessageAndReferenceView:(long)recalledMsgId {
    [self.dataSource didReloadRecalledMessage:recalledMsgId];
    
    RCMessageModel *referenceModel = [self currentReferenceInputBarMessageModel];
    if (referenceModel && referenceModel.messageId == recalledMsgId) {
        [self dismissReferencingView:self.referencingView];
    }
}

//删除消息
- (void)deleteMessage:(RCMessageModel *)model {
    [self deleteMessage:model memoryOnly:NO];
}


/// 删除消息
/// - Parameters:
///   - model: model
///   - memoryOnly: 只删除内存数据(针对阅后即焚)
- (void)deleteMessage:(RCMessageModel *)model memoryOnly:(BOOL)memoryOnly {
    [self p_invalidateMessageMenuForUId:model.messageUId messageId:model.messageId];
    if (self.conversationDataRepository.count == 0) {
        return;
    }
    [self.util stopVoiceMessageIfNeed:model];
    
    NSIndexPath *indexPath = [self.util findDataIndexFromMessageList:model];
    if (!indexPath) {
        return;
    } else{
        //如果要删除的消息是显示时间的，且下一条消息又没有显示时间，则删除消息之后，下一条消息需要显示时间
        RCMessageModel *msgModel = self.conversationDataRepository[indexPath.row];
        if (msgModel.isDisplayMessageTime) {
            int nextIndex = (int)indexPath.row+1;
            if(nextIndex < self.conversationDataRepository.count){
                RCMessageModel *nextModel = self.conversationDataRepository[nextIndex];
                if (nextModel && !nextModel.isDisplayMessageTime) {
                    nextModel.isDisplayMessageTime = YES;
                    nextModel.cellSize = CGSizeZero;
                    NSInteger collectionCount = [self.conversationMessageCollectionView numberOfItemsInSection:0];
                    if (collectionCount == (NSInteger)self.conversationDataRepository.count &&
                        nextIndex < collectionCount) {
                        [self.conversationMessageCollectionView reloadItemsAtIndexPaths:@[[NSIndexPath indexPathForItem:nextIndex inSection:0]]];
                    }
                }
            }
        }
    }
    
    if ([model.content isKindOfClass:[RCMediaMessageContent class]]) {
        // 多媒体消息此刻要取消上传并停止重发逻辑
        [self cancelUploadMedia:model];
    }else {
        // 普通消息此刻要直接停止重发逻辑
        [self cancelResendMessageIfNeed:model];
    }

    long msgId = model.messageId;
    if(!memoryOnly) { // 已读回执的远端和本地都已清理, 无需重复删除
        if (self.needDeleteRemoteMessage && model.messageUId.length > 0) {
            // 用户设置需要删除远端消息
            RCMessage *delMsg = [[RCCoreClient sharedCoreClient] getMessage:msgId];
            if (delMsg && delMsg.messageUId.length > 0) {
                // 有远端消息可以调用删除远端删除
                [[RCCoreClient sharedCoreClient] deleteRemoteMessage:model.conversationType targetId:model.targetId messages:@[delMsg] success:nil error:nil];
            }else {
                // 未发送成功的，只删除本地消息
                [[RCCoreClient sharedCoreClient] deleteMessages:@[@(msgId)] completion:nil];
            }
        }else {
            // 用户未设置，只删除本地消息
            [[RCCoreClient sharedCoreClient] deleteMessages:@[@(msgId)] completion:nil];
        }
    }
    [self.conversationDataRepository removeObjectAtIndex:indexPath.item];
    //偶现 查看阅后即焚小视频或者图片， 切换到后台在进入崩溃，原因是 indexPath 越界，怀疑从后台进入后会自动重新刷新 collecttionView
    NSInteger collectionCount = [self.conversationMessageCollectionView numberOfItemsInSection:0];
    if (collectionCount == (NSInteger)self.conversationDataRepository.count + 1 &&
        indexPath.row < collectionCount) {
        [self.conversationMessageCollectionView deleteItemsAtIndexPaths:[NSArray arrayWithObject:indexPath]];
    } else {
        [self.conversationMessageCollectionView reloadData];
    }
    
    [self deleteOldMessageNotificationMessageIfNeed];
    
    if (model) {
        if ([[RCMessageSelectionUtility sharedManager] isContainMessage:model]) {
            [[RCMessageSelectionUtility sharedManager] removeMessageModel:model];
        }
    }
    // 消息删除后，清理引用消息
    RCMessageModel *referenceModel = [self currentReferenceInputBarMessageModel];
    if (referenceModel && referenceModel.messageId == model.messageId) {
        [self dismissReferencingView:self.referencingView];
    }
    if (model.messageUId.length > 0) {
        [self.dataSource edit_setUIReferenceMessagesEditStatus:RCReferenceMessageStatusDeleted forMessageUIds:@[model.messageUId]];
        
        [self edit_refreshEditInputReferenceViewIfNeeded:@[model] status:RCReferenceMessageStatusDeleted];
    }
}

- (void)deleteOldMessageNotificationMessageIfNeed {
    //如果“以上是历史消息(RCOldMessageNotificationMessage)”上面或者下面没有消息了，把RCOldMessageNotificationMessage也删除
    if (self.conversationDataRepository.count > 0) {
        RCMessageModel *lastOldModel = self.conversationDataRepository[0];
        RCMessageModel *lastNewModel = self.conversationDataRepository[self.conversationDataRepository.count - 1];

        if ([lastOldModel.content isKindOfClass:[RCOldMessageNotificationMessage class]]) {
            NSIndexPath *indexPath = [NSIndexPath indexPathForRow:0 inSection:0];
            [self.conversationDataRepository removeObject:lastOldModel];
            NSInteger collectionCount = [self.conversationMessageCollectionView numberOfItemsInSection:0];
            if (collectionCount == (NSInteger)self.conversationDataRepository.count + 1 &&
                indexPath.row < collectionCount) {
                [self.conversationMessageCollectionView deleteItemsAtIndexPaths:[NSArray arrayWithObject:indexPath]];
            }

            //删除“以上是历史消息”之后，会话的第一条消息显示时间，并且调整高度
            if (self.conversationDataRepository.count > 0) {
                RCMessageModel *topMsg = (self.conversationDataRepository)[0];
                topMsg.isDisplayMessageTime = YES;
                topMsg.cellSize = CGSizeMake(topMsg.cellSize.width, topMsg.cellSize.height + 30);
                RCMessageCell *__cell = (RCMessageCell *)[self.conversationMessageCollectionView
                    cellForItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
                if (__cell) {
                    [__cell setDataModel:topMsg];
                }
            }
            [self.conversationMessageCollectionView reloadData];
        }
        if (self.conversationDataRepository.count > 0 &&
            lastNewModel == self.conversationDataRepository.lastObject &&
            [lastNewModel.content isKindOfClass:[RCOldMessageNotificationMessage class]]) {
            NSIndexPath *indexPath =
                [NSIndexPath indexPathForRow:self.conversationDataRepository.count - 1 inSection:0];
            [self.conversationDataRepository removeObject:lastNewModel];
            NSInteger collectionCount = [self.conversationMessageCollectionView numberOfItemsInSection:0];
            if (collectionCount == (NSInteger)self.conversationDataRepository.count + 1 &&
                indexPath.row < collectionCount) {
                [self.conversationMessageCollectionView deleteItemsAtIndexPaths:[NSArray arrayWithObject:indexPath]];
            } else {
                [self.conversationMessageCollectionView reloadData];
            }
        }
    }
}

- (void)clearConversationUnreadStatus {
    [self clearConversationUnreadStatusBeforeTimestamp:0];
}

- (void)clearConversationUnreadStatusBeforeTimestamp:(long long)timestamp {
    NSString *channelId = self.channelId ?: @"";
    RCConversationIdentifier *identifier = [[RCConversationIdentifier alloc]
        initWithConversationIdentifier:self.conversationType targetId:self.targetId channelId:channelId];
    __weak typeof(self) weakSelf = self;
    void (^completion)(BOOL) = ^(BOOL ret) {
        if (!ret) {
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:RCKitConversationReadStatusDidChangeNotification
                                                                object:identifier];
            [weakSelf notifyUpdateUnreadMessageCount];
        });
    };
    if (timestamp > 0) {
        [[RCChannelClient sharedChannelManager] clearMessagesUnreadStatus:identifier.type
                                                                targetId:identifier.targetId
                                                               channelId:channelId
                                                                    time:timestamp
                                                              completion:completion];
    } else {
        [[RCChannelClient sharedChannelManager] clearMessagesUnreadStatus:identifier.type
                                                                targetId:identifier.targetId
                                                               channelId:channelId
                                                              completion:completion];
    }
}

- (void)notifyUpdateUnreadMessageCount {
    __weak typeof(self) __weakself = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        __strong typeof(__weakself) strongSelf = __weakself;
        if (!strongSelf) {
            return;
        }
        if (strongSelf.allowsMessageCellSelection) {
            if (strongSelf.hasMultiSelectNavigationItems) {
                return;
            }
            strongSelf.rightBarButtonItems = strongSelf.navigationItem.rightBarButtonItems;
            strongSelf.leftItemsBeforeMultiSelect = strongSelf.navigationItem.leftBarButtonItems;
            strongSelf.hasMultiSelectNavigationItems = YES;
            strongSelf.navigationItem.rightBarButtonItems = nil;
            strongSelf.navigationItem.leftBarButtonItems = nil;
            UIBarButtonItem *left =
                [[UIBarButtonItem alloc] initWithTitle:RCLocalizedString(@"Cancel")
                                                 style:UIBarButtonItemStylePlain
                                                target:strongSelf
                                                action:@selector(onCancelMultiSelectEvent:)];

            [left setTintColor:RCKitConfigCenter.ui.globalNavigationBarTintColor];
            strongSelf.navigationItem.leftBarButtonItem = left;
        } else {
            if(!strongSelf.displayConversationTypeArray) {
                if (!strongSelf.hasMultiSelectNavigationItems) {
                    return;
                }
                strongSelf.hasMultiSelectNavigationItems = NO;
                strongSelf.navigationItem.leftBarButtonItems = strongSelf.leftItemsBeforeMultiSelect;
                strongSelf.leftItemsBeforeMultiSelect = nil;
                if (strongSelf.conversationType != ConversationType_Encrypted && strongSelf.rightBarButtonItems) {
                    strongSelf.navigationItem.rightBarButtonItems = strongSelf.rightBarButtonItems;
                    strongSelf.rightBarButtonItems = nil;
                }
                return;
            }
            [strongSelf refreshConversationBackItems];
            strongSelf.hasMultiSelectNavigationItems = NO;
            strongSelf.leftItemsBeforeMultiSelect = nil;
            if (strongSelf.rightBarButtonItems) {
                strongSelf.navigationItem.rightBarButtonItems = strongSelf.rightBarButtonItems;
                strongSelf.rightBarButtonItems = nil;
            }
        }
    });
}


#pragma mark override
- (void)didTapImageTxtMsgCell:(NSString *)tapedUrl webViewController:(UIViewController *)rcWebViewController {
    rcWebViewController.modalPresentationStyle = UIModalPresentationFullScreen;
    if ([rcWebViewController isKindOfClass:[SFSafariViewController class]]) {
        [self presentViewController:rcWebViewController animated:YES completion:nil];
    } else {
        UIWindow *window = [RCKitUtility getKeyWindow];
        UINavigationController *navigationController = (UINavigationController *)window.rootViewController;
        [navigationController pushViewController:rcWebViewController animated:YES];
    }
}

#pragma mark - PublicService
- (void)fetchPublicServiceProfile {
    if ([[RCIM sharedRCIM].publicServiceInfoDataSource respondsToSelector:@selector(publicServiceProfile:)]) {
        RCPublicServiceProfile *serviceProfile =
            [[RCIM sharedRCIM].publicServiceInfoDataSource publicServiceProfile:self.targetId];
        void (^configureInputBar)(RCPublicServiceProfile *profile) = ^(RCPublicServiceProfile *profile) {
            if (profile.menu.menuItems) {
                [self.chatSessionInputBarControl
                    setInputBarType:RCChatSessionInputBarControlPubType
                              style:RC_CHAT_INPUT_BAR_STYLE_SWITCH_CONTAINER_EXTENTION];
                self.chatSessionInputBarControl.publicServiceMenu = profile.menu;
            }
            if (profile.disableInput && profile.disableMenu) {
                self.chatSessionInputBarControl.hidden = YES;
                CGFloat screenHeight = self.view.bounds.size.height;
                CGRect originFrame = self.conversationMessageCollectionView.frame;
                originFrame.size.height =
                    screenHeight - originFrame.origin.y - [self getSafeAreaExtraBottomHeight];
                self.conversationMessageCollectionView.frame = originFrame;
            }
        };
        if (serviceProfile) {
            configureInputBar(serviceProfile);
        } else {
            [[RCIM sharedRCIM]
                    .publicServiceInfoDataSource getPublicServiceProfile:self.targetId
                                                              completion:^(RCPublicServiceProfile *profile) {
                                                                  configureInputBar(serviceProfile);
                                                              }];
        }

    } else {
        RCPublicServiceProfile *profile =
            [[RCPublicServiceClient sharedPublicServiceClient] getPublicServiceProfile:(RCPublicServiceType)self.conversationType
                                                   publicServiceId:self.targetId];
        if (profile.menu.menuItems) {
            [self.chatSessionInputBarControl setInputBarType:RCChatSessionInputBarControlPubType
                                                       style:RC_CHAT_INPUT_BAR_STYLE_SWITCH_CONTAINER_EXTENTION];
            self.chatSessionInputBarControl.publicServiceMenu = profile.menu;
        }
    }

    RCPublicServiceCommandMessage *entryCommond =
        [RCPublicServiceCommandMessage messageWithCommand:@"entry" data:nil];
    [self sendMessage:entryCommond pushContent:nil];
}

- (void)onPublicServiceMenuItemSelected:(RCPublicServiceMenuItem *)selectedMenuItem {
    if (selectedMenuItem.type == RC_PUBLIC_SERVICE_MENU_ITEM_VIEW) {
        [RCKitUtility openURLInSafariViewOrWebView:selectedMenuItem.url base:self];
    }
    /// VIEW  要不要发消息
    RCPublicServiceCommandMessage *command = [RCPublicServiceCommandMessage messageFromMenuItem:selectedMenuItem];
    if (command) {
        [[RCCoreClient sharedCoreClient] sendMessage:self.conversationType
            targetId:self.targetId
            content:command
            pushContent:nil
            pushData:nil
            attached:^(RCMessage * _Nullable message) {
            
            } success:^(long messageId) {

            }
            error:^(RCErrorCode nErrorCode, long messageId){

            }];
    }
}

- (void)didTapUrlInPublicServiceMessageCell:(NSString *)url model:(RCMessageModel *)model {
    UIViewController *viewController = nil;
    url = [RCKitUtility checkOrAppendHttpForUrl:url];
    if (![RCIM sharedRCIM].embeddedWebViewPreferred && RC_IOS_SYSTEM_VERSION_GREATER_THAN_OR_EQUAL_TO(@"9.0")) {
        viewController = [[SFSafariViewController alloc] initWithURL:[NSURL URLWithString:url]];
    } else {
        viewController = [RCKitUtility getPublicServiceWebViewController:url];
        [viewController setValue:RCKitConfigCenter.ui.globalNavigationBarTintColor forKey:@"backButtonTextColor"];
    }
    [self didTapImageTxtMsgCell:url webViewController:viewController];
}
- (void)didLongTouchPublicServiceMessageCell:(RCMessageModel *)model inView:(UIView *)view {
    [self didLongTouchMessageCell:model inView:view];
}

#pragma mark - Thread Message

- (void)openThreadMessageDetailWithParentModel:(RCMessageModel *)parentModel
                                targetReplyModel:(nullable RCMessageModel *)targetReplyModel {
    if (![RCThreadMessageManager isThreadMessageEnabled] || self.conversationType == ConversationType_SYSTEM) {
        return;
    }
    // 长按线程回复时，parentModel 实际是回复本身；必须用其 parentId 打开所属线程并定位该回复。
    RCMessageModel *resolvedReplyModel = targetReplyModel;
    if (!resolvedReplyModel && parentModel.parentId.length > 0) {
        resolvedReplyModel = parentModel;
    }
    NSString *parentId = resolvedReplyModel ? resolvedReplyModel.parentId : parentModel.messageUId;
    if (parentId.length <= 0) {
        return;
    }
    if (!resolvedReplyModel) {
        BOOL canOpenParent = [self hasViewableThreadForModel:parentModel]
            ? [RCThreadMessageManager canAccessThreadForModel:parentModel]
            : [self shouldShowThreadMessageMenuItemForModel:parentModel];
        if (!canOpenParent) {
            return;
        }
    }
    self.suppressUnreadClearOnce = YES;
    RCMessageModel *parentDisplayModel = resolvedReplyModel ? nil : parentModel;
    RCThreadMessageDetailViewController *viewController =
        [[RCThreadMessageDetailViewController alloc] initWithConversationType:self.conversationType
                                                                    targetId:self.targetId
                                                                   channelId:self.channelId
                                                                    parentId:parentId
                                                               parentMessage:parentDisplayModel
                                                               targetReply:resolvedReplyModel];
    self.openedThreadDetail = viewController;
    viewController.threadSourceConversation = self;
    if (self.navigationController) {
        [self.navigationController pushViewController:viewController animated:YES];
    } else {
        [self presentViewController:viewController animated:YES completion:nil];
    }
}

- (void)handleReturnFromThreadDetail:(RCConversationViewController *)threadDetail {
    if (threadDetail != self.openedThreadDetail || threadDetail.parentViewController ||
        threadDetail.presentingViewController) {
        return;
    }
    self.openedThreadDetail = nil;
    self.suppressUnreadClearOnce = NO;
    if (!self.isConversationAppear || !self.viewIfLoaded.window || self.presentedViewController ||
        (self.navigationController && self.navigationController.topViewController != self) ||
        UIApplication.sharedApplication.applicationState == UIApplicationStateBackground ||
        self.conversationType != threadDetail.conversationType || ![self.targetId isEqualToString:threadDetail.targetId] ||
        ![(self.channelId ?: @"") isEqualToString:(threadDetail.channelId ?: @"")]) {
        return;
    }

    [self.util syncReadStatusAfterThreadReturn];
    if (self.conversationType != ConversationType_ULTRAGROUP) {
        [self clearConversationUnreadStatus];
    }
}

- (void)refreshThreadParentLayoutsIfNeeded {
    if (!self.needsThreadParentLayoutRefresh || self.isThreadMessageDetail ||
        ![RCThreadMessageManager isThreadMessageEnabled]) {
        return;
    }
    self.needsThreadParentLayoutRefresh = NO;

    NSMutableArray<NSIndexPath *> *indexPaths = [NSMutableArray array];
    [self.conversationDataRepository enumerateObjectsUsingBlock:^(RCMessageModel *model, NSUInteger index, BOOL *stop) {
        if (model.isParent && model.parentId.length == 0) {
            // 返回会话时按最终计数重算；最后一条回复被删除后也要移除原来的回复区。
            model.cellSize = CGSizeZero;
            [indexPaths addObject:[NSIndexPath indexPathForItem:index inSection:0]];
        }
    }];
    if (indexPaths.count > 0) {
        [self reloadMessageReactionAtIndexPaths:indexPaths];
    }
}

- (void)updateThreadReplyCount {
    if (![RCThreadMessageManager isThreadMessageEnabled]) {
        return;
    }
    RCConversationIdentifier *identifier = [[RCConversationIdentifier alloc]
        initWithConversationIdentifier:self.conversationType targetId:self.targetId channelId:self.channelId];
    [[RCThreadMessageManager sharedManager] loadCountsForModels:self.conversationDataRepository
                                        conversationIdentifier:identifier];
}

- (void)rc_onThreadMessageCountDidUpdate:(NSNotification *)notification {
    NSDictionary *userInfo = notification.userInfo;
    if ([userInfo[@"conversationType"] integerValue] != self.conversationType ||
        ![userInfo[@"targetId"] isEqualToString:self.targetId] ||
        ![(userInfo[@"channelId"] ?: @"") isEqualToString:(self.channelId ?: @"")]) {
        return;
    }
    [self rc_threadMessageCountDidUpdateWithUserInfo:userInfo];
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
    dispatch_main_async_safe(^{
        long messageId = [userInfo[@"messageId"] longValue];
        NSString *messageUId = userInfo[@"messageUId"];
        RCMessageModel *notifiedModel = userInfo[@"messageModel"];

        RCMessageModel *localModel = nil;
        if (messageUId.length > 0) {
            localModel = [self.util modelByMessageUId:messageUId];
        }
        if (!localModel && messageId > 0) {
            localModel = [self.util modelByMessageID:messageId];
        }
        if (localModel) {
            [self deleteMessage:localModel memoryOnly:YES];
            return;
        }
        [self p_invalidateMessageMenuForUId:messageUId messageId:messageId];
        // 目标消息不在当前页数据中（例如历史消息未加载）时，仍需清理引用输入条并刷新引用它的消息卡片。
        RCMessageModel *referenceModel = [self currentReferenceInputBarMessageModel];
        BOOL matchesReference = referenceModel &&
            ((messageUId.length > 0 && [referenceModel.messageUId isEqualToString:messageUId]) ||
             (messageId > 0 && referenceModel.messageId == messageId));
        if (matchesReference) {
            [self dismissReferencingView:self.referencingView];
        }
        if (messageUId.length > 0) {
            [self.dataSource edit_setUIReferenceMessagesEditStatus:RCReferenceMessageStatusDeleted
                                                    forMessageUIds:@[ messageUId ]];
            if (notifiedModel) {
                [self edit_refreshEditInputReferenceViewIfNeeded:@[ notifiedModel ]
                                                          status:RCReferenceMessageStatusDeleted];
            }
        }
    });
}

- (void)rc_threadMessageCountDidUpdateWithUserInfo:(NSDictionary *)userInfo {
    NSDictionary<NSString *, NSDictionary *> *countsByParentId = userInfo[@"countsByParentId"];
    NSString *parentId = userInfo[@"parentId"];
    if (!countsByParentId && parentId.length > 0) {
        countsByParentId = @{ parentId : userInfo };
    }
    if (countsByParentId.count == 0 || self.isThreadMessageDetail) {
        return;
    }
    NSMutableArray<RCMessageModel *> *changedModels = [NSMutableArray array];
    NSArray<RCMessageModel *> *models = self.conversationDataRepository;
    if (self.dataSource.cachedReloadMessages.count > 0) {
        models = [models arrayByAddingObjectsFromArray:self.dataSource.cachedReloadMessages];
    }
    for (RCMessageModel *model in models) {
        if (model.parentId.length > 0 || model.messageUId.length == 0) {
            continue;
        }
        NSDictionary *countInfo = countsByParentId[model.messageUId];
        if (!countInfo[@"replyCount"]) {
            continue;
        }
        NSInteger count = MAX([countInfo[@"replyCount"] integerValue], 0);
        model.threadLastReplyTime = [countInfo[@"lastReplyTime"] longLongValue];
        if (!model.isParent || model.threadReplyCount != count) {
            model.isParent = YES;
            model.threadReplyCount = count;
            model.cellSize = CGSizeZero;
            [changedModels addObject:model];
        }
    }
    [self rc_refreshThreadCountCellsForModels:changedModels];
}

- (void)rc_refreshThreadCountCellsForModels:(NSArray<RCMessageModel *> *)models {
    if (models.count == 0) {
        return;
    }
    if (!self.isConversationAppear && (!self.viewIfLoaded.window || self.openedThreadDetail)) {
        // Recompute the final counts when returning to the parent conversation.
        self.needsThreadParentLayoutRefresh = YES;
        [self.conversationMessageCollectionView.collectionViewLayout invalidateLayout];
        return;
    }
    NSMutableOrderedSet<NSIndexPath *> *indexPaths = [NSMutableOrderedSet orderedSet];
    for (RCMessageModel *model in models) {
        NSUInteger item = [self.conversationDataRepository indexOfObjectIdenticalTo:model];
        if (item != NSNotFound) {
            [indexPaths addObject:[NSIndexPath indexPathForItem:item inSection:0]];
        }
    }
    // Use the existing anchored item reload, once for the changed parents in this batch.
    [self reloadMessageReactionAtIndexPaths:indexPaths.array];
}

- (void)rc_threadMessageReplyDidUpdate:(RCMessage *)reply {
    if (![RCThreadMessageManager isThreadMessageEnabled] || reply.conversationType != self.conversationType ||
        ![reply.targetId isEqualToString:self.targetId] ||
        ![(reply.channelId ?: @"") isEqualToString:(self.channelId ?: @"")] ||
        (self.isThreadMessageDetail && ![reply.threadInfo.parentId isEqualToString:self.threadParentId])) {
        return;
    }
    [[RCThreadMessageManager sharedManager] scheduleCountForReply:reply];
}

- (void)rc_threadMessageDataSourceDidUpdate {
}

- (void)rc_threadMessageResultDidLoad:(RCThreadMessageResult *)result {
}

- (void)rc_updateThreadParentWithResult:(RCThreadMessageResult *)result {
}

- (void)rc_threadMessageLoadDidFail:(RCErrorCode)errorCode isInitial:(BOOL)isInitial {
    if (!isInitial) {
        // 分页失败后等待下一次拖动，避免同一次滚动重复触发请求。
        self.isTouchScrolled = NO;
    }
}

- (void)rc_reloadThreadMessages {
    if (self.threadParentId.length <= 0) {
        return;
    }
    [self.conversationDataRepository removeAllObjects];
    [self.dataSource loadLatestHistoryMessage];
}

- (Class)rc_registeredMessageCellClassForModel:(RCMessageModel *)model {
    NSString *objectName = [[model.content class] getObjectName];
    if (objectName.length == 0) {
        return Nil;
    }
    Class sourceCellClass = model.threadParentStyle ? self.threadSourceConversation.cellMsgDict[objectName] : Nil;
    Class cellClass = sourceCellClass ?: self.cellMsgDict[objectName];
    return [cellClass isSubclassOfClass:RCMessageBaseCell.class] ? cellClass : Nil;
}

- (RCMessageBaseCell *)rc_messageCellForModel:(RCMessageModel *)model width:(CGFloat)width {
    Class cellClass = [self rc_registeredMessageCellClassForModel:model];
    if (!cellClass || width <= 0) {
        return nil;
    }
    CGFloat extraHeight = [self.util referenceExtraHeight:cellClass messageModel:model];
    CGSize size = [cellClass sizeForMessageModel:model
                          withCollectionViewWidth:width
                             referenceExtraHeight:extraHeight];
    RCMessageBaseCell *cell = [[cellClass alloc] initWithFrame:CGRectMake(0, 0, width, size.height)];
    cell.delegate = self;
    [cell setDataModel:model];
    return cell;
}

#pragma mark - 点击事件
- (BOOL)p_disableTapCell:(RCMessageModel *)model{
    if (nil == model) {
        return YES;
    }

    if (model.messageDirection == MessageDirection_RECEIVE && model.content.destructDuration > 0) {
        if ([self.util alertDestructMessageRemind]) {
            return YES;
        }
    }
    return NO;
}

//点击cell
- (BOOL)willTapMessageCell:(RCMessageModel *)model {
    return NO;
}

- (void)didTapMessageCell:(RCMessageModel *)model {
    DebugLog(@"%s", __FUNCTION__);
    
    if ([self willTapMessageCell:model] || [self p_disableTapCell:model]) {
        return;
    }

    RCMessageContent *_messageContent = model.content;

    if ([_messageContent isKindOfClass:RCImageV2Message.class] ||
        [_messageContent isMemberOfClass:[RCImageMessage class]]) {
        [self p_didTapMessageCellForImageMessage:model];
        return;
    }

    if ([_messageContent isMemberOfClass:[RCSightMessage class]]) {
        [self p_didTapMessageCellForSightMessage:model];
        return;
    }
    
    if ([_messageContent isMemberOfClass:[RCGIFMessage class]]) {
        [self p_didTapMessageCellForGIFMessage:model];
        return;
    }
    
    if ([_messageContent isMemberOfClass:[RCCombineMessage class]]) {
        [self p_didTapMessageCellForCombineMessage:model];
        return;
    }
    
    if ([_messageContent isMemberOfClass:[RCVoiceMessage class]] ||
        [_messageContent isMemberOfClass:[RCHQVoiceMessage class]]) {
        [self p_didTapMessageCellForVoiceMessage:model];
        return;
    }
    
    if ([model.objectName isEqualToString:@"RC:LBSMsg"]) {
        [self p_didTapMessageCellForLocationMessage:model];
        return;
    }
    
    if ([_messageContent isMemberOfClass:[RCTextMessage class]]) {
        // 线程回复正文不承担“查看话题”入口，只有引用区域点击时才进入线程详情。
        [self p_didTapMessageCellForTextMessage:model];
        return;
    }
    
    if ([self isExtensionCell:_messageContent]) {
        [[RongIMKitExtensionManager sharedManager] didTapMessageCell:model];
        return;
    }
    
    if ([_messageContent isMemberOfClass:[RCFileMessage class]]) {
        [self presentFilePreviewViewController:model];
        return;
    }
    
    if ([_messageContent isMemberOfClass:[RCCSPullLeaveMessage class]]) {
        [self.csUtil didTapCSPullLeaveMessage:model];
        return;
    }
}

// 长按语音转文本内容
- (void)didLongTouchSTTInfo:(RCMessageModel *)model inView:(UIView *)view {
    [self stt_didLongTouchSTTInfo:model inView:view];
}

- (NSArray<UIMenuItem *> *)getLongTouchSTTInfoMenuList:(RCMessageModel *)model {
    return [self stt_getLongTouchSTTInfoMenuList:model];
}

//长按消息内容
- (void)didLongTouchMessageCell:(RCMessageModel *)model inView:(UIView *)view {
    self.currentSelectedModel = model;
    
    RCTextView *inputTextView;
    if ([self edit_isMessageEditing]) {
        inputTextView = self.editInputBarControl.editInputContainer.inputTextView;
    } else {
        inputTextView = self.chatSessionInputBarControl.inputTextView;
    }
    inputTextView.disableActionMenu = YES;
    if (![inputTextView isFirstResponder]) {
        //聊天界面不为第一响应者时，长按消息，UIMenuController不能正常显示菜单
        // inputTextView 是第一响应者时，不需要再设置 self 为第一响应者，否则会导致键盘收起
        [self becomeFirstResponder];
    }
    NSArray *menuItems = [self getLongTouchMessageCellMenuList:model];
    CGRect rect = [self.view convertRect:view.frame fromView:view.superview];
    if ([RCKitUtility isTraditionInnerThemes]) {
        UIMenuController *menu = [UIMenuController sharedMenuController];
        [menu setMenuItems:menuItems];
        if (@available(iOS 13.0, *)) {
            [menu showMenuFromView:self.view rect:rect];
        } else {
            [menu setTargetRect:rect inView:self.view];
            [menu setMenuVisible:YES animated:YES];
        }
    } else {
        [[RCMenuController sharedMenuController] showMenuFromView:view
                                                            menuItems:menuItems
                                                        actionHandler:^(RCMenuItem * _Nonnull menuItem, NSInteger index) {
            if ([self respondsToSelector:menuItem.action]) {
                [self performSelector:menuItem.action
                           withObject:[menuItems objectAtIndex:index]];
            }
        }];
    }
}

- (NSArray<UIMenuItem *> *)getLongTouchMessageCellMenuList:(RCMessageModel *)model {
    if ([model.content isKindOfClass:RCStreamMessage.class]) {
        return [self getLongTouchStreamMessageCellMenuList:model];
    }
    UIMenuItem *copyItem = [[RCMenuItem alloc] initWithTitle:RCLocalizedString(@"Copy")
                                                       image:RCDynamicImage(@"conversation_menu_item_copy_img", @"")
                                                      action:@selector(onCopyMessage:)];
    UIMenuItem *deleteItem =
        [[RCMenuItem alloc] initWithTitle:RCLocalizedString(@"Delete")
                                    image:RCDynamicImage(@"conversation_menu_item_delete_img", @"")
                                   action:@selector(onDeleteMessage:)];

    UIMenuItem *recallItem =
        [[RCMenuItem alloc] initWithTitle:RCLocalizedString(@"Recall")
                                    image:RCDynamicImage(@"conversation_menu_item_recall_img", @"")
                                   action:@selector(onRecallMessage:)];
    UIMenuItem *multiSelectItem =
        [[RCMenuItem alloc] initWithTitle:RCLocalizedString(@"MessageTapMore")
                                    image:RCDynamicImage(@"conversation_menu_item_multiple_img", @"")
                                   action:@selector(onMultiSelectMessageCell:)];

    UIMenuItem *referItem =
        [[RCMenuItem alloc] initWithTitle:RCLocalizedString(@"Reference")
                                    image:RCDynamicImage(@"conversation_menu_item_reference_img", @"")
                                   action:@selector(onReferenceMessageCell:)];
    UIMenuItem *reactionItem =
        [[RCMenuItem alloc] initWithTitle:RCLocalizedString(@"MessageReaction")
                                    image:RCDynamicImage(@"conversation_menu_item_reaction_img", @"menu_item_reaction")
                                   action:@selector(onMessageReactionMenuItem:)];
    NSMutableArray *items = @[].mutableCopy;
    if (model.content.destructDuration > 0) {
        [items addObject:deleteItem];
        if ([self.util canRecallMessageOfModel:model]) {
            [items addObject:recallItem];
        }
    } else {
        if ([model.content isMemberOfClass:[RCTextMessage class]] ||
            [model.content isMemberOfClass:[RCReferenceMessage class]]) {
            [items addObject:copyItem];
        }
        // 语音转文本
        UIMenuItem *sttItem = [self stt_menuItemForModel:model];
        if (sttItem) {
            [items addObject:sttItem];
        }
        [items addObject:deleteItem];
        if ([self.util canRecallMessageOfModel:model]) {
            [items addObject:recallItem];
        }
        if ([self.util canReferenceMessage:model]) {
            [items addObject:referItem];
        }
        UIMenuItem *threadItem = [self threadMessageMenuItemForModel:model];
        if (threadItem) {
            [items addObject:threadItem];
        }
        if ([self shouldShowMessageReactionMenuForModel:model]) {
            [items addObject:reactionItem];
        }
        if ([model edit_isMessageEditable]) {
            UIMenuItem *editItem = [[RCMenuItem alloc] initWithTitle:RCLocalizedString(@"Edit")
                                                               image:RCDynamicImage(@"conversation_menu_item_edit_img", @"")
                                                              action:@selector(onEditMessage:)];
            [items addObject:editItem];
        }
    }
    
    BOOL translateEnable = [self isTranslationEnable] && !model.isTranslated && [model.content isKindOfClass:[RCTextMessage class]] && !model.translating;
    if (translateEnable) {
        UIMenuItem *transItem =
        [[RCMenuItem alloc] initWithTitle:RCLocalizedString(@"Translate")
                                    image:RCDynamicImage(@"conversation_menu_item_translation_img", @"")
                                   action:@selector(onTranslateMessageCell:)];
        [items addObject:transItem];
    }
    if (self.conversationType != ConversationType_SYSTEM) {
        [items addObject:multiSelectItem];
    }
    
    return items.copy;
}

- (BOOL)hasViewableThreadForModel:(RCMessageModel *)model {
    if (!model) {
        return NO;
    }
    if (model.parentId.length > 0) {
        return YES;
    }
    return model.isParent && model.threadReplyCount > 0;
}

- (BOOL)shouldShowThreadMessageMenuItemForModel:(RCMessageModel *)model {
    if (self.isThreadMessageDetail || self.conversationType == ConversationType_SYSTEM ||
        ![RCThreadMessageManager canAccessThreadForModel:model] || model.content.destructDuration > 0) {
        return NO;
    }
    if ([model.content isKindOfClass:RCStreamMessage.class] && ![self isStreamMessageCompleteForModel:model]) {
        return NO;
    }
    return [self hasViewableThreadForModel:model] ||
        (model.threadParentStatus == RCThreadMessageParentStatusNormal &&
         ![model.content isKindOfClass:RCRecallNotificationMessage.class]);
}

- (UIMenuItem *)threadMessageMenuItemForModel:(RCMessageModel *)model {
    if (![self shouldShowThreadMessageMenuItemForModel:model]) {
        return nil;
    }
    NSString *title = [self hasViewableThreadForModel:model] ? RCLocalizedString(@"ViewThread")
                                                           : RCLocalizedString(@"CreateThread");
    return [[RCMenuItem alloc] initWithTitle:title
                                      image:RCDynamicImage(@"conversation_menu_item_thread_img", @"menu_item_thread")
                                     action:@selector(onThreadMessageMenuItem:)];
}

- (BOOL)shouldShowMessageReactionMenuForModel:(RCMessageModel *)model {
    if (!RCKitConfigCenter.message.enableMessageReaction) {
        return NO;
    }
    if (self.conversationType != ConversationType_PRIVATE && self.conversationType != ConversationType_GROUP) {
        return NO;
    }
    if (model.messageUId.length == 0 || model.content.destructDuration > 0) {
        return NO;
    }
    if (![self isMessageReactionSupportedMessage:model]) {
        return NO;
    }
    return YES;
}

- (BOOL)isMessageReactionSupportedMessage:(RCMessageModel *)model {
    NSArray<Class> *supportedClasses = @[
        RCTextMessage.class, RCRichContentMessage.class, RCImageMessage.class, RCImageV2Message.class,
        RCGIFMessage.class, RCVoiceMessage.class, RCHQVoiceMessage.class, RCSightMessage.class, RCFileMessage.class,
        RCReferenceMessage.class, RCCombineMessage.class, RCCombineV2Message.class
    ];
    for (Class messageClass in supportedClasses) {
        if ([model.content isKindOfClass:messageClass]) {
            return YES;
        }
    }
    Class locationMessageClass = NSClassFromString(@"RCLocationMessage");
    if (locationMessageClass && [model.content isKindOfClass:locationMessageClass]) {
        return YES;
    }
    return NO;
}

- (void)onMessageReactionMenuItem:(id)sender {
    [self showMessageReactionPanelForModel:self.currentSelectedModel];
}

- (void)showMessageReactionPanelForModel:(RCMessageModel *)model {
    if (![self shouldShowMessageReactionMenuForModel:model]) {
        return;
    }
    [self resetDefaultBottomBarStatusIfNeeded];
    NSMutableArray<NSString *> *recentReactionIds = [NSMutableArray array];
    NSArray<RCMessageReactionUsageInfo *> *usageInfos = [[RCIM sharedRCIM] getFrequentlyUsedMessageReactionsWithCount:RCKitConfigCenter.message.frequentlyUsedReactionDisplayCount];
    for (RCMessageReactionUsageInfo *info in usageInfos) {
        if (info.reactionId.length > 0) {
            [recentReactionIds addObject:info.reactionId];
        }
    }
    [self.messageReactionPanelView dismiss];
    self.messageReactionPanelView = [[RCMessageReactionPanelView alloc] initWithRecentReactionIds:recentReactionIds];
    self.messageReactionPanelView.delegate = self;
    UIView *presentationView = [self messageReactionPresentationView];
    self.messageReactionPanelView.topLimitInset = [self messageReactionTopLimitInsetInView:presentationView];
    [self.messageReactionPanelView showInView:presentationView];
}

#pragma mark - Message Reaction

- (void)rc_preloadMessageReactionPreviewUserInfosForModel:(RCMessageModel *)model {
    if (!model) {
        return;
    }
    [self rc_preloadMessageReactionPreviewUserInfosForModels:@[ model ]];
}

- (void)rc_preloadMessageReactionPreviewUserInfosForModels:(NSArray<RCMessageModel *> *)models {
    if (!RCKitConfigCenter.message.enableMessageReaction || models.count == 0 ||
        RCKitConfigCenter.message.messageReactionDisplayMode == RCMessageReactionDisplayModeCountOnly) {
        return;
    }
    NSMutableOrderedSet<NSString *> *userIds = [NSMutableOrderedSet orderedSet];
    for (RCMessageModel *model in models) {
        NSArray<RCMessageReaction *> *reactions = [model rc_visibleReactions];
        for (RCMessageReaction *reaction in reactions) {
            NSArray<NSString *> *previewUserIds = [model rc_previewUserIdsForMessageReaction:reaction
                                                                                       limit:RCConversationMessageReactionPreviewUserLimit];
            for (NSString *userId in previewUserIds) {
                if (userId.length > 0) {
                    [userIds addObject:userId];
                }
            }
        }
    }
    if (userIds.count == 0) {
        return;
    }

    NSArray<NSString *> *allUserIds = userIds.array;
    [[RCUserInfoCacheManager sharedManager] preloadUserInfos:allUserIds];
    if (self.conversationType == ConversationType_GROUP && self.targetId.length > 0) {
        [[RCUserInfoCacheManager sharedManager] preloadGroupMembers:allUserIds inGroup:self.targetId];
    }
}

- (void)messageReactionPanelView:(RCMessageReactionPanelView *)panelView didSelectReactionId:(NSString *)reactionId {
    RCMessageModel *model = self.currentSelectedModel;
    [panelView dismiss];
    self.messageReactionPanelView = nil;
    [self performMessageReaction:reactionId forModel:model];
}

- (void)messageCell:(RCMessageCell *)cell didTapMessageReaction:(RCMessageReaction *)reaction message:(RCMessageModel *)message {
    if (reaction.reactionId.length == 0 || !message) {
        return;
    }
    [self performMessageReaction:reaction.reactionId forModel:message];
}

- (void)messageCell:(RCMessageCell *)cell didTapMessageReactionDetail:(RCMessageReaction *)reaction message:(RCMessageModel *)message {
    [self showMessageReactionDetailForModel:message reaction:reaction];
}

- (void)performMessageReaction:(NSString *)reactionId forModel:(RCMessageModel *)model {
    if (reactionId.length == 0 || model.messageUId.length == 0) {
        return;
    }
    if (![self willPerformMessageReactionWithReactionId:reactionId message:model]) {
        return;
    }
    RCUpdateMessageReactionParam *param = [[RCUpdateMessageReactionParam alloc] init];
    param.messageUId = model.messageUId;
    param.reactionId = reactionId;
    BOOL hasReacted = [self currentUserHasReacted:reactionId inModel:model];
    __weak typeof(self) weakSelf = self;
    void (^successBlock)(void) = ^{
        dispatch_main_async_safe(^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!hasReacted) {
                [[RCMessageReactionManager sharedManager] recordReactionUsage:reactionId];
            }
            [strongSelf applyLocalMessageReaction:reactionId
                                     operationType:(hasReacted ? RCMessageReactionOperationTypeRemoved
                                                               : RCMessageReactionOperationTypeAdded)
                                              model:model];
        });
    };
    void (^errorBlock)(RCErrorCode) = ^(RCErrorCode errorCode) {
        dispatch_main_async_safe(^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            [strongSelf notifyMessageReactionFailure:errorCode model:model reactionId:reactionId];
        });
    };
    if (hasReacted) {
        [[RCCoreClient sharedCoreClient] removeMessageReaction:param success:successBlock error:errorBlock];
    } else {
        [[RCCoreClient sharedCoreClient] addMessageReaction:param success:successBlock error:errorBlock];
    }
}

- (BOOL)currentUserHasReacted:(NSString *)reactionId inModel:(RCMessageModel *)model {
    for (RCMessageReaction *reaction in model.messageReactions) {
        if ([reaction.reactionId isEqualToString:reactionId]) {
            return reaction.hasCurrentUserReacted;
        }
    }
    return NO;
}

- (void)notifyMessageReactionFailure:(RCErrorCode)errorCode model:(RCMessageModel *)model reactionId:(NSString *)reactionId {
    [self showMessageReactionErrorWithErrorCode:errorCode message:model reactionId:reactionId];
}

- (BOOL)willPerformMessageReactionWithReactionId:(NSString *)reactionId message:(RCMessageModel *)message {
    return YES;
}

- (void)didTapUserInMessageReactionDetail:(RCMessageReactionUser *)user
                                  message:(RCMessageModel *)message
                                 reaction:(RCMessageReaction *)reaction {
}

- (void)presentMessageReactionDetailForMessage:(RCMessageModel *)message
                                      reaction:(RCMessageReaction *)reaction {
    NSArray<RCMessageReaction *> *reactions = [message rc_visibleReactions];
    if (reactions.count == 0) {
        return;
    }
    [self.messageReactionDetailView dismiss];
    self.messageReactionDetailModel = message;
    self.messageReactionDetailViewModel = [[RCMessageReactionDetailViewModel alloc] initWithMessageModel:message
                                                                                                reactions:reactions
                                                                                        selectedReactionId:reaction.reactionId];
    self.messageReactionDetailView = [[RCMessageReactionDetailView alloc] initWithReactions:reactions
                                                                         selectedReactionId:reaction.reactionId];
    self.messageReactionDetailView.delegate = self;
    [self bindMessageReactionDetailViewModel:self.messageReactionDetailViewModel
                                  detailView:self.messageReactionDetailView];
    UIView *presentationView = [self messageReactionPresentationView];
    self.messageReactionDetailView.topLimitInset = [self messageReactionTopLimitInsetInView:presentationView];
    [self.messageReactionDetailView showInView:presentationView];
    [self.messageReactionDetailViewModel loadInitialUsers];
}

- (UIView *)messageReactionPresentationView {
    return self.navigationController.view ?: self.view;
}

- (CGFloat)messageReactionTopLimitInsetInView:(UIView *)presentationView {
    CGFloat topLimitInset;
    if (@available(iOS 11.0, *)) {
        topLimitInset = presentationView.safeAreaInsets.top;
        if (presentationView) {
            CGRect safeAreaFrame = [self.view convertRect:self.view.safeAreaLayoutGuide.layoutFrame
                                                  toView:presentationView];
            topLimitInset = MAX(topLimitInset, CGRectGetMinY(safeAreaFrame));
        }
    } else {
        topLimitInset = [RCKitUtility getWindowSafeAreaInsets].top;
    }
    UINavigationBar *navigationBar = self.navigationController.navigationBar;
    if (!presentationView || !navigationBar || !navigationBar.superview ||
        self.navigationController.navigationBarHidden || navigationBar.hidden) {
        return topLimitInset;
    }
    CGRect navigationBarFrame = [navigationBar.superview convertRect:navigationBar.frame toView:presentationView];
    return MAX(topLimitInset, CGRectGetMaxY(navigationBarFrame));
}

- (void)showMessageReactionErrorWithErrorCode:(RCErrorCode)errorCode
                                      message:(RCMessageModel *)message
                                   reactionId:(NSString *)reactionId {
    NSString *errorMessage = [self messageReactionFailureMessage:errorCode];
    [RCAlertView showAlertController:nil message:errorMessage hiddenAfterDelay:1 inViewController:self];
}

- (NSString *)messageReactionFailureMessage:(RCErrorCode)errorCode {
    if (errorCode == RC_MSG_REACTION_LIMIT_REACHED || errorCode == RC_MSG_REACTION_USER_LIMIT_REACHED) {
        return RCLocalizedString(@"MessageReactionLimitReached");
    }
    return RCLocalizedString(@"MessageReactionFailed");
}

- (void)applyLocalMessageReaction:(NSString *)reactionId operationType:(RCMessageReactionOperationType)operationType model:(RCMessageModel *)model {
    if (!model) {
        return;
    }
    if (operationType == RCMessageReactionOperationTypeCleared) {
        if (reactionId.length == 0) {
            model.messageReactions = @[];
            model.hasReactions = NO;
            [self rc_preloadMessageReactionPreviewUserInfosForModel:model];
            [self reloadMessageReactionForModel:model];
        } else {
            NSMutableArray<RCMessageReaction *> *reactions = [NSMutableArray arrayWithArray:model.messageReactions ?: @[]];
            NSIndexSet *indexes = [reactions indexesOfObjectsPassingTest:^BOOL(RCMessageReaction *reaction, NSUInteger idx, BOOL *stop) {
                return [reaction.reactionId isEqualToString:reactionId];
            }];
            if (indexes.count > 0) {
                [reactions removeObjectsAtIndexes:indexes];
            }
            model.messageReactions = reactions.copy;
            model.hasReactions = model.messageReactions.count > 0;
            [self rc_preloadMessageReactionPreviewUserInfosForModel:model];
            [self reloadMessageReactionForModel:model];
        }
        return;
    }
    if (reactionId.length == 0) {
        return;
    }
    NSMutableArray<RCMessageReaction *> *reactions = [NSMutableArray arrayWithArray:model.messageReactions ?: @[]];
    RCMessageReaction *targetReaction = nil;
    for (RCMessageReaction *reaction in reactions) {
        if ([reaction.reactionId isEqualToString:reactionId]) {
            targetReaction = reaction;
            break;
        }
    }
    if (operationType == RCMessageReactionOperationTypeAdded) {
        if (!targetReaction) {
            targetReaction = [[RCMessageReaction alloc] init];
            targetReaction.messageUId = model.messageUId;
            targetReaction.reactionId = reactionId;
            [reactions addObject:targetReaction];
        }
        targetReaction.totalCount += targetReaction.hasCurrentUserReacted ? 0 : 1;
        targetReaction.hasCurrentUserReacted = YES;
    } else {
        if (!targetReaction) {
            return;
        }
        targetReaction.totalCount = MAX(targetReaction.totalCount - (targetReaction.hasCurrentUserReacted ? 1 : 0), 0);
        targetReaction.hasCurrentUserReacted = NO;
        if (targetReaction.totalCount <= 0) {
            [reactions removeObject:targetReaction];
        }
    }
    model.messageReactions = reactions.copy;
    model.hasReactions = model.messageReactions.count > 0;
    [self rc_preloadMessageReactionPreviewUserInfosForModel:model];
    [self reloadMessageReactionForModel:model];
}

- (void)showMessageReactionDetailForModel:(RCMessageModel *)model reaction:(RCMessageReaction *)reaction {
    if (!model || !reaction) {
        return;
    }
    [self presentMessageReactionDetailForMessage:model reaction:reaction];
}

- (void)bindMessageReactionDetailViewModel:(RCMessageReactionDetailViewModel *)viewModel
                                detailView:(RCMessageReactionDetailView *)detailView {
    if (!viewModel || !detailView) {
        return;
    }
    __weak typeof(self) weakSelf = self;
    viewModel.onUsersChanged = ^(BOOL append) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (strongSelf.messageReactionDetailViewModel != viewModel || strongSelf.messageReactionDetailView != detailView) {
            return;
        }
        [detailView updateUserItems:viewModel.userItems
                          totalCount:viewModel.totalCount
                       nextPageToken:viewModel.nextPageToken
                       forReactionId:viewModel.selectedReaction.reactionId
                              append:append];
    };
    viewModel.onLoadFailed = ^(RCErrorCode errorCode) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (strongSelf.messageReactionDetailViewModel != viewModel || strongSelf.messageReactionDetailView != detailView) {
            return;
        }
        [detailView endLoadingUsersForReactionId:viewModel.selectedReaction.reactionId];
    };
}

- (void)messageReactionDetailViewDidDismiss:(RCMessageReactionDetailView *)detailView {
    if (detailView == self.messageReactionDetailView) {
        [self.messageReactionDetailViewModel invalidate];
        self.messageReactionDetailViewModel = nil;
        self.messageReactionDetailView = nil;
        self.messageReactionDetailModel = nil;
    }
}

- (void)messageReactionDetailView:(RCMessageReactionDetailView *)detailView didSelectReaction:(RCMessageReaction *)reaction {
    [self.messageReactionDetailViewModel selectReaction:reaction];
}

- (void)messageReactionDetailView:(RCMessageReactionDetailView *)detailView
 didRequestMoreUsersForReaction:(RCMessageReaction *)reaction
                    nextPageToken:(NSString *)nextPageToken {
    [self.messageReactionDetailViewModel loadMoreUsers];
}

- (void)messageReactionDetailView:(RCMessageReactionDetailView *)detailView
                        didTapUser:(RCMessageReactionUser *)user
                          reaction:(RCMessageReaction *)reaction {
    [self didTapUserInMessageReactionDetail:user message:self.messageReactionDetailModel reaction:reaction];
}

- (void)updateMessageReactionSummaries:(NSDictionary<NSString *, NSArray<RCMessageReaction *> *> *)reactionsMap {
    if (reactionsMap.count == 0) {
        return;
    }
    NSMutableArray<NSIndexPath *> *indexPaths = [NSMutableArray array];
    NSMutableArray<RCMessageModel *> *updatedModels = [NSMutableArray array];
    [self.conversationDataRepository enumerateObjectsUsingBlock:^(RCMessageModel *model, NSUInteger idx, BOOL *stop) {
        NSArray<RCMessageReaction *> *reactions = reactionsMap[model.messageUId];
        if (reactions) {
            model.messageReactions = reactions;
            model.hasReactions = reactions.count > 0;
            model.cellSize = CGSizeZero;
            [updatedModels addObject:model];
            [indexPaths addObject:[NSIndexPath indexPathForItem:idx inSection:0]];
        }
    }];
    [self rc_preloadMessageReactionPreviewUserInfosForModels:updatedModels];
    [self reloadMessageReactionAtIndexPaths:indexPaths shouldFollowLatestMessage:[self.dataSource isAtTheBottomOfTableView]];
}

- (void)reloadMessageReactionForModel:(RCMessageModel *)model {
    NSUInteger index = [self.conversationDataRepository indexOfObjectIdenticalTo:model];
    if (index == NSNotFound) {
        index = [self.conversationDataRepository indexOfObject:model];
    }
    if (index == NSNotFound) {
        return;
    }
    model.cellSize = CGSizeZero;
    [self reloadMessageReactionAtIndexPaths:@[[NSIndexPath indexPathForItem:index inSection:0]]];
}

- (void)reloadMessageReactionAtIndexPaths:(NSArray<NSIndexPath *> *)indexPaths {
    [self reloadMessageReactionAtIndexPaths:indexPaths shouldFollowLatestMessage:[self.dataSource isAtTheBottomOfTableView]];
}

- (void)reloadMessageReactionAtIndexPaths:(NSArray<NSIndexPath *> *)indexPaths shouldFollowLatestMessage:(BOOL)shouldFollowLatestMessage {
    if (indexPaths.count == 0) {
        return;
    }
    dispatch_main_async_safe(^{
        UICollectionView *collectionView = self.conversationMessageCollectionView;
        NSInteger itemCount = collectionView.numberOfSections > 0 ? [collectionView numberOfItemsInSection:0] : 0;
        if (itemCount != self.conversationDataRepository.count) {
            [collectionView.collectionViewLayout invalidateLayout];
            return;
        }
        NSMutableArray<NSIndexPath *> *validIndexPaths = [NSMutableArray array];
        for (NSIndexPath *indexPath in indexPaths) {
            if (indexPath.section == 0 && indexPath.item < itemCount) {
                [validIndexPaths addObject:indexPath];
            }
        }
        if (validIndexPaths.count == 0) {
            return;
        }
        BOOL isUserInteracting = [self.util rc_isUserInteractingWithMessageReactionCollectionView:collectionView];
        BOOL shouldKeepAtBottom =
            !isUserInteracting && (shouldFollowLatestMessage || [self.util rc_shouldKeepAtBottomForMessageReactionReload]);
        NSIndexPath *anchorIndexPath = nil;
        CGFloat anchorVisibleOffset = CGFLOAT_MAX;
        if (!shouldKeepAtBottom) {
            anchorIndexPath = [self.util rc_messageReactionVisibleAnchorIndexPathInCollectionView:collectionView];
            anchorVisibleOffset = [self.util rc_messageReactionVisibleOffsetForAnchorIndexPath:anchorIndexPath
                                                                                 collectionView:collectionView];
        }
        [UIView performWithoutAnimation:^{
            [collectionView.collectionViewLayout invalidateLayout];
            [collectionView reloadItemsAtIndexPaths:validIndexPaths];
            if (shouldKeepAtBottom) {
                [self.util rc_alignMessageReactionCollectionViewToBottomAfterLayout:collectionView];
            } else {
                [collectionView layoutIfNeeded];
                [self.util rc_restoreMessageReactionVisibleOffset:anchorVisibleOffset
                                                  anchorIndexPath:anchorIndexPath
                                                   collectionView:collectionView
                                               allowElasticOffset:isUserInteracting];
            }
        }];
    });
}

- (void)onMessageReactionChanged:(NSArray<RCMessageReactionEventData *> *)reactions {
    if (!RCKitConfigCenter.message.enableMessageReaction || reactions.count == 0) {
        return;
    }
    __weak typeof(self) weakSelf = self;
    [self.messageReactionEventProcessor enqueueEvents:reactions
                                       modelsProvider:^NSMutableArray<RCMessageModel *> *_Nullable {
        return weakSelf.conversationDataRepository;
    }
                                     previewUserLimit:RCConversationMessageReactionPreviewUserLimit
                  trackPreviewUserChangesProvider:^BOOL{
        return RCKitConfigCenter.message.messageReactionDisplayMode != RCMessageReactionDisplayModeCountOnly;
    }
                                           completion:^(RCMessageReactionEventProcessResult *result) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || !RCKitConfigCenter.message.enableMessageReaction) {
            return;
        }
        if (result.modelsNeedingUserInfoPreload.count > 0) {
            [strongSelf rc_preloadMessageReactionPreviewUserInfosForModels:result.modelsNeedingUserInfoPreload];
        }
        [strongSelf reloadMessageReactionAtIndexPaths:result.updatedIndexPaths];
    }];
}

- (void)applyMessageReactionEvent:(RCMessageReactionEventData *)eventData operationType:(RCMessageReactionOperationType)operationType model:(RCMessageModel *)model {
    if ([self.messageReactionEventProcessor applyEvent:eventData
                                         operationType:operationType
                                                 model:model
                                      previewUserLimit:RCConversationMessageReactionPreviewUserLimit]) {
        [self rc_preloadMessageReactionPreviewUserInfosForModel:model];
        [self reloadMessageReactionForModel:model];
    }
}

- (RCMessageReactionEventProcessor *)messageReactionEventProcessor {
    if (!_messageReactionEventProcessor) {
        _messageReactionEventProcessor = [[RCMessageReactionEventProcessor alloc] init];
    }
    return _messageReactionEventProcessor;
}



- (BOOL)isStreamMessageCompleteForModel:(RCMessageModel *)model {
    return ((RCStreamMessage *)model.content).isSync || [RCStreamUtilities parserStreamSummary:model].isComplete;
}

- (NSArray<UIMenuItem *> *)getLongTouchStreamMessageCellMenuList:(RCMessageModel *)model {
    
    if (![model.content isKindOfClass:RCStreamMessage.class]) {
        return @[];
    }
    NSMutableArray *items = @[].mutableCopy;
    
    UIMenuItem *copyItem = [[RCMenuItem alloc] initWithTitle:RCLocalizedString(@"Copy")
                                                       image:RCDynamicImage(@"conversation_menu_item_copy_img", @"")
                                                      action:@selector(onCopyMessage:)];
    UIMenuItem *deleteItem =
    [[RCMenuItem alloc] initWithTitle:RCLocalizedString(@"Delete")
                                image:RCDynamicImage(@"conversation_menu_item_delete_img", @"")
                               action:@selector(onDeleteMessage:)];
    [items addObjectsFromArray:@[copyItem, deleteItem]];
    
    if ([self isStreamMessageCompleteForModel:model]) {
        UIMenuItem *referItem =
        [[RCMenuItem alloc] initWithTitle:RCLocalizedString(@"Reference")
                                    image:RCDynamicImage(@"conversation_menu_item_reference_img", @"")
                                   action:@selector(onReferenceMessageCell:)];
        [items addObject:referItem];
    }
    UIMenuItem *threadItem = [self threadMessageMenuItemForModel:model];
    if (threadItem) {
        [items addObject:threadItem];
    }
    UIMenuItem *multiSelectItem =
    [[RCMenuItem alloc] initWithTitle:RCLocalizedString(@"MessageTapMore")
                                image:RCDynamicImage(@"conversation_menu_item_multiple_img", @"")
                               action:@selector(onMultiSelectMessageCell:)];
    [items addObject:multiSelectItem];
    return items;
}

- (void)didTapUrlInMessageCell:(NSString *)url model:(RCMessageModel *)model {
    [RCKitUtility openURLInSafariViewOrWebView:url base:self];
}

- (void)didTapReedit:(RCMessageModel *)model {
    if ([self edit_didTapReedit:model]) {
        return;
    }
    
    [self insertReeditText:model];
}

- (void)didTapReferencedContentView:(RCMessageModel *)model {
    if ([RCThreadMessageManager isThreadMessageEnabled] && !self.isThreadMessageDetail && model.parentId.length > 0) {
        if ([self willTapMessageCell:model]) {
            return;
        }
        [self openThreadMessageDetailWithParentModel:nil targetReplyModel:model];
        return;
    }
    [self previewReferenceView:model];
}

- (void)didTapThreadReplyCountView:(RCMessageModel *)model {
    if (![RCThreadMessageManager shouldShowThreadReplyCountForModel:model]) {
        return;
    }
    [self openThreadMessageDetailWithParentModel:model targetReplyModel:nil];
}

- (void)messageCell:(RCMessageCell *)cell
referenceContentView:(RCMessageCellReferenceContentView *)referenceContentView
   didPerformAction:(NSString *)action
              extra:(nullable NSDictionary *)extra {
    [self messageCellReferenceContentView:referenceContentView didPerformAction:action extra:extra];
}

- (void)didTapPhoneNumberInMessageCell:(NSString *)phoneNumber model:(RCMessageModel *)model {
    NSString *phoneStr = [phoneNumber stringByReplacingOccurrencesOfString:@" " withString:@""];
  if (@available(iOS 10.0, *)) {
        [[UIApplication sharedApplication] openURL:[NSURL URLWithString:phoneStr]
                                           options:@{}
                                 completionHandler:^(BOOL success) {
            
        }];
    } else {
        [[UIApplication sharedApplication] openURL:[NSURL URLWithString:phoneStr]];
    }
}

//点击头像
- (void)didTapCellPortrait:(NSString *)userId {
}

- (void)didLongPressCellPortrait:(NSString *)userId {
    if (!self.chatSessionInputBarControl.isMentionedEnabled ||
        [userId isEqualToString:[RCIM sharedRCIM].currentUserInfo.userId]) {
        return;
    }
    [self addMentionedUserToCurrentInput:[self getSelectingUserInfo:userId]];
}

- (BOOL)didTapCommonPhrasesButton {
    return NO;
}

// 插入撤回消息重新编辑的文本到输入框
- (void)insertReeditText:(RCMessageModel *)model {
    // 获取被撤回的文本消息的内容
    RCRecallNotificationMessage *recallMessage = (RCRecallNotificationMessage *)model.content;
    NSString *content = recallMessage.recallContent;
    if (content.length > 0) {
        RCTextView *textView = self.chatSessionInputBarControl.inputTextView;
        [textView becomeFirstResponder];
        NSString *replaceContent = [NSString stringWithFormat:@"%@%@", textView.text, content];
        NSRange range = NSMakeRange(textView.text.length, content.length);
        textView.text = replaceContent;
        [self inputTextView:textView shouldChangeTextInRange:range replacementText:replaceContent];
    }
    self.placeholderLabel.hidden = self.chatSessionInputBarControl.inputTextView.text.length > 0;
}

- (void)didTapReceiptStatusView:(RCMessageModel *)model {
    RCMessageReadDetailViewModel *viewModel = [[RCMessageReadDetailViewModel alloc] initWithMessageModel:model config:nil];
    RCMessageReadDetailViewController *readReceiptDetailVC = [[RCMessageReadDetailViewController alloc] initWithViewModel:viewModel];
    [self.navigationController pushViewController:readReceiptDetailVC animated:YES];
}

#pragma mark 内部点击方法
- (void)tapRightBottomMsgCountIcon:(UIGestureRecognizer *)gesture {
    [self.dataSource tapRightBottomMsgCountIcon:gesture];
}

- (void)tap4ResetDefaultBottomBarStatus:(UIGestureRecognizer *)gestureRecognizer {
    if (gestureRecognizer.state == UIGestureRecognizerStateEnded) {
        [self resetDefaultBottomBarStatusIfNeeded];
    }
}

- (void)resetDefaultBottomBarStatusIfNeeded {
    if (self.edit_isMessageEditing) {
        [self edit_hideEditBottomPanels];
        return;
    }
    if (self.chatSessionInputBarControl.currentBottomBarStatus != KBottomBarDefaultStatus &&
        self.chatSessionInputBarControl.currentBottomBarStatus != KBottomBarRecordStatus) {
        [self.chatSessionInputBarControl resetToDefaultStatus];
    }
}

- (void)updatePopGestureObservationForContainer:(RCConversationContainerViewController *)container {
    UINavigationController *navigation = self.navigationController;
    if (container.currentConversationViewController == self && self.splitViewController.isCollapsed &&
        navigation.viewControllers.firstObject == self) {
        navigation = container.conversationListViewController.navigationController;
    }
    self.observedPopNavigationController = navigation;
}

- (void)setObservedPopNavigationController:(UINavigationController *)navigation {
    UINavigationController *previous = _observedPopNavigationController;
    if (previous == navigation) {
        return;
    }
    SEL action = @selector(handleInteractivePopGesture:);
    [previous.interactivePopGestureRecognizer removeTarget:self action:action];
    [navigation.interactivePopGestureRecognizer addTarget:self action:action];
#if defined(__IPHONE_26_0)
    if (@available(iOS 26.0, *)) {
        [previous.interactiveContentPopGestureRecognizer removeTarget:self action:action];
        [navigation.interactiveContentPopGestureRecognizer addTarget:self action:action];
    }
#endif
    _observedPopNavigationController = navigation;
}

- (void)handleInteractivePopGesture:(UIGestureRecognizer *)gestureRecognizer {
    if (gestureRecognizer.state == UIGestureRecognizerStateBegan) {
        [self dismissMessageReactionPanelsIfNeeded];
    }
}

- (BOOL)dismissMessageReactionPanelsIfNeeded {
    BOOL didDismiss = NO;
    if (self.messageReactionPanelView) {
        [self.messageReactionPanelView dismissAnimated:YES];
        self.messageReactionPanelView = nil;
        didDismiss = YES;
    }
    if (self.messageReactionDetailView) {
        RCMessageReactionDetailView *detailView = self.messageReactionDetailView;
        [detailView dismissAnimated:YES];
        if (detailView == self.messageReactionDetailView) {
            [self.messageReactionDetailViewModel invalidate];
            self.messageReactionDetailViewModel = nil;
            self.messageReactionDetailView = nil;
            self.messageReactionDetailModel = nil;
        }
        didDismiss = YES;
    }
    return didDismiss;
}

- (void)tapRightTopMsgUnreadButton:(UIButton *)sender {
    //表明已点击过UnReadButton，加载了新消息，用来判断已加载了多少新消息
    self.unReadButton.selected = YES;
    [self.dataSource tapRightTopMsgUnreadButton];
}

- (void)didTapCancelUploadButton:(RCMessageModel *)model {
    [self cancelUploadMedia:model];
}

- (void)didTapmessageFailedStatusViewForResend:(RCMessageModel *)model {
    // resending message.
    DebugLog(@"%s", __FUNCTION__);

    RCMessageContent *content = model.content;
    
    NSIndexPath *indexPath = [self.util findDataIndexFromMessageList:model];
    if (!indexPath) {
        return;
    }
    if ([content isMemberOfClass:[RCHQVoiceMessage class]] && model.messageDirection == MessageDirection_RECEIVE) {
        RCMessage *message = [[RCCoreClient sharedCoreClient] getMessage:model.messageId];
        if (!message) {
            return;
        }
        [[RCHQVoiceMsgDownloadManager defaultManager] pushVoiceMsgs:@[ message ] priority:NO];
        [self.conversationMessageCollectionView reloadItemsAtIndexPaths:[NSArray arrayWithObject:indexPath]];
    } else {
        // 增加判断如果不在此条重发消息不在最底部，需要换到最底部
        if (indexPath.row != self.conversationDataRepository.count - 1) {
            [self.conversationDataRepository removeObject:model];
            [self.conversationDataRepository addObject:model];
            NSIndexPath *targetIndex = [NSIndexPath indexPathForItem:self.conversationDataRepository.count - 1 inSection:0];
            [self.conversationMessageCollectionView moveItemAtIndexPath:indexPath toIndexPath:targetIndex];
            [self scrollToBottomAnimated:NO];
        }
        [self resendMessageWithModel:model];
    }
}

- (void)onTypingStatusChanged:(RCConversationType)conversationType
                     targetId:(NSString *)targetId
                       status:(NSArray *)userTypingStatusList {
    if (conversationType == self.conversationType && [targetId isEqualToString:self.targetId] &&
        RCKitConfigCenter.message.enableTypingStatus) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (userTypingStatusList == nil || userTypingStatusList.count == 0) {
                // 恢复标题
                [self updateNavigationTitle:self.navigationTitle];
            } else {
                self.navigationTitle = [self currentNavigationTitle];
                // 显示输入状态
                RCUserTypingStatus *typingStatus = (RCUserTypingStatus *)userTypingStatusList[0];
                NSString *statusText = nil;
                if ([typingStatus.contentType isEqualToString:[RCTextMessage getObjectName]]) {
                    statusText = RCLocalizedString(@"typing");
                } else if ([typingStatus.contentType isEqualToString:[RCVoiceMessage getObjectName]]||[typingStatus.contentType isEqualToString:[RCHQVoiceMessage getObjectName]]) {
                    statusText = RCLocalizedString(@"Speaking");
                }
                
                if (statusText) {
                    [self updateNavigationTitle:statusText];
                }
            }
        });
    }
}

- (void)leftBarButtonItemPressed:(id)sender {
    RCConversationContainerViewController *container =
        [RCConversationContainerViewController containerForViewController:self];
    if (container.currentConversationViewController == self) {
        [container closeConversationAnimated:YES];
        return;
    }
    [self quitConversationViewAndClear];
    if (self.navigationController && [self.navigationController.viewControllers.lastObject isEqual:self]) {
        [self.navigationController popViewControllerAnimated:YES];
    }
}

- (void)customerServiceLeftCurrentViewController{
    [self.csUtil customerServiceLeftCurrentViewController];
}

- (void)alertErrorAndLeft:(NSString *)errorInfo {
    [RCAlertView showAlertController:nil message:errorInfo hiddenAfterDelay:1 inViewController:self dismissCompletion:^{
        [self.navigationController popViewControllerAnimated:YES];
    }];
}

- (void)rightBarButtonItemClicked:(id)sender {
    RCPublicServiceProfile *serviceProfile =
    [[RCPublicServiceClient sharedPublicServiceClient] getPublicServiceProfile:(RCPublicServiceType)self.conversationType
                                                               publicServiceId:self.targetId];
    
    RCPublicServiceProfileViewController *infoVC = [[RCPublicServiceProfileViewController alloc] init];
    infoVC.serviceProfile = serviceProfile;
    infoVC.fromConversation = YES;
    [self.navigationController pushViewController:infoVC animated:YES];
}

#pragma mark - Cell multi select
- (void)setAllowsMessageCellSelection:(BOOL)allowsMessageCellSelection {
    [[RCMessageSelectionUtility sharedManager] clear];
    [[RCMessageSelectionUtility sharedManager] setMultiSelect:allowsMessageCellSelection];
    dispatch_main_async_safe(^{
        [self updateConversationMessageCollectionView];
    });
}

- (BOOL)allowsMessageCellSelection {
    return [RCMessageSelectionUtility sharedManager].multiSelect;
}

- (void)onMultiSelectMessageCell:(id)sender {
    self.allowsMessageCellSelection = YES;
}

- (void)onCancelMultiSelectEvent:(UIBarButtonItem *)item {
    self.allowsMessageCellSelection = NO;
}

- (void)forwardMessageEnd {
    self.allowsMessageCellSelection = NO;
}

- (void)updateConversationMessageCollectionView {
    if ([self edit_updateConversationMessageCollectionView]) {
        return;
    }
    [self updateNavigationBarItem];
    if ([RCMessageSelectionUtility sharedManager].multiSelect) {
        if (self.chatSessionInputBarControl.currentBottomBarStatus != KBottomBarRecordStatus) {
            [self.chatSessionInputBarControl resetToDefaultStatus];
        }
        [[RCMessageSelectionUtility sharedManager] addMessageModel:self.currentSelectedModel];
    } else {
        self.currentSelectedModel = nil;
    }
    [self showToolBar:[RCMessageSelectionUtility sharedManager].multiSelect];
    
    // Xcode13、iOS15 下需要刷新不可视范围的 Cell，否则会出现 禅道 44945 这个问题
    // reloadItemsAtIndexPaths 和 reloadData 同时调用会有某些 cell 没有 reload 的情况
    // 网上也有人遇到类似的问题，提到如果间隔 0.3 秒以上就不会有问题
    [self.conversationMessageCollectionView reloadData];
    [self.conversationMessageCollectionView setNeedsLayout];
    [self.conversationMessageCollectionView layoutIfNeeded];
}

- (void)showToolBar:(BOOL)show {
    if (show) {
        [self.view addSubview:self.messageSelectionToolbar];
        [self dismissReferencingViewAndCommonPhrasesView:self.referencingView];
    } else {
        [self.messageSelectionToolbar removeFromSuperview];
        [self showCommonPhrasesViewIfNeeded];
    }
}

- (NSArray<RCMessageModel *> *)selectedMessages {
    return [[RCMessageSelectionUtility sharedManager] selectedMessages];
}

- (void)deleteMessages {
    NSArray *tempArray = [self.selectedMessages mutableCopy];
    self.allowsMessageCellSelection = NO;
    
    __block BOOL isAllLocalMessage = YES;
    [tempArray enumerateObjectsUsingBlock:^(RCMessageModel *msg, NSUInteger idx, BOOL * _Nonnull stop) {
        if (msg.messageUId.length > 0) {
            isAllLocalMessage = NO;
            *stop = YES;
        }
    }];
    RCNetworkStatus currentStatus = [[RCCoreClient sharedCoreClient] getCurrentNetworkStatus];
    if ((!isAllLocalMessage) && currentStatus == RC_NotReachable) {
        [RCAlertView showAlertController:nil message:RCLocalizedString(@"ConnectionDisconnect") cancelTitle:RCLocalizedString(@"Confirm") inViewController:self];
        return;
    }
    
    for (int i = 0; i < tempArray.count; i++) {
        [self deleteMessage:tempArray[i]];
    }
    // 批量删除后，缺少重置collectionViewNewContentSize 导致 IMSDK-8250
   RCConversationViewLayout *currentLayout = (RCConversationViewLayout *)self.conversationMessageCollectionView.collectionViewLayout;
    currentLayout.collectionViewNewContentSize = CGSizeZero;
    
    // 删除后，没有消息了会空屏，要自动触发拉取下一页
    if (self.conversationDataRepository.count == 0) {
        [self.collectionViewHeader startAnimating];
        [self.dataSource scrollToLoadMoreHistoryMessage];
    }
}

/// RCMessagesMultiSelectedProtocol method
/// @param status 选择状态：选择/取消选择
/// @param model cell 数据模型
- (BOOL)onMessagesMultiSelectedCountWillChanged:(RCMessageMultiSelectStatus)status model:(RCMessageModel *)model {
    BOOL executed = YES;
    switch (status) {
    case RCMessageMultiSelectStatusSelected:
        executed = [self willSelectMessage:model];
        break;
    case RCMessageMultiSelectStatusCancelSelected:
        executed = [self willCancelSelectMessage:model];
        break;
    default:
        break;
    }
    return executed;
}

- (void)onMessagesMultiSelectedCountDidChanged:(RCMessageMultiSelectStatus)status model:(RCMessageModel *)model {
    if (self.selectedMessages.count == 0) {
        for (UIBarButtonItem *item in self.messageSelectionToolbar.items) {
            item.enabled = NO;
        }
    } else {
        for (UIBarButtonItem *item in self.messageSelectionToolbar.items) {
            item.enabled = YES;
        }
    }
}

#pragma mark - Update Message SendStatus
- (void)updateForMessageSendOut:(RCMessage *)message {
    if ([message.content isKindOfClass:[RCImageMessage class]]) {
        RCImageMessage *img = (RCImageMessage *)message.content;
        img.originalImage = nil;
    }
    [self.dataSource appendSendOutMessage:message];
}

- (void)updateForMessageSendProgress:(int)progress messageId:(long)messageId {
    [self.util sendMessageStatusNotification:CONVERSATION_CELL_STATUS_SEND_PROGRESS messageId:messageId progress:progress];
}

- (void)updateForMessageSendSuccess:(RCMessage *)sentMessage {
    long messageId = sentMessage.messageId;
    RCMessageContent *content = sentMessage.content;
    DebugLog(@"message<%ld> send succeeded ", messageId);
    [self.csUtil startNotSendMessageAlertTimer];

    dispatch_async(dispatch_get_main_queue(), ^{
        RCMessage *message = [[RCCoreClient sharedCoreClient] getMessage:messageId];
        RCMessage *reply = sentMessage.threadInfo.parentId.length > 0 ? sentMessage : message;
        if ([RCThreadMessageManager isThreadMessageEnabled] && reply.threadInfo.parentId.length > 0) {
            [self rc_threadMessageReplyDidUpdate:reply];
        }
        if ([message.content isKindOfClass:[RCReferenceMessage class]]) {
            RCReferenceMessage *refMessage = (RCReferenceMessage *)message.content;
            RCMessageModel *uiMessageModel = [self.util modelByMessageUId:refMessage.referMsgUid];
            if (uiMessageModel && uiMessageModel.hasChanged) {
                refMessage.referMsgStatus = RCReferenceMessageStatusModified;
            }
        }
        NSArray *conversationDataRepository = self.conversationDataRepository.copy;
        for (RCMessageModel *model in conversationDataRepository) {
            if (model.messageId == messageId) {
                model.sentStatus = SentStatus_SENT;
                if (model.messageId > 0) {
                    if (message) {
                        model.sentTime = message.sentTime;
                        model.messageUId = message.messageUId;
                        model.content = message.content;
                    }
                }
                break;
            }
        }
        for(RCMessageModel *model in self.dataSource.cachedReloadMessages){
            if (model.messageId == messageId) {
                model.sentStatus = SentStatus_SENT;
                if (model.messageId > 0) {
                    if (message) {
                        model.sentTime = message.sentTime;
                        model.messageUId = message.messageUId;
                        model.content = message.content;
                    }
                }
                break;
            }
        }
        [self.util sendMessageStatusNotification:CONVERSATION_CELL_STATUS_SEND_SUCCESS messageId:messageId progress:0];
        if (messageId == self.dataSource.showUnreadViewMessageId && ![self isSupportReadReceiptV5]) {
            [self updateLastMessageReadReceiptStatus:messageId content:content];
        }
    });
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    [self didSendMessage:0 content:content];
#pragma clang diagnostic pop
    [self didSendMessageModel:0 model:[RCMessageModel modelWithMessage:sentMessage]];

    [self notifyNewPhotoSaveForContent:content];
}

- (void)notifyNewPhotoSaveForContent:(RCMessageContent *)content {
    if (!self.enableSaveNewPhotoToLocalSystem || !self.isTakeNewPhoto) {
        return;
    }

    UIImage *image = nil;
    if ([content isKindOfClass:[RCImageV2Message class]]) {
        RCImageInfo *largeImage = [RCImageV2Display imageOfType:RCImageTypeLarge
                                                     content:(RCImageV2Message *)content];
        if (largeImage.localPath.length) {
            image = [UIImage imageWithContentsOfFile:largeImage.localPath];
        }
    } else if ([content isKindOfClass:[RCImageMessage class]]) {
        RCImageMessage *imageMessage = (RCImageMessage *)content;
        image = [UIImage imageWithContentsOfFile:imageMessage.localPath];
    }

    if (image) {
        [self saveNewPhotoToLocalSystemAfterSendingSuccess:image];
    }
}

- (void)updateLastMessageReadReceiptStatus:(long)messageId content:(RCMessageContent *)content {
    RCMessage *message = [[RCCoreClient sharedCoreClient] getMessage:messageId];
    RCMessageModel *model = [RCMessageModel modelWithMessage:message];
    if ([self.util enabledReadReceiptMessage:model]) {
        if ([RCKitConfigCenter.message.enabledReadReceiptConversationTypeList containsObject:@(self.conversationType)] &&
            (self.conversationType == ConversationType_GROUP || self.conversationType == ConversationType_DISCUSSION)) {
            int len = (int)self.conversationDataRepository.count - 1;
            for (int i = len; i >= 0; i--) {
                RCMessageModel *model = self.conversationDataRepository[i];
                if (model.messageId == messageId) {
                    model.isCanSendReadReceipt = YES;
                    if (!model.readReceiptInfo) {
                        model.readReceiptInfo = [[RCReadReceiptInfo alloc] init];
                    }
                } else {
                    model.isCanSendReadReceipt = NO;
                }
            }
        }
        if ([RCKitConfigCenter.message.enabledReadReceiptConversationTypeList containsObject:@(self.conversationType)] &&
            (self.conversationType == ConversationType_DISCUSSION || self.conversationType == ConversationType_GROUP)) {
            NSDictionary *statusDic = @{
                @"targetId" : self.targetId,
                @"conversationType" : @(self.conversationType),
                @"messageId" : @(messageId)
            };
            [[NSNotificationCenter defaultCenter]
                postNotificationName:@"KNotificationMessageBaseCellUpdateCanReceiptStatus"
                              object:statusDic];
        }
    }
    dispatch_after(
        // 0.3s之后再刷新一遍，防止没有Cell绘制太慢
        dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self.util sendMessageStatusNotification:CONVERSATION_CELL_STATUS_SEND_SUCCESS messageId:messageId progress:0];
            if ([RCKitConfigCenter.message.enabledReadReceiptConversationTypeList containsObject:@(self.conversationType)] &&
                (self.conversationType == ConversationType_DISCUSSION ||
                 self.conversationType == ConversationType_GROUP) &&
                [content isMemberOfClass:[RCTextMessage class]]) {
                NSDictionary *statusDic = @{
                    @"targetId" : self.targetId,
                    @"conversationType" : @(self.conversationType),
                    @"messageId" : @(messageId)
                };
                [[NSNotificationCenter defaultCenter]
                    postNotificationName:@"KNotificationMessageBaseCellUpdateCanReceiptStatus"
                                  object:statusDic];
            }
        });
}

- (void)updateForMessageSendError:(RCErrorCode)nErrorCode
                          message:(RCMessage *)message
             ifResendNotification:(bool)ifResendNotification{
    long messageId = message.messageId;
    RCMessageContent *content = message.content;
    DebugLog(@"message<%ld> send failed error code %d", messageId, (int)nErrorCode);


    __weak typeof(self) __weakself = self;
    dispatch_after(
        // 发送失败0.3s之后再刷新，防止没有Cell绘制太慢
        dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC * 0.3f), dispatch_get_main_queue(), ^{
            __strong typeof(__weakself) strongSelf = __weakself;
            for (RCMessageModel *model in strongSelf.conversationDataRepository) {
                if (model.messageId == messageId) {
                    model.sentStatus = SentStatus_FAILED;
                    break;
                }
            }
            for (RCMessageModel *model in strongSelf.dataSource.cachedReloadMessages) {
                if (model.messageId == messageId) {
                    model.sentStatus = SentStatus_FAILED;
                    break;
                }
            }
            [strongSelf.util sendMessageStatusNotification:CONVERSATION_CELL_STATUS_SEND_FAILED messageId:messageId progress:0];
        });
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    [self didSendMessage:nErrorCode content:content];
#pragma clang diagnostic pop

    [self didSendMessageModel:nErrorCode model:[RCMessageModel modelWithMessage:message]];

    RCInformationNotificationMessage *informationNotifiMsg = [self.util getInfoNotificationMessageByErrorCode:nErrorCode];
    if (nil != informationNotifiMsg && !ifResendNotification) {
        [[RCCoreClient sharedCoreClient] insertOutgoingMessage:self.conversationType
                                                      targetId:self.targetId
                                                    sentStatus:SentStatus_SENT
                                                       content:informationNotifiMsg
                                                      sentTime:(message.sentTime + 1)
                                                    completion:^(RCMessage * _Nullable message) {
            __block RCMessage *tempMessage = message;
            dispatch_async(dispatch_get_main_queue(), ^{
                tempMessage = [self willAppendAndDisplayMessage:tempMessage];
                if (tempMessage) {
                    [self appendAndDisplayMessage:tempMessage];
                }
            });
        }];
    }
    if (nErrorCode == RC_MEDIA_EXCEPTION) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSString *alertMessage = RCLocalizedString(@"CannotUploadFiles");
            [RCAlertView showAlertController:nil message:alertMessage hiddenAfterDelay:1 inViewController:self];
        });
    }
}

- (void)updateForMessageSendCanceled:(long)messageId content:(RCMessageContent *)content {
    DebugLog(@"message<%ld> canceled", messageId);

    __weak typeof(self) __weakself = self;
    dispatch_after(
        // 发送失败0.3s之后再刷新，防止没有Cell绘制太慢
        dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC * 0.3f), dispatch_get_main_queue(), ^{
            __strong typeof(__weakself) strongSelf = __weakself;
            for (RCMessageModel *model in strongSelf.conversationDataRepository) {
                if (model.messageId == messageId) {
                    model.sentStatus = SentStatus_CANCELED;
                    break;
                }
            }

            [strongSelf.util sendMessageStatusNotification:CONVERSATION_CELL_STATUS_SEND_CANCELED messageId:messageId progress:0];
        });

    [self didCancelMessage:content];
}

#pragma mark - download
- (id)thumbnailKeyForModel:(RCMessageModel *)model {
    return model.messageId > 0 ? @(model.messageId) : [NSValue valueWithNonretainedObject:model];
}

- (void)downloadImageV2ThumbnailForModel:(RCMessageModel *)model {
    id key = [self thumbnailKeyForModel:model];
    if ([self.downloadingThumbnailKeys containsObject:key]) {
        return;
    }
    RCMessage *message = [RCImageV2Display messageForModel:model];
    if (![message.content isKindOfClass:RCImageV2Message.class]) {
        return;
    }
    if (!self.downloadingThumbnailKeys) {
        self.downloadingThumbnailKeys = [NSMutableSet set];
    }
    [self.downloadingThumbnailKeys addObject:key];
    [self updateThumbnailForModel:model content:nil];
    RCImageV2DownloadOption *option = [RCImageV2DownloadOption defaultOption];
    option.imageType = RCImageTypeSmall;
    __weak typeof(self) weakSelf = self;
    [[RCCoreClient sharedCoreClient] downloadMediaMessage:message
        option:option
        progressBlock:nil
        successBlock:^(RCMessage *downloadedMessage) {
            __strong typeof(weakSelf) self = weakSelf;
            [self.downloadingThumbnailKeys removeObject:key];
            [self updateThumbnailForModel:model content:downloadedMessage.content];
        }
        errorBlock:^(RCErrorCode code) {
            __strong typeof(weakSelf) self = weakSelf;
            [self.downloadingThumbnailKeys removeObject:key];
            [self updateThumbnailForModel:model content:nil];
        }
        cancelBlock:^{
            __strong typeof(weakSelf) self = weakSelf;
            [self.downloadingThumbnailKeys removeObject:key];
            [self updateThumbnailForModel:model content:nil];
        }];
}

- (void)updateThumbnailForModel:(RCMessageModel *)downloadModel content:(RCMessageContent *)content {
    for (RCMessageModel *model in self.conversationDataRepository) {
        if (![[self thumbnailKeyForModel:model] isEqual:[self thumbnailKeyForModel:downloadModel]] ||
            ![model.content isKindOfClass:RCImageV2Message.class]) {
            continue;
        }
        if (content) {
            model.content = content;
        }
        NSUInteger index = [self.conversationDataRepository indexOfObjectIdenticalTo:model];
        if (index == NSNotFound) {
            return;
        }
        NSIndexPath *indexPath = [NSIndexPath indexPathForItem:index inSection:0];
        RCImageMessageCell *cell = (RCImageMessageCell *)[self.conversationMessageCollectionView
            cellForItemAtIndexPath:indexPath];
        if ([cell isKindOfClass:RCImageMessageCell.class] && cell.model == model) {
            [cell setDataModel:model];
            cell.thumbnailLoading = [self.downloadingThumbnailKeys containsObject:[self thumbnailKeyForModel:model]];
        }
        return;
    }
}

- (void)updateDownloadStatus:(NSNotification *)noti {
    RCHQVoiceMsgDownloadInfo *info = noti.object;
    RCMessageModel *model;
    RCHQVoiceMessage *message;
    if (info.status == RCHQDownloadStatusSuccess) {
        for (int i = (int)self.conversationDataRepository.count - 1; i >= 0; i--) {
            model = self.conversationDataRepository[i];
            if (model.messageId == info.hqVoiceMsg.messageId &&
                [model.content isKindOfClass:[RCHQVoiceMessage class]]) {
                message = (RCHQVoiceMessage *)model.content;
                message.localPath = ((RCHQVoiceMessage *)info.hqVoiceMsg.content).localPath;
                break;
            }
        }
    }
}

- (void)downloadMediaNotification:(NSNotification *)noti {
    NSDictionary *info = noti.userInfo;
    if ([[info objectForKey:@"type"] isEqualToString:@"success"]) {
        NSInteger messageid = [[info objectForKey:@"messageId"] integerValue];
        RCMessageModel *model;
        RCGIFMessage *message;
        for (int i = 0; i < self.conversationDataRepository.count; i++) {
            model = self.conversationDataRepository[i];
            if (model.messageId == messageid && [model.content isKindOfClass:[RCGIFMessage class]]) {
                message = (RCGIFMessage *)model.content;
                message.localPath = [info objectForKey:@"mediaPath"];
                break;
            }
        }
    }
}

#pragma mark - 消息阅后即焚

/**
 阅后即焚消息正在焚烧的回调

 @param notification 通知对象
 notification的object为nil，userInfo为NSDictionary对象，
 其中key值分别为@"message"、@"remainDuration"
 对应的value为焚烧的消息对象、该消息剩余的焚烧时间。

 @discussion
 该方法即RCKitMessageDestructingNotification通知方法，如果继承该类则不需要注册RCKitMessageDestructingNotification通知，直接实现该方法即可
 @discussion 如果您使用IMLib请参考 RCCoreClient 的RCMessageDestructDelegate
 */
- (void)onMessageDestructing:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSDictionary *dataDict = notification.userInfo;
        RCMessage *message = dataDict[@"message"];
        NSTimeInterval duration = [dataDict[@"remainDuration"] doubleValue];

        if (duration > 0) {
            NSString *msgUId = message.messageUId;
            RCMessageModel *msgModel;
            for (RCMessageCell *cell in self.conversationMessageCollectionView.visibleCells) {
                msgModel = cell.model;
                if ([msgModel.messageUId isEqualToString:msgUId] &&
                    [cell respondsToSelector:@selector(messageDestructing)]) {
                    [cell performSelectorOnMainThread:@selector(messageDestructing) withObject:nil waitUntilDone:NO];
                }
            }
        } else {
            /*
             * 焚毁消息在倒计时会缓存一份 RCMessage 未结束前，消息被删除， 再次拉取远端消息后， cell 持有的 RCMessageModel.messageId 会变更
             * 后续的删除消息是依据 messageId 的，此时需要使用正确的 messageId，执行焚毁逻辑
             */
            
            RCMessageModel *delModel = [RCMessageModel modelWithMessage:message];
            for (RCMessageModel *msgModel in self.conversationDataRepository) {
                if ([msgModel.messageUId isEqualToString:message.messageUId]) {
                    delModel.messageId = msgModel.messageId;
                    break;
                }
            }
            [self deleteMessage:delModel memoryOnly:YES];
            UIMenuController *menu = [UIMenuController sharedMenuController];
            menu.menuVisible = NO;
            [[RCMenuController sharedMenuController] hideMenuAnimated:NO];
        }
        //钩子
        [self messageDestructing:notification];
    });
}

- (void)messageDestructing:(NSNotification *)notification {
}

- (void)updateNavigationBarItem {
    [self notifyUpdateUnreadMessageCount];
}

- (void)forwardMessages {
    [self showForwardActionSheet];
}

- (void)showForwardActionSheet {
    NSMutableArray *titleArray = [[NSMutableArray alloc]
        initWithObjects:RCLocalizedString(@"OneByOneForward"), nil];
    if (RCKitConfigCenter.message.enableSendCombineMessage &&
        (self.conversationType == ConversationType_PRIVATE || self.conversationType == ConversationType_GROUP)) {
        [titleArray addObject:RCLocalizedString(@"CombineAndForward")];
    }
    [RCActionSheetView showActionSheetView:nil
                                 cellArray:titleArray
                               cancelTitle:RCLocalizedString(@"Cancel")
                             selectedBlock:^(NSInteger index) {
        if (index == 0) {
            if ([RCCombineMessageUtility allSelectedOneByOneForwordMessagesAreLegal:self.selectedMessages]) {
                //逐条转发
                [self forwardMessage:0
                           completed:^(NSArray<RCConversation *> *conversationList) {
                    NSArray *selectedMessage = [NSArray arrayWithArray:self.selectedMessages];
                    if (conversationList && selectedMessage.count > 0) {
                        [[RCForwardManager sharedInstance] doForwardMessageList:selectedMessage
                                                               conversationList:conversationList
                                                                      isCombine:NO
                                                        forwardConversationType:self.conversationType
                                                                      completed:^(BOOL success){
                        }];
                        [self forwardMessageEnd];
                    }
                }];
            } else {
                [RCAlertView showAlertController:nil message:RCLocalizedString(@"OneByOneForwardingNotSupported") cancelTitle:RCLocalizedString(@"OK") inViewController:self];
            }
            
        } else if (index == 1) {
            if ([RCCombineMessageUtility allSelectedCombineForwordMessagesAreLegal:self.selectedMessages]) {
                [self forwardMessage:1
                           completed:^(NSArray<RCConversation *> *conversationList) {
                    NSArray *selectedMessage = [NSArray arrayWithArray:self.selectedMessages];
                    if (conversationList && selectedMessage.count > 0) {
                        [[RCForwardManager sharedInstance] doForwardMessageList:selectedMessage
                                                               conversationList:conversationList
                                                                      isCombine:YES
                                                        forwardConversationType:self.conversationType
                                                                      completed:^(BOOL success){
                        }];
                        [self forwardMessageEnd];
                    }
                }];
            } else {
                [RCAlertView showAlertController:nil message:RCLocalizedString(@"CombineForwardingNotSupported") cancelTitle:RCLocalizedString(@"OK") inViewController:self];
            }
        }
    }cancelBlock:^{
        
    }];
}

- (void)forwardMessage:(NSInteger)index
             completed:(void (^)(NSArray<RCConversation *> *conversationList))completedBlock {
    RCSelectConversationViewController *forwardSelectedVC = [[RCSelectConversationViewController alloc]
        initSelectConversationViewControllerCompleted:^(NSArray<RCConversation *> *conversationList) {
            completedBlock(conversationList);
        }];
    [self.navigationController pushViewController:forwardSelectedVC animated:NO];
}
#pragma mark -- RCTranslationClientDelegate

/// 翻译结束
/// @param translation model
/// @param code 返回码
- (void)onTranslation:(RCTranslation *)translation
         finishedWith:(NSInteger)code {
    Class cls = NSClassFromString(@"RCTranslation");
    if (cls) {
        RCMessageModel *model = [self translationModelForMessageID:translation.messageId];
        if (!model) {
            return;
        }
            model.translating = NO;
        if (code == 26200) {
            model.translationString = translation.translationString;
        } else {
            [RCAlertView showAlertController:RCLocalizedString(@"TranslateFailed")
                                     message:nil
                            hiddenAfterDelay:1
                            inViewController:self];
        }
        [self uploadTranslationByModel:model];

    }
}

#pragma mark -- Emoji

/*!
 禁用系统表情

 @discussion 禁用后只显示自定义表情。
 */
- (void)disableSystemDefaultEmoji {
    [self.chatSessionInputBarControl.emojiBoardView disableSystemDefaultEmoji];
}
/*!
 系统表情是否禁用

 @discussion 禁用状态。
 */
- (BOOL)isSystemEmojiDisable {
    return self.chatSessionInputBarControl.emojiBoardView.isSystemEmojiDisable;
}
#pragma mark - Helper
- (void)registerSectionHeaderView {
    [self.conversationMessageCollectionView registerClass:[RCConversationCollectionViewHeader class]
                               forSupplementaryViewOfKind:UICollectionElementKindSectionHeader
                                      withReuseIdentifier:@"RefreshHeadView"];
}


#pragma mark - dark
- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (@available(iOS 13.0, *)) {
        if (![self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
            return;
        }
    }
    [self fitDarkMode];
}

- (void)fitDarkMode {
    if (!RCKitConfigCenter.ui.enableDarkMode) {
        return;
    }
    if (@available(iOS 13.0, *)) {
        if (self.unReadButton) {
            [self.unReadButton setBackgroundImage:RCDynamicImage(@"conversation_unread_button_bg_img", @"up") forState:UIControlStateNormal];
        }
        if (self.unReadMentionedButton) {
            [self.unReadMentionedButton setBackgroundImage:RCDynamicImage(@"conversation_unread_button_bg_img", @"up") forState:UIControlStateNormal];
        }
        [self.conversationMessageCollectionView reloadData];
    }
}

#pragma mark - Reference
- (RCReferenceInputBarView *)currentReferenceInputBarView {
    return self.activeReferenceInputBarView;
}

- (RCMessageModel *)rc_threadReplyQuoteParentModel {
    return [self.util modelByMessageUId:self.threadParentId];
}

- (RCMessageModel *)currentReferenceInputBarMessageModel {
    return self.activeReferenceInputBarView.messageModel;
}

- (CGSize)validReferenceInputBarViewSizeForView:(RCReferenceInputBarView *)referenceView
                                       maxWidth:(CGFloat)maxWidth {
    if (!referenceView || maxWidth <= 0) {
        return CGSizeZero;
    }

    CGSize boundsSize = referenceView.bounds.size;
    if (boundsSize.height > 0) {
        CGFloat width = boundsSize.width > 0 ? MIN(boundsSize.width, maxWidth) : maxWidth;
        return CGSizeMake(width, boundsSize.height);
    }

    CGSize fittingSize = [referenceView sizeThatFits:CGSizeMake(maxWidth, CGFLOAT_MAX)];
    if (fittingSize.height <= 0) {
        return CGSizeZero;
    }

    CGFloat width = fittingSize.width > 0 ? MIN(fittingSize.width, maxWidth) : maxWidth;
    return CGSizeMake(width, fittingSize.height);
}

- (void)showReferenceInputBarView:(RCReferenceInputBarView *)referenceView size:(CGSize)size {
    referenceView.frame = CGRectMake(CGRectGetMinX(self.chatSessionInputBarControl.frame), CGRectGetMaxY(self.view.bounds),
                                     MIN(size.width, CGRectGetWidth(self.chatSessionInputBarControl.bounds)), size.height);
    [self.view addSubview:referenceView];
    self.activeReferenceInputBarView = referenceView;
    [referenceView setOffsetY:CGRectGetMinY(self.chatSessionInputBarControl.frame) - CGRectGetHeight(referenceView.frame)];
}

- (void)onReferenceMessageCell:(id)sender {
    if ([self edit_onReferenceMessageCell:sender])  {
        return;
    }
    // 进入普通输入引用消息模式
    [self onReferenceMessageCellAndEditing:YES];
}

- (void)onReferenceMessageCellAndEditing:(BOOL)editing {
    [self p_showReferenceInputBarForModel:self.currentSelectedModel editing:editing];
}

- (void)p_showReferenceInputBarForModel:(RCMessageModel *)messageModel editing:(BOOL)editing {
    [self removeReferencingView];
    CGFloat maxWidth = MAX(CGRectGetWidth(self.chatSessionInputBarControl.bounds), 0);
    RCReferenceInputBarView *customView =
        maxWidth > 0 ? [self referenceInputBarViewForMessageModel:messageModel] : nil;
    BOOL didShowCustomView = NO;
    if (customView) {
        [customView setReferencedMessageModel:messageModel];
        CGSize customSize = [self validReferenceInputBarViewSizeForView:customView maxWidth:maxWidth];
        if (!CGSizeEqualToSize(customSize, CGSizeZero)) {
            self.referencingView = nil;
            [self showReferenceInputBarView:customView size:customSize];
            didShowCustomView = YES;
        }
    }
    if (!didShowCustomView) {
        RCReferencingView *referencingView = [[RCReferencingView alloc] initWithModel:messageModel inView:self.view];
        referencingView.delegate = self;
        self.referencingView = referencingView;
        [self showReferenceInputBarView:referencingView size:referencingView.frame.size];
    }
    if (editing) {
        [self.chatSessionInputBarControl.inputTextView becomeFirstResponder];
    }
    [self updateReferenceViewFrame];
}

#pragma mark RCReferencingViewDelegate
- (void)dismissReferencingView:(RCReferencingView *)referencingView {
    RCThreadScrollLog(self.dataSource, @"quote.dismiss");
    [self removeReferencingView];
    __block CGRect messageCollectionView = self.conversationMessageCollectionView.frame;
    [UIView animateWithDuration:0.25
                     animations:^{
        if (self.chatSessionInputBarControl) {
            messageCollectionView.size.height =
            CGRectGetMinY(self.chatSessionInputBarControl.frame) - messageCollectionView.origin.y;
            self.conversationMessageCollectionView.frame = messageCollectionView;
        }
        
    }];
}

- (void)dismissReferencingViewAndCommonPhrasesView:(RCReferencingView *)referencingView {
    [self removeReferencingView];
    __block CGRect messageCollectionView = self.conversationMessageCollectionView.frame;
    [UIView animateWithDuration:0.25
                     animations:^{
        if (self.chatSessionInputBarControl) {
            NSInteger diff = [self.chatSessionInputBarControl currentCommonPhrasesViewHeight];
            messageCollectionView.size.height =
            CGRectGetMinY(self.chatSessionInputBarControl.frame) - messageCollectionView.origin.y + diff;
            self.conversationMessageCollectionView.frame = messageCollectionView;
        }
    }];
}

- (void)showCommonPhrasesViewIfNeeded {
    __block CGRect messageCollectionView = self.conversationMessageCollectionView.frame;
    [UIView animateWithDuration:0.25
                     animations:^{
        NSInteger diff = [self.chatSessionInputBarControl currentCommonPhrasesViewHeight];
        if (self.chatSessionInputBarControl) {
            messageCollectionView.size.height = messageCollectionView.size.height - diff;
            self.conversationMessageCollectionView.frame = messageCollectionView;
        }
    }];
}

- (void)previewReferenceView:(RCMessageModel *)messageModel {
    if ([self disableReferencedPreview:messageModel]) {
        return;
    }

    if ([RCReferencedContentView shouldShowQuoteCardForMessageModel:messageModel]) {
        NSString *messageUId = [[RCReferencedContentView referenceMessageUIdForMessageModel:messageModel] copy];
        [[RCCoreClient sharedCoreClient] getMessageByUId:messageUId completion:^(RCMessage * _Nullable message) {
            // 与 v1 保持一致：消息不存在、已删除或已撤回时，引用卡片已展示对应状态文案，
            // 点击不做任何跳转（同 disableReferencedPreview 的行为）
            if (!message || message.messageId == 0 ||
                [message.content isKindOfClass:[RCRecallNotificationMessage class]]) {
                return;
            }
            RCMessageModel *referenceModel = [RCMessageModel modelWithMessage:message];
            dispatch_async(dispatch_get_main_queue(), ^{
                [self p_previewReferenceContentWithModel:referenceModel];
            });
        }];
        return;
    }
    [self p_previewReferenceContentWithModel:messageModel];
}

- (void)p_previewReferenceContentWithModel:(RCMessageModel *)messageModel {
    RCMessageContent *msgContent = messageModel.content;
    if ([messageModel.content isKindOfClass:[RCReferenceMessage class]]) {
        RCReferenceMessage *refer = (RCReferenceMessage *)messageModel.content;
        msgContent = refer.referMsg;
    }
    if (messageModel.content.destructDuration > 0 || msgContent.destructDuration > 0) {
        return;
    }

    if ([msgContent isKindOfClass:RCImageV2Message.class]) {
        if ([messageModel.content isKindOfClass:RCReferenceMessage.class]) {
            NSString *messageUId = ((RCReferenceMessage *)messageModel.content).referMsgUid;
            if (messageUId.length == 0) {
                return;
            }
            [[RCCoreClient sharedCoreClient] getMessageByUId:messageUId completion:^(RCMessage * _Nullable message) {
                if (message.messageId <= 0 || ![message.content isKindOfClass:RCImageV2Message.class]) {
                    return;
                }
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self presentImagePreviewController:[RCMessageModel modelWithMessage:message]
                              onlyPreviewCurrentMessage:YES];
                });
            }];
        } else {
            [self presentImagePreviewController:messageModel onlyPreviewCurrentMessage:YES];
        }
    } else if ([msgContent isKindOfClass:[RCImageMessage class]]) {
        RCMessage *referencedMsg = [[RCMessage alloc] initWithType:self.conversationType
                                                          targetId:self.targetId
                                                         direction:MessageDirection_SEND
                                                           content:msgContent];
        referencedMsg.messageId = messageModel.messageId;
        RCMessageModel *imageModel = [RCMessageModel modelWithMessage:referencedMsg];
        [self presentImagePreviewController:imageModel onlyPreviewCurrentMessage:YES];
    } else if ([msgContent isKindOfClass:[RCFileMessage class]]) {
        [self presentFilePreviewViewController:messageModel];
    } else if ([msgContent isKindOfClass:[RCRichContentMessage class]]) {
        RCRichContentMessage *richMsg = (RCRichContentMessage *)msgContent;
        if (richMsg.url.length > 0) {
            [RCKitUtility openURLInSafariViewOrWebView:richMsg.url base:self];
        } else if (richMsg.imageURL.length > 0) {
            [RCKitUtility openURLInSafariViewOrWebView:richMsg.imageURL base:self];
        }
    } else if ([msgContent isKindOfClass:[RCTextMessage class]] ||
               [msgContent isKindOfClass:[RCReferenceMessage class]]) {
        if ([self.chatSessionInputBarControl.inputTextView isFirstResponder]) {
            [self.chatSessionInputBarControl.inputTextView resignFirstResponder];
        }
        BOOL isEdited = NO;
        if ([messageModel.content isKindOfClass:[RCReferenceMessage class]]) {
            isEdited = ((RCReferenceMessage *)messageModel.content).referMsgStatus == RCReferenceMessageStatusModified;
        }
        NSString *showText = [RCKitUtility formatMessage:msgContent targetId:self.targetId conversationType:self.conversationType isAllMessage:YES];
        [RCTextPreviewView edit_showText:showText messageId:messageModel.messageId edited:isEdited delegate:self];
    } else if ([msgContent isKindOfClass:[RCStreamMessage class]]) {
        if ([self.chatSessionInputBarControl.inputTextView isFirstResponder]) {
            [self.chatSessionInputBarControl.inputTextView resignFirstResponder];
        }
        RCStreamMessage *stream = (RCStreamMessage *)msgContent;
        [RCTextPreviewView showText:stream.content messageId:messageModel.messageId  delegate:self];
    }
}

- (BOOL)updateReferenceViewFrame {
    RCReferenceInputBarView *referenceView = self.activeReferenceInputBarView;
    if (referenceView) {
        UIButton *recordBtn = (UIButton *)self.chatSessionInputBarControl.recordButton;
        UIButton *emojiBtn = (UIButton *)self.chatSessionInputBarControl.emojiButton;
        UIButton *additionalBtn = (UIButton *)self.chatSessionInputBarControl.additionalButton;
        BOOL shouldKeepReferencingView = RCKitConfigCenter.message.enableQuoteV2;
        if (!shouldKeepReferencingView) {
            // V1 仅支持文本引用，切换到语音/扩展面板后保持原有清空行为。
            shouldKeepReferencingView =
                (recordBtn.hidden || emojiBtn.state == UIControlStateHighlighted) &&
                additionalBtn.state == UIControlStateNormal;
        }
        if (shouldKeepReferencingView) {
            CGRect referenceFrame = referenceView.frame;
            referenceFrame.origin.x = CGRectGetMinX(self.chatSessionInputBarControl.frame);
            CGFloat availableWidth = CGRectGetWidth(self.chatSessionInputBarControl.bounds);
            referenceFrame.size.width = referenceView == self.referencingView ? availableWidth : MIN(referenceFrame.size.width, availableWidth);
            referenceView.frame = referenceFrame;
            [referenceView setOffsetY:CGRectGetMinY(self.chatSessionInputBarControl.frame) -
                                       referenceView.frame.size.height];

            BOOL followThreadBottom = self.isThreadMessageDetail && [self shouldFollowBottomOnInputBarChange];
            RCThreadScrollLog(self.dataSource, @"quote.before top=%.2f follow=%d layout=%d",
                              CGRectGetMinY(referenceView.frame), followThreadBottom, self.applyingConversationSizeLayout);
            __block CGRect messageCollectionView = self.conversationMessageCollectionView.frame;
            [UIView
                animateWithDuration:0.25
                         animations:^{
                             messageCollectionView.size.height =
                                 CGRectGetMinY(referenceView.frame) - messageCollectionView.origin.y;
                             self.conversationMessageCollectionView.frame = messageCollectionView;
                             if (followThreadBottom) {
                                 [self scrollToBottomAnimated:NO];
                             } else if (!self.isThreadMessageDetail &&
                                        self.conversationMessageCollectionView.contentSize.height > messageCollectionView.size.height) {
                                 [self.conversationMessageCollectionView
                                     setContentOffset:CGPointMake(
                                                          0, self.conversationMessageCollectionView.contentSize.height -
                                                                 messageCollectionView.size.height)
                                             animated:NO];
                                 //引用view显示时，页面滚动到最新处，右下方气泡消失
                                 [self.dataSource.unreadNewMsgArr removeAllObjects];
                                 [self updateUnreadMsgCountLabel];
                             }
                         }];
            RCThreadScrollLog(self.dataSource, @"quote.after");
            return YES;
        } else {
            [self removeReferencingView];
        }
    }
    return NO;
}

- (BOOL)sendReferenceMessage:(NSString *)content {
    RCReferenceInputBarView *referenceView = self.activeReferenceInputBarView;
    RCMessageModel *referModel = referenceView.messageModel;
    if (referModel) {
        if (RCKitConfigCenter.message.enableQuoteV2) {
            if (self.isThreadMessageDetail) {
                // 线程详情的引用对象已经在输入条内，随常规发送一起填写；不要求它出现在普通会话本地历史中。
                return NO;
            }
            NSString *messageUId = [referModel.messageUId copy];
            NSString *targetId = [self.targetId copy];
            NSString *channelId = [self.channelId copy];
            NSString *textContent = [content copy] ?: @"";
            RCMentionedInfo *mentionedInfo = self.chatSessionInputBarControl.mentionedInfo;
            __weak typeof(self) weakSelf = self;
            __block BOOL didSend = NO;
            [[RCChannelClient sharedChannelManager] getBatchLocalMessages:self.conversationType
                                                                  targetId:targetId
                                                                 channelId:channelId
                                                               messageUIDs:@[ messageUId ?: @"" ]
                                                                   success:^(NSArray<RCMessage *> *messages,
                                                                             NSArray<NSString *> *mismatch) {
                dispatch_main_async_safe(^{
                    __strong typeof(weakSelf) strongSelf = weakSelf;
                    if (!strongSelf || didSend) {
                        return;
                    }
                    if (referenceView != strongSelf.activeReferenceInputBarView ||
                        ![strongSelf.activeReferenceInputBarView.messageModel.messageUId isEqualToString:messageUId]) {
                        return;
                    }
                    RCMessage *quotedMessage = nil;
                    for (RCMessage *message in messages) {
                        if ([message.messageUId isEqualToString:messageUId]) {
                            quotedMessage = message;
                            break;
                        }
                    }
                    if (quotedMessage.messageId <= 0 || !quotedMessage.content) {
                        return;
                    }
                    didSend = YES;
                    RCTextMessage *messageContent = [RCTextMessage messageWithContent:textContent];
                    messageContent.mentionedInfo = mentionedInfo;
                    [strongSelf sendMessage:messageContent pushContent:nil];
                    // 与 v1 保持一致，显式 dismiss 引用视图，不依赖 applyQuoteInfoIfActiveToMessage 内的异步 dismiss
                    [strongSelf dismissReferencingView:strongSelf.referencingView];
                });
            } error:nil];
            return YES;
        }
        RCReferenceMessage *reference = [[RCReferenceMessage alloc] init];
        reference.content = content;
        reference.referMsg = referModel.content;
        reference.referMsgUserId = referModel.senderUserId;
        reference.mentionedInfo = self.chatSessionInputBarControl.mentionedInfo;
        reference.referMsgUid = referModel.messageUId;
        if (referModel.hasChanged) {
            [reference setValue:@(RCReferenceMessageStatusModified) forKey:@"referMsgStatus"];
        }
        [self sendMessage:reference pushContent:nil];
        [self dismissReferencingView:self.referencingView];
        return YES;
    }
    return NO;
}

- (void)removeReferencingView {
    RCReferenceInputBarView *referenceView = self.activeReferenceInputBarView;
    if (referenceView) {
        [referenceView removeFromSuperview];
        self.activeReferenceInputBarView = nil;
    }
    if (self.referencingView && self.referencingView != referenceView) {
        [self.referencingView removeFromSuperview];
    }
    self.referencingView = nil;
    [self updateUnreadMsgCountLabelFrame];
}

#pragma mark - Config
- (void)setDefaultInputType:(RCChatSessionInputBarInputType)defaultInputType {
    if (_defaultInputType != defaultInputType) {
        _defaultInputType = defaultInputType;
        if (self.chatSessionInputBarControl) {
            [self.chatSessionInputBarControl setDefaultInputType:defaultInputType];
        }
    }
}

- (void)setLocatedMessageSentTime:(long long)locatedMessageSentTime {
    _locatedMessageSentTime = locatedMessageSentTime;
}

- (BOOL)rc_isThreadMessageLocationProtected {
    return self.isThreadMessageDetail &&
        (self.threadMessageLocationCompleted || self.threadLocatedMessageUId.length > 0);
}

- (BOOL)rc_scrollToThreadLocatedMessageIfLoaded {
    if (!self.isThreadMessageDetail || self.threadLocatedMessageUId.length <= 0 ||
        self.conversationDataRepository.count <= 0) {
        return NO;
    }
    [self.conversationMessageCollectionView layoutIfNeeded];
    for (NSUInteger index = 0; index < self.conversationDataRepository.count; index++) {
        RCMessageModel *model = self.conversationDataRepository[index];
        if (![model.messageUId isEqualToString:self.threadLocatedMessageUId]) {
            continue;
        }
        NSIndexPath *indexPath = [NSIndexPath indexPathForItem:index inSection:0];
        [self.conversationMessageCollectionView scrollToItemAtIndexPath:indexPath
                                                       atScrollPosition:UICollectionViewScrollPositionTop
                                                               animated:NO];
        self.threadLocatedMessageUId = nil;
        self.locatedMessageSentTime = 0;
        self.threadMessageLocationCompleted = YES;
        if (!self.threadShouldScrollToBottomAfterSend) {
            self.threadShouldFollowNewIncomingMessages = NO;
        }
        return YES;
    }
    return NO;
}

- (void)rc_failThreadMessageLocation {
    if (!self.isThreadMessageDetail) {
        return;
    }
    self.threadLocatedMessageUId = nil;
    self.locatedMessageSentTime = 0;
    self.threadMessageLocationCompleted = YES;
    self.threadShouldFollowNewIncomingMessages = YES;
}

- (void)setDefaultLocalHistoryMessageCount:(int)count {
    self.defaultMessageCount = count;
}

- (void)setDefaultRemoteHistoryMessageCount:(int)count {
    self.defaultMessageCount = count;
}

- (void)setDefaultMessageCount:(int)count {
    if (count > 100) {
        _defaultMessageCount = 100;
    }else if(count < 2){
        _defaultMessageCount = 10;
    } else {
        _defaultMessageCount = count;
    }
}

- (int)defaultMessageCount {
    return _defaultMessageCount;
}

- (int)defaultLocalHistoryMessageCount {
    return self.defaultMessageCount;
}

- (int)defaultRemoteHistoryMessageCount {
    return self.defaultMessageCount;
}
//设置头像样式
- (void)setMessageAvatarStyle:(RCUserAvatarStyle)avatarStyle {
    RCKitConfigCenter.ui.globalMessageAvatarStyle = avatarStyle;
}

//设置头像大小
- (void)setMessagePortraitSize:(CGSize)size {
    RCKitConfigCenter.ui.globalMessagePortraitSize = size;
}

#pragma mark - Util
- (void)refreshVisibleCells {
    //刷新当前屏幕的cell
    NSMutableArray *indexPathes = [[NSMutableArray alloc] init];
    for (RCMessageCell *cell in self.conversationMessageCollectionView.visibleCells) {
        NSIndexPath *indexPath = [self.conversationMessageCollectionView indexPathForCell:cell];
        [indexPathes addObject:indexPath];
    }
    [self.conversationMessageCollectionView reloadItemsAtIndexPaths:[indexPathes copy]];
}

- (void)playNextVoiceMesage:(NSNumber *)msgId {
    long messageId = [msgId longValue];
    long long currentVoiceSentTime = 0;
    for (RCMessageModel *model in self.conversationDataRepository) {
        if (currentVoiceSentTime == 0) {
            if (messageId == model.messageId) {
                currentVoiceSentTime = model.sentTime;
            }
            continue;
        }
        if (currentVoiceSentTime < model.sentTime && ([model.content isMemberOfClass:RCVoiceMessage.class] ||
                                                     [model.content isMemberOfClass:RCHQVoiceMessage.class]) &&
            !model.receivedStatusInfo.isListened && model.messageDirection == MessageDirection_RECEIVE &&
            model.content.destructDuration == 0) {
            [self startPlayAudio:model];
            return;
        }
    }
    self.isContinuousPlaying = NO;
}

- (void)startPlayAudio:(RCMessageModel *)model {
    self.voicePlaybackGeneration++;
    [[RCVoicePlayer defaultPlayer] playAudio:model owner:self];
}

- (void)voiceMessageListened:(NSNotification *)notification {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self voiceMessageListened:notification];
        });
        return;
    }
    for (NSArray<RCMessageModel *> *models in @[self.conversationDataRepository ?: @[], self.dataSource.cachedReloadMessages ?: @[]]) {
        for (RCMessageModel *model in models) {
            if (model.messageDirection == MessageDirection_RECEIVE &&
                RCVoiceListenedNotificationMatchesMessage(notification, model.messageId, model.messageUId)) {
                [model.receivedStatusInfo markAsListened];
            }
        }
    }
}

- (void)markMessageListened:(RCMessageModel *)model {
    if (model.receivedStatusInfo.isListened) {
        return;
    }
    [model.receivedStatusInfo markAsListened];
    [[RCCoreClient sharedCoreClient] setMessageReceivedStatus:model.messageId
                                           receivedStatusInfo:model.receivedStatusInfo
                                                   completion:nil];
}

- (BOOL)canBecomeFirstResponder {
    return YES;
}

- (BOOL)canPerformAction:(SEL)action withSender:(id)sender {
    return [super canPerformAction:action withSender:sender];
}

- (BOOL)resignFirstResponder {
    // 🎯 当RCConversationViewController丧失第一响应者身份时，清空UIMenuController的菜单项
    // 这样可以避免消息cell的菜单项残留，影响输入框的菜单显示
    UIMenuController *menu = [UIMenuController sharedMenuController];
    
    // 只有当菜单项不为空时才进行清空操作，避免不必要的UI更新
    if (menu.menuItems.count > 0) {
        // iOS 13+ 和之前版本的兼容性处理
        if (@available(iOS 13.0, *)) {
            // iOS 13+ 使用新的API，需要同时隐藏菜单和清空菜单项
            [menu hideMenuFromView:self.view];
            [menu setMenuItems:nil];
        } else {
            // iOS 13以下使用传统方式
            [menu setMenuItems:nil];
            [menu setMenuVisible:NO animated:NO];
        }
    }
    [[RCMenuController sharedMenuController] hideMenuAnimated:NO];

    return [super resignFirstResponder];
}

- (float)getSafeAreaExtraBottomHeight {
    return [self conversationSafeAreaInsets].bottom;
}

- (BOOL)isExtensionCell:(RCMessageContent *)messageContent {
    for (RCExtensionMessageCellInfo *cellInfo in self.extensionMessageCellInfoList) {
        if (cellInfo.messageContentClass == [messageContent class]) {
            return YES;
        }
    }
    return NO;
}

// 清理环境（退出讨论组、移除监听等）
- (void)quitConversationViewAndClear {

    [[RongIMKitExtensionManager sharedManager] containerViewWillDestroy:self.conversationType
                                                               targetId:self.targetId];
    
    [self.dataSource quitChatRoomIfNeed];
    
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    
    // 清理批量提交管理器
    [self.readReceiptBatchManager invalidate];

}

- (BOOL)isRemainMessageExisted {
    return self.locatedMessageSentTime != 0;
}

- (void)addMentionedUserToCurrentInput:(RCUserInfo *)userInfo {
    if ([self edit_addMentionedUserToCurrentInput:userInfo]) {
        return;
    }
    // 普通模式
    if (self.chatSessionInputBarControl.isMentionedEnabled) {
        [self.chatSessionInputBarControl addMentionedUser:userInfo];
        [self.chatSessionInputBarControl.inputTextView becomeFirstResponder];
    }
}

- (BOOL)isSupportReadReceiptV5 {
    return [[RCCoreClient sharedCoreClient] getAppSettings].readReceiptVersion == RCMessageReadReceiptVersion5;
}

- (BOOL)isDisplayOnlineStatus {
    NSString *userId = [RCCoreClient sharedCoreClient].currentUserInfo.userId;
    // 只处理单聊且有自定义标题视图的情况
    return self.conversationType == ConversationType_PRIVATE
            && [RCUserOnlineStatusUtil shouldDisplayOnlineStatus]
            && !([userId isEqualToString:self.targetId]);
}

#pragma mark - Title Management
/**
 * 重写 setTitle: 方法，支持外部通过 self.title 设置标题
 * 
 * @param title 标题文本
 * 
 * @discussion
 *   - 当使用自定义标题视图时，将标题更新到自定义视图
 *   - 否则使用系统默认的标题设置方式
 */
- (void)setTitle:(NSString *)title {
    [super setTitle:title];
    
    // 如果有自定义标题视图，同步更新到自定义视图
    if (self.conversationTitleView) {
        [self.conversationTitleView setTitle:title];
    }
}

/**
 * 获取当前导航栏标题
 * 
 * @return 当前标题文本
 */
- (NSString *)currentNavigationTitle {
    if (self.conversationTitleView) {
        return self.conversationTitleView.titleLabel.text;
    } else {
        return self.navigationItem.title;
    }
}

/// 更新导航栏标题的在线状态显示
- (void)updateNavigationTitleOnlineStatus {
    // 如果子类自定义了 titleView 那就不用处理了。
    if (![self isDisplayOnlineStatus]
        || !self.conversationTitleView
        || ![self.navigationItem.titleView isKindOfClass:[self.conversationTitleView class]]) {
        return;
    }
    
    RCSubscribeUserOnlineStatus *onlineStatus = [[RCUserOnlineStatusManager sharedManager] getCachedOnlineStatus:self.targetId];
    // 无论是否在线，都需要显示图标
    [self.conversationTitleView updateOnlineStatus:onlineStatus.isOnline];
    if (!onlineStatus) {
        [[RCUserOnlineStatusManager sharedManager] fetchOnlineStatus:self.targetId processSubscribeLimit:NO];
    }
}

- (void)updateNavigationTitle:(NSString *)title {
    if (self.conversationTitleView) {
        self.conversationTitleView.titleLabel.text = title;
    } else {
        self.navigationItem.title = title;
    }
}

#pragma mark - 钩子
- (void)fullScreenEditStateDidChange:(BOOL)isFullScreenEdit {
}

- (RCMessageContent *)willSendMessage:(RCMessageContent *)message {
    DebugLog(@"super %s", __FUNCTION__);
    return message;
}

- (RCMessage *)willAppendAndDisplayMessage:(RCMessage *)message {
    DebugLog(@"super %s", __FUNCTION__);
    return message;
}

- (void)appendAndDisplayMessage:(RCMessage *)message{
    [self.dataSource appendAndDisplayMessage:message];
}

- (void)didSendMessage:(NSInteger)status content:(RCMessageContent *)messageContent {
    DebugLog(@"super %s, %@", __FUNCTION__, messageContent);
}

- (void)didSendMessageModel:(NSInteger)status model:(RCMessageModel *)messageModel {
    DebugLog(@"super %s, %@", __FUNCTION__, messageModel);
}

- (void)didCancelMessage:(RCMessageContent *)messageContent {
    DebugLog(@"super %s, %@", __FUNCTION__, messageContent);
}

- (BOOL)willSelectMessage:(RCMessageModel *)model {
    DebugLog(@"super %s, %@", __FUNCTION__, model);
    return YES;
}

- (BOOL)willCancelSelectMessage:(RCMessageModel *)model {
    DebugLog(@"super %s, %@", __FUNCTION__, model);
    return YES;
}

- (void)saveNewPhotoToLocalSystemAfterSendingSuccess:(UIImage *)newImage {
}

- (void)willDisplayMessageCell:(RCMessageBaseCell *)cell atIndexPath:(NSIndexPath *)indexPath {
}

//历史遗留接口
- (void)willDisplayConversationTableCell:(RCMessageBaseCell *)cell atIndexPath:(NSIndexPath *)indexPath {
}

#pragma mark - Getter & Setter
- (RCBaseImageView *)unreadRightBottomIcon {
    if (!_unreadRightBottomIcon) {
        UIImage *msgCountIcon = RCDynamicImage(@"conversation_unread_button_bubble_img", @"bubble");
        _unreadRightBottomIcon = [[RCBaseImageView alloc] initWithFrame:CGRectMake(0, 0, 35, 35)];
        _unreadRightBottomIcon.userInteractionEnabled = YES;
        _unreadRightBottomIcon.image = msgCountIcon;
        //        _unreadRightBottomIcon.translatesAutoresizingMaskIntoConstraints = NO;
        UITapGestureRecognizer *tap =
            [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapRightBottomMsgCountIcon:)];
        [_unreadRightBottomIcon addGestureRecognizer:tap];
        _unreadRightBottomIcon.hidden = YES;
        [self.view addSubview:_unreadRightBottomIcon];
    }
    return _unreadRightBottomIcon;
}

- (UILabel *)unReadNewMessageLabel {
    if (!_unReadNewMessageLabel) {
        _unReadNewMessageLabel = [[UILabel alloc] initWithFrame:_unreadRightBottomIcon.bounds];
        _unReadNewMessageLabel.backgroundColor = [UIColor clearColor];
        _unReadNewMessageLabel.font = [[RCKitConfig defaultConfig].font fontOfAnnotationLevel];
        _unReadNewMessageLabel.textAlignment = NSTextAlignmentCenter;
        _unReadNewMessageLabel.textColor = RCDynamicColor(@"control_title_white_color", @"0xffffff", @"0x111111");
        _unReadNewMessageLabel.center = CGPointMake(_unReadNewMessageLabel.frame.size.width / 2,
                                                    _unReadNewMessageLabel.frame.size.height / 2 - 2.5);
        [self.unreadRightBottomIcon addSubview:_unReadNewMessageLabel];
    }
    return _unReadNewMessageLabel;
}


- (UITapGestureRecognizer *)resetBottomTapGesture {
    if (!_resetBottomTapGesture) {
        _resetBottomTapGesture =
            [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tap4ResetDefaultBottomBarStatus:)];
        [_resetBottomTapGesture setDelegate:self];
        _resetBottomTapGesture.cancelsTouchesInView = NO;
        _resetBottomTapGesture.delaysTouchesEnded = NO;
    }
    return _resetBottomTapGesture;
}


- (RCBaseButton *)unReadButton {
    if (!_unReadButton) {
        _unReadButton = [RCBaseButton new];
        CGFloat height = 48;
        if (![RCKitUtility isTraditionInnerThemes]) {
            height = 32;
        }
        _unReadButton.frame = CGRectMake(0, 0, 0, height);
        [_unReadButton setBackgroundImage:RCDynamicImage(@"conversation_unread_button_bg_img", @"up") forState:UIControlStateNormal];
        [_unReadButton addSubview:self.unReadMessageLabel];
        [_unReadButton addTarget:self
                          action:@selector(tapRightTopMsgUnreadButton:)
                forControlEvents:UIControlEventTouchUpInside];
    }
    return _unReadButton;
}

- (UILabel *)unReadMessageLabel {
    if (!_unReadMessageLabel) {
        _unReadMessageLabel =
            [[UILabel alloc] initWithFrame:CGRectZero];
        NSString *newMessageCount = [NSString stringWithFormat:@"%ld", (long)_unReadMessage];
        if (_unReadMessage > UNREAD_MESSAGE_MAX_COUNT) {
            newMessageCount = [NSString stringWithFormat:@"%d+", UNREAD_MESSAGE_MAX_COUNT];
        }
        NSString *stringUnread = [NSString
            stringWithFormat:RCLocalizedString(@"Right_unReadMessage"), newMessageCount];
        _unReadMessageLabel.text = stringUnread;
        _unReadMessageLabel.font = [[RCKitConfig defaultConfig].font fontOfFourthLevel];
        _unReadMessageLabel.textColor = RCDynamicColor(@"primary_color", @"0x111f2c", @"0x0099ff");
        _unReadMessageLabel.textAlignment = NSTextAlignmentCenter;
        _unReadMessageLabel.tag = 1001;
    }
    return _unReadMessageLabel;
}

- (RCBaseButton *)unReadMentionedButton {
    if (_unReadMentionedButton == nil) {
        _unReadMentionedButton = [RCBaseButton new];
        CGFloat height = 48;
        if (![RCKitUtility isTraditionInnerThemes]) {
            height = 32;
        }
        _unReadMentionedButton.frame = CGRectMake(0, 0, 0, height);
        [_unReadMentionedButton setBackgroundImage:RCDynamicImage(@"conversation_unread_button_bg_img", @"up") forState:UIControlStateNormal];
        [_unReadMentionedButton addTarget:self action:@selector(tapRightTopUnReadMentionedButton:) forControlEvents:UIControlEventTouchUpInside];
        [self.view addSubview:_unReadMentionedButton];
        [_unReadMentionedButton addSubview:self.unReadMentionedLabel];
        [self.view setNeedsLayout];
    }
    return _unReadMentionedButton;
}

- (UILabel *)unReadMentionedLabel {
    if (!_unReadMentionedLabel) {
        _unReadMentionedLabel = [[UILabel alloc] initWithFrame:CGRectMake(17 + 9 + 6, 0, 0, 48)];
        _unReadMentionedLabel.font = [[RCKitConfig defaultConfig].font fontOfFourthLevel];
        _unReadMentionedLabel.textColor = RCDynamicColor(@"hint_color", @"0x111f2c", @"0x0099ff");
        _unReadMentionedLabel.textAlignment = NSTextAlignmentCenter;
        _unReadMentionedLabel.tag = 1002;
    }
    return _unReadMentionedLabel;
}

- (UIToolbar *)messageSelectionToolbar {
    if (!_messageSelectionToolbar) {
        _messageSelectionToolbar = [[UIToolbar alloc] init];
        [_messageSelectionToolbar setShadowImage:[UIImage new] forToolbarPosition:UIBarPositionAny];
        _messageSelectionToolbar.backgroundColor =  RCDynamicColor(@"common_background_color", @"0xf5f6f9", @"0x090909");
        _messageSelectionToolbar.barTintColor = RCDynamicColor(@"common_background_color", @"0xf5f6f9", @"0x1c1c1c");

        RCButton *forwardBtn = [[RCButton alloc] initWithFrame:CGRectMake(0, 0, 32, 32)];
        [forwardBtn setImage:RCResourceImage(@"forward_message") forState:UIControlStateNormal];
        [forwardBtn addTarget:self action:@selector(forwardMessages) forControlEvents:UIControlEventTouchUpInside];
        UIBarButtonItem *forwardBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:forwardBtn];

        RCButton *deleteBtn = [[RCButton alloc] initWithFrame:CGRectMake(0, 0, 32, 32)];
        [deleteBtn setImage:RCResourceImage(@"delete_message") forState:UIControlStateNormal];
        [deleteBtn addTarget:self action:@selector(deleteMessages) forControlEvents:UIControlEventTouchUpInside];
        UIBarButtonItem *deleteBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:deleteBtn];
        UIBarButtonItem *spaceItem =
            [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace
                                                          target:nil
                                                          action:nil];

        NSArray *items = @[ spaceItem, forwardBarButtonItem, spaceItem, deleteBarButtonItem, spaceItem ];
        
        if ([RCKitUtility isRTL]){
            _messageSelectionToolbar.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
        }else{
            _messageSelectionToolbar.semanticContentAttribute = UISemanticContentAttributeForceLeftToRight;
        }

        [_messageSelectionToolbar setItems:items animated:YES];
        _messageSelectionToolbar.translucent = NO;

    }
    return _messageSelectionToolbar;
}

- (NSArray *)getLeftBackButton {
    int count = [[RCCoreClient sharedCoreClient] getUnreadCount:self.displayConversationTypeArray];
    
    NSString *backString = nil;
    if (count > 0 && count < 100) {
        backString = [NSString
            stringWithFormat:@"%@(%d)", RCLocalizedString(@"Back"), count];
    } else if (count >= 100 && count < 1000) {
        backString = [NSString
            stringWithFormat:@"%@(99+)", RCLocalizedString(@"Back")];
    } else if (count >= 1000) {
        backString =
            [NSString stringWithFormat:@"%@(...)", RCLocalizedString(@"Back")];
    } else {
        backString = RCLocalizedString(@"Back");
    }
    NSArray *items;
    UIImage *imgMirror = RCDynamicImage(@"navigation_bar_btn_back_img", @"navigator_btn_back");
    imgMirror = [RCSemanticContext imageflippedForRTL:imgMirror];
    if (self.conversationType == ConversationType_CUSTOMERSERVICE) {
        items = [RCKitUtility getLeftNavigationItems:imgMirror title:backString target:self action:@selector(customerServiceLeftCurrentViewController)];
    } else {
        items = [RCKitUtility getLeftNavigationItems:imgMirror title:backString target:self action:@selector(leftBarButtonItemPressed:)];
    }
    return items;
}

//接口向后兼容[[++
- (void)setCsInfo:(RCCustomerServiceInfo *)csInfo {
    self.csUtil.csInfo = csInfo;
}

- (RCCustomerServiceInfo *)csInfo {
    return self.csUtil.csInfo;
}

//接口向后兼容--]]

- (UIView *)extensionView {
    if (!_extensionView) {
        _extensionView = [[UIView alloc] init];
        [self.view addSubview:_extensionView];
    }
    return _extensionView;
}

- (void)setIsTouchScrolled:(BOOL)isTouchScrolled {
    if (isTouchScrolled != self.isTouchScrolled) {
        _isTouchScrolled = isTouchScrolled;
        [[NSNotificationCenter defaultCenter] postNotificationName:RCConversationViewScrollNotification object:@(isTouchScrolled)];
    }
}

#pragma -mark private method
- (void)p_didTapMessageCellForImageMessage:(RCMessageModel *)model {
    RCMessageContent *_messageContent = model.content;
    if ([_messageContent isKindOfClass:RCImageV2Message.class] && _messageContent.destructDuration <= 0) {
        RCImageInfo *small = [RCImageV2Display imageOfType:RCImageTypeSmall
                                                content:(RCImageV2Message *)_messageContent];
        if (small && ![RCImageV2Display localImage:small]) {
            [self downloadImageV2ThumbnailForModel:model];
            return;
        }
    }
    RCImageMessage *imageMsg = (RCImageMessage *)_messageContent;
    if (imageMsg.destructDuration > 0) {
        [self presentDestructImagePreviewController:model];
    } else if (model.messageId <= 0 && [imageMsg isKindOfClass:RCImageV2Message.class]) {
        [self presentImagePreviewController:model onlyPreviewCurrentMessage:YES];
    } else {
        [self presentImagePreviewController:model];
    }
}

- (void)p_didTapMessageCellForSightMessage:(RCMessageModel *)model {
    RCMessageContent *_messageContent = model.content;
    if ([RCKitUtility isCameraHolding]) {
        NSString *alertMessage = RCLocalizedString(@"VoIPVideoCallExistedWarning");
        [RCAlertView showAlertController:nil message:alertMessage hiddenAfterDelay:1 inViewController:self];
        return;
    }
    if ([RCKitUtility isAudioHolding]) {
        NSString *alertMessage = RCLocalizedString(@"VoIPAudioCallExistedWarning");
        [RCAlertView showAlertController:nil message:alertMessage hiddenAfterDelay:1 inViewController:self];
        return;
    }
    RCSightMessage *sightMsg = (RCSightMessage *)_messageContent;
    if (sightMsg.destructDuration > 0) {
        [self presentDestructSightViewPreviewViewController:model];
    } else {
        [self presentSightViewPreviewViewController:model];
    }
}

- (void)p_didTapMessageCellForGIFMessage:(RCMessageModel *)model {
    RCMessageContent *_messageContent = model.content;
    RCGIFMessage *gifMsg = (RCGIFMessage *)_messageContent;
    if (gifMsg.destructDuration > 0) {
        [self pushDestructGIFPreviewViewController:model];
    } else {
        [self pushGIFPreviewViewController:model];
    }
}

- (void)p_didTapMessageCellForCombineMessage:(RCMessageModel *)model {
    RCMessageContent *_messageContent = model.content;
    RCCombineMessage *combineMsg = (RCCombineMessage *)_messageContent;
    if (combineMsg.destructDuration > 0) {
    } else {
        [self pushCombinePreviewViewController:model];
    }
}

- (void)p_didTapMessageCellForVoiceMessage:(RCMessageModel *)model {
    if ([RCKitUtility isAudioHolding]) {
        NSString *alertMessage = RCLocalizedString(@"AudioHoldingWarning");
        [RCAlertView showAlertController:nil message:alertMessage hiddenAfterDelay:1 inViewController:self];
        return;
    }
    if (model.messageDirection == MessageDirection_RECEIVE && NO == model.receivedStatusInfo.isListened) {
        self.isContinuousPlaying = YES;
    } else {
        self.isContinuousPlaying = NO;
    }
    RCVoicePlayer *player = [RCVoicePlayer defaultPlayer];
    if (player.owner == self && player.isPlaying && model.messageId == player.messageId) {
        [self stopPlayingVoiceMessage];
    } else {
        [self startPlayAudio:model];
    }
}

- (void)p_didTapMessageCellForLocationMessage:(RCMessageModel *)model {
    RCMessageContent *_messageContent = model.content;
    // Show the location view controller
    RCLocationMessage *locationMessage = (RCLocationMessage *)(_messageContent);
    [self presentLocationViewController:locationMessage];
}

- (void)p_didTapMessageCellForTextMessage:(RCMessageModel *)model {
    RCMessageContent *_messageContent = model.content;
    // link
    RCTextMessage *textMsg = (RCTextMessage *)(_messageContent);
    if (model.messageDirection == MessageDirection_RECEIVE && textMsg.destructDuration > 0) {
        NSUInteger row = [self.conversationDataRepository indexOfObject:model];
        NSIndexPath *indexPath = [NSIndexPath indexPathForRow:row inSection:0];
        [[RCCoreClient sharedCoreClient] getMessage:model.messageId completion:^(RCMessage * _Nullable message) {
            [[RCCoreClient sharedCoreClient] messageBeginDestruct:message];
            dispatch_async(dispatch_get_main_queue(), ^{
                model.cellSize = CGSizeZero;
                //更新UI
                [self.conversationMessageCollectionView reloadItemsAtIndexPaths:@[ indexPath ]];
                
                [self.conversationMessageCollectionView scrollToItemAtIndexPath:indexPath
                                                               atScrollPosition:UICollectionViewScrollPositionNone
                                                                       animated:YES];
            });
        }];
    }
    // phoneNumber
}

#pragma mark - Edit Message

- (BOOL)disableReferencedPreview:(RCMessageModel *)messageModel {
    if ([RCReferencedContentView shouldShowQuoteCardForMessageModel:messageModel]) {
        // V2 预览沿用按 UID 查询后的状态检查，不受同时存在的 V1 引用状态影响。
        return NO;
    }
    if ([messageModel.content isKindOfClass:[RCReferenceMessage class]]) {
        RCReferenceMessage *refMsg = (RCReferenceMessage *)messageModel.content;
        if (refMsg.referMsgStatus == RCReferenceMessageStatusDeleted
            || refMsg.referMsgStatus == RCReferenceMessageStatusRecalled) {
            return YES;
        }
    }
    return NO;
}

- (void)onEditMessage:(id)sender {
    [self edit_onEditMessage:sender];
}

- (void)didTapEditRetryButton:(RCMessageModel *)model {
    [self edit_didTapEditRetryButton:model];
}

#pragma mark RCEditBarControlDelegate

- (void)editInputBarControl:(RCEditInputBarControl *)editInputBarControl didConfirmWithText:(NSString *)text {
    [self edit_editInputBarControl:editInputBarControl didConfirmWithText:text];
}

- (void)editInputBarControlDidCancel:(RCEditInputBarControl *)editInputBarControl {
    [self edit_editInputBarControlDidCancel:editInputBarControl];
}

- (void)editInputBarControl:(RCEditInputBarControl *)editInputBarControl shouldChangeFrame:(CGRect)frame {
    [self edit_editInputBarControl:editInputBarControl shouldChangeFrame:frame];
}

- (void)editInputBarControl:(RCEditInputBarControl *)editInputBarControl
           showUserSelector:(void (^)(RCUserInfo *selectedUser))selectedBlock
                     cancel:(void (^)(void))cancelBlock {
    [self edit_editInputBarControl:editInputBarControl showUserSelector:selectedBlock cancel:cancelBlock];
}

- (void)editInputBarControlRequestFullScreenEdit:(RCEditInputBarControl *)editInputBarControl {
    [self edit_editInputBarControlRequestFullScreenEdit:editInputBarControl];
}

#pragma mark FullScreenEditViewDelegate

- (void)fullScreenEditViewCollapse:(RCFullScreenEditView *)fullScreenEditView {
    [self edit_fullScreenEditViewCollapse:fullScreenEditView];
}

- (void)fullScreenEditViewCancel:(RCFullScreenEditView *)fullScreenEditView {
    [self edit_fullScreenEditViewCancel:fullScreenEditView];
}

- (void)fullScreenEditView:(RCFullScreenEditView *)fullScreenEditView didConfirmWithText:(NSString *)text {
    [self edit_fullScreenEditView:fullScreenEditView didConfirmWithText:text];
}

- (void)fullScreenEditView:(RCFullScreenEditView *)fullScreenEditView showUserSelector:(void (^)(RCUserInfo * _Nonnull))selectedBlock cancel:(void (^)(void))cancelBlock {
    [self edit_fullScreenEditView:fullScreenEditView showUserSelector:selectedBlock cancel:cancelBlock];
}

#pragma mark RCEditBarControlDataSource

- (nullable RCUserInfo *)editInputBarControl:(RCEditInputBarControl *)editInputBarControl
                            getUserInfo:(NSString *)userId {
    return [self edit_editInputBarControl:editInputBarControl getUserInfo:userId];
}


@end
