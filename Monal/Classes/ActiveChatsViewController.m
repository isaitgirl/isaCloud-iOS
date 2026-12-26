//
//  ActiveChatsViewController.m
//  Monal
//
//  Created by Anurodh Pokharel on 6/14/13.
//
//

#include "metamacros.h"

#import "ActiveChatsViewController.h"
#import <monalxmpp/DataLayer.h>
#import <monalxmpp/xmpp.h>
#import "MLNotificationManager.h"
#import <monalxmpp/MLXMPPManager.h>
#import "MLContactCell.h"
#import "MetricsCollector.h"
#import "MonalAppDelegate.h"
#import <monalxmpp/MLImageManager.h>
#import "MLXEPSlashMeHandler.h"
#import <monalxmpp/MLNotificationQueue.h>
#import "MLSettingsAboutViewController.h"
#import <monalxmpp/MLVoIPProcessor.h>
#import <monalxmpp/MLCall.h>      //for MLCallType
#import <Monal-Swift.h>
#import <monalxmpp/monalxmpp-Swift.h>
#import "chatViewController.h"
#import "GeneratedAssetSymbols.h"

//isaCloud: same switch as in MonalAppDelegate.m (ISACLOUD_SYNC_INDICATOR_ONLY_WHEN_CONNECTING there; keep both equal, HOW TO REVERT: set to 0)
#define ISACLOUD_SYNC_INDICATOR_ONLY_WHEN_CONNECTING 1

#define prependToViewQueue(firstArg, ...)                           metamacro_if_eq(0, metamacro_argcount(__VA_ARGS__))([self prependToViewQueue:firstArg withId:MLViewIDUnspecified andFile:(char*)__FILE__ andLine:__LINE__ andFunc:(char*)__func__])(_prependToViewQueue(firstArg, __VA_ARGS__))
#define _prependToViewQueue(ownId, block)                           [self prependToViewQueue:block withId:ownId andFile:(char*)__FILE__ andLine:__LINE__ andFunc:(char*)__func__]
#define appendToViewQueue(firstArg, ...)                            metamacro_if_eq(0, metamacro_argcount(__VA_ARGS__))([self appendToViewQueue:firstArg withId:MLViewIDUnspecified andFile:(char*)__FILE__ andLine:__LINE__ andFunc:(char*)__func__])(_appendToViewQueue(firstArg, __VA_ARGS__))
#define _appendToViewQueue(ownId, block)                            [self appendToViewQueue:block withId:ownId andFile:(char*)__FILE__ andLine:__LINE__ andFunc:(char*)__func__]
#define appendingReplaceOnViewQueue(firstArg, secondArg, ...)       metamacro_if_eq(0, metamacro_argcount(__VA_ARGS__))([self replaceIdOnViewQueue:firstArg withBlock:secondArg havingId:MLViewIDUnspecified andAppendOnUnknown:YES withFile:(char*)__FILE__ andLine:__LINE__ andFunc:(char*)__func__])(_appendingReplaceOnViewQueue(firstArg, secondArg, __VA_ARGS__))
#define prependingReplaceOnViewQueue(firstArg, secondArg, ...)      metamacro_if_eq(0, metamacro_argcount(__VA_ARGS__))([self replaceIdOnViewQueue:firstArg withBlock:secondArg havingId:MLViewIDUnspecified andAppendOnUnknown:NO withFile:(char*)__FILE__ andLine:__LINE__ andFunc:(char*)__func__])(_prependingReplaceOnViewQueue(firstArg, secondArg, __VA_ARGS__))
#define _appendingReplaceOnViewQueue(replaceId, ownId, block)       [self replaceIdOnViewQueue:replaceId withBlock:block havingId:ownId andAppendOnUnknown:YES withFile:(char*)__FILE__ andLine:__LINE__ andFunc:(char*)__func__]
#define _prependingReplaceOnViewQueue(replaceId, ownId, block)      [self replaceIdOnViewQueue:replaceId withBlock:block havingId:ownId andAppendOnUnknown:NO withFile:(char*)__FILE__ andLine:__LINE__ andFunc:(char*)__func__]
typedef void (^view_queue_block_t)(PMKResolver _Nonnull);

@import QuartzCore.CATransaction;

@interface DZNEmptyDataSetView
@property (atomic, strong) UIView* contentView;
@property (atomic, strong) UIImageView* imageView;
@property (atomic, strong) UILabel* titleLabel;
@property (atomic, strong) UILabel* detailLabel;
@end

@interface UIScrollView () <UIGestureRecognizerDelegate>
@property (nonatomic, readonly) DZNEmptyDataSetView* emptyDataSetView;
@end

/*
//prevent display of _UIAlternateApplicationIconsAlertContentViewController
@interface UISplitViewController (nopresent)
-(void) swizzled_presentViewController:(UIViewController*) viewControllerToPresent animated:(BOOL) flag completion:(void (^)(void))completion;
@end
@implementation UISplitViewController (nopresent)
-(void) swizzled_presentViewController:(UIViewController*) viewControllerToPresent animated:(BOOL) flag completion:(void (^)(void))completion
{
    //ignore errors when trying to access key contentViewController if it is not existing
    @try {
        UIViewController* contentVC = [viewControllerToPresent valueForKey:@"contentViewController"];
        if(contentVC)
        {
            NSString* className = NSStringFromClass([contentVC class]);
            if([className isEqualToString:@"_UIAlternateApplicationIconsAlertContentViewController"])
            {
                DDLogWarn(@"Ignoring _UIAlternateApplicationIconsAlertContentViewController...");
                if(completion)
                    completion();
                return;     //ignore this alert view (don't show it)
            }
        }
    } @catch(id ignoredException) {
        DDLogDebug(@"Ignoring exception while trying to prevent _UIAlternateApplicationIconsAlertContentViewController: %@", ignoredException);
    }
    
    //call original method we swizzled
    [self swizzled_presentViewController:viewControllerToPresent animated:flag completion:completion];
}
//see https://stackoverflow.com/a/13326633 and https://fek.io/blog/method-swizzling-in-obj-c-and-swift/
+(void) load
{
    if(self == UISplitViewController.self)
    {
        static dispatch_once_t onceToken;
        dispatch_once(&onceToken, ^{
            swizzle([self class], @selector(presentViewController:animated:completion:), @selector(swizzled_presentViewController:animated:completion:));
        });
    }
}
@end
*/


#pragma mark - isaCloud: filtros da lista de conversas

//isaCloud: the chips under the search bar. Multi-select and kept in the defaults: "Unread" is independent and the three types are a
//set where "no type selected" means every type (the filters alone never leave the screen empty without an explanation).
@interface ChatListFilterBar : UIView
@property (nonatomic, copy) void (^onChange)(void);
-(instancetype) initWithUnread:(BOOL) unread types:(NSSet<NSString*>*) types;
-(BOOL) unreadSelected;
-(NSSet<NSString*>*) selectedTypes;
@end

@implementation ChatListFilterBar
{
    UIButton* _unread;
    NSMutableDictionary<NSString*, UIButton*>* _types;
}

-(void) refreshLook:(UIButton*) button
{
    //isaCloud: gray instead of pink: filled means selected, outline only means not selected (the same in light and dark mode).
    //A UIButton draws its background through its configuration (the plain backgroundColor is covered by the tint), so the look
    //is set on the configuration.
    UIColor* gray = [UIColor systemGrayColor];
    UIButtonConfiguration* config = button.configuration ?: [UIButtonConfiguration plainButtonConfiguration];
    config.baseForegroundColor = button.isSelected ? [UIColor whiteColor] : gray;
    config.background.backgroundColor = button.isSelected ? gray : [UIColor clearColor];
    config.background.cornerRadius = 12;
    config.contentInsets = NSDirectionalEdgeInsetsMake(2, 7, 2, 7);
    button.configuration = config;
    button.layer.borderWidth = 1;
    button.layer.cornerRadius = 12;
    button.layer.borderColor = gray.CGColor;
    [button setAccessibilityTraits:button.isSelected ? (UIAccessibilityTraitButton | UIAccessibilityTraitSelected) : UIAccessibilityTraitButton];
}

-(instancetype) initWithUnread:(BOOL) unread types:(NSSet<NSString*>*) types
{
    self = [super initWithFrame:CGRectZero];
    if(self == nil)
        return nil;
    _types = [NSMutableDictionary new];
    UIScrollView* scrollView = [UIScrollView new];
    scrollView.showsHorizontalScrollIndicator = NO;
    scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    //the content view is at least as wide as the screen (so a short row is centered) and grows with the chips (so a long one scrolls)
    UIView* contentView = [UIView new];
    contentView.translatesAutoresizingMaskIntoConstraints = NO;
    UIStackView* stack = [UIStackView new];
    stack.axis = UILayoutConstraintAxisHorizontal;
    stack.spacing = 6;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:scrollView];
    [scrollView addSubview:contentView];
    [contentView addSubview:stack];

    _unread = [self makeButton:NSLocalizedString(@"Unread", @"filter of the chat list: only chats with unread messages")];
    [_unread setSelected:unread];
    [self refreshLook:_unread];
    [stack addArrangedSubview:_unread];
    NSArray* ordered = @[@"contact", @"group", @"channel"];
    NSArray* titles = @[NSLocalizedString(@"Filter: contacts", @""), NSLocalizedString(@"Filter: groups", @""), NSLocalizedString(@"Filter: channels", @"")];
    for(NSUInteger i = 0; i < ordered.count; i++)
    {
        UIButton* button = [self makeButton:titles[i]];
        [button setSelected:[types containsObject:ordered[i]]];
        [self refreshLook:button];
        _types[ordered[i]] = button;
        [stack addArrangedSubview:button];
    }

    [NSLayoutConstraint activateConstraints:@[
        [scrollView.topAnchor constraintEqualToAnchor:self.topAnchor],
        [scrollView.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        [scrollView.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [scrollView.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [contentView.topAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.topAnchor],
        [contentView.bottomAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.bottomAnchor],
        [contentView.leadingAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.leadingAnchor],
        [contentView.trailingAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.trailingAnchor],
        [contentView.heightAnchor constraintEqualToAnchor:scrollView.frameLayoutGuide.heightAnchor],
        [contentView.widthAnchor constraintGreaterThanOrEqualToAnchor:scrollView.frameLayoutGuide.widthAnchor],
        [stack.centerXAnchor constraintEqualToAnchor:contentView.centerXAnchor],
        [stack.centerYAnchor constraintEqualToAnchor:contentView.centerYAnchor],
        [stack.leadingAnchor constraintGreaterThanOrEqualToAnchor:contentView.leadingAnchor constant:16],
        [stack.trailingAnchor constraintLessThanOrEqualToAnchor:contentView.trailingAnchor constant:-16],
    ]];
    return self;
}

-(UIButton*) makeButton:(NSString*) title
{
    UIButton* button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:title forState:UIControlStateNormal];
    UIButtonConfiguration* config = [UIButtonConfiguration plainButtonConfiguration];
    //isaCloud: 11 pt with a little negative kerning: the system font has no real condensed variant on iOS, so the horizontal
    //spacing is tightened by hand (the pills get shorter without shrinking the glyphs as much as a smaller size would)
    config.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:@{
        NSFontAttributeName: [UIFont systemFontOfSize:7 weight:UIFontWeightMedium],
        NSKernAttributeName: @(-0.2),
    }];
    button.configuration = config;
    button.titleLabel.font = [UIFont systemFontOfSize:7 weight:UIFontWeightMedium];
    [button addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventTouchUpInside];
    [button.heightAnchor constraintEqualToConstant:24].active = YES;
    return button;
}

-(void) toggle:(UIButton*) button
{
    [button setSelected:!button.isSelected];
    [self refreshLook:button];
    if(self.onChange != nil)
        self.onChange();
}

-(BOOL) unreadSelected
{
    return _unread.isSelected;
}

-(NSSet<NSString*>*) selectedTypes
{
    NSMutableSet* selected = [NSMutableSet new];
    for(NSString* key in _types)
        if(_types[key].isSelected)
            [selected addObject:key];
    return selected;
}

@end

//isaCloud: the "isaCloud news" item on top of the chats list (the table header). It looks like a chat row: the app icon, the title
//with the "New" badge, the date, the preview and an archive button on the row. Its height is set by the list (72 pt, or 86 pt).
@interface ChatListNewsView : UIView <UIGestureRecognizerDelegate>
@property (nonatomic, copy) void (^onOpen)(void);
@property (nonatomic, copy) void (^onArchive)(void);
-(void) updateWithUnread:(BOOL) unread preview:(NSString*) preview date:(NSString* _Nullable) date;
@end

@implementation ChatListNewsView
{
    UIImageView* _icon;
    UILabel* _title;
    UILabel* _newBadge;
    UILabel* _date;
    UILabel* _preview;
    UIButton* _archive;
    UIView* _separator;
    UIView* _stripe;
}

-(instancetype) initWithFrame:(CGRect) frame
{
    self = [super initWithFrame:frame];
    if(self)
    {
        self.backgroundColor = [UIColor clearColor];

        //isaCloud: the strip on the left edge, the same gray as the one of a 1:1 chat row (the color follows light/dark mode)
        _stripe = [UIView new];
        _stripe.backgroundColor = [UIColor colorNamed:@"isaCloudStripeChat"];
        [self addSubview:_stripe];

        _icon = [UIImageView new];
        //the 3D balloon of isaCloud (isaCloud/branding/logo-isacloud-im-balao-3d-1024.png), without the background of the app icon
        _icon.image = [UIImage imageNamed:@"IsaCloudNewsIcon"];
        _icon.contentMode = UIViewContentModeScaleAspectFit;
        [self addSubview:_icon];

        _title = [UILabel new];
        _title.text = NSLocalizedString(@"isaCloud news", @"");
        _title.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
        _title.textColor = [UIColor labelColor];
        [self addSubview:_title];

        //the "New" badge: pink, white text, like the unread marks of the app
        _newBadge = [UILabel new];
        _newBadge.text = NSLocalizedString(@"New", @"");
        _newBadge.font = [UIFont boldSystemFontOfSize:11];
        _newBadge.textColor = [UIColor whiteColor];
        _newBadge.backgroundColor = [UIColor colorNamed:@"isaCloudPink"];
        _newBadge.textAlignment = NSTextAlignmentCenter;
        _newBadge.layer.cornerRadius = 8;
        _newBadge.clipsToBounds = YES;
        [self addSubview:_newBadge];

        //the date of the newest release, right aligned like the time of a chat row
        _date = [UILabel new];
        _date.font = [UIFont systemFontOfSize:13 weight:UIFontWeightLight];
        _date.textColor = [UIColor colorWithDynamicProvider:^UIColor*(UITraitCollection* traits) {
            return [UIColor colorWithWhite:traits.userInterfaceStyle == UIUserInterfaceStyleDark ? 0.6 : 0.33 alpha:1.0];
        }];
        _date.textAlignment = NSTextAlignmentRight;
        [self addSubview:_date];

        _preview = [UILabel new];
        _preview.font = [UIFont systemFontOfSize:16];
        //the same light gray as the last message preview of a chat row
        _preview.textColor = [UIColor lightGrayColor];
        _preview.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_preview];

        _archive = [UIButton buttonWithType:UIButtonTypeCustom];
        [_archive setImage:[UIImage systemImageNamed:@"archivebox" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightRegular]] forState:UIControlStateNormal];
        _archive.tintColor = [UIColor colorNamed:@"isaCloudPink"];
        _archive.accessibilityLabel = NSLocalizedString(@"Archive news", @"");
        [_archive addTarget:self action:@selector(archiveTapped) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_archive];

        _separator = [UIView new];
        _separator.backgroundColor = [UIColor separatorColor];
        [self addSubview:_separator];

        //a tap on the row (not on the archive button) opens the news; the highlight is brief, as on a chat row
        UITapGestureRecognizer* tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(rowTapped)];
        tap.delegate = self;
        [self addGestureRecognizer:tap];
    }
    return self;
}

