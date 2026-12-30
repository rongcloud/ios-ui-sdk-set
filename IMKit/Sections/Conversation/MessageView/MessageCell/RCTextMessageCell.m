//
//  RCTextMessageCell.m
//  RongIMKit
//
//  Created by xugang on 15/2/2.
//  Copyright (c) 2015年 RongCloud. All rights reserved.
//

#import "RCTextMessageCell.h"
#import "RCTextMessageCell+ThreadParent.h"
#import "RCCustomerServiceMessageModel.h"
#import "RCIM.h"
#import "RCKitCommonDefine.h"
#import "RCKitUtility.h"
#import "RCMessageCellTool.h"
#import "RCKitConfig.h"
#import "RCCoreClient+Destructing.h"
#import "RCAttributedLabel+Edit.h"
#import "RCMessageCell+Edit.h"
#import "RCReferencedContentView.h"
#import "RCMessageCell+Internal.h"
#import "RCThreadMessageManager.h"
#import <CoreText/CoreText.h>
#define TEXT_SPACE_LEFT 12
#define TEXT_SPACE_RIGHT 12
#define TEXT_SPACE_TOP 9.5
#define TEXT_SPACE_BOTTOM 9.5
#define DESTRUCT_TEXT_ICON_WIDTH 13
#define DESTRUCT_TEXT_ICON_HEIGHT 28
#define QUOTE_CARD_HORIZONTAL_INSET 12
#define QUOTE_DIVIDER_HORIZONTAL_INSET 12
#define QUOTE_DIVIDER_TOP_SPACING 6
#define QUOTE_DIVIDER_HEIGHT 1
#define QUOTE_DIVIDER_BOTTOM_SPACING 10
#define QUOTE_BODY_BOTTOM_PADDING 10
#define QUOTE_BODY_TRAILING_PADDING 14
#define QUOTE_TEXT_HORIZONTAL_PADDING 26
#define THREAD_TEXT_LINE_SPACING 5.5
#define THREAD_PARENT_COLLAPSED_LINE_LIMIT 10
#define THREAD_PARENT_MORE_ROW_HEIGHT 44.0

@interface RCAttributedLabel (RCThreadParagraphStyle)
@property (nonatomic, copy) NSParagraphStyle *rc_threadParagraphStyle;
@end

@interface RCThreadTextMoreButton : UIButton
@end

@implementation RCThreadTextMoreButton

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    CGFloat horizontalInset = MAX((52.0 - CGRectGetWidth(self.bounds)) / 2.0, 16.0);
    CGFloat verticalInset = MAX((52.0 - CGRectGetHeight(self.bounds)) / 2.0, 10.0);
    return CGRectContainsPoint(CGRectInset(self.bounds, -horizontalInset, -verticalInset), point);
}

@end

static NSParagraphStyle *RCTextMessageThreadParagraphStyle(RCMessageModel *model) {
    if (![RCThreadMessageManager usesThreadStyleForMessageModel:model]) {
        return nil;
    }
    NSMutableParagraphStyle *paragraphStyle = [[NSMutableParagraphStyle alloc] init];
    paragraphStyle.lineSpacing = THREAD_TEXT_LINE_SPACING;
    paragraphStyle.lineBreakMode = NSLineBreakByWordWrapping;
    return paragraphStyle;
}

static CGFloat RCTextMessageContentMaxWidth(RCMessageModel *model, CGFloat containerWidth) {
    if (model.threadDetailStyle && model.threadParentStyle &&
        [RCThreadMessageManager usesThreadStyleForMessageModel:model]) {
        return MAX(containerWidth - RCThreadDetailParentContentInset -
                       RCThreadDetailParentContentViewTrailingInset,
                   0);
    }
    return MAX([RCMessageCellTool getMessageContentViewMaxWidthWithContainerWidth:containerWidth], 0);
}

static UIEdgeInsets RCTextMessageInsetsForModel(RCMessageModel *model) {
    if ([RCThreadMessageManager usesThreadStyleForMessageModel:model]) {
        return UIEdgeInsetsMake(10.0, 10.0, 10.0, 10.0);
    }
    return UIEdgeInsetsMake(TEXT_SPACE_TOP, TEXT_SPACE_LEFT, TEXT_SPACE_BOTTOM, TEXT_SPACE_RIGHT);
}

static UIFont *RCTextMessageFontForModel(RCMessageModel *model) {
    UIFont *baseFont = [[RCKitConfig defaultConfig].font fontOfSecondLevel];
    if (![RCThreadMessageManager usesThreadStyleForMessageModel:model]) {
        return baseFont;
    }
    return [UIFont fontWithDescriptor:baseFont.fontDescriptor size:14.0] ?: baseFont;
}

static CGFloat RCThreadVisibleTextHeight(CGFloat fullTextHeight, UIFont *font, BOOL expanded) {
    if (expanded) {
        return fullTextHeight;
    }
    CGFloat collapsedHeight = ceil(font.lineHeight * THREAD_PARENT_COLLAPSED_LINE_LIMIT +
                                   THREAD_TEXT_LINE_SPACING * (THREAD_PARENT_COLLAPSED_LINE_LIMIT - 1));
    return MIN(fullTextHeight, collapsedHeight);
}

