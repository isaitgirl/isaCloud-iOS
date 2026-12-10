//
//  MLContactCell.m
//  Monal
//
//  Created by Anurodh Pokharel on 7/7/13.
//
//

#import "MLContactCell.h"
#import <monalxmpp/MLConstants.h>
#import <monalxmpp/MLContact.h>
#import <monalxmpp/MLMessage.h>
#import <monalxmpp/DataLayer.h>
#import "MLXEPSlashMeHandler.h"
#import <monalxmpp/HelperTools.h>
#import <monalxmpp/MLXMPPManager.h>
#import <monalxmpp/xmpp.h>
#import <monalxmpp/MLImageManager.h>
#import <monalxmpp/MLFiletransferInfo.h>
#import <QuartzCore/QuartzCore.h>
#import <Monal-Swift.h>

@interface MLContactCell()

@end

@implementation MLContactCell
{
    //isaCloud: the jid of the account this chat belongs to, under the name, while more than one account is enabled
    UILabel* _accountJid;
    //isaCloud: the little person icon before the account jid, the same one the contacts list shows
    UIImageView* _accountIcon;
    //isaCloud: the "@" shown before the notification-type bell when the chat has unread notifications/mentions
    UILabel* _atMark;
    //isaCloud: the status icon of my last message (sent, delivered, read...), first in the row at the right of the preview line
    UIImageView* _sendStatus;
    //isaCloud: cached result of the pink/gray badge rule, computed once per cell update (it queries the database for mentions)
    BOOL _badgeIsGray;
    //isaCloud: whether the next preview text should be highlighted (pink counter: notification or mention)
    BOOL _previewHighlight;
    NSLayoutConstraint* _statusTopConstraint;
    //isaCloud: the colored strip on the left edge that tells the type of chat (1:1, group, channel)
    CALayer* _typeStripe;
    UIColor* _typeStripeColor;
    //isaCloud: the "@" and the bell icons and the unread counter, in a row at the right of the preview line
    UIStackView* _trailingAccessories;
    //isaCloud: the xib constraint that ties the preview to the right margin, deactivated for the row above
    NSLayoutConstraint* _statusTrailingMarginConstraint;
    //isaCloud: the counter's width, from the width of its number (see setCount:)
    NSLayoutConstraint* _badgeWidthConstraint;
}