//isaCloud: the badge only while there are unread news, the date only when there is one
-(void) updateWithUnread:(BOOL) unread preview:(NSString*) preview date:(NSString* _Nullable) date
{
    _newBadge.hidden = !unread;
    _preview.text = preview;
    _date.text = date;
    _date.hidden = date == nil;
    [self setNeedsLayout];
}

-(void) layoutSubviews
{
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    CGFloat height = self.bounds.size.height;
    //where the name of a chat row starts (the avatar is 48 pt at x 12, after the 4 pt strip)
    CGFloat textX = 75;
    CGFloat rightMargin = 16;
    //the two text lines (title, preview) are centered in the row
    CGFloat titleTop = (height - 41) / 2;
    CGFloat previewTop = titleTop + 22;

    _stripe.frame = CGRectMake(0, 0, 4, height);
    _icon.frame = CGRectMake(12, (height - 48) / 2, 48, 48);
    _separator.frame = CGRectMake(textX, height - 1.0 / self.traitCollection.displayScale, width - textX, 1.0 / self.traitCollection.displayScale);

    CGFloat dateLeft = width - rightMargin;
    if(!_date.hidden)
    {
        CGSize dateSize = [_date sizeThatFits:CGSizeMake(width, 20)];
        dateLeft = width - rightMargin - dateSize.width;
        _date.frame = CGRectMake(dateLeft, titleTop + 2, dateSize.width, 16);
    }

    //the title keeps clear of the date and the badge
    CGFloat badgeWidth = 0;
    if(!_newBadge.hidden)
        badgeWidth = [_newBadge sizeThatFits:CGSizeMake(width, 16)].width + 10 + 6;
    CGSize titleSize = [_title sizeThatFits:CGSizeMake(width, 20)];
    CGFloat titleWidth = MIN(titleSize.width, MAX(0, dateLeft - 8 - textX - badgeWidth));
    _title.frame = CGRectMake(textX, titleTop, titleWidth, 20);
    if(!_newBadge.hidden)
    {
        CGFloat badgeW = [_newBadge sizeThatFits:CGSizeMake(width, 16)].width + 10;
        _newBadge.frame = CGRectMake(textX + titleWidth + 6, titleTop + 2, badgeW, 16);
    }

    //the archive button sits on the preview line, at the right
    _archive.frame = CGRectMake(width - 8 - 32, previewTop + 9.5 - 16, 32, 32);
    _preview.frame = CGRectMake(textX, previewTop, MAX(0, _archive.frame.origin.x - 8 - textX), 19);
}

//the row highlights for a moment when it is tapped
-(void) rowTapped
{
    self.backgroundColor = [UIColor systemGray5Color];
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        weakSelf.backgroundColor = [UIColor clearColor];
    });
    if(self.onOpen != nil)
        self.onOpen();
}

-(void) archiveTapped
{
    if(self.onArchive != nil)
        self.onArchive();
}

//the archive button takes its own taps: the row does not open the news for them
-(BOOL) gestureRecognizer:(UIGestureRecognizer*) gestureRecognizer shouldReceiveTouch:(UITouch*) touch
{
    return !(_archive != nil && [touch.view isDescendantOfView:_archive]);
}

@end

//isaCloud: the title view only has the size of the title, so the title stays centered when the dot comes and goes (the dot is outside of it)
@interface IsaCloudChatsTitleView : UIView
@property (nonatomic, strong) UILabel* label;
@end
@implementation IsaCloudChatsTitleView
-(CGSize) intrinsicContentSize
{
    return self.label.bounds.size;
}
@end

@interface ActiveChatsViewController() <UISearchResultsUpdating, UISearchControllerDelegate> {
    int _startedOrientation;
    double _portraitTop;
    double _landscapeTop;
    BOOL _loginAlreadyAutodisplayed;
    NSDictionary<NSNumber*, NSString*>* _accountJids;      //isaCloud: account id -> jid, only while more than one account is enabled (shown under the names)
    NSString* _accountAvatarSignature;      //isaCloud: what the profile button shows now, to not set the same image again
    BOOL _isaCloudAccountAvatarPending;     //isaCloud: C20, the avatar update was skipped while the app was frozen, done again on the unfreeze
    NSMutableArray* _blockQueue;
    ChatListFilterBar* _chatListFilterBar;      //isaCloud: chips under the search bar
    ChatListNewsView* _chatListNewsView;        //isaCloud: "isaCloud news" on top of the list (the table header), made when first needed
    UIView* _isaCloudTitleView;                 //isaCloud: the "Chats" title with the "updating" dot (see isaCloudSetupTitleView)
    UIView* _isaCloudCatchupDot;                //isaCloud: the pulsing pink dot after the title
    BOOL _isaCloudCatchupDotVisible;
    dispatch_semaphore_t _blockQueueSemaphore;
}
@property (atomic, strong) NSMutableArray* unpinnedContacts;
@property (nonatomic, strong) ChatListSearch* chatListSearch;
@property (nonatomic, strong) NSNumber* _Nullable jumpToHistoryIdOfNextChat;        //isaCloud: the message of the search the next opened chat shows (nil: the newest ones)
@property (nonatomic, copy) monal_void_block_t openAfterSearchDismissed;      //isaCloud: opens the chat chosen in the search as soon as the search is gone
@property (atomic, strong) NSMutableArray* pinnedContacts;
@end

@implementation SizeClassWrapper
@end

@implementation ActiveChatsViewController

enum activeChatsControllerSections {
    pinnedChats,
    unpinnedChats,
    activeChatsViewControllerSectionCnt
};

typedef NS_ENUM(NSUInteger, MLViewID) {
    MLViewIDUnspecified,
    MLViewIDRegisterView,
    MLViewIDWelcomeLoginView,
};

static NSMutableSet* _mamWarningDisplayed;
static NSMutableSet* _smacksWarningDisplayed;
static NSMutableSet* _pushWarningDisplayed;
//isaCloud supervision: the accounts whose "Before you chat" alert is waiting in the view queue or on screen
static NSMutableSet<NSNumber*>* _isaCloudSafetyTipsQueued;
static BOOL _dnssecWarningDisplayed;
static NSMutableSet<NSNumber*>* _hiddenChatListAccountIDs;      //isaCloud: only in memory on purpose (see the header)

+(void) initialize
{
    DDLogDebug(@"initializing active chats class");
    _mamWarningDisplayed = [NSMutableSet new];
    _smacksWarningDisplayed = [NSMutableSet new];
    _pushWarningDisplayed = [NSMutableSet new];
    _dnssecWarningDisplayed = NO;
}

-(instancetype)initWithNibName:(NSString*) nibNameOrNil bundle:(NSBundle*) nibBundleOrNil
{
    self = [super initWithNibName:nibNameOrNil bundle:nibBundleOrNil];
    [self commonInit];
    return self;
}

-(instancetype) initWithStyle:(UITableViewStyle) style
{
    self = [super initWithStyle:style];
    [self commonInit];
    return self;
}

-(instancetype) initWithCoder:(NSCoder*) coder
{
    self = [super initWithCoder:coder];
    [self commonInit];
    return self;
}

-(void) commonInit
{
    _blockQueue = [NSMutableArray new];
    _blockQueueSemaphore = dispatch_semaphore_create(1);
}

-(void) resetViewQueue
{
    @synchronized(_blockQueue) {
        [_blockQueue removeAllObjects];
    }
}

-(void) prependToViewQueue:(view_queue_block_t) block withId:(MLViewID) viewId andFile:(char*) file andLine:(int) line andFunc:(char*) func
{
    @synchronized(_blockQueue) {
        DDLogDebug(@"Prepending block with id %lu defined in %s at %@:%d to queue...", (unsigned long)viewId, func, [HelperTools sanitizeFilePath:file], line);
        [_blockQueue insertObject:@{@"id":@(viewId), @"block":^(PMKResolver resolve) {
            DDLogDebug(@"Calling block with id %lu defined in %s at %@:%d...", (unsigned long)viewId, func, [HelperTools sanitizeFilePath:file], line);
            block(resolve);
            DDLogDebug(@"Block with id %lu defined in %s at %@:%d finished...", (unsigned long)viewId, func, [HelperTools sanitizeFilePath:file], line);
        }} atIndex:0];
    }
    [self processViewQueue];
}

-(void) appendToViewQueue:(view_queue_block_t) block withId:(MLViewID) viewId andFile:(char*) file andLine:(int) line andFunc:(char*) func
{
    @synchronized(_blockQueue) {
        DDLogDebug(@"Appending block with id %lu defined in %s at %@:%d to queue...", (unsigned long)viewId, func, [HelperTools sanitizeFilePath:file], line);
        [_blockQueue addObject:@{@"id":@(viewId), @"block":^(PMKResolver resolve) {
            DDLogDebug(@"Calling block with id %lu defined in %s at %@:%d...", (unsigned long)viewId, func, [HelperTools sanitizeFilePath:file], line);
            block(resolve);
            DDLogDebug(@"Block with id %lu defined in %s at %@:%d finished...", (unsigned long)viewId, func, [HelperTools sanitizeFilePath:file], line);
        }}];
    }
    [self processViewQueue];
}

-(void) replaceIdOnViewQueue:(MLViewID) previousId withBlock:(view_queue_block_t) block havingId:(MLViewID) viewId andAppendOnUnknown:(BOOL) appendOnUnknown withFile:(char*) file andLine:(int) line andFunc:(char*) func
{
    @synchronized(_blockQueue) {
        DDLogDebug(@"Replacing block with id %lu with new block having id %lu defined in %s at %@:%d to queue...", (unsigned long)previousId, (unsigned long)viewId, func, [HelperTools sanitizeFilePath:file], line);
        
        //search for old block to replace and remove it
        NSInteger index = -1;
        BOOL found = NO;
        for(NSDictionary* blockInfo in _blockQueue)
        {
            index++;
            if(((NSNumber*)blockInfo[@"id"]).unsignedIntegerValue == previousId)
            {
                DDLogDebug(@"Found blockInfo at index %d: %@", (int)index, blockInfo);
                [self->_blockQueue removeObjectAtIndex:index];
                found = YES;
                break;
            }
        }
        if(!found)
        {
            if(appendOnUnknown)
            {
                DDLogDebug(@"Did not find block with id %lu on queue, appending block instead...", (unsigned long)previousId);
                [self appendToViewQueue:block withId:viewId andFile:file andLine:line andFunc:func];
            }
            else
            {
                DDLogDebug(@"Did not find block with id %lu on queue, prepending block instead...", (unsigned long)previousId);
                [self prependToViewQueue:block withId:viewId andFile:file andLine:line andFunc:func];
            }
            return;
        }
        
        //add replaement block at right position
        [_blockQueue insertObject:@{@"id":@(viewId), @"block":^(PMKResolver resolve) {
            DDLogDebug(@"Calling block with id %lu defined in %s at %@:%d...", (unsigned long)viewId, func, [HelperTools sanitizeFilePath:file], line);
            block(resolve);
            DDLogDebug(@"Block with id %lu defined in %s at %@:%d finished...", (unsigned long)viewId, func, [HelperTools sanitizeFilePath:file], line);
        }} atIndex:index];
    }
    [self processViewQueue];
}

-(void) processViewQueue
{
    //we are using uikit api all over the place: make sure we always run in the main queue
    [HelperTools dispatchAsync:YES reentrantOnQueue:dispatch_get_main_queue() withBlock:^{
        NSMutableArray* viewControllerHierarchy = [self getCurrentViewControllerHierarchy];
        
        //don't show the next entry if there is still the previous one
        //if(self.splitViewController.collapsed)
        if([viewControllerHierarchy count] > 0)
        {
            DDLogDebug(@"Ignoring call to processViewQueue, already showing: %@", viewControllerHierarchy);
            return;
        }
        
        //don't run the next block if the previous one did not yet complete
        if(dispatch_semaphore_wait(self->_blockQueueSemaphore, DISPATCH_TIME_NOW) != 0)
        {
            DDLogDebug(@"Ignoring call to processViewQueue, block still running, showing: %@", viewControllerHierarchy);
            return;
        }
        
        NSDictionary* blockInfo = nil;
        @synchronized(self->_blockQueue) {
            if(self->_blockQueue.count > 0)
            {
                blockInfo = [self->_blockQueue objectAtIndex:0];
                [self->_blockQueue removeObjectAtIndex:0];
            }
            else
                DDLogDebug(@"Queue is empty...");
        }
        if(blockInfo)
        {
            //DDLogDebug(@"Calling next block, stacktrace: %@", [NSThread callStackSymbols]);
            monal_void_block_t looper = ^{
                dispatch_semaphore_signal(self->_blockQueueSemaphore);
                DDLogDebug(@"Looping to next block...");
                [self processViewQueue];
            };
            [AnyPromise promiseWithResolverBlock:^(PMKResolver resolve) {
                ((view_queue_block_t)blockInfo[@"block"])(resolve);
            }].ensure(^{
                looper();
            });
        }
        else
        {
            DDLogDebug(@"Not calling next block: there is none...");
            dispatch_semaphore_signal(self->_blockQueueSemaphore);
        }
    }];
}

#pragma mark view lifecycle