static CGFloat RCTextMessageQuoteMaxTextWidth(CGFloat maxBubbleWidth) {
    return MAX(maxBubbleWidth - QUOTE_TEXT_HORIZONTAL_PADDING, 0);
}

static CGFloat RCTextMessageQuoteTextWidth(CGFloat bubbleWidth) {
    return MAX(bubbleWidth - QUOTE_TEXT_HORIZONTAL_PADDING, 0);
}

static CGFloat RCTextMessageQuoteBubbleWidth(RCMessageModel *model, CGSize labelSize, CGFloat maxBubbleWidth) {
    CGFloat maxCardWidth = MAX(maxBubbleWidth - QUOTE_CARD_HORIZONTAL_INSET * 2, 0);
    CGSize quoteCardSize = [RCReferencedContentView quoteCardContentSizeForMessageModel:model maxWidth:maxCardWidth];
    CGFloat quoteWidth = quoteCardSize.width + QUOTE_CARD_HORIZONTAL_INSET * 2;
    CGFloat textWidth = labelSize.width + QUOTE_TEXT_HORIZONTAL_PADDING;
    return MIN(MAX(quoteWidth, textWidth), maxBubbleWidth);
}

static CGFloat RCTextMessageQuoteContentOffset(RCMessageModel *model, CGFloat bubbleWidth) {
    CGFloat cardWidth = MAX(bubbleWidth - QUOTE_CARD_HORIZONTAL_INSET * 2, 0);
    CGFloat cardHeight = [RCReferencedContentView quoteCardHeightForMessageModel:model maxWidth:cardWidth];
    return RCQuoteCardTopMargin + cardHeight;
}

static CGFloat RCTextMessageQuoteBodyTopSpacing(void) {
    return QUOTE_DIVIDER_TOP_SPACING + QUOTE_DIVIDER_HEIGHT + QUOTE_DIVIDER_BOTTOM_SPACING;
}

static CGFloat RCTextMessageQuoteBodyHeight(RCMessageModel *model, CGSize labelSize) {
    CGFloat bodyHeight = RCTextMessageQuoteBodyTopSpacing() + labelSize.height + QUOTE_BODY_BOTTOM_PADDING;
    if ([model isKindOfClass:[RCCustomerServiceMessageModel class]] &&
        [((RCCustomerServiceMessageModel *)model) isNeedEvaluateArea]) {
        bodyHeight += 25;
    }
    return bodyHeight;
}

static NSString *RCTextMessageDisplayText(RCMessageModel *model) {
    RCTextMessage *textMessage = (RCTextMessage *)model.content;
    NSNumber *numDuration = [[RCCoreClient sharedCoreClient] getDestructMessageRemainDuration:model.messageUId];
    if (textMessage.destructDuration > 0 && model.messageDirection == MessageDirection_RECEIVE && !numDuration) {
        return RCLocalizedString(@"ClickToView");
    }
    return [RCMessageEditUtil displayTextForOriginalText:textMessage.content isEdited:model.hasChanged];
}

static CGFloat RCTextMessageTextMaxWidth(RCMessageModel *model, CGFloat containerWidth) {
    CGFloat maxBubbleWidth = RCTextMessageContentMaxWidth(model, containerWidth);
    if ([RCReferencedContentView shouldShowQuoteCardForMessageModel:model]) {
        return RCTextMessageQuoteMaxTextWidth(maxBubbleWidth);
    }
    UIEdgeInsets textInsets = RCTextMessageInsetsForModel(model);
    return MAX(maxBubbleWidth - textInsets.left - textInsets.right, 0);
}

static NSInteger RCTextMessageLineCount(RCMessageModel *model, CGFloat containerWidth) {
    if (![model.content isKindOfClass:[RCTextMessage class]] || containerWidth <= 0) {
        return 0;
    }
    NSString *displayText = RCTextMessageDisplayText(model);
    if (displayText.length == 0) {
        return 0;
    }
    UIFont *font = RCTextMessageFontForModel(model);
    NSParagraphStyle *paragraphStyle = RCTextMessageThreadParagraphStyle(model);
    NSMutableDictionary *attributes = [@{NSFontAttributeName : font} mutableCopy];
    if (paragraphStyle) {
        attributes[NSParagraphStyleAttributeName] = paragraphStyle;
    }
    NSAttributedString *attributedText = [[NSAttributedString alloc] initWithString:displayText
                                                                            attributes:attributes];
    CTFramesetterRef framesetter = CTFramesetterCreateWithAttributedString((CFAttributedStringRef)attributedText);
    CGPathRef path = CGPathCreateWithRect(CGRectMake(0, 0, RCTextMessageTextMaxWidth(model, containerWidth), CGFLOAT_MAX), NULL);
    CTFrameRef frame = CTFramesetterCreateFrame(framesetter, CFRangeMake(0, attributedText.length), path, NULL);
    CFArrayRef lines = frame ? CTFrameGetLines(frame) : NULL;
    NSInteger lineCount = lines ? (NSInteger)CFArrayGetCount(lines) : 0;
    if (frame) {
        CFRelease(frame);
    }
    CGPathRelease(path);
    CFRelease(framesetter);
    return lineCount;
}