-(void) awakeFromNib
{
    [super awakeFromNib];
    
    //isaCloud: created in code to not touch the xib; the status label is moved down by its top constraint when the line is shown
    _accountJid = [UILabel new];
    _accountJid.translatesAutoresizingMaskIntoConstraints = NO;
    _accountJid.font = [UIFont systemFontOfSize:12];
    //a bit darker than the last message preview (light gray, set by the chat list), in light and dark mode
    _accountJid.textColor = [UIColor colorWithDynamicProvider:^UIColor*(UITraitCollection* traits) {
        return [UIColor colorWithWhite:traits.userInterfaceStyle == UIUserInterfaceStyleDark ? 0.55 : 0.4 alpha:1.0];
    }];
    _accountJid.lineBreakMode = NSLineBreakByTruncatingMiddle;
    _accountJid.hidden = YES;
    [self.contentView addSubview:_accountJid];
    //a template image tinted with the text color (a symbol inside the text would be drawn black)
    _accountIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"person.crop.circle" withConfiguration:[UIImageSymbolConfiguration configurationWithFont:_accountJid.font]]];
    _accountIcon.translatesAutoresizingMaskIntoConstraints = NO;
    _accountIcon.tintColor = _accountJid.textColor;
    _accountIcon.contentMode = UIViewContentModeScaleAspectFit;
    _accountIcon.hidden = YES;
    [self.contentView addSubview:_accountIcon];
    [NSLayoutConstraint activateConstraints:@[
        [_accountIcon.leadingAnchor constraintEqualToAnchor:self.displayName.leadingAnchor],
        [_accountIcon.centerYAnchor constraintEqualToAnchor:_accountJid.centerYAnchor],
        [_accountIcon.widthAnchor constraintEqualToConstant:13],
        [_accountIcon.heightAnchor constraintEqualToConstant:13],
        [_accountJid.leadingAnchor constraintEqualToAnchor:_accountIcon.trailingAnchor constant:3],
        [_accountJid.trailingAnchor constraintEqualToAnchor:self.displayName.trailingAnchor],
        [_accountJid.topAnchor constraintEqualToAnchor:self.displayName.bottomAnchor constant:1],
    ]];
    for(NSLayoutConstraint* constraint in self.contentView.constraints)
        if(constraint.firstItem == self.statusText && constraint.firstAttribute == NSLayoutAttributeTop)
            _statusTopConstraint = constraint;
    
    //isaCloud: the "@" that marks a chat with unread notifications/mentions, just before the notification-type bell
    _atMark = [UILabel new];
    _atMark.translatesAutoresizingMaskIntoConstraints = NO;
    _atMark.text = @"@";
    _atMark.font = [UIFont boldSystemFontOfSize:13];
    //isaCloud: the same pink as the notification-type bell
    _atMark.textColor = [UIColor colorNamed:@"isaCloudPink"] ?: [UIColor systemPinkColor];
    _atMark.hidden = YES;

    //isaCloud: the status icon of my last message, 15 pt square; it is hidden when the last message has no status
    _sendStatus = [UIImageView new];
    _sendStatus.contentMode = UIViewContentModeScaleAspectFit;
    _sendStatus.hidden = YES;
    _sendStatus.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [_sendStatus.widthAnchor constraintEqualToConstant:15],
        [_sendStatus.heightAnchor constraintEqualToConstant:15],
    ]];

    //isaCloud: the colored strip on the left edge of the row, drawn with a layer so the cell selection does not hide it
    //(a subview would lose its background color when the cell is highlighted)
    _typeStripe = [CALayer layer];
    [self.contentView.layer addSublayer:_typeStripe];

    //isaCloud: the strip and the pink counter are resolved colors, so they are set again when light/dark changes
    //(registered, not overridden: traitCollectionDidChange: is deprecated since iOS 17)
    __weak typeof(self) weakSelf = self;
    [self registerForTraitChanges:@[UITraitUserInterfaceStyle.class] withHandler:^(id<UITraitEnvironment> environment, UITraitCollection* previousTraitCollection) {
        [weakSelf updateTypeStripe];
        [weakSelf updateBadgeBubble];
    }];

    //isaCloud: the avatar and the pin move 4 pt to the right, to leave room for the strip (the text moves with the avatar)
    for(NSLayoutConstraint* constraint in self.contentView.constraints)
    {
        if(constraint.firstItem == self.userImage && constraint.firstAttribute == NSLayoutAttributeLeading)
            constraint.constant += 4;
        if(constraint.firstItem == self.pinBadge && constraint.firstAttribute == NSLayoutAttributeLeading)
            constraint.constant += 4;
        if(constraint.firstAttribute == NSLayoutAttributeTrailingMargin && constraint.secondItem == self.statusText)
            _statusTrailingMarginConstraint = constraint;
    }

    //isaCloud: the xib constraints of the counter and the bells (counter at the avatar corner, bells centered at the right, the
    //centered name after the counter) stay alive inside the row below, because the content view is still their ancestor:
    //they are removed first, or they fight the row and Auto Layout breaks other constraints (the name disappeared)
    NSMutableArray<NSLayoutConstraint*>* oldAccessoryConstraints = [NSMutableArray new];
    for(NSLayoutConstraint* constraint in self.contentView.constraints)
    {
        for(UIView* view in @[self.badge, self.muteBadge, self.mentionBadge])
            if(constraint.firstItem == view || constraint.secondItem == view)
            {
                [oldAccessoryConstraints addObject:constraint];
                break;
            }
    }
    [NSLayoutConstraint deactivateConstraints:oldAccessoryConstraints];

    //isaCloud: the "@", the bell icons and the unread counter sit in one row at the right of the preview line,
    //so the preview never runs under them; the row hides the views that are hidden, as before
    _trailingAccessories = [UIStackView new];
    _trailingAccessories.translatesAutoresizingMaskIntoConstraints = NO;
    _trailingAccessories.axis = UILayoutConstraintAxisHorizontal;
    _trailingAccessories.alignment = UIStackViewAlignmentCenter;
    _trailingAccessories.spacing = 4;
    [self.contentView addSubview:_trailingAccessories];
    //isaCloud: the status icon is the first item of the row, before the "@"
    [_trailingAccessories addArrangedSubview:_sendStatus];
    [_trailingAccessories addArrangedSubview:_atMark];
    //isaCloud: the bells are gray (the same gray as a counter that does not notify), not the pink accent of the app
    self.mentionBadge.tintColor = UIColor.systemGrayColor;
    self.muteBadge.tintColor = UIColor.systemGrayColor;
    [_trailingAccessories addArrangedSubview:self.mentionBadge];
    [_trailingAccessories addArrangedSubview:self.muteBadge];
    [_trailingAccessories addArrangedSubview:self.badge];
    //each item keeps its own width: with the default hugging (250, lower than the preview's 251) the counter took all the free space
    for(UIView* view in @[_sendStatus, _atMark, self.mentionBadge, self.muteBadge, self.badge])
    {
        [view setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [view setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    }
    [_trailingAccessories setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_trailingAccessories setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [self.statusText setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

    //isaCloud: the preview's old trailing constraint (to the right margin) is replaced by the ones to the row
    _statusTrailingMarginConstraint.active = NO;
    NSLayoutConstraint* statusTrailingPreferred = [self.statusText.trailingAnchor constraintEqualToAnchor:_trailingAccessories.leadingAnchor constant:-6];
    statusTrailingPreferred.priority = UILayoutPriorityDefaultHigh;
    //the row is as narrow as its visible items: without this an empty row (no counter, no bell) had no width of its own and
    //grew to the left, cutting the preview short
    NSLayoutConstraint* accessoriesNarrow = [_trailingAccessories.widthAnchor constraintEqualToConstant:0];
    accessoriesNarrow.priority = 500;
    //the bubble image is 22 pt: the counter keeps that height, and its width comes from its number (see setCount:).
    //Not required, so they do not fight the zero width the row gives to a hidden counter
    NSLayoutConstraint* badgeHeight = [self.badge.heightAnchor constraintEqualToConstant:22];
    badgeHeight.priority = 999;
    _badgeWidthConstraint = [self.badge.widthAnchor constraintEqualToConstant:22];
    _badgeWidthConstraint.priority = 999;
    [NSLayoutConstraint activateConstraints:@[
        [_trailingAccessories.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor],
        [_trailingAccessories.centerYAnchor constraintEqualToAnchor:self.statusText.centerYAnchor],
        accessoriesNarrow,
        badgeHeight,
        _badgeWidthConstraint,
        //the preview ends 6 pt before the row (and never past the right edge), so the icons do not cover it
        [self.statusText.trailingAnchor constraintLessThanOrEqualToAnchor:_trailingAccessories.leadingAnchor constant:-6],
        [self.statusText.trailingAnchor constraintLessThanOrEqualToAnchor:self.contentView.trailingAnchor],
        statusTrailingPreferred,
    ]];
}

-(void) showAccountJid:(NSString* _Nullable) accountJid
{
    if(accountJid.length == 0)
    {
        _accountJid.hidden = YES;
        _accountIcon.hidden = YES;
        _statusTopConstraint.constant = 2;
        return;
    }
    //the line sits next to the name; the last message keeps a bit more distance, below it
    _accountJid.text = accountJid;
    _accountIcon.hidden = NO;
    _accountJid.hidden = NO;
    _statusTopConstraint.constant = 19;
    //without a last message the name is centered: use the top aligned one to leave room for the line
    self.centeredDisplayName.hidden = YES;
    self.displayName.hidden = NO;
}

//isaCloud: the strip color follows the type of chat: 1:1 chats gray, channels pink, any other room blue
-(void) setTypeStripeForContact:(MLContact*) contact
{
    if(!contact.isMuc)
        _typeStripeColor = [UIColor colorNamed:@"isaCloudStripeChat"];
    else if([kMucTypeChannel isEqualToString:contact.mucType])
        _typeStripeColor = [UIColor colorNamed:@"isaCloudStripeChannel"];
    else
        _typeStripeColor = [UIColor colorNamed:@"isaCloudStripeGroup"];
    [self updateTypeStripe];
}

//isaCloud: the layer keeps no dynamic colors, so the color is resolved again for the current light/dark style
-(void) updateTypeStripe
{
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _typeStripe.frame = CGRectMake(0, 0, 4, self.contentView.bounds.size.height);
    _typeStripe.backgroundColor = [_typeStripeColor resolvedColorWithTraitCollection:self.traitCollection].CGColor;
    [CATransaction commit];
}

-(void) layoutSubviews
{
    [super layoutSubviews];
    [self updateTypeStripe];
}

-(void) initCell:(MLContact*) contact withLastMessage:(MLMessage* _Nullable) lastMessage
{
    [self setTypeStripeForContact:contact];
    [self showDisplayName:contact.contactDisplayName];
    [self setPinned:contact.isPinned];
    [self setCount:(long)contact.unreadCount];
    [self setBadgeColorForContact:contact];
    //isaCloud: the highlight has to be known before the preview is built: showStatusText: rewrites the label and would
    //throw away attributes applied afterwards (it compares against the label's own original text)
    _previewHighlight = contact.unreadCount > 0 && !_badgeIsGray;
    [self displayLastMessage:lastMessage forContact:contact];
    
    //isaCloud: the avatar may be decoded in background now, so use the placeholder returned right away and swap it when the
    //real image arrives (without this the reused cell would keep the previous contact's avatar until the decode finished)
    UIImage* immediateIcon = [[MLImageManager sharedInstance] getIconForContact:contact withCompletion:^(UIImage *image) {
        if(image != nil)
            self.userImage.image = image;
    }];
    if(immediateIcon != nil)
        self.userImage.image = immediateIcon;
    
    if(contact.isMuc && contact.isMentionOnly)
    {
        self.muteBadge.hidden = YES;
        self.mentionBadge.hidden = NO;
    }
    else
    {
        self.muteBadge.hidden = !contact.isMuted;
        self.mentionBadge.hidden = YES;
    }
    
    //isaCloud: a pink unread counter (notification or mention) makes the preview bold and puts a "@" before the bell
    [self applyUnreadHighlightForContact:contact];
}

//isaCloud: bold preview + "@" for chats with unread notifications/mentions (the pink counter, not the gray one)
-(void) applyUnreadHighlightForContact:(MLContact*) contact
{
    BOOL highlight = contact.unreadCount > 0 && !_badgeIsGray;
    self.previewHighlighted = highlight;
    //the "@" only makes sense next to the bell that tells the notification type of the chat:
    //without that bell (a normal 1:1 chat, for instance) the bold preview is the only marker
    _atMark.hidden = !(highlight && (!self.muteBadge.hidden || !self.mentionBadge.hidden));
}

//isaCloud: bold and near black (not pure black, so it does not look like the chat name) for a preview of a chat with a pink counter
//isaCloud: the color of a highlighted preview (Isadora's #373736): near black, but not the same as the chat name
+(UIColor*) previewHighlightColor
{
    return [UIColor colorWithRed:0x37/255.0 green:0x37/255.0 blue:0x36/255.0 alpha:1.0];
}

-(void) highlightPreviewText:(NSMutableAttributedString*) text
{
    //isaCloud: only the color changes: bold made the preview look bigger than the chat name on the iPhone
    //the color has to be an attribute: the chat list sets statusText.textColor after configuring the cell (light gray,
    //or white for the selected chat), and a label textColor does not override attributes of the attributed string
    [text addAttribute:NSForegroundColorAttributeName value:[MLContactCell previewHighlightColor] range:NSMakeRange(0, text.length)];
}

-(void) displayLastMessage:(MLMessage* _Nullable) lastMessage forContact:(MLContact*) contact
{
    //isaCloud: the status icon of my last message; it is reset here too, because the cell is reused (lastMessage nil)
    UIImage* statusImage = lastMessage != nil ? [IsaCloudListStatusIcons imageFor:lastMessage] : nil;
    _sendStatus.image = statusImage;
    _sendStatus.hidden = statusImage == nil;

    if(lastMessage)
    {
        if(lastMessage.timestamp)
        {
            self.time.text = [self formattedDateWithSource:lastMessage.timestamp];
            self.time.hidden = NO;
        }
        else
            self.time.hidden = YES;
        
        if(lastMessage.retracted)
        {
            NSString* retractedStatus = NSLocalizedString(@"This message got retracted", @"");
            [self showStatusTextItalic:retractedStatus withItalicRange:NSMakeRange(0, retractedStatus.length)];
            return;
        }
        else if ([lastMessage.messageType isEqualToString:kMessageTypeMessageDraft])
        {
            NSString* draftPreviewPrefix = NSLocalizedString(@"Draft:", @"");
            NSString* draftPreview = [NSString stringWithFormat:@"%@ %@", draftPreviewPrefix, lastMessage.messageText];
            [self showStatusTextItalic:draftPreview withItalicRange:NSMakeRange(0, draftPreviewPrefix.length)];
            return;
        }
        
        NSString* senderOfLastGroupMsg;     // set to nick of sender in a group chat, if this is a group chat (1:1 MUST be nil)
        if(lastMessage.isMuc)
            senderOfLastGroupMsg = lastMessage.contactDisplayName;
        
        if([lastMessage.messageType isEqualToString:kMessageTypeUrl] && [[HelperTools defaultsDB] boolForKey:@"ShowURLPreview"])
            [self showStatusText:NSLocalizedString(@"🔗 A Link", @"") inboundDir:lastMessage.inbound fromUser:senderOfLastGroupMsg];
        else if([lastMessage.messageType isEqualToString:kMessageTypeGeo])
            [self showStatusText:NSLocalizedString(@"📍 A Location", @"") inboundDir:lastMessage.inbound fromUser:senderOfLastGroupMsg];
        else if([lastMessage.messageType isEqualToString:kMessageTypeFiletransfer])
        {
            if(lastMessage.fileInfo.isImage)
                [self showStatusText:NSLocalizedString(@"📷 An Image", @"") inboundDir:lastMessage.inbound fromUser:senderOfLastGroupMsg];
            else if(lastMessage.fileInfo.isAudio)
                [self showStatusText:NSLocalizedString(@"🎵 An Audiomessage", @"") inboundDir:lastMessage.inbound fromUser:senderOfLastGroupMsg];
            else if(lastMessage.fileInfo.isVideo)
                [self showStatusText:NSLocalizedString(@"🎥 A Video", @"") inboundDir:lastMessage.inbound fromUser:senderOfLastGroupMsg];
            else if(lastMessage.fileInfo.isPDF)
                [self showStatusText:NSLocalizedString(@"📄 A Document", @"") inboundDir:lastMessage.inbound fromUser:senderOfLastGroupMsg];
            else
                [self showStatusText:NSLocalizedString(@"📁 A File", @"") inboundDir:lastMessage.inbound fromUser:senderOfLastGroupMsg];
        }
        else
        {
            if([lastMessage.messageText hasPrefix:@"/me "])
            {
                NSString* replacedMessageText = [[MLXEPSlashMeHandler sharedInstance] stringSlashMeWithMessage:lastMessage];
                [self showStatusTextItalic:replacedMessageText withItalicRange:NSMakeRange(0, replacedMessageText.length)];
            }
            else
            {
                //isaCloud: a forwarded text starts with a line like "<arrow> Forwarded": the preview shows it on one line, with the text after it
                //(otherwise only the label would be seen). Same rule as MessageForward.split in the app: a short first line that starts with the arrow.
                NSString* previewText = lastMessage.messageText;
                NSRange lineBreak = [previewText rangeOfString:@"\n"];
                if(lineBreak.location != NSNotFound && lineBreak.location <= 30 && lineBreak.location + 1 < previewText.length
                   && ([previewText hasPrefix:@"\u21AA"] || [previewText hasPrefix:@"\u21B7"] || [previewText hasPrefix:@"\u27A6"]))
                    previewText = [previewText stringByReplacingCharactersInRange:lineBreak withString:@" "];
                [self showStatusText:previewText inboundDir:lastMessage.inbound fromUser:senderOfLastGroupMsg];
            }
        }
    }
    else
    {
        [self showStatusText:nil inboundDir:NO fromUser:nil];
        self.time.hidden = YES;
    }
}

-(void) showStatusText:(NSString *) text inboundDir:(BOOL) inboundDir fromUser:(NSString* _Nullable) fromUser
{
    NSString* statusMessage = @"";
    if(inboundDir == NO)
        statusMessage = [NSString stringWithFormat:@"%@ ", NSLocalizedString(@"Me:", @"Prefix for own messages in chat overview")];
    else if(inboundDir == YES && fromUser != nil && fromUser.length > 0)
        statusMessage = [NSString stringWithFormat:@"%@: ", fromUser];

    // set range of "Me" prefix that should be gray
    NSRange meAttrRange = NSMakeRange(0, statusMessage.length);

    if(text != nil)
    {
        statusMessage = [statusMessage stringByAppendingString:text];
        // set attribute settings
        NSMutableAttributedString* attrStatusText = [[NSMutableAttributedString alloc] initWithString:statusMessage];
        [attrStatusText addAttribute:NSForegroundColorAttributeName value:[UIColor lightGrayColor] range:meAttrRange];

        if(_previewHighlight)
            [self highlightPreviewText:attrStatusText];
        if(![attrStatusText isEqualToAttributedString:self.statusText.originalAttributedText])
        {
            // only update UI if needed
            self.statusText.attributedText = attrStatusText;
            [self setStatusTextLayout:text];
        }
    }
    else
    {
        self.statusText.text = nil;
    }
}

-(void) showStatusTextItalic:(NSString*) text withItalicRange:(NSRange) italicRange
{
    UIFont* italicFont = [UIFont italicSystemFontOfSize:self.statusText.font.pointSize];
    NSMutableAttributedString* italicString = [[NSMutableAttributedString alloc] initWithString:text];
    [italicString addAttribute:NSFontAttributeName value:italicFont range:italicRange];

    if(![italicString isEqualToAttributedString:self.statusText.originalAttributedText])
    {
        self.statusText.attributedText = italicString;
        [self setStatusTextLayout:text];
    }
}

-(void) setStatusTextLayout:(NSString*) text
{
    if(text)
    {
        self.centeredDisplayName.hidden = YES;
        self.displayName.hidden = NO;
        self.statusText.hidden = NO;
    }
    else
    {
        self.centeredDisplayName.hidden = NO;
        self.displayName.hidden=YES;
        self.statusText.hidden=YES;
    }
}

-(void) showDisplayName:(NSString *) name
{
    if(self.displayName && ![self.displayName.text isEqualToString:name])
    {
        self.centeredDisplayName.text = name;
        self.displayName.text = name;
    }
}

-(void) setCount:(long)count
{
    if(count > 0)
    {
        // show number of unread messages
        NSString* title = [NSString stringWithFormat:@"%ld", (long)count];
        [self.badge setTitle:title forState:UIControlStateNormal];
        //isaCloud: a circle for one digit, a pill with 6 pt on each side of the number for more digits
        CGFloat textWidth = ceil([title sizeWithAttributes:@{NSFontAttributeName: self.badge.titleLabel.font}].width);
        _badgeWidthConstraint.constant = MAX(22, textWidth + 12);
        self.badge.hidden = NO;
    }
    else
    {
        // hide number of unread messages
        [self.badge setTitle:@"" forState:UIControlStateNormal];
        self.badge.hidden = YES;
    }
}

//isaCloud: the unread counter is gray when the chat is muted or a mention-only group has no unread mention for us
-(BOOL) shouldShowGrayBadgeForContact:(MLContact*) contact
{
    //a muted chat is always gray, even when one of its unread messages mentions us
    if(contact.isMuted)
        return YES;
    //one to one chats and groups with all notifications are pink
    if(!(contact.isMuc && contact.isMentionOnly))
        return NO;
    //a mention-only group without unread messages has no visible counter anyway
    if(contact.unreadCount <= 0)
        return YES;
    //the names are the same ones the notification manager uses to detect a mention
    NSMutableArray<NSString*>* names = [NSMutableArray new];
    NSString* nick = [[DataLayer sharedInstance] ownNickNameforMuc:contact.contactJid forAccount:contact.accountID];
    [names addObject:nick ?: @""];
    xmpp* xmppAccount = [[MLXMPPManager sharedInstance] getEnabledAccountForID:contact.accountID];
    if(xmppAccount)
    {
        NSString* ownJid = xmppAccount.connectionProperties.identity.jid;
        [names addObject:[MLContact ownDisplayNameForAccount:xmppAccount] ?: @""];
        [names addObject:[HelperTools splitJid:ownJid][@"user"] ?: @""];
        [names addObject:ownJid ?: @""];
    }
    BOOL mentioned = [[DataLayer sharedInstance] hasUnreadMentionInMuc:contact.contactJid forAccount:contact.accountID withNames:names];
    return !mentioned;
}

//isaCloud: cells are reused, so the image is always set again to avoid a gray counter staying in a pink one
-(void) setBadgeColorForContact:(MLContact*) contact
{
    _badgeIsGray = [self shouldShowGrayBadgeForContact:contact];
    [self updateBadgeBubble];
}

//isaCloud: the counter is gray (muted, or a group without a mention for us) or pink (notification). The pink color is resolved
//for the current light/dark style, because a tinted image does not follow the dynamic color by itself
-(void) updateBadgeBubble
{
    UIImage* bubble = [UIImage imageNamed:@"NotificationBubble"];
    UIColor* tint = _badgeIsGray ? UIColor.systemGrayColor : [[UIColor colorNamed:@"isaCloudBadgeNotify"] resolvedColorWithTraitCollection:self.traitCollection];
    bubble = [bubble imageWithTintColor:tint renderingMode:UIImageRenderingModeAlwaysOriginal];
    //fixed round ends, so a wider counter is a pill and not an ellipse
    bubble = [bubble resizableImageWithCapInsets:UIEdgeInsetsMake(11, 11, 11, 11) resizingMode:UIImageResizingModeStretch];
    [self.badge setBackgroundImage:bubble forState:UIControlStateNormal];
}

-(void) setPinned:(BOOL) pinned
{
    self.isPinned = pinned;
    
    if(pinned) {
        self.pinBadge.hidden = NO;
    } else {
        self.pinBadge.hidden = YES;
    }
}

#pragma mark - date
-(NSString*) formattedDateWithSource:(NSDate*) sourceDate
{
    NSDateFormatter* dateFormatter = [NSDateFormatter new];
    if([[NSCalendar currentCalendar] isDateInToday:sourceDate])
    {
        //today just show time
        [dateFormatter setDateStyle:NSDateFormatterNoStyle];
        [dateFormatter setTimeStyle:NSDateFormatterShortStyle];
    }
    else
    {
        // note: if it isnt the same day we want to show the full day
        [dateFormatter setDateStyle:NSDateFormatterMediumStyle];
        //no more need for seconds
        [dateFormatter setTimeStyle:NSDateFormatterNoStyle];
    }
    NSString* dateString = [dateFormatter stringFromDate:sourceDate];
    return dateString ? dateString : @"";
}

@end