//isaCloud: C20, called on kMonalUnfrozen (any thread): redoes the account avatar update that was skipped while the app was frozen
-(void) isaCloudUpdateAccountAvatarAfterUnfreeze
{
    dispatch_async(dispatch_get_main_queue(), ^{
        if(!self->_isaCloudAccountAvatarPending)
            return;
        self->_isaCloudAccountAvatarPending = NO;
        [self updateAccountAvatar];
    });
}

//isaCloud: the avatars of the enabled accounts on the profile button: one round avatar, or two overlapped ones (the first account of the list in front)
//and a "+N" badge when there are more; a default icon while there is none
-(void) updateAccountAvatar
{
    //the avatar notification can arrive on a background thread; the button may only be changed on the main thread
    if(![NSThread isMainThread])
    {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self updateAccountAvatar];
        });
        return;
    }
    //isaCloud: C20, while the app is frozen the database must not be read here (the suspension would hold its lock):
    //the update is done again on kMonalUnfrozen
    if([HelperTools isaCloudSuspendedFast])
    {
        _isaCloudAccountAvatarPending = YES;
        return;
    }
    //same order as the account list of the settings, so the account in front does not change from one launch to the next
    NSMutableArray<UIImage*>* avatars = [NSMutableArray new];
    NSMutableString* signature = [NSMutableString new];
    NSMutableDictionary<NSNumber*, NSString*>* accountJids = [NSMutableDictionary new];
    for(NSDictionary* accountDict in [[DataLayer sharedInstance] accountList])
    {
        if(![accountDict[@"enabled"] boolValue])
            continue;
        NSString* jid = [(NSString*)accountDict[@"domain"] length] > 0 ? [NSString stringWithFormat:@"%@@%@", accountDict[@"username"], accountDict[@"domain"]] : accountDict[@"username"];
        accountJids[accountDict[@"account_id"]] = jid;
        MLContact* ownContact = [MLContact createContactFromJid:jid andAccountID:accountDict[@"account_id"]];
        UIImage* avatar = [[MLImageManager sharedInstance] getIconForContact:ownContact];
        [avatars addObject:avatar ?: [UIImage imageNamed:ACImageNameNoicon]];
        [signature appendFormat:@"%@:%@;", accountDict[@"account_id"], accountDict[@"iconhash"] ?: @""];
    }
    //the chat list names the account under each chat while there is more than one
    _accountJids = accountJids.count > 1 ? [accountJids copy] : nil;
    //isaCloud: the news item is as high as a chat row, and a chat row is 86 pt with the account jids
    [self isaCloudUpdateNewsHeader];
    //setting the image again makes UIKit rebuild the bar button items: only when something changed
    [signature appendFormat:@"%d", (int)self.traitCollection.userInterfaceStyle];
    if([signature isEqualToString:_accountAvatarSignature] && self.settingsButton.image != nil)
        return;
    _accountAvatarSignature = [signature copy];
    
    CGFloat size = 30;
    //isaCloud: on iOS 26+ the system draws a glass bubble around a bar button with a fixed padding, and a 40pt avatar looks lost in it.
    //Without the bubble the round avatar is the button itself and fills all of its space.
    if(@available(iOS 26.0, *))
    {
        size = 44;
        if(!self.settingsButton.hidesSharedBackground)
            self.settingsButton.hidesSharedBackground = YES;
    }
    UIImage* icon;
    if(avatars.count <= 1)
    {
        UIImage* avatar = avatars.firstObject ?: [UIImage imageNamed:ACImageNameNoicon];
        icon = [HelperTools roundAvatar:avatar diameter:size disabled:NO];
    }
    else
    {
        //two overlapped avatars take a bit less height than a single one, to keep the button not much wider
        icon = [HelperTools imageWithOverlappedAvatars:@[avatars[0], avatars[1]] extraCount:(NSInteger)avatars.count - 2 diameter:size - 4 ringColor:[UIColor systemBackgroundColor]];
    }
    self.settingsButton.image = [icon imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

-(void) setSyncIndicatorVisible:(BOOL) visible
{
    NSMutableArray* right = [NSMutableArray arrayWithArray:self.navigationItem.rightBarButtonItems ?: @[]];
    NSMutableArray* left = [NSMutableArray arrayWithArray:self.navigationItem.leftBarButtonItems ?: @[]];
    [right removeObject:self.spinnerButton];
    [left removeObject:self.spinnerButton];
    if(visible && self.spinnerButton != nil)
        [right addObject:self.spinnerButton];
    self.navigationItem.rightBarButtonItems = right;
    self.navigationItem.leftBarButtonItems = left;
    if(visible)
        [self.spinner startAnimating];
    else
        [self.spinner stopAnimating];
}

#pragma mark - isaCloud: bolinha de atualização

//isaCloud: the "Chats" title as a plain label that looks like the system title, plus the "updating" dot, small and up like a superscript
-(void) isaCloudSetupTitleView
{
    NSString* title = self.navigationItem.title ?: NSLocalizedString(@"Chats", @"");
    NSDictionary* attributes = self.navigationController.navigationBar.standardAppearance.titleTextAttributes;
    IsaCloudChatsTitleView* titleView = [IsaCloudChatsTitleView new];
    UILabel* label = [UILabel new];
    label.text = title;
    label.font = attributes[NSFontAttributeName] ?: [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    label.textColor = attributes[NSForegroundColorAttributeName] ?: [UIColor labelColor];
    [label sizeToFit];
    titleView.label = label;
    titleView.frame = label.bounds;
    titleView.clipsToBounds = NO;
    [titleView addSubview:label];
    
    CGFloat size = 7;
    //top of the dot at the top of the capital letters
    CGFloat capTop = label.font.ascender - label.font.capHeight + (label.bounds.size.height - label.font.lineHeight) / 2;
    UIView* dot = [[UIView alloc] initWithFrame:CGRectMake(label.bounds.size.width + 3, MAX(0, capTop - 1), size, size)];
    dot.backgroundColor = [UIColor colorNamed:@"isaCloudPink"];
    dot.layer.cornerRadius = size / 2;
    dot.hidden = YES;
    dot.alpha = 0;
    dot.userInteractionEnabled = NO;
    [titleView addSubview:dot];
    
    titleView.isAccessibilityElement = YES;
    titleView.accessibilityTraits = UIAccessibilityTraitHeader;
    titleView.accessibilityLabel = title;
    _isaCloudTitleView = titleView;
    _isaCloudCatchupDot = dot;
    self.navigationItem.titleView = titleView;
}

-(void) setCatchupDotVisible:(BOOL) visible
{
    if(_isaCloudCatchupDot == nil || _isaCloudCatchupDotVisible == visible)
        return;
    _isaCloudCatchupDotVisible = visible;
    UIView* dot = _isaCloudCatchupDot;
    NSString* title = self.navigationItem.title ?: NSLocalizedString(@"Chats", @"");
    _isaCloudTitleView.accessibilityLabel = visible ? [NSString stringWithFormat:@"%@, %@", title, NSLocalizedString(@"updating", @"isaCloud: accessibility, added to the title of the chats list while the chats are being updated")] : title;
    if(visible)
    {
        dot.hidden = NO;
        [dot.layer removeAllAnimations];
        [UIView animateWithDuration:0.2 animations:^{
            dot.alpha = 1;
        }];
        //with "Reduce Motion" the dot stays still
        if(!UIAccessibilityIsReduceMotionEnabled())
        {
            CABasicAnimation* fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
            fade.fromValue = @1.0;
            fade.toValue = @0.3;
            CABasicAnimation* shrink = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
            shrink.fromValue = @1.0;
            shrink.toValue = @0.7;
            CAAnimationGroup* pulse = [CAAnimationGroup animation];
            pulse.animations = @[fade, shrink];
            pulse.duration = 0.8;
            pulse.autoreverses = YES;
            pulse.repeatCount = HUGE_VALF;
            pulse.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
            pulse.removedOnCompletion = NO;
            [dot.layer addAnimation:pulse forKey:@"isaCloudPulse"];
        }
    }
    else
    {
        [UIView animateWithDuration:0.25 animations:^{
            dot.alpha = 0;
        } completion:^(BOOL finished) {
            if(self->_isaCloudCatchupDotVisible)
                return;     //shown again meanwhile
            [dot.layer removeAllAnimations];
            dot.hidden = YES;
        }];
    }
}

//isaCloud: the badge of the contacts button counts the pending invites too
-(void) isaCloudPendingInvitesUpdated
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self configureComposeButton];
    });
}

//isaCloud supervision: the circles were read again, so a supervised account may need its "Before you chat" alert now
-(void) isaCloudSafetyTipsCirclesUpdated
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self isaCloudShowSafetyTipsIfNeeded];
    });
}

//isaCloud supervision: "Before you chat" for each enabled supervised account that has not understood it yet (per account, and again when the account is added again).
//One alert at a time: they go through the view queue, and an account is queued only once until its alert is answered with "Understood".
-(void) isaCloudShowSafetyTipsIfNeeded
{
    if(!_isaCloudSafetyTipsQueued)
        _isaCloudSafetyTipsQueued = [NSMutableSet new];
    for(NSNumber* accountID in [IsaCloudSupervision enabledSupervisedAccountIDsWithPendingTips])
    {
        if([_isaCloudSafetyTipsQueued containsObject:accountID])
            continue;
        [_isaCloudSafetyTipsQueued addObject:accountID];
        appendToViewQueue((^(PMKResolver resolve) {
            UIAlertController* alert = [UIAlertController alertControllerWithTitle:[IsaCloudSupervision safetyTipsTitle] message:[IsaCloudSupervision safetyTipsMessage] preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:[IsaCloudSupervision understoodTitle] style:UIAlertActionStyleDefault handler:^(UIAlertAction* action __unused) {
                [IsaCloudSupervision markSafetyTipsSeenWithAccountID:accountID];
                [_isaCloudSafetyTipsQueued removeObject:accountID];
                resolve(nil);
            }]];
            [self presentViewController:alert animated:YES completion:nil];
        }));
    }
}

-(void) configureComposeButton
{
    //don't replace an existing customView: this makes UIKit rebuild all bar button items
    //and iOS > 18 sometimes hides all of them if this happens during a navigation transition
    //or while a chat view is covering us
    if(![self.composeButton.customView isKindOfClass:[UIImageView class]])
    {
        self.composeButton.customView = [UIImageView new];
        UITapGestureRecognizer* tapRecognizer = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(showContacts:)];
        [self.composeButton.customView addGestureRecognizer:tapRecognizer];
        [self.composeButton setIsAccessibilityElement:YES];
        [self.composeButton setAccessibilityTraits:UIAccessibilityTraitButton];
    }
    
    //replace the image
    //isaCloud: a bit bigger than the default size of the symbol (it looked small next to the avatar button); the glass bubble of iOS 26+ is bigger, too
    CGFloat symbolSize = 23;
    if(@available(iOS 26.0, *))
        symbolSize = 25;
    UIImage* image = [[UIImage systemImageNamed:@"person.2.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:symbolSize weight:UIImageSymbolWeightRegular]] imageWithTintColor:UIColor.tintColor];
    //isaCloud: the badge shows how many contact requests and pending group or channel invites are waiting
    NSUInteger contactRequestCount = [[DataLayer sharedInstance] allContactRequests].count + [[DataLayer sharedInstance] isaCloudPendingInviteCount];
    ((UIImageView*)self.composeButton.customView).image = [HelperTools imageWithNotificationCount:(NSInteger)contactRequestCount forImage:image];
    
    if(contactRequestCount > 0)
        [self.composeButton setAccessibilityLabel:NSLocalizedString(@"Open contact list (contact requests pending)", @"")];
    else
        [self.composeButton setAccessibilityLabel:NSLocalizedString(@"Open contact list", @"")];
}

-(void) viewDidLoad
{
    DDLogDebug(@"active chats view did load");
    [super viewDidLoad];
    
    _loginAlreadyAutodisplayed = NO;
    _startedOrientation = 0;
    
    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.spinner.hidesWhenStopped = YES;
    [self isaCloudSetupTitleView];      //isaCloud: before appDelegate.activeChats is set (it sets the dot)
    
    self.view.backgroundColor = [UIColor lightGrayColor];
    self.view.autoresizingMask = UIViewAutoresizingFlexibleHeight|UIViewAutoresizingFlexibleWidth;
    self.navigationItem.backButtonTitle = @"";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    
    MonalAppDelegate* appDelegate = (MonalAppDelegate*)[[UIApplication sharedApplication] delegate];
    appDelegate.activeChats = self;
    
    self.chatListTable = [UITableView new];
    self.chatListTable.delegate = self;
    self.chatListTable.dataSource = self;
    
    //isaCloud: the search bar finds contacts, groups and channels by name; choosing one opens its chat
    __weak typeof(self) weakSelf = self;
    monal_id_block_t openChat = ^(MLContact* contact) {
        //the chat can only be pushed once the search results are gone: its dismissal takes longer than any fixed wait (iOS 27),
        //so the chat opens when the search controller says it is dismissed (and after one second at most, if it never does)
        __block BOOL done = NO;
        monal_void_block_t open = ^{
            if(done)
                return;
            done = YES;
            weakSelf.openAfterSearchDismissed = nil;
            [weakSelf presentChatWithContact:contact];
        };
        weakSelf.openAfterSearchDismissed = open;
        [weakSelf.navigationItem.searchController setActive:NO];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), open);
    };
    self.chatListSearch = [[ChatListSearch alloc] initOnSelect:^(MLContact* contact) {
        weakSelf.jumpToHistoryIdOfNextChat = nil;
        openChat(contact);
    } onSelectMessage:^(MLContact* contact, NSNumber* historyId) {
        DDLogVerbose(@"Search: opening the conversation at message %@", historyId);
        weakSelf.jumpToHistoryIdOfNextChat = historyId;
        openChat(contact);
    }];
    UISearchController* searchController = [[UISearchController alloc] initWithSearchResultsController:self.chatListSearch.resultsController];
    searchController.searchResultsUpdater = self;
    searchController.delegate = self;
    searchController.obscuresBackgroundDuringPresentation = NO;
    self.navigationItem.searchController = searchController;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
    //isaCloud: keep the bar under the title; iOS 26+ otherwise moves it next to the title as a search button
    self.navigationItem.preferredSearchBarPlacement = UINavigationItemSearchBarPlacementStacked;
    self.definesPresentationContext = YES;

    //isaCloud: the filter chips stay above the list (fixed), the list gets the rest of the screen
    UIView* container = [UIView new];
    container.backgroundColor = self.chatListTable.backgroundColor;
    _chatListFilterBar = [[ChatListFilterBar alloc] initWithUnread:[self chatListFilterUnread] types:[self chatListFilterTypes]];
    __weak typeof(self) weakSelfForFilter = self;
    _chatListFilterBar.onChange = ^{ [weakSelfForFilter chatListFilterChanged]; };
    _chatListFilterBar.translatesAutoresizingMaskIntoConstraints = NO;
    self.chatListTable.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:_chatListFilterBar];
    [container addSubview:self.chatListTable];
    [NSLayoutConstraint activateConstraints:@[
        [_chatListFilterBar.topAnchor constraintEqualToAnchor:container.safeAreaLayoutGuide.topAnchor],
        [_chatListFilterBar.heightAnchor constraintEqualToConstant:36],
        [_chatListFilterBar.leadingAnchor constraintEqualToAnchor:container.leadingAnchor],
        [_chatListFilterBar.trailingAnchor constraintEqualToAnchor:container.trailingAnchor],
        [self.chatListTable.topAnchor constraintEqualToAnchor:_chatListFilterBar.bottomAnchor],
        [self.chatListTable.leadingAnchor constraintEqualToAnchor:container.leadingAnchor],
        [self.chatListTable.trailingAnchor constraintEqualToAnchor:container.trailingAnchor],
        [self.chatListTable.bottomAnchor constraintEqualToAnchor:container.bottomAnchor],
    ]];
    self.view = container;
    
    self.sizeClass = [SizeClassWrapper new];
    [self updateSizeClass];

    NSNotificationCenter* nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(handleRefreshDisplayNotification:) name:kMonalRefresh object:nil];
    [nc addObserver:self selector:@selector(handleContactRemoved:) name:kMonalContactRemoved object:nil];
    [nc addObserver:self selector:@selector(handleRefreshDisplayNotification:) name:kMonalMessageFiletransferUpdateNotice object:nil];
    [nc addObserver:self selector:@selector(refreshContact:) name:kMonalContactRefresh object:nil];
    [nc addObserver:self selector:@selector(handleNewMessage:) name:kMonalNewMessageNotice object:nil];
    [nc addObserver:self selector:@selector(refreshContact:) name:kMonalUpdatedMessageNotice object:nil];
    [nc addObserver:self selector:@selector(refreshContact:) name:kMonalDeletedMessageNotice object:nil];
    [nc addObserver:self selector:@selector(messageSent:) name:kMLMessageSentToContact object:nil];
    [nc addObserver:self selector:@selector(handleDeviceRotation) name:UIDeviceOrientationDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(showWarningsIfNeeded) name:kMonalFinishedCatchup object:nil];
    //isaCloud: C20, the avatar update skipped while the app was frozen is done now (removed with the other observers in dealloc)
    [nc addObserver:self selector:@selector(isaCloudUpdateAccountAvatarAfterUnfreeze) name:kMonalUnfrozen object:nil];
    [nc addObserver:self selector:@selector(isaCloudUpdateAccountAvatarAfterUnfreeze) name:kIsaCloudFreezeEndedWithoutSuspension object:nil];
    //isaCloud: a pending group or channel invite came, was accepted or declined: the badge of the contacts button follows it
    [nc addObserver:self selector:@selector(isaCloudPendingInvitesUpdated) name:kMonalIsaCloudPendingInvitesUpdated object:nil];
    //isaCloud supervision: the circles are read again (the supervision of the account may have come with them)
    [nc addObserver:self selector:@selector(isaCloudSafetyTipsCirclesUpdated) name:kMonalIsaCloudCirclesUpdated object:nil];
    //isaCloud: the news were read, archived or unarchived (the item follows it)
    [nc addObserver:self selector:@selector(isaCloudUpdateNewsHeader) name:[IsaCloudChangelog changedNotification] object:nil];
    //isaCloud: the status icon of the last message (sent, delivered, read, error) follows these notices
    [nc addObserver:self selector:@selector(isaCloudMessageStatusChanged:) name:kMonalSentMessageNotice object:nil];
    [nc addObserver:self selector:@selector(isaCloudMessageStatusChanged:) name:kMonalMessageReceivedNotice object:nil];
    [nc addObserver:self selector:@selector(isaCloudMessageStatusChanged:) name:kMonalMessageDisplayedNotice object:nil];
    [nc addObserver:self selector:@selector(isaCloudMessageStatusChanged:) name:kMonalMessageErrorNotice object:nil];

    [_chatListTable registerNib:[UINib nibWithNibName:@"MLContactCell" bundle:[NSBundle mainBundle]] forCellReuseIdentifier:@"ContactCell"];
    
    self.splitViewController.preferredDisplayMode = UISplitViewControllerDisplayModeOneBesideSecondary;