@interface RCTextMessageCell ()
@property (nonatomic, strong) RCBaseButton *acceptBtn;
@property (nonatomic, strong) RCBaseButton *rejectBtn;
@property (nonatomic, strong) UIView *separateLine;
@property (nonatomic, strong) UIView *quoteDividerView;
@property (nonatomic, strong) RCBaseImageView *destructTextImage;
@property (nonatomic, strong) UILabel *tipLablel;
@property (nonatomic, strong) UIButton *threadMoreButton;
@property (nonatomic, copy) void (^threadMoreAction)(void);
+ (CGSize)getQuoteTextSize:(RCMessageModel *)model;
+ (CGSize)getTextSize:(RCMessageModel *)model maxWidth:(CGFloat)textMaxWidth;
+ (CGFloat)getMessageContentHeight:(RCMessageModel *)model maxBubbleWidth:(CGFloat)maxBubbleWidth;
+ (CGFloat)rc_threadParentTextHeightForModel:(RCMessageModel *)model
                              containerWidth:(CGFloat)containerWidth;
- (void)rc_applyThreadTextExpanded:(BOOL)expanded
                         showsMore:(BOOL)showsMore
                        moreButton:(UIButton *)moreButton;
- (void)didTapThreadMoreButton:(id)sender;
@end

@implementation RCTextMessageCell

#pragma mark - Life Cycle

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        [self initialize];
    }
    return self;
}

- (id)initWithCoder:(NSCoder *)aDecoder {
    self = [super initWithCoder:aDecoder];
    if (self) {
        [self initialize];
    }
    return self;
}

#pragma mark - Super Methods
+ (CGSize)sizeForMessageModel:(RCMessageModel *)model
      withCollectionViewWidth:(CGFloat)collectionViewWidth
         referenceExtraHeight:(CGFloat)extraHeight {
    CGFloat maxBubbleWidth = RCTextMessageContentMaxWidth(model, collectionViewWidth);
    BOOL showsQuoteCard = [RCReferencedContentView shouldShowQuoteCardForMessageModel:model];
    CGFloat __messagecontentview_height = [self getMessageContentHeight:model maxBubbleWidth:maxBubbleWidth];
    if (showsQuoteCard) {
        CGSize labelSize = [self getTextSize:model maxWidth:RCTextMessageQuoteMaxTextWidth(maxBubbleWidth)];
        CGFloat bubbleWidth = RCTextMessageQuoteBubbleWidth(model, labelSize, maxBubbleWidth);
        CGFloat quoteOffset = RCTextMessageQuoteContentOffset(model, bubbleWidth);
        __messagecontentview_height = quoteOffset + RCTextMessageQuoteBodyHeight(model, labelSize);
        // 文本消息使用 top layout，引用卡片高度已包含在上方计算中；
        // 但 referenceExtraHeight: 对所有消息统一追加了 quoteCardHeight + RCQuoteCardTopMargin，
        // 需扣除以避免重复计算导致气泡下方出现大面积空白
        CGFloat duplicatedCardHeight =
            [RCReferencedContentView quoteCardHeightForMessageModel:model
                                                           maxWidth:[RCMessageCellTool getMessageContentViewMaxWidth]];
        extraHeight -= (duplicatedCardHeight + RCQuoteCardTopMargin);
    }
    __messagecontentview_height += extraHeight;
    __messagecontentview_height += [self edit_editStatusBarHeightWithModel:model];
    return CGSizeMake(collectionViewWidth, __messagecontentview_height);
}

+ (CGFloat)rc_threadParentTextHeightForModel:(RCMessageModel *)model
                              containerWidth:(CGFloat)containerWidth {
    CGSize labelSize = [self getTextSize:model maxWidth:RCTextMessageTextMaxWidth(model, containerWidth)];
    return labelSize.height;
}

+ (BOOL)rc_threadParentTextNeedsCollapseForModel:(RCMessageModel *)model
                                  containerWidth:(CGFloat)containerWidth {
    return [self rc_threadTextNeedsCollapseForModel:model containerWidth:containerWidth];
}

+ (CGFloat)rc_threadParentCellHeightWithDefaultHeight:(CGFloat)defaultHeight
                                                model:(RCMessageModel *)model
                                       containerWidth:(CGFloat)containerWidth
                                             expanded:(BOOL)expanded
                                            showsMore:(BOOL)showsMore {
    return [self rc_threadTextCellHeightWithDefaultHeight:defaultHeight
                                                    model:model
                                           containerWidth:containerWidth
                                                 expanded:expanded
                                                showsMore:showsMore];
}

+ (NSInteger)rc_threadTextLineCountForModel:(RCMessageModel *)model
                             containerWidth:(CGFloat)containerWidth {
    return RCTextMessageLineCount(model, containerWidth);
}

+ (BOOL)rc_threadTextNeedsCollapseForModel:(RCMessageModel *)model
                             containerWidth:(CGFloat)containerWidth {
    return [self rc_threadTextLineCountForModel:model containerWidth:containerWidth] >
        THREAD_PARENT_COLLAPSED_LINE_LIMIT;
}