#if !TARGET_OS_MACCATALYST
    self.splitViewController.primaryBackgroundStyle = UISplitViewControllerBackgroundStyleSidebar;
#endif
    // isaCloud: the profile button shows the account's own avatar, round; it opens the account screen
    [self updateAccountAvatar];
    [self configureComposeButton];

    self.spinnerButton.customView = self.spinner;
    // isaCloud: the spinner stays out of the glass bubble of the buttons (iOS 26+), otherwise that bubble grows and shrinks every time it comes and goes
    if(@available(iOS 26.0, *))
        self.spinnerButton.hidesSharedBackground = YES;
    [self setSyncIndicatorVisible:NO];
    self.spinnerButton.isAccessibilityElement = YES;
    //isaCloud: with ISACLOUD_SYNC_INDICATOR_ONLY_WHEN_CONNECTING (MonalAppDelegate.m) the spinner only means "connecting", so it is labelled that way (the Weblate translation of "Syncing" is missing in pt-BR)
    if(ISACLOUD_SYNC_INDICATOR_ONLY_WHEN_CONNECTING)
        self.spinnerButton.accessibilityLabel = NSLocalizedString(@"Connecting...", @"Accessibility label for the network indicator shown in the chats toolbar when an XMPP account cannot connect");
    else
        self.spinnerButton.accessibilityLabel = NSLocalizedString(@"Syncing", @"Accessibility label for the network/sync activity indicator shown in the chats toolbar when XMPP accounts or file transfers are active");
    
    self.chatListTable.emptyDataSetSource = self;
    self.chatListTable.emptyDataSetDelegate = self;
    
    [self refresh];
    
    //has to be done here to not always prepend intro screens onto our view queue
    //once a fullscreen view is dismissed (or the app is switched to foreground)
    [self segueToIntroScreensIfNeeded];

    [self isaCloudUpdateNewsHeader];
}

-(void) dealloc
{
    DDLogDebug(@"active chats dealloc");
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

-(void) handleDeviceRotation
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self imageForEmptyDataSet:nil];
        [self.chatListTable setNeedsDisplay];
    });
}

#pragma mark - isaCloud: novidades na lista

//isaCloud: the "isaCloud news" item is the table header of the chats list. It shows while the news are not archived, no filter is on
//(the list is incomplete then) and the search is not on. A table header does not size itself: the frame is set here, with the width
//of the table and the height of a chat row (72 pt, or 86 pt while the account jids are shown, see heightForRowAtIndexPath).
//Called from viewDidLoad, viewWillAppear, viewDidLayoutSubviews (width), updateAccountAvatar (account jids), chatListFilterChanged,
//refreshDisplay (hidden accounts come with kMonalRefresh), the search delegate methods and the changed notification of the news.
-(void) isaCloudUpdateNewsHeader
{
    if(![NSThread isMainThread])
    {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self isaCloudUpdateNewsHeader];
        });
        return;
    }
    BOOL searching = self.navigationItem.searchController.isActive;
    BOOL show = [IsaCloudChangelog isVisible] && ![self chatListFiltersActive] && !searching;
    UIView* current = self.chatListTable.tableHeaderView;
    if(!show)
    {
        if(current != nil)
        {
            self.chatListTable.tableHeaderView = nil;
            //the empty state is back when the list is empty
            [self.chatListTable reloadEmptyDataSet];
        }
        return;
    }
    if(_chatListNewsView == nil)
    {
        _chatListNewsView = [[ChatListNewsView alloc] initWithFrame:CGRectZero];
        __weak typeof(self) weakSelf = self;
        _chatListNewsView.onOpen = ^{
            [weakSelf isaCloudOpenNews];
        };
        _chatListNewsView.onArchive = ^{
            [weakSelf isaCloudAskArchiveNews];
        };
    }
    [_chatListNewsView updateWithUnread:[IsaCloudChangelog isUnread] preview:[IsaCloudChangelog previewText] date:[IsaCloudChangelog latestDate]];

    CGFloat width = self.chatListTable.bounds.size.width;
    CGFloat height = _accountJids != nil ? 86.0f : 72.0f;
    BOOL changed = current != _chatListNewsView || _chatListNewsView.frame.size.width != width || _chatListNewsView.frame.size.height != height;
    if(!changed)
        return;
    //the same view again is not laid out by UIKit: it is removed first when only its size changed
    if(current == _chatListNewsView)
        self.chatListTable.tableHeaderView = nil;
    _chatListNewsView.frame = CGRectMake(0, 0, width, height);
    self.chatListTable.tableHeaderView = _chatListNewsView;
    [self.chatListTable reloadEmptyDataSet];
}

//isaCloud: the row opens the news screen (it marks them as read there)
-(void) isaCloudOpenNews
{
    UIViewController* newsViewController = [[SwiftuiInterface new] makeViewWithName:@"IsaCloudChangelog"];
    [self showDetailViewController:newsViewController sender:self];
}

//isaCloud: the archive button asks first; the news come back with the next update
-(void) isaCloudAskArchiveNews
{
    UIAlertController* alert = [UIAlertController alertControllerWithTitle:NSLocalizedString(@"Archive news?", @"") message:NSLocalizedString(@"You can reopen them in Settings → About → isaCloud news.", @"") preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"Archive", @"") style:UIAlertActionStyleDefault handler:^(UIAlertAction* action __unused) {
        [IsaCloudChangelog archive];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"Cancel", @"") style:UIAlertActionStyleCancel handler:^(UIAlertAction* action __unused) {}]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - isaCloud: filtros da lista

-(BOOL) chatListFilterUnread
{
    return [[HelperTools defaultsDB] boolForKey:@"chatListFilterUnread"];
}

-(NSSet<NSString*>*) chatListFilterTypes
{
    id stored = [[HelperTools defaultsDB] objectForKey:@"chatListFilterTypes"];
    //an array (what this code writes) or a comma separated string (handy for a launch argument while debugging)
    if([stored isKindOfClass:[NSString class]])
        stored = [(NSString*)stored componentsSeparatedByString:@","];
    return [NSSet setWithArray:[stored isKindOfClass:[NSArray class]] ? stored : @[]];
}

+(NSSet<NSNumber*>*) hiddenChatListAccountIDs
{
    return [_hiddenChatListAccountIDs copy] ?: [NSSet new];
}

+(BOOL) isChatListAccountHidden:(NSNumber*) accountID
{
    if(accountID == nil || _hiddenChatListAccountIDs == nil)
        return NO;
    return [_hiddenChatListAccountIDs containsObject:@([accountID integerValue])];
}

+(void) setChatListAccount:(NSNumber*) accountID hidden:(BOOL) hidden
{
    if(accountID == nil)
        return;
    if(_hiddenChatListAccountIDs == nil)
        _hiddenChatListAccountIDs = [NSMutableSet new];
    if(hidden)
        [_hiddenChatListAccountIDs addObject:@([accountID integerValue])];
    else
        [_hiddenChatListAccountIDs removeObject:@([accountID integerValue])];
}

-(BOOL) chatListFiltersActive
{
    //isaCloud: a hidden account also makes the list incomplete, so it counts as an active filter
    return [self chatListFilterUnread] || [self chatListFilterTypes].count > 0 || [ActiveChatsViewController hiddenChatListAccountIDs].count > 0;
}

//isaCloud: a chat passes when it is unread (if the filter asks for that) and its type is one of the selected ones: with no type
//selected every type passes, so the screen never looks empty just because of the filter.
//The unread chats come from one grouped query for the whole list: asking contact.unreadCount per chat ran a count query per chat
//(4.8 ms each, 650 ms for the 135 chats of the Isadora's database) and that was the delay felt when turning "Unread" on.
-(BOOL) contactPassesChatListFilter:(MLContact*) contact unreadChats:(NSSet<NSString*>*) unreadChats
{
    //isaCloud: chats of a hidden account (eye button in the accounts screen) never show in the list
    if([ActiveChatsViewController isChatListAccountHidden:contact.accountID])
        return NO;
    if([self chatListFilterUnread] && unreadChats != nil)
    {
        NSString* key = [NSString stringWithFormat:@"%@:%@", contact.accountID, contact.contactJid];
        if(![unreadChats containsObject:key])
            return NO;
    }
    NSSet<NSString*>* types = [self chatListFilterTypes];
    if(types.count == 0)
        return YES;
    NSString* kind = !contact.isMuc ? @"contact" : ([contact.mucType isEqualToString:kMucTypeGroup] ? @"group" : @"channel");
    return [types containsObject:kind];
}

-(NSMutableArray<MLContact*>*) filteredChatList:(NSArray<MLContact*>*) contacts
{
    NSSet<NSString*>* unreadChats = [self chatListFilterUnread] ? [[DataLayer sharedInstance] chatsWithUnreadMessages] : nil;
    NSMutableArray<MLContact*>* filtered = [NSMutableArray new];
    for(MLContact* contact in contacts)
        if([self contactPassesChatListFilter:contact unreadChats:unreadChats])
            [filtered addObject:contact];
    return filtered;
}

-(void) chatListFilterChanged
{
    [[HelperTools defaultsDB] setBool:_chatListFilterBar.unreadSelected forKey:@"chatListFilterUnread"];
    NSArray* types = [_chatListFilterBar.selectedTypes.allObjects sortedArrayUsingSelector:@selector(compare:)];
    [[HelperTools defaultsDB] setObject:types forKey:@"chatListFilterTypes"];
    [[HelperTools defaultsDB] synchronize];
    //the list is not filtered incrementally on purpose: the change can hide or show many chats at once
    self.pinnedContacts = [NSMutableArray new];
    self.unpinnedContacts = [NSMutableArray new];
    [self.chatListTable reloadData];
    //isaCloud: a filter on hides the news item, a filter off shows it again
    [self isaCloudUpdateNewsHeader];
    [self refreshDisplay];
}

-(void) refreshDisplay
{
    //isaCloud: the news item follows the hidden accounts and the filters (refresh comes with both)
    [self isaCloudUpdateNewsHeader];
    void (^resizeSections)(UITableView*, size_t, int) = ^void(UITableView* table, size_t section, int diff){
        if(diff > 0)
        {
            // remove rows
            for(int i = 0; i < diff; i++)
            {
                NSIndexPath* posInSection = [NSIndexPath indexPathForRow:i inSection:section];
                [table deleteRowsAtIndexPaths:@[posInSection] withRowAnimation:UITableViewRowAnimationNone];
            }
        }
        else if(diff < 0)
        {
            // add rows
            for(size_t i = (-1) * diff; i > 0; i--)
            {
                NSIndexPath* posInSectin = [NSIndexPath indexPathForRow:(i - 1) inSection:section];
                [table insertRowsAtIndexPaths:@[posInSectin] withRowAnimation:UITableViewRowAnimationNone];
            }
        }
    };

    [HelperTools dispatchAsync:YES reentrantOnQueue:dispatch_get_main_queue() withBlock:^{
        CFTimeInterval launchListStart = CACurrentMediaTime();      //isaCloud: measured on the launch record below
        size_t unpinnedConCntBefore = self.unpinnedContacts.count;
        size_t pinnedConCntBefore = self.pinnedContacts.count;
        NSMutableArray<MLContact*>* newUnpinnedContacts = [[DataLayer sharedInstance] activeContactsWithPinned:NO];
        NSMutableArray<MLContact*>* newPinnedContacts = [[DataLayer sharedInstance] activeContactsWithPinned:YES];
        if(!newUnpinnedContacts)
            newUnpinnedContacts = [NSMutableArray new];
        if(!newPinnedContacts)
            newPinnedContacts = [NSMutableArray new];
        //isaCloud: the chips above the list decide what is shown (pinned chats included)
        CFTimeInterval filterStart = CACurrentMediaTime();
        newUnpinnedContacts = [self filteredChatList:newUnpinnedContacts];
        newPinnedContacts = [self filteredChatList:newPinnedContacts];
        if([self chatListFiltersActive])
            DDLogDebug(@"isaCloud: filtro dos chips levou %.1f ms (%lu + %lu conversas)", (CACurrentMediaTime() - filterStart) * 1000.0, (unsigned long)newUnpinnedContacts.count, (unsigned long)newPinnedContacts.count);
        //isaCloud: diagnostics for a chat list that misses a new 1:1 message on foreground; only the top chat is read
        //(unreadCount is lazy and queries the db once, the visible cell reuses the cached value of the same object)
        MLContact* isaCloudTop = newUnpinnedContacts.firstObject;
        DDLogInfo(@"isaCloud list: refreshDisplay loaded %lu pinned + %lu unpinned, top: %@ at %@ unread=%ld last=%@", (unsigned long)newPinnedContacts.count, (unsigned long)newUnpinnedContacts.count, isaCloudTop.contactJid ?: @"(none)", isaCloudTop.accountID, (long)(isaCloudTop != nil ? isaCloudTop.unreadCount : 0), isaCloudTop.lastInteractionTime);

        int unpinnedCntDiff = (int)unpinnedConCntBefore - (int)newUnpinnedContacts.count;
        int pinnedCntDiff = (int)pinnedConCntBefore - (int)newPinnedContacts.count;
        
        //make sure we don't display a chat view for a disabled account
        if([MLNotificationManager sharedInstance].currentContact != nil)
        {
            BOOL found = NO;
            for(NSDictionary* accountDict in [[DataLayer sharedInstance] enabledAccountList])
            {
                NSNumber* accountID = accountDict[kAccountID];
                if([MLNotificationManager sharedInstance].currentContact.accountID.intValue == accountID.intValue)
                    found = YES;
            }
            if(!found)
                [self presentChatWithContact:nil];
        }
        
//         if(self.chatListTable.hasUncommittedUpdates)
//             return;
        [CATransaction begin];
        [UIView performWithoutAnimation:^{
            [self.chatListTable beginUpdates];
            resizeSections(self.chatListTable, unpinnedChats, unpinnedCntDiff);
            resizeSections(self.chatListTable, pinnedChats, pinnedCntDiff);
            self.unpinnedContacts = newUnpinnedContacts;
            self.pinnedContacts = newPinnedContacts;
            [self.chatListTable reloadSections:[NSIndexSet indexSetWithIndex:pinnedChats] withRowAnimation:UITableViewRowAnimationNone];
            [self.chatListTable reloadSections:[NSIndexSet indexSetWithIndex:unpinnedChats] withRowAnimation:UITableViewRowAnimationNone];
            [self.chatListTable endUpdates];
        }];
        [CATransaction commit];
        [self.chatListTable reloadEmptyDataSet];

        MonalAppDelegate* appDelegate = (MonalAppDelegate*)[UIApplication sharedApplication].delegate;
        [appDelegate updateUnread];
        //isaCloud: the launch measurement only counts the refresh that actually filled the list (the first ones may be empty and
        //instant); if the account has no chats at all, it falls back to the first refreshes so the launch is still recorded
        static NSInteger launchRefreshCount = 0;
        launchRefreshCount++;
        BOOL listHasChats = (newPinnedContacts.count + newUnpinnedContacts.count) > 0;
        if(listHasChats || launchRefreshCount > 3)
        {
            [MetricsCollector launchMark:@"chat_list"];
            [MetricsCollector launchDuration:@"list_build" milliseconds:(CACurrentMediaTime() - launchListStart) * 1000.0];
            [MetricsCollector launchFinished];
        }
    }];
}

-(void) refreshContact:(NSNotification*) notification
{
    MLContact* contact = [notification.userInfo objectForKey:@"contact"];
    DDLogInfo(@"Refreshing contact %@ at %@: unread=%lu", contact.contactJid, contact.accountID, (unsigned long)contact.unreadCount);
    //isaCloud: the account's own avatar may have changed, here or in another app using the same account
    if(contact.isSelf)
        [self updateAccountAvatar];
    
    //update red dot
    dispatch_async(dispatch_get_main_queue(), ^{
        [self configureComposeButton];
    });
    
    // if pinning changed we have to move the user to a other section
    //isaCloud: an unarchived chat (archivedChanged) has no row yet, so it has to be inserted as well
    if([notification.userInfo objectForKey:@"pinningChanged"] || [notification.userInfo objectForKey:@"archivedChanged"])
        [self insertOrMoveContact:contact completion:nil];
    else
    {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSIndexPath* indexPath = nil;
            for(size_t section = pinnedChats; section < activeChatsViewControllerSectionCnt && !indexPath; section++)
            {
                NSMutableArray* curContactArray = [self getChatArrayForSection:section];
                // check if contact is already displayed -> get coresponding indexPath
                NSUInteger rowIdx = 0;
                for(MLContact* rowContact in curContactArray)
                {
                    if([rowContact isEqualToContact:contact])
                    {
                        indexPath = [NSIndexPath indexPathForRow:rowIdx inSection:section];
                        break;
                    }
                    rowIdx++;
                }
            }
            // reload contact entry if we found it
            if(indexPath)
            {
                DDLogDebug(@"Reloading row at %@", indexPath);
                [self.chatListTable reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
            }
            [self.chatListTable reloadEmptyDataSet];
        });
    }
}

-(void) handleRefreshDisplayNotification:(NSNotification*) notification
{
    // filter notifcations from within this class
    if([notification.object isKindOfClass:[ActiveChatsViewController class]])
        return;
    //isaCloud: an account may have been enabled or disabled
    [self updateAccountAvatar];
    [self refresh];
}

-(void) handleContactRemoved:(NSNotification*) notification
{
    MLContact* removedContact = [notification.userInfo objectForKey:@"contact"];
    if(removedContact == nil)
        unreachable();
    
    dispatch_async(dispatch_get_main_queue(), ^{
        DDLogInfo(@"Contact removed, refreshing active chats...");
        
        //update red dot
        [self configureComposeButton];
        
        // remove contact from activechats table
        [self refreshDisplay];
        
        // open placeholder if the removed contact was "in foreground"
        if([removedContact isEqualToContact:[MLNotificationManager sharedInstance].currentContact])
        {
            DDLogInfo(@"Contact removed, closing chat view...");
            [self presentChatWithContact:nil];
        }
    });
}


-(void) messageSent:(NSNotification*) notification
{
    MLContact* contact = [notification.userInfo objectForKey:@"contact"];
    if(!contact)
        unreachable();
    [self insertOrMoveContact:contact completion:nil];
}

//isaCloud: a message changed its status (sent, received, displayed or error): the visible rows are reloaded, so their status icon follows.
//The notices can come from background threads, so the work is done on the main queue, and a burst of notices reloads the rows once
-(void) isaCloudMessageStatusChanged:(NSNotification*) notification
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(isaCloudReloadVisibleChatRows) object:nil];
        [self performSelector:@selector(isaCloudReloadVisibleChatRows) withObject:nil afterDelay:0.3];
    });
}

//isaCloud: refreshes the rows on screen in place (reconfigure keeps the cells, no flicker); cellForRow reads the last message
//of each chat again from the database
-(void) isaCloudReloadVisibleChatRows
{
    NSArray<NSIndexPath*>* visibleRows = [_chatListTable indexPathsForVisibleRows];
    if(visibleRows.count > 0)
        [_chatListTable reconfigureRowsAtIndexPaths:visibleRows];
}

-(void) handleNewMessage:(NSNotification*) notification
{
    MLMessage* newMessage = notification.userInfo[@"message"];
    MLContact* contact = notification.userInfo[@"contact"];
    xmpp* msgAccount = (xmpp*)notification.object;
    if(!newMessage || !contact || !msgAccount)
    {
        unreachable();
        return;
    }
    if([newMessage.messageType isEqualToString:kMessageTypeStatus])
        return;

    // contact.statusMessage = newMessage;
    [self insertOrMoveContact:contact completion:nil];
}

-(void) insertOrMoveContact:(MLContact*) contact completion:(void (^ _Nullable)(BOOL finished)) completion
{
    //isaCloud: an archived chat does not come back into the list by a message or a send (a 1:1 chat was unarchived in the db before this call by addActiveBuddies)
    if([[DataLayer sharedInstance] isArchivedBuddy:contact.contactJid forAccount:contact.accountID])
    {
        if(completion) completion(YES);
        return;
    }
    //isaCloud: a chat that does not pass the filter chips does not enter the list (a new message in a channel must not show up
    //while "Contacts" is the only filter, for instance). Chats already on screen keep updating through the normal paths.
    if(![self contactPassesChatListFilter:contact unreadChats:([self chatListFilterUnread] ? [[DataLayer sharedInstance] chatsWithUnreadMessages] : nil)])
    {
        if(completion) completion(YES);
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        //extract chat array inside main queue (we only write to these arrays from the main queue)
        //this makes sure that the call to performBatchUpdates probably running in another thread
        //doesn't access inconsistent chat array states
        NSMutableArray* unpinnedChatsArray = [self getChatArrayForSection:unpinnedChats];
        NSMutableArray* pinnedChatsArray = [self getChatArrayForSection:pinnedChats];
        DDLogVerbose(@"unpinnedChatsArray=%@", unpinnedChatsArray);
        DDLogVerbose(@"pinnedChatsArray=%@", pinnedChatsArray);
        [self.chatListTable performBatchUpdates:^{
            __block NSIndexPath* indexPath = nil;
            for(size_t section = pinnedChats; section < activeChatsViewControllerSectionCnt && !indexPath; section++) {
                NSMutableArray* curContactArray = section == unpinnedChats ? unpinnedChatsArray : pinnedChatsArray;

                // check if contact is already displayed -> get coresponding indexPath
                [curContactArray enumerateObjectsUsingBlock:^(id  _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
                    MLContact* rowContact = (MLContact *) obj;
                    if([rowContact isEqualToContact:contact])
                    {
                        indexPath = [NSIndexPath indexPathForRow:idx inSection:section];
                        *stop = YES;
                    }
                }];
            }

            size_t insertInSection = unpinnedChats;
            NSMutableArray* insertContactToArray = unpinnedChatsArray;
            if(contact.isPinned) {
                insertInSection = pinnedChats;
                insertContactToArray = pinnedChatsArray;
            }
            NSIndexPath* insertAtPath = [NSIndexPath indexPathForRow:0 inSection:insertInSection];

            if(indexPath && insertAtPath.section == indexPath.section && insertAtPath.row == indexPath.row)
            {
                DDLogVerbose(@"replacing already present contact '%@' in array(%@): %@", contact, insertAtPath, insertContactToArray);
                [insertContactToArray replaceObjectAtIndex:insertAtPath.row  withObject:contact];
                [self.chatListTable reloadRowsAtIndexPaths:@[insertAtPath] withRowAnimation:UITableViewRowAnimationNone];
                return;
            }
            else if(indexPath)
            {
                // Contact is already in our active chats list
                DDLogVerbose(@"moving already present contact...");
                NSMutableArray* removeContactFromArray = indexPath.section == unpinnedChats ? unpinnedChatsArray : pinnedChatsArray;
                DDLogVerbose(@"deleting already present contact '%@' from array(%@): %@", contact, indexPath, removeContactFromArray);
                [self.chatListTable deleteRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
                [removeContactFromArray removeObjectAtIndex:indexPath.row];
                DDLogVerbose(@"inserting already present contact '%@' into array(%@): %@", contact, insertAtPath, insertContactToArray);
                [insertContactToArray insertObject:contact atIndex:0];
                [self.chatListTable insertRowsAtIndexPaths:@[insertAtPath] withRowAnimation:UITableViewRowAnimationNone];
            }
            else
            {
                // Chats does not exists in active Chats yet
                DDLogVerbose(@"inserting new contact '%@' into array(%@): %@", contact, insertAtPath, insertContactToArray);
                NSUInteger oldCount = [insertContactToArray count];
                [insertContactToArray insertObject:contact atIndex:0];
                [self.chatListTable insertRowsAtIndexPaths:@[insertAtPath] withRowAnimation:UITableViewRowAnimationRight];
                //make sure to fully refresh to remove the empty dataset (yes this will trigger on first chat pinning, too, but that does no harm)
                //but make sure to not do this nested inside our current performBatchUpdates call!
                if(oldCount == 0)
                    dispatch_async(dispatch_get_main_queue(), ^{
                        [self refreshDisplay];
                    });
            }
        } completion:^(BOOL finished) {
            if(completion) completion(finished);
        }];
    });
}

-(void) viewWillAppear:(BOOL) animated
{
    DDLogDebug(@"active chats view will appear");
    [super viewWillAppear:animated];
    
    [self presentSplitPlaceholder];
    //isaCloud: the news can be archived or read in another screen since the last time
    [self isaCloudUpdateNewsHeader];
}

//isaCloud: the table header keeps the width of the list (rotation, split view): set again when it changed
-(void) viewDidLayoutSubviews
{
    [super viewDidLayoutSubviews];
    [self isaCloudUpdateNewsHeader];
}

-(void) viewWillDisappear:(BOOL) animated
{
    DDLogDebug(@"active chats view will disappear");
    [super viewWillDisappear:animated];
}