+ (CGFloat)rc_threadTextCellHeightWithDefaultHeight:(CGFloat)defaultHeight
                                               model:(RCMessageModel *)model
                                      containerWidth:(CGFloat)containerWidth
                                            expanded:(BOOL)expanded
                                           showsMore:(BOOL)showsMore {
    if (![model.content isKindOfClass:[RCTextMessage class]] || containerWidth <= 0) {
        return defaultHeight;
    }
    CGFloat fullTextHeight = [self rc_threadParentTextHeightForModel:model containerWidth:containerWidth];
    CGFloat visibleTextHeight = RCThreadVisibleTextHeight(fullTextHeight, RCTextMessageFontForModel(model), expanded);
    CGFloat buttonRowHeight = showsMore ? THREAD_PARENT_MORE_ROW_HEIGHT : 0;
    return MAX(defaultHeight + visibleTextHeight - fullTextHeight + buttonRowHeight, 44.0);
}

- (void)rc_configureThreadParentExpanded:(BOOL)expanded
                               showsMore:(BOOL)showsMore
                               moreButton:(UIButton *)moreButton {
    [self rc_applyThreadTextExpanded:expanded showsMore:showsMore moreButton:moreButton];
}

- (void)rc_configureThreadReplyExpanded:(BOOL)expanded
                              showsMore:(BOOL)showsMore
                           toggleExpand:(void (^)(void))toggleExpand {
    self.threadMoreAction = toggleExpand;
    [self.threadMoreButton setTitle:expanded ? RCLocalizedString(@"ThreadCollapse")
                                        : RCLocalizedString(@"ThreadMore")
                             forState:UIControlStateNormal];
    [self rc_applyThreadTextExpanded:expanded
                           showsMore:showsMore
                          moreButton:self.threadMoreButton];
}

- (void)rc_applyThreadTextExpanded:(BOOL)expanded
                         showsMore:(BOOL)showsMore
                        moreButton:(UIButton *)moreButton {
    if (![self.model.content isKindOfClass:[RCTextMessage class]]) {
        return;
    }
    [self layoutTextExpanded:expanded showsMore:showsMore];
    self.textLabel.numberOfLines = expanded ? 0 : THREAD_PARENT_COLLAPSED_LINE_LIMIT;
    self.textLabel.lineBreakMode = expanded ? NSLineBreakByWordWrapping : NSLineBreakByTruncatingTail;

    [moreButton removeFromSuperview];
    if (showsMore) {
        [self.messageContentView addSubview:moreButton];
        CGRect textFrame = self.textLabel.frame;
        CGFloat buttonWidth =
            MAX(88.0, ceil([moreButton.titleLabel sizeThatFits:CGSizeMake(CGFLOAT_MAX, 32.0)].width) + 12.0);
        BOOL isRTL = [RCKitUtility isRTL];
        CGFloat buttonX = isRTL ? CGRectGetMaxX(textFrame) - buttonWidth : CGRectGetMinX(textFrame);
        moreButton.contentHorizontalAlignment = isRTL ? UIControlContentHorizontalAlignmentRight
                                                      : UIControlContentHorizontalAlignmentLeft;
        moreButton.frame = CGRectMake(buttonX,
                                      CGRectGetMaxY(textFrame) + 8.0,
                                      buttonWidth,
                                      32.0);
    }
    [self setNeedsLayout];
}

- (void)didTapThreadMoreButton:(id)sender {
    if (self.threadMoreAction) {
        self.threadMoreAction();
    }
}

- (void)setDataModel:(RCMessageModel *)model {
    [super setDataModel:model];
    [self.threadMoreButton removeFromSuperview];
    self.threadMoreAction = nil;
    self.textLabel.font = RCTextMessageFontForModel(model);
    [self layoutTextExpanded:YES showsMore:NO];
}

- (void)messageContentViewFrameDidChange {
    [super messageContentViewFrameDidChange];
    [self updateQuoteDividerLayoutIfNeeded];
}

#pragma mark - RCAttributedLabelDelegate

- (void)attributedLabel:(RCAttributedLabel *)label didSelectLinkWithURL:(NSURL *)url {
    NSString *urlString = [url absoluteString];
    urlString = [RCKitUtility checkOrAppendHttpForUrl:urlString];
    if ([self.delegate respondsToSelector:@selector(didTapUrlInMessageCell:model:)]) {
        [self.delegate didTapUrlInMessageCell:urlString model:self.model];
        return;
    }
}

/**
 Tells the delegate that the user did select a link to an address.

 @param label The label whose link was selected.
 @param addressComponents The components of the address for the selected link.
 */
- (void)attributedLabel:(RCAttributedLabel *)label didSelectLinkWithAddress:(NSDictionary *)addressComponents {
}

/**
 Tells the delegate that the user did select a link to a phone number.

 @param label The label whose link was selected.
 @param phoneNumber The phone number for the selected link.
 */