-(void) viewDidAppear:(BOOL) animated
{
    //isaCloud: marks the first time this screen is on screen (the end of the launch for the user) and closes the record
    [MetricsCollector launchMark:@"first_frame"];
    [MetricsCollector launchFinished];
    DDLogDebug(@"active chats view did appear");
    [super viewDidAppear:animated];
    [self refresh];
    //isaCloud supervision: the reminder of a supervised account, once per account until it is understood
    [self isaCloudShowSafetyTipsIfNeeded];
}

-(void) sheetDismissed
{
    [self refresh];
}

-(void) refresh
{
    [HelperTools dispatchAsync:YES reentrantOnQueue:dispatch_get_main_queue() withBlock:^{
        [self refreshDisplay];      // load contacts
        [self processViewQueue];
    }];
}

-(void) didReceiveMemoryWarning
{
    [super didReceiveMemoryWarning];
}

-(void) showAddContactWithJid:(NSString*) jid preauthToken:(NSString* _Nullable) preauthToken prefillAccount:(xmpp* _Nullable) account andOmemoFingerprints:(NSDictionary* _Nullable) fingerprints
{
    //check if contact is already known in any of our accounts and open a chat with the first contact we can find
    for(xmpp* checkAccount in [MLXMPPManager sharedInstance].connectedXMPP)
    {
        MLContact* checkContact = [MLContact createContactFromJid:jid andAccountID:checkAccount.accountID];
        if(checkContact.isInRoster)
        {
            [self presentChatWithContact:checkContact];
            return;
        }
    }
    
    //isaCloud supervision: a supervised account does not add contacts (a contact already in the roster still opens its chat above), neither with the account chosen nor without one
    if((account != nil && [IsaCloudSupervision isSupervisedWithAccountID:account.accountID]) || (account == nil && [IsaCloudSupervision allEnabledSupervised]))
    {
        appendToViewQueue((^(PMKResolver resolve) {
            UIAlertController* alert = [UIAlertController alertControllerWithTitle:NSLocalizedString(@"This account is supervised and cannot do this.", @"") message:nil preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"Close", @"") style:UIAlertActionStyleCancel handler:^(UIAlertAction* action __unused) {
                resolve(nil);
            }]];
            [self presentViewController:alert animated:YES completion:nil];
        }));
        return;
    }
    appendToViewQueue((^(PMKResolver resolve) {
        UIViewController* addContactMenuView = [[SwiftuiInterface new] makeAddContactViewForJid:jid preauthToken:preauthToken prefillAccount:account andOmemoFingerprints:fingerprints withDismisser:^(MLContact* _Nonnull newContact) {
            [self presentChatWithContact:newContact];
        }];
        addContactMenuView.ml_disposeCallback = ^{
            [self sheetDismissed];
        };
        [self dismissCompleteViewChainWithAnimation:NO andCompletion:^{
            [self presentViewController:addContactMenuView animated:NO completion:^{resolve(nil);}];
        }];
    }));
}

-(void) showAddContact
{
    appendToViewQueue((^(PMKResolver resolve) {
        UIViewController* addContactMenuView = [[SwiftuiInterface new] makeAddContactViewWithDismisser:^(MLContact* _Nonnull newContact) {
            [self presentChatWithContact:newContact];
        }];
        addContactMenuView.ml_disposeCallback = ^{
            [self sheetDismissed];
        };
        [self dismissCompleteViewChainWithAnimation:NO andCompletion:^{
            [self presentViewController:addContactMenuView animated:NO completion:^{resolve(nil);}];
        }];
    }));
}

-(void) segueToIntroScreensIfNeeded
{
    DDLogDebug(@"segueToIntroScreensIfNeeded got called...");
    //prepend in a prepend block to make sure we have prepended everything in order before showing the first view
    //(if we would not do this, the first view prepended would be shown regardless of other views prepended after it)
    //every entry in here is flipped, because we want to prepend all intro screens to our queue
    prependToViewQueue((^(PMKResolver resolve) {
        [self showWarningsIfNeeded];
        
        prependToViewQueue((^(PMKResolver resolve) {
            if(!_dnssecWarningDisplayed)
            {
                if([[HelperTools defaultsDB] boolForKey: @"useDnssecForAllConnections"])
                {
                    DDLogDebug(@"Showing dnssec bug warning...");
                    UIAlertController* messageAlert = [UIAlertController alertControllerWithTitle:NSLocalizedString(@"DNSSEC bug in iOS/macOS", @"") message:NSLocalizedString(@"Unfortunately iOS (and probably also macOS) has a bug that stops DNSSEC from working at all. You can read more about this at https://monal-im.org/dnssec. You'll have to turn of DNSSEC in the settings to make sure you can connect to your XMPP server until Apple fixes this bug.", @"") preferredStyle:UIAlertControllerStyleAlert];
                    [messageAlert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"Close", @"") style:UIAlertActionStyleCancel handler:^(UIAlertAction* action __unused) {
                        _dnssecWarningDisplayed = YES;
                        resolve(nil);
                    }]];
                    [self dismissCompleteViewChainWithAnimation:NO andCompletion:^{
                        [self presentViewController:messageAlert animated:YES completion:nil];
                    }];
                }
                else
                {
                    _dnssecWarningDisplayed = YES;
                    resolve(nil);
                }
            }
            else
                resolve(nil);
        }));
        
        prependToViewQueue(MLViewIDWelcomeLoginView, (^(PMKResolver resolve) {
            //display quick start if the user never seen it or if there are 0 configured accounts
            //disabled accounts won't display the welcomelogin view because that seems to irritate users
            if([[DataLayer sharedInstance] accountCnts].intValue == 0 && !self->_loginAlreadyAutodisplayed)
            {
                DDLogDebug(@"Showing WelcomeLogIn view...");
                UIViewController* loginViewController = [[SwiftuiInterface new] makeViewWithName:@"WelcomeLogIn"];
                loginViewController.ml_disposeCallback = ^{
                    self->_loginAlreadyAutodisplayed = YES;
                    [self sheetDismissed];
                };
                [self dismissCompleteViewChainWithAnimation:NO andCompletion:^{
                    [self presentViewController:loginViewController animated:YES completion:^{resolve(nil);}];
                }];
            }
            else
                resolve(nil);
        }));
    
        prependToViewQueue((^(PMKResolver resolve) {
            if(![[HelperTools defaultsDB] boolForKey:@"hasCompletedOnboarding"])
            {
                DDLogDebug(@"Showing onboarding view...");
                UIViewController* view = [[SwiftuiInterface new] makeViewWithName:@"OnboardingView"];
                if(UIDevice.currentDevice.userInterfaceIdiom != UIUserInterfaceIdiomPad)
                    view.modalPresentationStyle = UIModalPresentationFullScreen;
                else
                    view.ml_disposeCallback = ^{
                        [self sheetDismissed];
                    };
                [self dismissCompleteViewChainWithAnimation:NO andCompletion:^{
                    [self presentViewController:view animated:NO completion:^{resolve(nil);}];
                }];
            }
            else
                resolve(nil);
        }));
        
        prependToViewQueue((^(PMKResolver resolve) {
            //open password migration if needed
            NSArray* needingMigration = [[DataLayer sharedInstance] accountListNeedingPasswordMigration];
            if(needingMigration.count > 0)
            {
                DDLogDebug(@"Showing password migration view...");
                UIViewController* passwordMigration = [[SwiftuiInterface new] makePasswordMigration:needingMigration];
                passwordMigration.ml_disposeCallback = ^{
                    [self sheetDismissed];
                };
                [self dismissCompleteViewChainWithAnimation:NO andCompletion:^{
                    [self presentViewController:passwordMigration animated:YES completion:^{resolve(nil);}];
                }];
            }
            else
                resolve(nil);
        }));
        
        resolve(nil);
    }));
}

-(void) showWarningsIfNeeded
{
    for(NSDictionary* accountDict in [[DataLayer sharedInstance] enabledAccountList])
    {
        NSNumber* accountID = accountDict[kAccountID];
        xmpp* account = [[MLXMPPManager sharedInstance] getEnabledAccountForID:accountID];
        //isaCloud: on iOS 27 this runs before the account objects exist when the app is opened while the notification extension is still
        //running: willFinishLaunching waits for the extension in a nested run loop, UIKit builds the first screen in that time (viewDidLoad
        //ends up here), and didFinishLaunching, which creates the accounts, has not run yet. The original code threw an exception here and
        //crashed the app on launch. The warnings are only skipped for now: they are checked again when the catchup of the account is done
        //(kMonalFinishedCatchup, see viewDidLoad).
        if(!account)
        {
            DDLogWarn(@"Not checking the warnings of account %@ now: xmpp* object does not exist yet, waiting for the catchup...", accountID);
            continue;
        }
        
        prependToViewQueue((^(PMKResolver resolve) {
            if(![_mamWarningDisplayed containsObject:accountID] && account.accountState >= kStateInitStarted && account.connectionProperties.accountDiscoDone)
            {
                if(![account.connectionProperties.accountDiscoFeatures containsObject:@"urn:xmpp:mam:2"])
                {
                    //isaCloud: no pop-up for a server without MAM (a technical warning the person can do nothing about): only the log
                    DDLogWarn(@"Server of account %@ does not support MAM", account.connectionProperties.identity.jid);
                    [_mamWarningDisplayed addObject:accountID];
                    resolve(nil);
                }
                else
                {
                    [_mamWarningDisplayed addObject:accountID];
                    resolve(nil);
                }
            }
            else
                resolve(nil);
        }));
        
        prependToViewQueue((^(PMKResolver resolve) {
            if(![_smacksWarningDisplayed containsObject:accountID] && account.accountState >= kStateInitStarted)
            {
                if(!account.connectionProperties.supportsSM3)
                {
                    //isaCloud: no pop-up for a server without smacks (a technical warning the person can do nothing about): only the log
                    DDLogWarn(@"Server of account %@ does not support smacks", account.connectionProperties.identity.jid);
                    [_smacksWarningDisplayed addObject:accountID];
                    resolve(nil);
                }
                else
                {
                    [_smacksWarningDisplayed addObject:accountID];
                    resolve(nil);
                }
            }
            else
                resolve(nil);
        }));
        
        prependToViewQueue((^(PMKResolver resolve) {
            if(![_pushWarningDisplayed containsObject:accountID] && account.accountState >= kStateInitStarted && account.connectionProperties.accountDiscoDone)
            {
                if(![account.connectionProperties.accountDiscoFeatures containsObject:@"urn:xmpp:push:0"])
                {
                    //isaCloud: no pop-up for a server without push (a technical warning the person can do nothing about): only the log
                    DDLogWarn(@"Server of account %@ does not support push", account.connectionProperties.identity.jid);
                    [_pushWarningDisplayed addObject:accountID];
                    resolve(nil);
                }
                else
                {
                    [_pushWarningDisplayed addObject:accountID];
                    resolve(nil);
                }
            }
            else
                resolve(nil);
        }));
    }
}

-(void) presentSplitPlaceholder
{
    // only show placeholder if we use a split view
    if(!self.splitViewController.collapsed)
    {
        DDLogVerbose(@"Presenting Chat Placeholder...");
        UIViewController* detailsViewController = [[SwiftuiInterface new] makeViewWithName:@"ChatPlaceholder"];
        [self showDetailViewController:detailsViewController sender:self];
    }
    [MLNotificationManager sharedInstance].currentContact = nil;
}

-(void) showNotificationSettings
{
    [self dismissCompleteViewChainWithAnimation:NO andCompletion:^{
        UIViewController* view = [[SwiftuiInterface new] makeViewWithName:@"ActiveChatsNotificationSettings"];
        view.ml_disposeCallback = ^{
            [self sheetDismissed];
        };
        [self presentViewController:view animated:YES completion:nil];
    }];
}

-(void) prependGeneralSettings
{
    prependToViewQueue((^(PMKResolver resolve) {
        UIViewController* view = [[SwiftuiInterface new] makeViewWithName:@"ActiveChatsGeneralSettings"];
        view.ml_disposeCallback = ^{
            [self sheetDismissed];
        };
        [self dismissCompleteViewChainWithAnimation:NO andCompletion:^{
            [self presentViewController:view animated:YES completion:^{resolve(nil);}];
        }];
    }));
}

-(void) prependOneClickRegistration
{
    prependToViewQueue((^(PMKResolver resolve) {
        UIViewController* view = [[SwiftuiInterface new] makeViewWithName:@"OneClickRegistration"];
        view.ml_disposeCallback = ^{
            [self sheetDismissed];
        };
        [self dismissCompleteViewChainWithAnimation:NO andCompletion:^{
            [self presentViewController:view animated:YES completion:^{resolve(nil);}];
        }];
    }));
}

-(void) showGeneralSettings
{
    appendToViewQueue((^(PMKResolver resolve) {
        UIViewController* view = [[SwiftuiInterface new] makeViewWithName:@"ActiveChatsGeneralSettings"];
        view.ml_disposeCallback = ^{
            [self sheetDismissed];
        };
        [self dismissCompleteViewChainWithAnimation:NO andCompletion:^{
            [self presentViewController:view animated:YES completion:^{resolve(nil);}];
        }];
    }));
}

-(void) showSettings
{
    appendToViewQueue((^(PMKResolver resolve) {
        [self performSegueWithIdentifier:@"showSettings" sender:self];
        resolve(nil);
    }));
}

-(void) showCallContactNotFoundAlert:(NSString*) jid
{
    UIAlertController* messageAlert = [UIAlertController alertControllerWithTitle:NSLocalizedString(@"Contact not found", @"") message:[NSString stringWithFormat:NSLocalizedString(@"You tried to call contact '%@' but this contact could not be found in your contact list.", @""), jid] preferredStyle:UIAlertControllerStyleAlert];
    [messageAlert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"Close", @"") style:UIAlertActionStyleCancel handler:^(UIAlertAction* action __unused) {}]];
    [self dismissCompleteViewChainWithAnimation:NO andCompletion:^{
        [self presentViewController:messageAlert animated:NO completion:nil];
    }];
}

-(void) callContact:(MLContact*) contact withCallType:(MLCallType) callType
{
    MonalAppDelegate* appDelegate = (MonalAppDelegate *)[[UIApplication sharedApplication] delegate];
    MLCall* activeCall = [appDelegate.voipProcessor getActiveCallWithContact:contact];
    if(activeCall != nil)
        [self presentCall:activeCall];
    else
        [self presentCall:[appDelegate.voipProcessor initiateCallWithType:callType toContact:contact]];
}

-(void) callContact:(MLContact*) contact withUIKitSender:(_Nullable id) sender
{
    MonalAppDelegate* appDelegate = (MonalAppDelegate *)[[UIApplication sharedApplication] delegate];
    MLCall* activeCall = [appDelegate.voipProcessor getActiveCallWithContact:contact];
    if(activeCall != nil)
        [self presentCall:activeCall];
    else
    {
        //isaCloud: on iPhone with iOS 26+ the call type is picked in a bottom sheet (CallTypeSheet); other devices keep the alert below
        if(@available(iOS 26, *))
        {
            if([UIDevice currentDevice].userInterfaceIdiom == UIUserInterfaceIdiomPhone)
            {
                __weak typeof(self) weakSelf = self;
                UIViewController* callTypeSheet = [[SwiftuiInterface new] makeCallTypeSheetWithChoose:^(NSUInteger callType) {
                    [weakSelf dismissViewControllerAnimated:YES completion:^{
                        [weakSelf presentCall:[appDelegate.voipProcessor initiateCallWithType:(MLCallType) callType toContact:contact]];
                    }];
                } cancel:^{
                    [weakSelf dismissViewControllerAnimated:YES completion:nil];
                }];
                [self presentViewController:callTypeSheet animated:YES completion:nil];
                return;
            }
        }
        UIAlertController* alert = [UIAlertController alertControllerWithTitle:NSLocalizedString(@"Call Type", @"") message:NSLocalizedString(@"What call do you want to place?", @"") preferredStyle:UIAlertControllerStyleActionSheet];
        [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"🎵 Audio", @"") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [self dismissViewControllerAnimated:YES completion:nil];
            [self presentCall:[appDelegate.voipProcessor initiateCallWithType:MLCallTypeAudio toContact:contact]];
        }]];
        [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"🎥 Video", @"") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [self dismissViewControllerAnimated:YES completion:nil];
            [self presentCall:[appDelegate.voipProcessor initiateCallWithType:MLCallTypeVideo toContact:contact]];
        }]];
        [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"Cancel", @"") style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) {
            [self dismissViewControllerAnimated:YES completion:nil];
        }]];
        UIPopoverPresentationController* popPresenter = [alert popoverPresentationController];
        if(sender != nil)
            popPresenter.sourceItem = sender;
        else
            popPresenter.sourceView = self.view;
        [self presentViewController:alert animated:YES completion:nil];
    }
}

-(void) presentAccountPickerForContacts:(NSArray<MLContact*>*) contacts andCallType:(MLCallType) callType
{
    [self dismissCompleteViewChainWithAnimation:NO andCompletion:^{
        UIViewController* accountPickerController = [[SwiftuiInterface new] makeAccountPickerForContacts:contacts andCallType:callType];
        accountPickerController.ml_disposeCallback = ^{
            [self sheetDismissed];
        };
        [self presentViewController:accountPickerController animated:YES completion:^{}];
    }];
}

-(void) presentCall:(MLCall*) call
{
    [self dismissCompleteViewChainWithAnimation:NO andCompletion:^{
        UIViewController* callViewController = [[SwiftuiInterface new] makeCallScreenForCall:call];
        callViewController.modalPresentationStyle = UIModalPresentationFullScreen;
        [self presentViewController:callViewController animated:NO completion:^{}];
    }];
}

//isaCloud: the search is gone: now a chat chosen in it can be opened
-(void) didDismissSearchController:(UISearchController*) searchController
{
    //isaCloud: the news item comes back with the list
    [self isaCloudUpdateNewsHeader];
    if(self.openAfterSearchDismissed != nil)
        self.openAfterSearchDismissed();
}

//isaCloud: the search is on: the news item goes away while the results are shown
-(void) didPresentSearchController:(UISearchController*) searchController
{
    [self isaCloudUpdateNewsHeader];
}

-(void) updateSearchResultsForSearchController:(UISearchController*) searchController
{
    [self.chatListSearch updateWithQuery:searchController.searchBar.text ?: @""];
}

-(void) presentChatWithContact:(MLContact*) contact
{
    return [self presentChatWithContact:contact andCompletion:nil];
}

-(void) presentChatWithContact:(MLContact*) contact andCompletion:(monal_id_block_t _Nullable) completion
{
    DDLogVerbose(@"presenting chat with contact: %@, stacktrace: %@", contact, [NSThread callStackSymbols]);
    [HelperTools dispatchAsync:YES reentrantOnQueue:dispatch_get_main_queue() withBlock:^{
        [self dismissCompleteViewChainWithAnimation:YES andCompletion:^{
            // only open contact chat when it is not opened yet (needed for opening via notifications and for macOS)
            if([contact isEqualToContact:[MLNotificationManager sharedInstance].currentContact])
            {
                // make sure the already open chat is reloaded and return
                [[MLNotificationQueue currentQueue] postNotificationName:kMonalRefresh object:nil userInfo:nil];
                if(completion != nil)
                    completion(@YES);
                return;
            }
            
            // clear old chat before opening a new one (but not for splitView == YES)
            if(self.splitViewController.collapsed)
                [self.navigationController popViewControllerAnimated:NO];
            
            // show placeholder if contact is nil, open chat otherwise
            if(contact == nil)
            {
                [self presentSplitPlaceholder];
                if(completion != nil)
                    completion(@NO);
                return;
            }
            
            //this will open the chat
            monal_void_block_t presentator = ^{
                NSNumber* jumpToHistoryId = self.jumpToHistoryIdOfNextChat;
                self.jumpToHistoryIdOfNextChat = nil;
                UIViewController* chatView = [[SwiftuiInterface new] makeChatViewFor:contact atMessage:jumpToHistoryId];
                chatView.ml_disposeCallback = ^{
                    [self sheetDismissed];
                };
                [self scrollToContact:contact];
                [self showDetailViewController:chatView sender:self];
            };
            
            //open chat (make sure we have an active buddy for it and add it to our ui, if needed)
            //but don't animate this if the contact is already present in our list
            [[DataLayer sharedInstance] addActiveBuddies:contact.contactJid forAccount:contact.accountID];
            if([[self getChatArrayForSection:pinnedChats] containsObject:contact] || [[self getChatArrayForSection:unpinnedChats] containsObject:contact])
            {
                if([[HelperTools defaultsDB] boolForKey:@"showNewChatView"])
                    presentator();
                else
                {
                    [self scrollToContact:contact];
                    [self performSegueWithIdentifier:@"showConversation" sender:contact];
                }
                if(completion != nil)
                    completion(@YES);
            }
            else
            {
                [self insertOrMoveContact:contact completion:^(BOOL finished __unused) {
                    if([[HelperTools defaultsDB] boolForKey:@"showNewChatView"])
                        presentator();
                    else
                    {
                        [self scrollToContact:contact];
                        [self performSegueWithIdentifier:@"showConversation" sender:contact];
                    }
                    if(completion != nil)
                        completion(@YES);
                }];
            }
        }];
    }];
}

/*
 * return YES if no enabled account was found && a alert will open
 */
-(BOOL) showAccountNumberWarningIfNeeded
{
    // Only open contacts list / roster if at least one account is enabled
    if([[DataLayer sharedInstance] enabledAccountCnts].intValue == 0) {
        // Show warning
        UIAlertController* alert = [UIAlertController alertControllerWithTitle:NSLocalizedString(@"No enabled account found", @"") message:NSLocalizedString(@"Please add a new account under settings first. If you already added your account you may need to enable it under settings", @"") preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"Close", @"") style:UIAlertActionStyleDefault handler:^(UIAlertAction* action __unused) {
            [alert dismissViewControllerAnimated:YES completion:nil];
        }]];
        [self presentViewController:alert animated:YES completion:nil];
        return YES;
    }
    return NO;
}

-(BOOL) shouldPerformSegueWithIdentifier:(NSString*) identifier sender:(id) sender
{
    return YES;
}

//this is needed to prevent segues invoked programmatically
-(void) performSegueWithIdentifier:(NSString*) identifier sender:(id) sender
{
    [super performSegueWithIdentifier:identifier sender:sender];
}

-(void) prepareForSegue:(UIStoryboardSegue*) segue sender:(id) sender
{
    DDLogInfo(@"Got segue identifier '%@'", segue.identifier);
    
    if([segue.identifier isEqualToString:@"showConversation"])
    {
        UINavigationController* nav = segue.destinationViewController;
        chatViewController* chatVC = (chatViewController*)nav.topViewController;
        UIBarButtonItem* barButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"" style:UIBarButtonItemStylePlain target:nil action:nil];
        self.navigationItem.backBarButtonItem = barButtonItem;
        [chatVC setupWithContact:sender];
    }
    
    if([segue.identifier isEqualToString:@"showDetails"])
    {
        UIViewController* detailsViewController = [[SwiftuiInterface new] makeContactDetails:sender];
        detailsViewController.ml_disposeCallback = ^{
            [self sheetDismissed];
        };
        [self presentViewController:detailsViewController animated:YES completion:^{}];
    }
}

-(void) updateSizeClass {
    self.sizeClass.horizontal = self.view.traitCollection.horizontalSizeClass;
}

-(NSMutableArray*) getChatArrayForSection:(size_t) section
{
    NSMutableArray* chatArray = nil;
    if(section == pinnedChats) {
        chatArray = self.pinnedContacts;
    } else if(section == unpinnedChats) {
        chatArray = self.unpinnedContacts;
    }
    return chatArray;
}
#pragma mark - tableview datasource

-(NSInteger) numberOfSectionsInTableView:(UITableView *)tableView
{
    return activeChatsViewControllerSectionCnt;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
    if(section == pinnedChats) {
        return [self.pinnedContacts count];
    } else if(section == unpinnedChats) {
        return [self.unpinnedContacts count];
    } else {
        return 0;
    }
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
    MLContactCell* cell = (MLContactCell*)[tableView dequeueReusableCellWithIdentifier:@"ContactCell" forIndexPath:indexPath];

    MLContact* chatContact = nil;
    // Select correct contact array
    if(indexPath.section == pinnedChats)
        chatContact = [self.pinnedContacts objectAtIndex:indexPath.row];
    else
        chatContact = [self.unpinnedContacts objectAtIndex:indexPath.row];
    
    // Display msg draft or last msg
    MLMessage* messageRow = [[DataLayer sharedInstance] lastMessageForContact:chatContact.contactJid forAccount:chatContact.accountID];

    [cell initCell:chatContact withLastMessage:messageRow];
    [cell showAccountJid:_accountJids[chatContact.accountID]];

    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    
    // Highlight the selected chat
    if([MLNotificationManager sharedInstance].currentContact != nil && [chatContact isEqual:[MLNotificationManager sharedInstance].currentContact])
    {
        cell.backgroundColor = [UIColor lightGrayColor];
        cell.statusText.textColor = [UIColor whiteColor];
    }
    else
    {
        cell.backgroundColor = [UIColor clearColor];
        //isaCloud: this runs after initCell, so it is the one that decides the preview color (a highlighted chat gets
        //the near black of the bold preview instead of the usual light gray)
        cell.statusText.textColor = cell.previewHighlighted ? [MLContactCell previewHighlightColor] : [UIColor lightGrayColor];
    }

    return cell;
}


#pragma mark - tableview delegate

-(CGFloat) tableView:(UITableView*) tableView heightForRowAtIndexPath:(NSIndexPath*) indexPath
{
    //isaCloud: room for the account's jid under the name while there is more than one account;
    //the rows are 12 pt taller than the original ones (60 pt) so the chats are not squeezed together: the avatar and the
    //texts are centered in the row, so only the height has to change
    return _accountJids != nil ? 86.0f : 72.0f;
}

-(NSString*) tableView:(UITableView*) tableView titleForDeleteConfirmationButtonForRowAtIndexPath:(NSIndexPath*) indexPath
{
    return NSLocalizedString(@"Archive chat", @"");
}

-(BOOL) tableView:(UITableView*) tableView canEditRowAtIndexPath:(NSIndexPath*) indexPath
{
    return YES;
}

-(BOOL)tableView:(UITableView*) tableView shouldIndentWhileEditingRowAtIndexPath:(NSIndexPath*) indexPath
{
    return YES;
}

-(void)tableView:(UITableView*) tableView commitEditingStyle:(UITableViewCellEditingStyle) editingStyle forRowAtIndexPath:(NSIndexPath*) indexPath
{
    if (editingStyle == UITableViewCellEditingStyleDelete) {
        MLContact* contact = nil;
        // Delete contact from view
        if(indexPath.section == pinnedChats) {
            contact = [self.pinnedContacts objectAtIndex:indexPath.row];
            [self.pinnedContacts removeObjectAtIndex:indexPath.row];
        } else {
            contact = [self.unpinnedContacts objectAtIndex:indexPath.row];
            [self.unpinnedContacts removeObjectAtIndex:indexPath.row];
        }
        [self.chatListTable deleteRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationAutomatic];
        //isaCloud: archive the chat in db: its activechats row stays (pinned and lastMessageTime survive) and its messages stay unread
        [[DataLayer sharedInstance] archiveBuddy:contact.contactJid forAccount:contact.accountID];
        //isaCloud: remove the delivered notifications of the chat, without marking its messages as read
        [[MLNotificationManager sharedInstance] removeDeliveredNotificationsForContact:contact];
        //isaCloud: every MLContact of this chat (the contacts list, open details) rereads the db and shows "Archived" right away
        [[MLNotificationQueue currentQueue] postNotificationName:kMonalContactRefresh object:contact.account userInfo:@{@"contact": contact}];
        [self refreshDisplay];
        //isaCloud: update the badge (the archived chat does not count anymore)
        [[MLNotificationQueue currentQueue] postNotificationName:kMonalUpdateUnread object:nil];
        // open placeholder
        [self presentChatWithContact:nil];
    }
}

-(void) tableView:(UITableView*) tableView didSelectRowAtIndexPath:(NSIndexPath*) indexPath
{
    MLContact* selected = nil;
    if(indexPath.section == pinnedChats) {
        selected = self.pinnedContacts[indexPath.row];
    } else {
        selected = self.unpinnedContacts[indexPath.row];
    }
    [self presentChatWithContact:selected];
}

-(void) tableView:(UITableView*) tableView accessoryButtonTappedForRowWithIndexPath:(NSIndexPath*) indexPath
{
    MLContact* selected = nil;
    if(indexPath.section == pinnedChats) {
        selected = self.pinnedContacts[indexPath.row];
    } else {
        selected = self.unpinnedContacts[indexPath.row];
    }
    UIViewController* detailsViewController = [[SwiftuiInterface new] makeContactDetails:selected];
    detailsViewController.ml_disposeCallback = ^{
        [self sheetDismissed];
    };
    [self presentViewController:detailsViewController animated:YES completion:^{}];
}