- (void)attributedLabel:(RCAttributedLabel *)label didSelectLinkWithPhoneNumber:(NSString *)phoneNumber {
    NSString *number = [@"tel://" stringByAppendingString:phoneNumber];
    if ([self.delegate respondsToSelector:@selector(didTapPhoneNumberInMessageCell:model:)]) {
        [self.delegate didTapPhoneNumberInMessageCell:number model:self.model];
        return;
    }
}

- (void)attributedLabel:(RCAttributedLabel *)label didTapLabel:(NSString *)content {
    if ([self.delegate respondsToSelector:@selector(didTapMessageCell:)]) {
        [self.delegate didTapMessageCell:self.model];
    }
}

#pragma mark - 阅后即焚

- (void)setDestructViewLayout {
    [super setDestructViewLayout];
    UIEdgeInsets textInsets = RCTextMessageInsetsForModel(self.model);
    if (self.model.content.destructDuration > 0) {
        if ([RCKitUtility isRTL]) {
            self.destructTextImage.frame = CGRectMake(DESTRUCT_TEXT_ICON_WIDTH , (CGRectGetHeight(self.messageContentView.frame) - DESTRUCT_TEXT_ICON_HEIGHT) / 2, DESTRUCT_TEXT_ICON_WIDTH, DESTRUCT_TEXT_ICON_HEIGHT);
        } else {
            self.destructTextImage.frame = CGRectMake(self.messageContentView.frame.size.width-DESTRUCT_TEXT_ICON_WIDTH-textInsets.right,(CGRectGetHeight(self.messageContentView.frame) - DESTRUCT_TEXT_ICON_HEIGHT)/ 2, DESTRUCT_TEXT_ICON_WIDTH, DESTRUCT_TEXT_ICON_HEIGHT);
        }
    }
}

#pragma mark - Target Action
- (void)didAccepted:(id)sender {
    [self evaluate:YES];
}

- (void)didRejected:(id)sender {
    [self evaluate:NO];
}

#pragma mark - Private Methods
- (void)initialize {
    [self showBubbleBackgroundView:YES];

    [self.messageContentView addSubview:self.textLabel];
    [self.messageContentView addSubview:self.quoteDividerView];
    [self.messageContentView addSubview:self.destructTextImage];
}


- (void)layoutTextExpanded:(BOOL)expanded showsMore:(BOOL)showsMore {
    self.textLabel.rc_threadParagraphStyle = RCTextMessageThreadParagraphStyle(self.model);
    self.textLabel.numberOfLines = 0;
    self.textLabel.lineBreakMode = NSLineBreakByWordWrapping;
    BOOL showsQuoteCard = [RCReferencedContentView shouldShowQuoteCardForMessageModel:self.model];
    CGFloat containerWidth = CGRectGetWidth(self.bounds);
    CGFloat maxWidth = RCTextMessageContentMaxWidth(self.model, containerWidth);
    UIEdgeInsets textInsets = RCTextMessageInsetsForModel(self.model);
    CGSize labelSize = showsQuoteCard ?
        [RCTextMessageCell getTextSize:self.model maxWidth:RCTextMessageQuoteMaxTextWidth(maxWidth)] :
        [RCTextMessageCell getTextSize:self.model maxWidth:MAX(maxWidth - textInsets.left - textInsets.right, 0)];
    CGFloat bubbleHeight = [RCTextMessageCell getMessageContentHeight:self.model maxBubbleWidth:maxWidth];
    CGFloat quoteBubbleWidth = showsQuoteCard ? RCTextMessageQuoteBubbleWidth(self.model, labelSize, maxWidth) : 0;
    CGFloat quoteOffset = showsQuoteCard ? RCTextMessageQuoteContentOffset(self.model, quoteBubbleWidth) : 0;
    CGFloat contentHeight = bubbleHeight + quoteOffset;
    CGFloat textOriginY = quoteOffset + (bubbleHeight - labelSize.height) / 2;
    CGFloat bubbleWidth = labelSize.width + textInsets.left + textInsets.right;
    if (bubbleWidth >= maxWidth) {
        bubbleWidth = maxWidth;
    }
    if (showsQuoteCard) {
        bubbleWidth = quoteBubbleWidth;
        contentHeight = quoteOffset + RCTextMessageQuoteBodyHeight(self.model, labelSize);
        textOriginY = quoteOffset + RCTextMessageQuoteBodyTopSpacing();
    }
    
    [self setCSEvaUILayout:bubbleWidth bubbleHeight:contentHeight];

    CGFloat visibleTextHeight = RCThreadVisibleTextHeight(labelSize.height, self.textLabel.font, expanded);
    contentHeight += visibleTextHeight - labelSize.height + (showsMore ? THREAD_PARENT_MORE_ROW_HEIGHT : 0);
    labelSize.height = visibleTextHeight;
    self.messageContentView.contentSize = CGSizeMake(bubbleWidth, contentHeight);
    self.quoteDividerView.hidden = !showsQuoteCard;
    if (showsQuoteCard) {
        CGFloat dividerWidth = MAX(bubbleWidth - QUOTE_TEXT_HORIZONTAL_PADDING, 0);
        self.quoteDividerView.frame = CGRectMake(QUOTE_DIVIDER_HORIZONTAL_INSET,
                                                 quoteOffset + QUOTE_DIVIDER_TOP_SPACING,
                                                 dividerWidth,
                                                 QUOTE_DIVIDER_HEIGHT);
        [self.messageContentView bringSubviewToFront:self.quoteDividerView];
    } else {
        self.quoteDividerView.frame = CGRectZero;
    }
    [self updateQuoteDividerLayoutIfNeeded];
    RCTextMessage *textMessage = (RCTextMessage *)self.model.content;
    self.destructTextImage.hidden = YES;
    NSNumber *numDuration = [[RCCoreClient sharedCoreClient] getDestructMessageRemainDuration:self.model.messageUId];
    if (textMessage.destructDuration > 0 && self.model.messageDirection == MessageDirection_RECEIVE &&
        !numDuration) {
        self.destructTextImage.hidden = NO;
    }
    
    if (self.model.messageDirection == MessageDirection_RECEIVE) {
        UIColor *textColor = [RCThreadMessageManager usesThreadStyleForMessageModel:self.model]
            ? RCDynamicColor(@"thread_detail_text_color", @"0x020814", @"0xFFFFFFCC")
            : RCDynamicColor(@"text_primary_color", @"0x262626", @"0xffffffcc");
        [self.textLabel setTextColor:textColor];
        if ([RCKitUtility isRTL] && !self.destructTextImage.hidden) {
            CGFloat textOriginX = DESTRUCT_TEXT_ICON_WIDTH / 2 + DESTRUCT_TEXT_ICON_WIDTH + textInsets.left;
            CGFloat textWidth = showsQuoteCard ? MAX(bubbleWidth - textOriginX - QUOTE_BODY_TRAILING_PADDING, 0) : labelSize.width;
            self.textLabel.frame =  CGRectMake(textOriginX, textOriginY, textWidth, labelSize.height);
        } else {
            CGFloat textWidth = showsQuoteCard ? RCTextMessageQuoteTextWidth(bubbleWidth) : labelSize.width;
            self.textLabel.frame =  CGRectMake(textInsets.left, textOriginY, textWidth, labelSize.height);
        }
    } else {
        UIColor *textColor = [RCThreadMessageManager usesThreadStyleForMessageModel:self.model]
            ? RCDynamicColor(@"thread_detail_text_color", @"0x020814", @"0xFFFFFFCC")
            : RCDynamicColor(@"text_primary_color", @"0x262626", @"0x040A0F");
        [self.textLabel setTextColor:textColor];
        CGFloat textWidth = showsQuoteCard ? RCTextMessageQuoteTextWidth(bubbleWidth) : labelSize.width;
        self.textLabel.frame =  CGRectMake(textInsets.left, textOriginY, textWidth, labelSize.height);
    }
    
    if (textMessage.destructDuration > 0 && self.model.messageDirection == MessageDirection_RECEIVE && !numDuration) {
        // 统一调用 edit_setTextWithEditedState 设置文本，防止 cell 重用出现问题
        [self.textLabel edit_setTextWithEditedState:RCLocalizedString(@"ClickToView") isEdited:NO];
    } else if (textMessage){
        [self.textLabel edit_setTextWithEditedState:textMessage.content isEdited:self.model.hasChanged];
    } else {
        DebugLog(@"[RongIMKit]: RCMessageModel.content is NOT RCTextMessage object");
    }
}

- (void)updateQuoteDividerLayoutIfNeeded {
    if (![RCReferencedContentView shouldShowQuoteCardForMessageModel:self.model]) {
        return;
    }
    if (self.quoteDividerView.hidden || CGRectGetWidth(self.quoteDividerView.frame) <= 0) {
        return;
    }
    CGFloat bubbleWidth = CGRectGetWidth(self.messageContentView.bounds);
    if (bubbleWidth <= 0) {
        return;
    }
    CGRect frame = self.quoteDividerView.frame;
    frame.size.width = MAX(bubbleWidth - QUOTE_TEXT_HORIZONTAL_PADDING, 0);
    self.quoteDividerView.frame = frame;
}

- (BOOL)usesTopQuoteCardLayout {
    return YES;
}

- (NSDictionary *)attributeDictionary {
    return [RCMessageCellTool getTextLinkOrPhoneNumberAttributeDictionary:self.model.messageDirection];
}