#pragma mark - empty data set

-(void) viewWillTransitionToSize:(CGSize) size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>) coordinator
{
    //DDLogError(@"Transitioning to size: %@", NSStringFromCGSize(size));
    [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
}


-(UIImage*) imageForEmptyDataSet:(UIScrollView*) scrollView
{
    //isaCloud: with the filters on, the empty state is just the title (the manual layout below expects the full "no conversations
    //yet" block and scaled the image to the whole screen)
    if([self chatListFiltersActive])
        return nil;
    int orientation;
    if(self.tableView.frame.size.height > self.tableView.frame.size.width)
    {
        orientation = 1;        //portrait
        _portraitTop = self.navigationController.navigationBar.frame.size.height;
    }
    else
    {
        orientation = 2;        //landscape
        _landscapeTop = self.navigationController.navigationBar.frame.size.height;
    }
    if(_startedOrientation == 0)
        _startedOrientation = orientation;

    //DDLogError(@"started orientation: %@", _startedOrientation == 1 ? @"portrait" : @"landscape");
    //DDLogError(@"current orientation: %@", orientation == 1 ? @"portrait" : @"landscape");
    
    DZNEmptyDataSetView* emptyDataSetView = self.tableView.emptyDataSetView;
    CGRect headerFrame = self.navigationController.navigationBar.frame;
    CGRect tableFrame = self.tableView.frame;
    //CGRect contentFrame = emptyDataSetView.contentView.frame;
    //DDLogError(@"headerFrame: %@", NSStringFromCGRect(headerFrame));
    //DDLogError(@"tableFrame: %@", NSStringFromCGRect(tableFrame));
    //DDLogError(@"contentFrame: %@", NSStringFromCGRect(contentFrame));
    tableFrame.size.height *= 0.5;
    
    //started in landscape, moved to portrait
    if(_startedOrientation == 2 && orientation == 1)
    {
        tableFrame.origin.y += headerFrame.size.height - _landscapeTop - _portraitTop;
    }
    //started in portrait, moved to landscape
    else if(_startedOrientation == 1 && orientation == 2)
    {
        tableFrame.origin.y += (_portraitTop + _landscapeTop * 2);
        tableFrame.size.height -= _portraitTop;
    }
    //started in any orientation, moved to same orientation (or just started)
    else
    {
        tableFrame.origin.y += headerFrame.size.height;
    }
    
    //isaCloud: the empty view may not have built its subviews yet (a filter can empty the list on the first layout);
    //building the constraints dictionary with a nil view throws and killed the app
    if(emptyDataSetView.imageView == nil || emptyDataSetView.titleLabel == nil || emptyDataSetView.detailLabel == nil)
    {
        if(self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark)
            return [UIImage imageNamed:ACImageNameChatDark];
        return [UIImage imageNamed:ACImageNameChat];
    }
    emptyDataSetView.contentView.frame = tableFrame;
    emptyDataSetView.imageView.frame = tableFrame;
    [emptyDataSetView.contentView addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"V:|[imageView]-(32@750)-[titleLabel]-(16@750)-[detailLabel]|" options:0 metrics:nil views:@{
        @"imageView": emptyDataSetView.imageView,
        @"titleLabel": emptyDataSetView.titleLabel,
        @"detailLabel": emptyDataSetView.detailLabel,
    }]];
    emptyDataSetView.imageView.translatesAutoresizingMaskIntoConstraints = YES;
    if(self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark)
        return [UIImage imageNamed:ACImageNameChatDark];
    return [UIImage imageNamed:ACImageNameChat];
    
    /*
    DZNEmptyDataSetView* emptyDataSetView = self.chatListTable.emptyDataSetView;
    CGRect headerFrame = self.navigationController.navigationBar.frame;
    CGRect tableFrame = self.chatListTable.frame;
    CGRect contentFrame = emptyDataSetView.contentView.frame;
    DDLogError(@"headerFrame: %@", NSStringFromCGRect(headerFrame));
    DDLogError(@"tableFrame: %@", NSStringFromCGRect(tableFrame));
    DDLogError(@"contentFrame: %@", NSStringFromCGRect(contentFrame));
    if(tableFrame.size.height > tableFrame.size.width)
    {
        DDLogError(@"height is bigger");
        tableFrame.size.height *= 0.5;
        tableFrame.origin.y += headerFrame.size.height;
    }
    else
    {
        DDLogError(@"width is bigger");
        tableFrame.size.height *= 2.0;
    }
    //tableFrame.size.height *= (tableFrame.size.width / tableFrame.size.height);
    emptyDataSetView.imageView.frame = tableFrame;
    emptyDataSetView.contentView.frame = tableFrame;
    [emptyDataSetView.contentView addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"V:|[imageView]-(48@750)-[titleLabel]-(16@750)-[detailLabel]|" options:0 metrics:nil views:@{
        @"imageView": emptyDataSetView.imageView,
        @"titleLabel": emptyDataSetView.titleLabel,
        @"detailLabel": emptyDataSetView.detailLabel,
    }]];
    emptyDataSetView.imageView.translatesAutoresizingMaskIntoConstraints = YES;
    return [UIImage imageNamed:ACImageNameChat];
    */
}

-(CGFloat) spaceHeightForEmptyDataSet:(UIScrollView*) scrollView
{
    return 480.0f;
}

-(NSAttributedString*) titleForEmptyDataSet:(UIScrollView*) scrollView
{
    //isaCloud: with the filters on, say why the list is empty instead of showing the "no conversations yet" text
    NSString* text;
    if([ActiveChatsViewController hiddenChatListAccountIDs].count > 0)
        text = NSLocalizedString(@"No conversations in the visible accounts", @"");
    else
        text = [self chatListFiltersActive] ? NSLocalizedString(@"No conversations with these filters", @"") : NSLocalizedString(@"No active conversations", @"");
    
    NSDictionary* attributes = @{NSFontAttributeName: [UIFont boldSystemFontOfSize:18.0f],
                                 NSForegroundColorAttributeName: (self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark ? [UIColor whiteColor] : [UIColor blackColor])};
    
    return [[NSAttributedString alloc] initWithString:text attributes:attributes];
}

- (NSAttributedString*)descriptionForEmptyDataSet:(UIScrollView*) scrollView
{
    //isaCloud: with the filters on, the title already explains the empty list
    if([self chatListFiltersActive])
        return nil;
    NSString* text = NSLocalizedString(@"When you start a conversation\nwith someone, they will\nshow up here.", @"");
    
    NSMutableParagraphStyle* paragraph = [NSMutableParagraphStyle new];
    paragraph.lineBreakMode = NSLineBreakByWordWrapping;
    paragraph.alignment = NSTextAlignmentCenter;
    
    NSDictionary* attributes = @{NSFontAttributeName: [UIFont systemFontOfSize:14.0f],
                                 NSForegroundColorAttributeName: (self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark ? [UIColor whiteColor] : [UIColor blackColor]),
                                 NSParagraphStyleAttributeName: paragraph};
    
    return [[NSAttributedString alloc] initWithString:text attributes:attributes];
}

-(UIColor*) backgroundColorForEmptyDataSet:(UIScrollView*) scrollView
{
    return [UIColor colorNamed:ACColorNameChats];
}

-(BOOL) emptyDataSetShouldDisplay:(UIScrollView*) scrollView
{
    //isaCloud: with the news item on top, the item is the first thing of the list: the empty state would cover it
    if(_chatListNewsView != nil && self.chatListTable.tableHeaderView == _chatListNewsView)
        return NO;
    BOOL toreturn = (self.unpinnedContacts.count == 0 && self.pinnedContacts.count == 0) ? YES : NO;
    if(toreturn)
    {
        // A little trick for removing the cell separators
        self.tableView.tableFooterView = [UIView new];
    }
    return toreturn;
}

#pragma mark - mac menu

-(void) showContacts:(id) sender { // function definition for @selector
    [self showContacts];
}

-(void) showContacts
{
    if([self showAccountNumberWarningIfNeeded]) {
        return;
    }

    appendToViewQueue((^(PMKResolver resolve) {
        contactCompletion callback = ^(MLContact* selectedContact) {
            DDLogVerbose(@"Got selected contact from contactlist ui: %@", selectedContact);
            [self presentChatWithContact:selectedContact];
        };

        UIViewController* contactsView = [[SwiftuiInterface new] makeContactsViewWithDismisser: callback onButton: self.composeButton];
        //isaCloud: the contact list opens right away, without the system animation (closing is still animated)
        [self presentViewController:contactsView animated:NO completion:^{resolve(nil);}];
    }));
}

//we can not call this var "completion" because then some dumb comiler check kicks in and tells us "completion handler is never called"
//which is plainly wrong. "callback" on the other hand doesn't seem to be a word in the objc compiler's "bad words" dictionary,
//so this makes it compile again
-(void) showRegisterWithUsername:(NSString*) username onHost:(NSString*) host withToken:(NSString*) token usingCompletion:(monal_id_block_t) callback
{
    [self showRegisterWithUsername:username onHost:host withToken:token isaCloudSupervised:NO usingCompletion:callback];
}

//isaCloud supervision: isaCloudSupervised makes the register screen generate the password itself and never show it
-(void) showRegisterWithUsername:(NSString*) username onHost:(NSString*) host withToken:(NSString*) token isaCloudSupervised:(BOOL) isaCloudSupervised usingCompletion:(monal_id_block_t) callback
{
    prependingReplaceOnViewQueue(MLViewIDWelcomeLoginView, MLViewIDRegisterView, (^(PMKResolver resolve) {
        UIViewController* registerViewController = [[SwiftuiInterface new] makeAccountRegistration:@{
            @"host": nilWrapper(host),
            @"username": nilWrapper(username),
            @"token": nilWrapper(token),
            @"isaCloudSupervised": @(isaCloudSupervised),
            @"completion": nilDefault(callback, (^(id accountID) {
                DDLogWarn(@"Dummy reg completion called for accountID: %@", accountID);
            })),
        }];
        registerViewController.ml_disposeCallback = ^{
            [self sheetDismissed];
        };
        [self dismissCompleteViewChainWithAnimation:NO andCompletion:^{
            [self presentViewController:registerViewController animated:YES completion:^{resolve(nil);}];
        }];
    }));
}

-(void) showDetails
{
    appendToViewQueue((^(PMKResolver resolve) {
        if([MLNotificationManager sharedInstance].currentContact != nil)
        {
            UIViewController* detailsViewController = [[SwiftuiInterface new] makeContactDetails:[MLNotificationManager sharedInstance].currentContact];
            detailsViewController.ml_disposeCallback = ^{
                [self sheetDismissed];
            };
            [self dismissCompleteViewChainWithAnimation:NO andCompletion:^{
                [self presentViewController:detailsViewController animated:YES completion:^{resolve(nil);}];
            }];
        }
        else
            resolve(nil);
    }));
}

-(void) deleteConversation
{
    for(size_t section = pinnedChats; section < activeChatsViewControllerSectionCnt; section++)
    {
        NSMutableArray* curContactArray = [self getChatArrayForSection:section];
        // check if contact is already displayed -> get coresponding indexPath
        [curContactArray enumerateObjectsUsingBlock:^(id  _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop __unused) {
            MLContact* rowContact = (MLContact*)obj;
            if([rowContact isEqualToContact:[MLNotificationManager sharedInstance].currentContact])
            {
                [self tableView:self.chatListTable commitEditingStyle:UITableViewCellEditingStyleDelete forRowAtIndexPath:[NSIndexPath indexPathForRow:idx inSection:section]];
                // remove contact from activechats table
                [self refreshDisplay];
                // open placeholder
                [self presentChatWithContact:nil];
                return;
            }
        }];
    }
}

-(NSMutableArray*) getCurrentViewControllerHierarchy
{
    MonalAppDelegate* appDelegate = (MonalAppDelegate *)[[UIApplication sharedApplication] delegate];
    UIViewController* rootViewController = appDelegate.window.rootViewController;
    NSMutableArray* viewControllers = [NSMutableArray new];
    while(rootViewController.presentedViewController)
    {
        [viewControllers addObject:rootViewController.presentedViewController];
        rootViewController = rootViewController.presentedViewController;
    }
    return [[[viewControllers reverseObjectEnumerator] allObjects] mutableCopy];
}

-(void) dismissCompleteViewChainWithAnimation:(BOOL) animation andCompletion:(monal_void_block_t _Nullable) completion
{
    NSMutableArray* viewControllers = [self getCurrentViewControllerHierarchy];
    DDLogVerbose(@"Dismissing view controller hierarchy: %@", viewControllers);
    [self dismissRecursorWithViewControllers:viewControllers animation:animation andCompletion:completion];
}

-(void) dismissRecursorWithViewControllers:(NSMutableArray*) viewControllers animation:(BOOL) animation andCompletion:(monal_void_block_t _Nullable) completion
{
    if([viewControllers count] > 0)
    {
        UIViewController* viewController = viewControllers[0];
        [viewControllers removeObjectAtIndex:0];
        DDLogVerbose(@"Dismissing: %@", viewController);
        [viewController dismissViewControllerAnimated:animation completion:^{
            [self dismissRecursorWithViewControllers:viewControllers animation:animation andCompletion:completion];
        }];
    }
    else
    {
        DDLogVerbose(@"View chain completely dismissed...");
        completion();
    }
}

-(chatViewController* _Nullable) currentChatView
{
    //TODO: this has to be adapted to the new chatui
    if([[HelperTools defaultsDB] boolForKey:@"showNewChatView"])
        return nil;
    
    NSArray* controllers = ((UINavigationController*)self.splitViewController.viewControllers[0]).viewControllers;
    chatViewController* chatView = nil;
    if(controllers.count > 1)
        chatView = [((UINavigationController*)controllers[1]).viewControllers firstObject];
    if(![chatView isKindOfClass:NSClassFromString(@"chatViewController")])
        chatView = nil;
    return chatView;
}

-(void) scrollToContact:(MLContact*) contact
{
    __block NSIndexPath* indexPath = nil;
    for(size_t section = pinnedChats; section < activeChatsViewControllerSectionCnt && !indexPath; section++) {
        NSMutableArray* curContactArray = [self getChatArrayForSection:section];

        // get indexPath
        [curContactArray enumerateObjectsUsingBlock:^(id  _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
            MLContact* rowContact = (MLContact*)obj;
            if([rowContact isEqualToContact:contact])
            {
                indexPath = [NSIndexPath indexPathForRow:idx inSection:section];
                *stop = YES;
            }
        }];
    }
    [self.chatListTable selectRowAtIndexPath:indexPath animated:NO scrollPosition:UITableViewScrollPositionNone];
}

@end