- (void)setCSEvaUILayout:(CGFloat)bubbleWidth bubbleHeight:(CGFloat)bubbleHeight{
    if ([self.model isKindOfClass:[RCCustomerServiceMessageModel class]] &&
        [((RCCustomerServiceMessageModel *)self.model)isNeedEvaluateArea]) {

        RCCustomerServiceMessageModel *csModel = (RCCustomerServiceMessageModel *)self.model;

        if (bubbleWidth < 150) { //太短了，评价显示不下，加长吧
            bubbleWidth = 150;
        }

        if (self.separateLine) {
            [self.acceptBtn removeFromSuperview];
            [self.rejectBtn removeFromSuperview];
            [self.separateLine removeFromSuperview];
            [self.tipLablel removeFromSuperview];
        }
        self.separateLine =
            [[UIView alloc] initWithFrame:CGRectMake(15, bubbleHeight - 23, bubbleWidth - 15 - 5, 0.5)];
        [self.separateLine setBackgroundColor:RCDynamicColor(@"line_background_color", @"0xD3D3D3", @"0xD3D3D3")];

        if (csModel.alreadyEvaluated) {
            self.tipLablel =
                [[UILabel alloc] initWithFrame:CGRectMake(bubbleWidth - 80 - 7, bubbleHeight - 18, 80, 15)];
            self.tipLablel.text = @"感谢您的评价";
            self.tipLablel.textColor = RCDynamicColor(@"line_background_color", @"0xD3D3D3", @"0xD3D3D3");
            self.tipLablel.font = [[RCKitConfig defaultConfig].font fontOfGuideLevel];
            self.acceptBtn =
                [[RCBaseButton alloc] initWithFrame:CGRectMake(bubbleWidth - 95 - 7 - 3, bubbleHeight - 18, 15, 15)];
            [self.acceptBtn setImage:RCDynamicImage(@"conversation_msg_cell_eva_complete_img",@"cs_eva_complete")
                            forState:UIControlStateNormal];
            [self.acceptBtn setImage:RCDynamicImage(@"conversation_msg_cell_eva_complete_hover_img",@"cs_eva_complete_hover")
                            forState:UIControlStateHighlighted];

            [self.messageContentView addSubview:self.acceptBtn];
        } else {
            self.tipLablel =
                [[UILabel alloc] initWithFrame:CGRectMake(bubbleWidth - 118 - 10, bubbleHeight - 18, 80, 15)];
            self.tipLablel.text = @"您对我的回答";
            self.tipLablel.textColor = RCDynamicColor(@"line_background_color", @"0xD3D3D3", @"0xD3D3D3");
            self.tipLablel.font = [[RCKitConfig defaultConfig].font fontOfGuideLevel];

            self.acceptBtn =
                [[RCBaseButton alloc] initWithFrame:CGRectMake(bubbleWidth - 30 - 7 - 6, bubbleHeight - 18, 15, 15)];
            self.rejectBtn =
                [[RCBaseButton alloc] initWithFrame:CGRectMake(bubbleWidth - 15 - 7, bubbleHeight - 18, 15, 15)];
            [self.acceptBtn setImage:RCDynamicImage(@"conversation_msg_cell_cs_yes_img",@"cs_yes")
                            forState:UIControlStateNormal];
            [self.acceptBtn setImage:RCDynamicImage(@"conversation_msg_cell_cs_yes_hover_img",@"cs_yes_hover") forState:UIControlStateHighlighted];

            [self.self.rejectBtn setImage:RCDynamicImage(@"conversation_msg_cell_cs_no_img",@"cs_no") forState:UIControlStateNormal];
            [self.messageContentView addSubview:self.acceptBtn];
            [self.messageContentView addSubview:self.rejectBtn];

            [self.acceptBtn addTarget:self action:@selector(didAccepted:) forControlEvents:UIControlEventTouchDown];
            [self.rejectBtn addTarget:self action:@selector(didRejected:) forControlEvents:UIControlEventTouchDown];
        }

        [self.messageContentView addSubview:self.tipLablel];
        [self.messageContentView addSubview:self.separateLine];

    } else {
        [self.acceptBtn removeFromSuperview];
        [self.rejectBtn removeFromSuperview];
        [self.separateLine removeFromSuperview];
        [self.tipLablel removeFromSuperview];
        self.acceptBtn = nil;
        self.rejectBtn = nil;
        self.separateLine = nil;
        self.tipLablel = nil;
    }
}

- (void)evaluate:(BOOL)isresolved {
    if ([self.delegate respondsToSelector:@selector(didTapCustomerService:RobotResoluved:)]) {
        [self.delegate didTapCustomerService:self.model RobotResoluved:isresolved];
    }
}

+ (CGFloat)getMessageContentHeight:(RCMessageModel *)model{
    return [self getMessageContentHeight:model maxBubbleWidth:[RCMessageCellTool getMessageContentViewMaxWidth]];
}

+ (CGFloat)getMessageContentHeight:(RCMessageModel *)model maxBubbleWidth:(CGFloat)maxBubbleWidth {
    UIEdgeInsets textInsets = RCTextMessageInsetsForModel(model);
    CGFloat textMaxWidth = MAX(maxBubbleWidth - textInsets.left - textInsets.right, 0);
    CGSize textMessageSize = [self getTextSize:model maxWidth:textMaxWidth];
    //背景图的最小高度
    CGFloat messagecontentview_height = textMessageSize.height + textInsets.top + textInsets.bottom;

    if ([model isKindOfClass:[RCCustomerServiceMessageModel class]] &&
        [((RCCustomerServiceMessageModel *)model)isNeedEvaluateArea]) { //机器人评价高度
        messagecontentview_height += 25;
    }
    if (messagecontentview_height < RCKitConfigCenter.ui.globalMessagePortraitSize.height) {
        messagecontentview_height = RCKitConfigCenter.ui.globalMessagePortraitSize.height;
    }
    return messagecontentview_height;
}

+ (CGSize)getTextSize:(RCMessageModel *)model{
    UIEdgeInsets textInsets = RCTextMessageInsetsForModel(model);
    CGFloat textMaxWidth = [RCMessageCellTool getMessageContentViewMaxWidth] - textInsets.left - textInsets.right;
    return [self getTextSize:model maxWidth:textMaxWidth];
}

+ (CGSize)getQuoteTextSize:(RCMessageModel *)model {
    return [self getTextSize:model maxWidth:RCTextMessageQuoteMaxTextWidth([RCMessageCellTool getMessageContentViewMaxWidth])];
}

+ (CGSize)getTextSize:(RCMessageModel *)model maxWidth:(CGFloat)textMaxWidth{
    RCTextMessage *textMessage = (RCTextMessage *)model.content;
    NSNumber *numDuration = [[RCCoreClient sharedCoreClient] getDestructMessageRemainDuration:model.messageUId];
    CGSize textMessageSize;
    if (textMessage.destructDuration > 0 && model.messageDirection == MessageDirection_RECEIVE &&
        !numDuration) {
        textMessageSize =
            [RCKitUtility getTextDrawingSize:RCLocalizedString(@"ClickToView")
                                        font:[[RCKitConfig defaultConfig].font fontOfSecondLevel]
                             constrainedSize:CGSizeMake(textMaxWidth, 80000)];
        textMessageSize.width += 20;
    } else {
        UIFont *font = RCTextMessageFontForModel(model);
        NSParagraphStyle *paragraphStyle = RCTextMessageThreadParagraphStyle(model);
        if (paragraphStyle) {
            NSString *displayText = RCTextMessageDisplayText(model);
            NSDictionary *attributes = @{
                NSFontAttributeName : font,
                NSParagraphStyleAttributeName : paragraphStyle,
            };
            CGRect textRect = [displayText boundingRectWithSize:CGSizeMake(textMaxWidth, 80000)
                                                        options:NSStringDrawingUsesLineFragmentOrigin |
                                                                NSStringDrawingUsesFontLeading
                                                     attributes:attributes
                                                        context:nil];
            textMessageSize = CGSizeMake(ceilf(CGRectGetWidth(textRect)), ceilf(CGRectGetHeight(textRect)));
        } else {
            textMessageSize = [RCMessageEditUtil sizeForText:textMessage.content
                                                    isEdited:model.hasChanged
                                                        font:font
                                             constrainedSize:CGSizeMake(textMaxWidth, 80000)];
        }
    }
    if (textMessageSize.width > textMaxWidth) {
        textMessageSize.width = textMaxWidth;
    }
    textMessageSize = CGSizeMake(ceilf(textMessageSize.width), ceilf(textMessageSize.height));
    return textMessageSize;
}

#pragma mark - Getter & Setter
- (RCAttributedLabel *)textLabel{
    if (!_textLabel) {
        _textLabel = [[RCAttributedLabel alloc] initWithFrame:CGRectZero];
        [_textLabel setFont:[[RCKitConfig defaultConfig].font fontOfSecondLevel]];
        _textLabel.numberOfLines = 0;
        [_textLabel setLineBreakMode:NSLineBreakByWordWrapping];
        if([RCKitUtility isRTL]){
            _textLabel.textAlignment = NSTextAlignmentRight;
        }else{
            _textLabel.textAlignment = NSTextAlignmentLeft;
        }
        _textLabel.delegate = self;
        _textLabel.userInteractionEnabled = YES;
        _textLabel.attributeDictionary = [self attributeDictionary];
        _textLabel.highlightedAttributeDictionary = [self attributeDictionary];
    }
    return _textLabel;
}

- (UIButton *)threadMoreButton {
    if (!_threadMoreButton) {
        _threadMoreButton = [RCThreadTextMoreButton buttonWithType:UIButtonTypeCustom];
        _threadMoreButton.titleLabel.font = [[RCKitConfig defaultConfig].font fontOfThirdLevel];
        [_threadMoreButton setTitleColor:RCDynamicColor(@"primary_color", @"0x0047FF", @"0x4177FF")
                                forState:UIControlStateNormal];
        [_threadMoreButton addTarget:self
                              action:@selector(didTapThreadMoreButton:)
                    forControlEvents:UIControlEventTouchUpInside];
    }
    return _threadMoreButton;
}

- (RCBaseImageView *)destructTextImage{
    if (!_destructTextImage) {
        _destructTextImage = [[RCBaseImageView alloc] initWithFrame:CGRectMake(0, 0, 13, 28)];
        [_destructTextImage setImage:RCDynamicImage(@"conversation_msg_status_text_destruct_img", @"text_burn_img")];
        _destructTextImage.contentMode = UIViewContentModeScaleAspectFit;
        _destructTextImage.hidden = YES;
    }
    return _destructTextImage;
}

- (UIView *)quoteDividerView {
    if (!_quoteDividerView) {
        _quoteDividerView = [UIView new];
        _quoteDividerView.backgroundColor = RCDynamicColor(@"line_background_color", @"0xE2E4E5", @"0xE2E4E5");
        _quoteDividerView.hidden = YES;
    }
    return _quoteDividerView;
}
@end
