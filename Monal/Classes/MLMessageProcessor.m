//
//  MLMessageProcessor.m
//  Monal
//
//  Created by Anurodh Pokharel on 9/1/19.
//  Copyright © 2019 Monal.im. All rights reserved.
//

#import "MLMessageProcessor.h"
#import <monalxmpp/DataLayer.h>
#import "SignalAddress.h"
#import <monalxmpp/HelperTools.h>
#import "AESGcm.h"
#import <monalxmpp/MLConstants.h>
#import <monalxmpp/MLImageManager.h>
#import "XMPPIQ.h"
#import <monalxmpp/MLPubSub.h>
#import <monalxmpp/MLOMEMO.h>
#import <monalxmpp/MLFileTransfer.h>
#import <monalxmpp/MLMucProcessor.h>
#import <monalxmpp/MLNotificationQueue.h>
#import <monalxmpp/MLContact.h>
#import <monalxmpp/MLChannelContact.h>
#import <monalxmpp/MLReactionsEntry.h>
#import "MonalAppDelegate.h"
#import <monalxmpp/monalxmpp-Swift.h>

@interface MLPubSub ()
-(void) handleHeadlineMessage:(XMPPMessage*) messageNode;
@end

//isaCloud: helpers of the polls, defined below processMessage:
@interface MLMessageProcessor (PollHelpers)
+(BOOL) isTrueXMLBoolean:(NSString* _Nullable) value;
+(BOOL) processPollClosedNode:(MLXMLNode*) messageNode historyId:(NSNumber*) historyId inChat:(NSString*) chat forAccount:(xmpp*) account participantJid:(NSString* _Nullable) participantJid occupantId:(NSString* _Nullable) occupantId actualFrom:(NSString* _Nullable) actualFrom;
+(void) adoptEarlierPollClosingsForPollHistoryId:(NSNumber*) pollHistoryId messageId:(NSString*) messageId inChat:(NSString*) chat forAccount:(xmpp*) account;
@end

static NSMutableDictionary* _typingNotifications;

@implementation MLMessageProcessor

+(void) initialize
{
    _typingNotifications = [NSMutableDictionary new];
}

+(MLMessage* _Nullable) processMessage:(XMPPMessage*) messageNode andOuterMessage:(XMPPMessage*) outerMessageNode forAccount:(xmpp*) account
{
    return [self processMessage:messageNode andOuterMessage:outerMessageNode forAccount:account withHistoryId:nil];
}

//isaCloud: the line "your group history starts here" in place of an old group message that could not be decrypted (see the MLhistory
//branch of processMessage). Only one per chat; the line keeps the stanza id and the date of that message, so it sits where the readable history begins.
+(MLMessage* _Nullable) isaCloudHistoryStartLineForChat:(NSString*) buddyName stanzaId:(NSString* _Nullable) stanzaid date:(NSDate* _Nullable) date historyId:(NSNumber* _Nullable) historyIdToUse account:(xmpp*) account
{
    if([[DataLayer sharedInstance] isaCloudHasHistoryStartLineInChat:buddyName onAccount:account.accountID])
    {
        DDLogInfo(@"isaCloud: hiding an old OMEMO group message that could not be decrypted (the history start line is already there)");
        return nil;
    }
    NSNumber* historyId = [[DataLayer sharedInstance] addMessageToChatBuddy:buddyName
                                                             withInboundDir:YES
                                                                 forAccount:account.accountID
                                                                   withBody:NSLocalizedString(@"Your group history starts from now on", @"isaCloud: line in a group where the older messages could not be decrypted (someone new in the group or a new device)")
                                                               actuallyfrom:@""
                                                                 occupantId:nil
                                                             participantJid:buddyName
                                                                       sent:YES
                                                                     unread:NO
                                                                  messageId:kIsaCloudHistoryStartMessageId
                                                            serverMessageId:stanzaid
                                                                messageType:kMessageTypeStatus
                                                            andOverrideDate:date
                                                                  encrypted:NO
                                                        displayMarkerWanted:NO
                                                             usingHistoryId:historyIdToUse
                                                         checkForDuplicates:stanzaid != nil];
    DDLogInfo(@"isaCloud: old OMEMO group message could not be decrypted, history start line added in %@: %@", buddyName, historyId);
    if(historyId == nil)
        return nil;
    return [MLMessage createMessageFromHistoryID:historyId];
}

//isaCloud: a 1:1 message that can't be decrypted on this device becomes one discreet status line (the user almost never sees OMEMO text).
//Only one in a row: if the last message of the chat is already this line, nothing is written (only the log). The screen is told without any notification.
+(void) isaCloudUndecryptableLineForChat:(NSString*) buddyName stanzaId:(NSString* _Nullable) stanzaid date:(NSDate* _Nullable) date historyId:(NSNumber* _Nullable) historyIdToUse account:(xmpp*) account
{
    if([[DataLayer sharedInstance] isaCloudLastMessageInChat:buddyName onAccount:account.accountID hasMessageId:kIsaCloudUndecryptableMessageId])
    {
        DDLogInfo(@"isaCloud: an OMEMO message of %@ could not be decrypted (the line is already the last one of the chat, only logged)", buddyName);
        return;
    }
    NSNumber* historyId = [[DataLayer sharedInstance] addMessageToChatBuddy:buddyName
                                                             withInboundDir:YES
                                                                 forAccount:account.accountID
                                                                   withBody:NSLocalizedString(@"A message could not be opened on this device", @"isaCloud: discreet line in a 1:1 chat when a message could not be decrypted")
                                                               actuallyfrom:@""
                                                                 occupantId:nil
                                                             participantJid:nil
                                                                       sent:YES
                                                                     unread:NO
                                                                  messageId:kIsaCloudUndecryptableMessageId
                                                            serverMessageId:stanzaid
                                                                messageType:kMessageTypeStatus
                                                            andOverrideDate:date
                                                                  encrypted:NO
                                                        displayMarkerWanted:NO
                                                             usingHistoryId:historyIdToUse
                                                         checkForDuplicates:stanzaid != nil];
    if(historyId == nil)
    {
        DDLogInfo(@"isaCloud: OMEMO message of %@ could not be decrypted, not added to the chat (duplicate)", buddyName);
        return;
    }
    DDLogInfo(@"isaCloud: OMEMO message of %@ could not be decrypted, discreet line added: %@", buddyName, historyId);
    MLMessage* message = [MLMessage createMessageFromHistoryID:historyId];
    MLContact* contact = [MLContact createContactFromJid:buddyName andAccountID:account.accountID];
    [[MLNotificationQueue currentQueue] postNotificationName:kMonalNewMessageNotice object:account userInfo:@{
        @"message": message,
        @"showAlert": @(NO),
        @"contact": contact,
    }];
}

+(MLMessage* _Nullable) processMessage:(XMPPMessage*) messageNode andOuterMessage:(XMPPMessage*) outerMessageNode forAccount:(xmpp*) account withHistoryId:(NSNumber* _Nullable) historyIdToUse
{
    MLAssert(messageNode != nil, @"messageNode should not be nil!");
    MLAssert(outerMessageNode != nil, @"outerMessageNode should not be nil!");
    MLAssert(account != nil, @"account should not be nil!");
    
    //this will be the return value of this method
    //(a valid MLMessage, if this was a new message added to the db or nil, if it was another stanza not added
    //directly to the message_history table (but possibly altering it, e.g. marking someentr as read)
    MLMessage* message = nil;
    
    //history messages have already been collected mam-page wise and reordered before they are inserted into db db
    //(that's because mam always sorts the messages in a page by timestamp in ascending order)
    BOOL isMLhistory = NO;
    if([outerMessageNode check:@"{urn:xmpp:mam:2}result"] && [[outerMessageNode findFirst:@"{urn:xmpp:mam:2}result@queryid"] hasPrefix:@"MLhistory:"])
        isMLhistory = YES;
    MLAssert(!isMLhistory || historyIdToUse != nil, @"processing of MLhistory: mam messages is only possible if a history id was given", (@{
        @"isMLhistory": @(isMLhistory),
        @"historyIdToUse": historyIdToUse != nil ? historyIdToUse : @"(nil)",
    }));
    
    if([messageNode check:@"/<type=error>"])
    {
        DDLogError(@"Error type message received");
        
        if(![messageNode check:@"/@id"])
        {
            DDLogError(@"Ignoring error messages having an empty ID");
            return nil;
        }
        
        NSString* errorType = [messageNode findFirst:@"error@type"];
        if(!errorType)
            errorType= @"unknown error";
        NSString* errorReason = [messageNode findFirst:@"error/{urn:ietf:params:xml:ns:xmpp-stanzas}!text$"];
        NSString* errorText = [messageNode findFirst:@"error/{urn:ietf:params:xml:ns:xmpp-stanzas}text#"];
        DDLogInfo(@"Got errorType='%@', errorReason='%@', errorText='%@' for message '%@'", errorType, errorReason, errorText, messageNode.id);
        
        if(errorReason)
            errorType = [NSString stringWithFormat:@"%@ - %@", errorType, errorReason];
        if(!errorText)
            errorText = NSLocalizedString(@"No further error description", @"");
        
        //isaCloud: ignore a late bounce for a group message the room already reflected (it was delivered, see DataLayer)
        if([[DataLayer sharedInstance] isReflectedGroupMessage:messageNode.id andJid:messageNode.fromUser])
        {
            DDLogInfo(@"isaCloud: ignoring late error for group message '%@', the room already reflected it", messageNode.id);
            return nil;
        }
        
        //update db
        [[DataLayer sharedInstance]
            setMessageId:messageNode.id
            andJid:messageNode.fromUser
            errorType:errorType
            errorReason:errorText
        ];
        [[MLNotificationQueue currentQueue] postNotificationName:kMonalMessageErrorNotice object:nil userInfo:@{
            kMessageId: messageNode.id,
            @"jid": messageNode.fromUser,
            @"errorType": errorType,
            @"errorReason": errorText,
        }];

        //isaCloud: a room answers not-acceptable when it no longer counts us as an occupant ("You are not currently connected to this chat"),
        //for example after it restarted. Like the isaCloud Android, ping the room: on not-acceptable the ping rejoins it, so "Resend" works
        if(!isMLhistory && [messageNode check:@"error/{urn:ietf:params:xml:ns:xmpp-stanzas}not-acceptable"] && [[[DataLayer sharedInstance] listMucsForAccount:account.accountID] containsObject:messageNode.fromUser])
        {
            DDLogInfo(@"isaCloud: group message '%@' bounced with not-acceptable, pinging room %@ to rejoin if needed", messageNode.id, messageNode.fromUser);
            [account.mucProcessor ping:messageNode.fromUser];
        }

        return nil;
    }
    
    //isaCloud circles: a change in one of our circles (docs/contrato-circulos.md, section 5). Only from the domain of our own account: then we read the circles again.
    //No notification and no message, and no database transaction here (the notification extension passes through this code too).
    //Before the filter of unknown contacts below: our own domain is never in the roster, and with allowNonRosterContacts off the notice would be dropped
    if([messageNode check:@"/<type=headline>/{urn:xmpp:isacloud:circle:0}circles-changed"] && [messageNode.from isEqualToString:account.connectionProperties.identity.domain])
    {
        [account isaCloudRefreshCircles];
        return nil;
    }

    //isaCloud fediverse: a change of our friends of the fediverse (docs/contrato-fediverso.md, section 5.4). Only from our own account: no 'from', or our bare jid
    //(a jid with a resource is not ours). No notification to the user, no history, no message; the inbox is read again by the FediverseService
    if([messageNode check:@"/<type=headline>/{urn:xmpp:isacloud:fediverse:0}changed"])
    {
        if(!isMLhistory && (messageNode.from == nil || [messageNode.from isEqualToString:account.connectionProperties.identity.jid]))
            [[MLNotificationQueue currentQueue] postNotificationName:kMonalIsaCloudFediverseChanged object:account userInfo:nil];
        return nil;
    }

    NSString* buddyName = [messageNode.fromUser isEqualToString:account.connectionProperties.identity.jid] ? messageNode.toUser : messageNode.fromUser;
    MLContact* possiblyUnknownContact = [MLContact createContactFromJid:buddyName andAccountID:account.accountID];
    
    //ignore unknown contacts if configured to do so
    if(![[HelperTools defaultsDB] boolForKey: @"allowNonRosterContacts"] && !possiblyUnknownContact.isSubscribedFrom)
    {
        DDLogWarn(@"Ignoring incoming message stanza from unknown contact: %@", possiblyUnknownContact);
        return nil;
    }
    
    //ignore prosody mod_muc_notifications muc push stanzas (they are only needed to trigger an apns push)
    //but trigger a muc ping for these mucs nonetheless (if this muc is known, we don't want to arbitrarily join mucs just because of this stanza)
    if([messageNode check:@"{http://quobis.com/xmpp/muc#push}notification"])
    {
        NSString* roomJid = [messageNode findFirst:@"{http://quobis.com/xmpp/muc#push}notification@jid"];
        if([[[DataLayer sharedInstance] listMucsForAccount:account.accountID] containsObject:roomJid])
            [account.mucProcessor ping:roomJid];
        return nil;
    }
    
    if([messageNode check:@"/<type=headline>/{http://jabber.org/protocol/pubsub#event}event"] && !isMLhistory)
    {
        [account.pubsub handleHeadlineMessage:messageNode];
        return nil;
    }
    
    //ignore messages older than our autodelete time
    //(history backscrolling ones AND normal ones, both would otherwise disappear again immediately afterwards)
    //do this before handling the message stanza: only non-MLhistory pubsub messages and error-type stanzas should be processed
    //regardless of their age (but pubsub messages only if they aren't MLhistory ones)
    double autodeleteInterval = [[HelperTools defaultsDB] doubleForKey:@"AutodeleteInterval"];
    if(autodeleteInterval > 0)
    {
        NSDate* pastDate = [NSDate dateWithTimeIntervalSinceNow:-autodeleteInterval];
        NSDate* messageTimestamp = [messageNode findFirst:@"{urn:xmpp:delay}delay@stamp|datetime"];
        if(messageTimestamp != nil && [messageTimestamp compare:pastDate] == NSOrderedAscending)
        {
            DDLogInfo(@"Ignoring incoming message being too old (probably an MLhistory one)...");
            return nil;
        }
    }
    
    //ignore messages from our own device, see this github issue: https://github.com/monal-im/Monal/issues/941
    if(!isMLhistory && [messageNode.from isEqualToString:account.connectionProperties.identity.fullJid] && [messageNode.toUser isEqualToString:account.connectionProperties.identity.jid])
        return nil;

    //handle incoming jmi calls (TODO: add entry to local history, once the UI for this is implemented)
    //only handle incoming propose messages if not older than 60 seconds
    if([messageNode check:@"{urn:xmpp:jingle-message:0}*"] && ![HelperTools shouldProvideVoip])
    {
        DDLogWarn(@"VoIP not supported, ignoring incoming JMI message!");
        return nil;
    }
    else if([messageNode check:@"{urn:xmpp:jingle-message:0}*"])
    {
        MLContact* jmiContact = [MLContact createContactFromJid:messageNode.fromUser andAccountID:account.accountID];
        if([messageNode.fromUser isEqualToString:account.connectionProperties.identity.jid])
            jmiContact = [MLContact createContactFromJid:messageNode.toUser andAccountID:account.accountID];
        
        if(jmiContact.isMuc)
        {
            DDLogWarn(@"Ignoring incoming JMI propose coming from MUC jid: %@", jmiContact);
            return nil;
        }
        
        //only handle *incoming* call proposals
        if([messageNode check:@"{urn:xmpp:jingle-message:0}propose"])
        {
            if(![messageNode.toUser isEqualToString:account.connectionProperties.identity.jid])
            {
                //TODO: record this call in history db even if it was outgoing from another device on our account
                DDLogWarn(@"Ignoring incoming JMI propose coming from another device on our account");
                return nil;
            }
            
            //only handle jmi stanzas exchanged with contacts allowed to see us and ignore all others
            //--> no presence leak and no unwanted spam calls
            //but: outgoing calls are still allowed even without presence subscriptions in either direction
            if(![[HelperTools defaultsDB] boolForKey:@"allowCallsFromNonRosterContacts"] && !jmiContact.isSubscribedFrom)
            {
                DDLogWarn(@"Ignoring incoming JMI propose coming from a contact we are not subscribed from");
                return nil;
            }
            
            NSDate* delayStamp = [messageNode findFirst:@"{urn:xmpp:delay}delay@stamp|datetime"];
            if(delayStamp == nil)
                delayStamp = [NSDate date];
            if([[NSDate date] timeIntervalSinceDate:delayStamp] > 60.0)
            {
                DDLogWarn(@"Ignoring incoming JMI propose: too old");
                return nil;
            }
            
            DDLogInfo(@"Got incoming JMI propose");
            NSDictionary* callData = @{
                @"messageNode": messageNode,
                @"accountID": account.accountID,
            };
            //this is needed because this file resides in the monalxmpp compilation unit while the MLVoipProcessor resides
            //in the monal compilation unit (the ui unit), the NSE resides in yet another compilation unit (the nse-appex unit)
            [[MLNotificationQueue currentQueue] postNotificationName:kMonalIncomingVoipCall object:account userInfo:callData];
            
            return nil;
        }
        //handle all other JMI events (TODO: add entry to local history, once the UI for this is implemented)
        //if the corresponding call is unknown these will just be ignored by MLVoipProcessor --> no presence leak
        else
        {
            DDLogInfo(@"Got %@ for JMI call %@", [messageNode findFirst:@"{urn:xmpp:jingle-message:0}*$"], [messageNode findFirst:@"{urn:xmpp:jingle-message:0}*@id"]);
            if([HelperTools isAppExtension])
            {
                DDLogWarn(@"Ignoring incoming JMI message: we are in the appex which means any outgoing or ongoing call was already terminated");
                //isaCloud: the call was cancelled, refused or answered (maybe on another device of ours): stop the repeats of the local
                //"incoming call" notification posted when CallKit refused it (NotificationService isaCloudPostCallFallbackForMessage:)
                if([messageNode check:@"{urn:xmpp:jingle-message:0}retract"] || [messageNode check:@"{urn:xmpp:jingle-message:0}reject"]
                    || [messageNode check:@"{urn:xmpp:jingle-message:0}accept"] || [messageNode check:@"{urn:xmpp:jingle-message:0}proceed"]
                    || [messageNode check:@"{urn:xmpp:jingle-message:0}finish"])
                    [HelperTools isaCloudRemoveCallNotificationsForJmiid:[messageNode findFirst:@"{urn:xmpp:jingle-message:0}*@id"]];
            }
            else
            {
                NSDictionary* callData = @{
                    @"messageNode": messageNode,
                    @"accountID": account.accountID,
                };
                //this is needed because this file resides in the monalxmpp compilation unit while the MLVoipProcessor resides
                //in the monal compilation unit (the ui unit), the NSE resides in yet another compilation unit (the nse-appex unit)
                [[MLNotificationQueue currentQueue] postNotificationName:kMonalIncomingJMIStanza object:account userInfo:callData];
            }
            return nil;
        }
    }
    
    //ignore muc PMs (after discussion with holger we don't want to support that)
    if(
        ![messageNode check:@"/<type=groupchat>"] &&
        [messageNode check:@"{http://jabber.org/protocol/muc#user}x"] &&
        ![messageNode check:@"{http://jabber.org/protocol/muc#user}x/invite"] &&
        [messageNode check:@"body#"]
    )
    {
        DDLogWarn(@"Ignoring muc pm marked as such...");
        //ignore muc pms without id attribute (we can't send out errors pointing to this message without an id)
        if(messageNode.id == nil)
            return nil;
        //don't send error messages if this isn't even a muc
        if(!possiblyUnknownContact.isMuc)
            return nil;
        XMPPMessage* errorReply = [XMPPMessage new];
        [errorReply.attributes setObject:@"error" forKey:@"type"];
        [errorReply.attributes setObject:messageNode.from forKey:@"to"];                       //this has to be the full jid here
        [errorReply.attributes setObject:messageNode.id forKey:@"id"];        //don't set origin id here
        [errorReply addChildNode:[[MLXMLNode alloc] initWithElement:@"error" withAttributes:@{@"type": @"cancel"} andChildren:@[
            [[MLXMLNode alloc] initWithElement:@"feature-not-implemented" andNamespace:@"urn:ietf:params:xml:ns:xmpp-stanzas"],
            [[MLXMLNode alloc] initWithElement:@"text" andNamespace:@"urn:ietf:params:xml:ns:xmpp-stanzas" withAttributes:@{} andChildren:@[] andData:@"The receiver does not seem to support MUC-PMs"]
        ] andData:nil]];
        [errorReply setStoreHint];
        [account send:errorReply];
        return nil;
    }
    //ignore carbon copied muc pms not marked as such
    NSString* carbonType = [outerMessageNode findFirst:@"{urn:xmpp:carbons:2}*$"];
    if(carbonType != nil)
    {
        NSString* maybeMucJid = [carbonType isEqualToString:@"sent"] ? messageNode.toUser : messageNode.fromUser;
        MLContact* carbonTestContact = [MLContact createContactFromJid:maybeMucJid andAccountID:account.accountID];
        if(carbonTestContact.isMuc)
        {
            DDLogWarn(@"Ignoring carbon copied muc pm...");
            return nil;
        }
        else
            DDLogVerbose(@"Not a carbon copy of a muc pm for contact: %@", carbonTestContact);
    }
    
    
    if(([messageNode check:@"/<type=groupchat>"] || [messageNode check:@"{http://jabber.org/protocol/muc#user}x"]) && ![messageNode check:@"{http://jabber.org/protocol/muc#user}x/invite"])
    {
        // Ignore all group chat msgs from unkown groups
        if(![[[DataLayer sharedInstance] listMucsForAccount:account.accountID] containsObject:messageNode.fromUser])
        {
            // ignore message
            DDLogWarn(@"Ignoring groupchat message from %@", messageNode.fromUser);
            return nil;
        }
    }
    else
    {
        // handle KeyTransportMessages directly without adding a 1:1 buddy
        if([messageNode check:@"{eu.siacs.conversations.axolotl}encrypted/header"] == YES && [messageNode check:@"{eu.siacs.conversations.axolotl}encrypted/payload#"] == NO)
        {
            if(!isMLhistory)
            {
                DDLogInfo(@"Handling KeyTransportElement without trying to add a 1:1 buddy %@", possiblyUnknownContact);
                [account.omemo decryptMessage:messageNode withMucParticipantJid:nil];
            }
            else
                DDLogInfo(@"Ignoring MLhistory KeyTransportElement for buddy %@", possiblyUnknownContact);
            return nil;
        }
    }

    NSString* stanzaid = [outerMessageNode findFirst:@"{urn:xmpp:mam:2}result@id"];
    //check stanza-id @by according to the rules outlined in XEP-0359
    if(!stanzaid)
    {
        if(!possiblyUnknownContact.isMuc && [messageNode check:@"{urn:xmpp:sid:0}stanza-id<by=%@>", account.connectionProperties.identity.jid])
            stanzaid = [messageNode findFirst:@"{urn:xmpp:sid:0}stanza-id<by=%@>@id", account.connectionProperties.identity.jid];
        else if(possiblyUnknownContact.isMuc && [messageNode check:@"{urn:xmpp:sid:0}stanza-id<by=%@>", messageNode.fromUser] && [[account.mucProcessor getRoomFeaturesForMuc:messageNode.fromUser] containsObject:@"urn:xmpp:sid:0"])
            stanzaid = [messageNode findFirst:@"{urn:xmpp:sid:0}stanza-id<by=%@>@id", messageNode.fromUser];
    }
    
    //all modern clients using origin-id should use the same id for origin-id AND message id 
    NSString* messageId = [messageNode findFirst:@"{urn:xmpp:sid:0}origin-id@id"];
    if(messageId == nil || !messageId.length)
        messageId = messageNode.id;
    if(messageId == nil || !messageId.length)
    {
        if([messageNode check:@"body#"])
            DDLogWarn(@"Message containing body has an empty stanza ID, using random UUID instead");
        else
            DDLogVerbose(@"Empty stanza ID, using random UUID instead");
        messageId = [[NSUUID UUID] UUIDString];
    }
    
    //handle muc status changes or invites (this checks for the muc namespace itself)
    if(isMLhistory)
    {
        if([messageNode check:@"{http://jabber.org/protocol/muc#user}x/invite"] || ([messageNode check:@"{jabber:x:conference}x@jid"] && [[messageNode findFirst:@"{jabber:x:conference}x@jid"] length] > 0))
            return nil;     //stop processing because this is a (mediated) muc invite received through backscrolling history
        else
            ;   //continue processing for backscrolling history but don't call mucProcessor.processMessage to not process ancient status/memberlist updates
    }
    else if([account.mucProcessor processMessage:messageNode withIsFromMucMam:[outerMessageNode check:@"{urn:xmpp:mam:2}result"] && [outerMessageNode.fromUser isEqualToString:messageNode.fromUser]])
    {
        DDLogVerbose(@"Muc processor said we have to stop message processing here...");
        return nil;     //the muc processor said we have stop processing
    }
    
    //add contact if possible (ignore groupchats or already existing contacts, or KeyTransportElements)
    DDLogInfo(@"Adding possibly unknown contact for %@ to local contactlist (not updating remote roster!), doing nothing if contact is already known...", possiblyUnknownContact);
    [[DataLayer sharedInstance] addContact:possiblyUnknownContact.contactJid forAccount:account.accountID nickname:nil];
    
    NSString* ownNick = nil;
    NSString* ownOccupantId = nil;
    NSString* actualFrom = messageNode.fromUser;
    NSString* participantJid = nil;
    NSString* occupantId = nil;
    if(possiblyUnknownContact.isMuc)
    {
        actualFrom = messageNode.fromResource ?: @"";
        
        ownNick = [[DataLayer sharedInstance] ownNickNameforMuc:messageNode.fromUser forAccount:account.accountID];
        ownOccupantId = [[DataLayer sharedInstance] getOwnOccupantIdForMuc:messageNode.fromUser onAccountID:account.accountID];
        
        //occupant ids are widely supported now and allow us to have a stable identifier of every muc participant,
        //even if it is a semi-anonymous channel
        if([[account.mucProcessor getRoomFeaturesForMuc:messageNode.fromUser] containsObject:@"urn:xmpp:occupant-id:0"] && [messageNode check:@"{urn:xmpp:occupant-id:0}occupant-id@id"])
        {
            occupantId = [messageNode findFirst:@"{urn:xmpp:occupant-id:0}occupant-id@id"];
            NSDictionary* mucParticipant = [[DataLayer sharedInstance] getParticipantForOccupant:occupantId inRoom:messageNode.fromUser forAccountID:account.accountID];
            //we will be able to get to know the real jid, if this is a group or we are the channel admin
            participantJid = mucParticipant ? mucParticipant[@"participant_jid"] : nil;
        }
        
        //mam catchups will contain a muc#user item listing the jid of the participant
        //this can't be reconstructed from *current* participant lists because someone new could have taken the same nick
        //we don't accept this in non-mam context to make sure this can't be spoofed somehow
        //we also don't do that, if this was a message from the bare muc jid
        //NOTE: this will override the participantJid extracted using the occupantId above,
        //NOTE: but those should ALWAYS be the same (that's the exact purpose of occupant ids)
        if([outerMessageNode check:@"{urn:xmpp:mam:2}result"] && ![@"" isEqualToString:actualFrom])
            participantJid = [messageNode findFirst:@"{http://jabber.org/protocol/muc#user}x/item@jid"];
        
        //try to get the jid of the current participant if the occupant-id based approach above did not work
        //but don't do so, if this was a message from the bare muc jid
        if(![outerMessageNode check:@"{urn:xmpp:mam:2}result"] && occupantId == nil && participantJid == nil && ![@"" isEqualToString:actualFrom])
        {
            NSDictionary* mucParticipant = [[DataLayer sharedInstance] getParticipantForNick:actualFrom inRoom:messageNode.fromUser forAccountID:account.accountID];
            participantJid = mucParticipant ? mucParticipant[@"participant_jid"] : nil;
        }
        
        //make sure this is not the full jid
        if(participantJid != nil)
            participantJid = [HelperTools splitJid:participantJid][@"user"];
        DDLogInfo(@"Extracted participantJid: %@", participantJid);
    }
    
    //inbound value for 1:1 chats
    BOOL inbound = ![messageNode.fromUser isEqualToString:account.connectionProperties.identity.jid];
    //inbound value for groupchat messages
    if(ownNick != nil)
    {
        //we got an occupant-id? --> use that for inbound calculation
        //use the reported jid otherwise (note: biboumi will report made-up jids not matching our real jid, so this will fail)
        //if both don't work, try the nickname (but only for inbound calculation, NOT for calculating LMC or retraction auth)
        if(occupantId != nil)
            inbound = ![occupantId isEqualToString:ownOccupantId];
        else if(participantJid != nil)
            inbound = ![participantJid isEqualToString:account.connectionProperties.identity.jid];
        else
            inbound = ![ownNick isEqualToString:actualFrom];
        DDLogDebug(@"This is muc, inbound is now: %@ (ownNick: %@, ownOccupantId: %@, ownJid: %@, occupantId: %@, actualFrom: %@, participantJid: %@)", bool2str(inbound), ownNick, ownOccupantId, account.connectionProperties.identity.jid, occupantId, actualFrom, participantJid);
        
        //just generate a random occupantId if the server doesn't support occupant ids
        //this makes our MLChannelContact happy and should not have any negative side effects
        //(LMC and retraction were already blocked if no occupantId was given and will now just never match our made up occupantId)
        //reactions are always blocked if the occupantId room feature isn't present
        if(occupantId == nil)
            occupantId = [[NSUUID UUID] UUIDString];
    }
    
    if([messageNode check:@"/<type=groupchat>/subject"])
    {
        if(!possiblyUnknownContact.isMuc)
            DDLogWarn(@"Ignoring muc subject of unknown muc: %@", possiblyUnknownContact);
        else if(isMLhistory)
            DDLogVerbose(@"Ignoring muc subject: isMLhistory=YES...");
        else
        {
            NSString* subject = nilDefault([messageNode findFirst:@"/<type=groupchat>/subject#"], @"");
            subject = [subject stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            NSString* currentSubject = [[DataLayer sharedInstance] mucSubjectforAccount:account.accountID andRoom:messageNode.fromUser];
            DDLogInfo(@"Got MUC subject for %@: '%@'", messageNode.fromUser, subject);
            
            if([subject isEqualToString:currentSubject])
            {
                DDLogVerbose(@"Ignoring subject, nothing changed for %@", possiblyUnknownContact);
                return nil;
            }
            
            DDLogVerbose(@"Updating subject for %@ in database: %@", possiblyUnknownContact, subject);
            [[DataLayer sharedInstance] updateMucSubject:subject forAccount:account.accountID andRoom:messageNode.fromUser];
            
            [[MLNotificationQueue currentQueue] postNotificationName:kMonalMucSubjectChanged object:account userInfo:@{
                @"room": messageNode.fromUser,
                @"subject": subject,
            }];
        }
        return nil;
    }
    
    NSString* decrypted;
    //isaCloud: a message sent by this very device (a group reflection, a carbon or the archive) is not encrypted for this device: it never
    //decrypts, and it is not a message we lost. It never becomes one of the lines below and goes on without a body, like before:
    //further down it still confirms our own message (stanza id) or stores a scheduled one, and sentByOwnOmemoDevice drops the body
    BOOL isaCloudFromThisDevice = NO;
#ifndef DISABLE_OMEMO
    if([messageNode check:@"{eu.siacs.conversations.axolotl}encrypted/header@sid|uint"])
        isaCloudFromThisDevice = ((NSNumber*)[messageNode findFirst:@"{eu.siacs.conversations.axolotl}encrypted/header@sid|uint"]).unsignedIntValue == [account.omemo getDeviceId].unsignedIntValue;
#endif
    if([messageNode check:@"{eu.siacs.conversations.axolotl}encrypted/header"])
    {
        if(isMLhistory)
        {
            //isaCloud: old messages loaded when the chat is scrolled back are decrypted too, in a quiet mode that does not touch the session
            //(MLOMEMO isaCloudDecryptHistoryMessage). Someone who was already in the group reads them; a message that can't be decrypted
            //(someone new in the group, a new device) is hidden: no OMEMO text is ever shown to people. In a group the first hidden
            //message becomes the line "your group history starts here", once per chat.
            decrypted = [account.omemo isaCloudDecryptHistoryMessage:messageNode withMucParticipantJid:participantJid];
            if(decrypted == nil)
            {
                if(!isaCloudFromThisDevice && possiblyUnknownContact.isMuc && [messageNode check:@"body#"])
                    return [self isaCloudHistoryStartLineForChat:buddyName stanzaId:stanzaid date:[messageNode findFirst:@"{urn:xmpp:delay}delay@stamp|datetime"] historyId:historyIdToUse account:account];
                DDLogInfo(@"isaCloud: hiding an old OMEMO message that could not be decrypted (or a key transport element)");
                return nil;
            }
        }
        else
        {
            //isaCloud: a live message is decrypted with the session repair, but never with an error text (MLOMEMO isaCloudDecryptLiveMessage)
            BOOL isaCloudDuplicate = NO;
            decrypted = [account.omemo isaCloudDecryptLiveMessage:messageNode withMucParticipantJid:participantJid isDuplicate:&isaCloudDuplicate];
            if(decrypted == nil)
            {
                //a key transport element (no payload) is not a message for the chat
                if(![messageNode check:@"{eu.siacs.conversations.axolotl}encrypted/payload"])
                {
                    DDLogInfo(@"Ignoring OMEMO message indicated as 'throwaway' by MLOMEMO...");
                    return nil;
                }
                if(isaCloudFromThisDevice)
                    DDLogInfo(@"isaCloud: OMEMO message sent by this device, not encrypted for it: going on without a body");
                else if(possiblyUnknownContact.isMuc)
                {
                    DDLogInfo(@"isaCloud: hiding a live OMEMO group message that could not be decrypted");
                    return nil;
                }
                else
                {
                    //isaCloud: a message sent by this account to itself comes in two copies with the same id (a carbon 'sent' and the direct
                    //delivery). The first one is decrypted and stored; the second one can't be decrypted again (duplicate). If the message is
                    //already in the chat it is not lost, so there is no line for it. A correction has no line of its own: it changes the original
                    if(isaCloudDuplicate)
                    {
                        NSMutableArray<NSString*>* isaCloudIdsOfMessage = [NSMutableArray arrayWithObject:messageId];
                        NSString* isaCloudReplacedId = [messageNode findFirst:@"{urn:xmpp:message-correct:0}replace@id"];
                        if(isaCloudReplacedId)
                            [isaCloudIdsOfMessage addObject:isaCloudReplacedId];
                        if([[DataLayer sharedInstance] isaCloudHasMessageWithId:isaCloudIdsOfMessage inChat:buddyName onAccount:account.accountID])
                        {
                            DDLogInfo(@"isaCloud: repeated copy of OMEMO message %@ of %@, already in the chat: ignoring it", messageId, buddyName);
                            return nil;
                        }
                    }
                    [self isaCloudUndecryptableLineForChat:buddyName stanzaId:stanzaid date:[messageNode findFirst:@"{urn:xmpp:delay}delay@stamp|datetime"] historyId:historyIdToUse account:account];
                    return nil;
                }
            }
        }
        
        DDLogVerbose(@"Decrypted: %@", decrypted);
    }
    
#ifdef IS_ALPHA
    //thats the negation of our case from line 375
    //--> opportunistic omemo in alpha builds should use the fallback body instead of the EME error because the fallback body could be the cleartext message
    //    (it could be a real omemo fallback, too, but there is no harm in using that instead of the EME message)
    if(!([messageNode check:@"{eu.siacs.conversations.axolotl}encrypted/header"] && isMLhistory && [messageNode check:@"body#"]))
#endif
    //implement reading support for EME for messages having a fallback body (e.g. no silent key exchanges) that could not be decrypted
    //this sets the var "decrypted" to the locally generated "fallback body"
    if([messageNode check:@"body#"] && !decrypted && [messageNode check:@"{urn:xmpp:eme:0}encryption@namespace"])
    {
        if([[messageNode findFirst:@"{urn:xmpp:eme:0}encryption@namespace"] isEqualToString:@"eu.siacs.conversations.axolotl"])
        {
            //isaCloud: no OMEMO text in the chat (the user almost never sees it), only the log, and the message is hidden
            //(our own device's message goes on without a body, see isaCloudFromThisDevice)
            if(!isaCloudFromThisDevice)
            {
                DDLogInfo(@"isaCloud: hiding an OMEMO message (EME) that could not be decrypted");
                return nil;
            }
        }
        else
        {
            NSString* encryptionName = [messageNode check:@"{urn:xmpp:eme:0}encryption@name"] ? [messageNode findFirst:@"{urn:xmpp:eme:0}encryption@name"] : [messageNode findFirst:@"{urn:xmpp:eme:0}encryption@namespace"];
            //hardcoded names mandated by XEP 0380
            if([[messageNode findFirst:@"{urn:xmpp:eme:0}encryption@namespace"] isEqualToString:@"urn:xmpp:otr:0"])
                encryptionName = @"OTR";
            else if([[messageNode findFirst:@"{urn:xmpp:eme:0}encryption@namespace"] isEqualToString:@"jabber:x:encrypted"])
                encryptionName = @"Legacy OpenPGP";
            else if([[messageNode findFirst:@"{urn:xmpp:eme:0}encryption@namespace"] isEqualToString:@"urn:xmpp:openpgp:0"])
                encryptionName = @"OpenPGP for XMPP";
            decrypted = [NSString stringWithFormat:NSLocalizedString(@"Message was encrypted with '%@' which isn't supported by Monal", @""), encryptionName];
        }
    }
    
    //ignore encrypted messages coming from our own device id (most probably a muc reflection)
    BOOL sentByOwnOmemoDevice = NO;
#ifndef DISABLE_OMEMO
    if([messageNode check:@"{eu.siacs.conversations.axolotl}encrypted/header@sid|uint"])
        sentByOwnOmemoDevice = ((NSNumber*)[messageNode findFirst:@"{eu.siacs.conversations.axolotl}encrypted/header@sid|uint"]).unsignedIntValue == [account.omemo getDeviceId].unsignedIntValue;
#endif

    //isaCloud: our own scheduled message comes back (carbon or MAM) when the server sends it: it goes into the history with the text kept here, dated
    //at the scheduled time, and its row is removed. The copy is OMEMO-encrypted for our other devices only, so the rule below would drop it anyway
    //(docs/analise-mensagem-agendada.md, section 4). Only 1:1 chats; a message without a row takes the normal way
    if(!isMLhistory && !inbound && !possiblyUnknownContact.isMuc && messageId != nil)
    {
        NSDictionary* scheduled = [[DataLayer sharedInstance] scheduledMessageForMessageId:messageId account:account.accountID buddy:buddyName];
        if(scheduled != nil)
        {
            DDLogInfo(@"Got the copy of our scheduled message %@ to %@, putting it in the history", messageId, buddyName);
            NSDate* scheduledAt = [NSDate dateWithTimeIntervalSince1970:[scheduled[@"scheduled_at"] doubleValue]];
            NSNumber* scheduledHistoryId = [[DataLayer sharedInstance]
                addMessageToChatBuddy:buddyName
                withInboundDir:NO
                forAccount:account.accountID
                withBody:[scheduled[@"body"] copy]
                actuallyfrom:account.connectionProperties.identity.jid
                occupantId:nil
                participantJid:nil
                sent:YES
                unread:NO
                messageId:messageId
                serverMessageId:stanzaid
                messageType:kMessageTypeText
                andOverrideDate:scheduledAt
                encrypted:[scheduled[@"encrypted"] boolValue]
                displayMarkerWanted:NO
                usingHistoryId:nil
                checkForDuplicates:YES
            ];
            [[DataLayer sharedInstance] deleteScheduledMessageWithMessageId:messageId forAccount:account.accountID];
            if(scheduledHistoryId == nil)
                return nil;
            MLMessage* scheduledMessage = [MLMessage createMessageFromHistoryID:scheduledHistoryId];
            [[DataLayer sharedInstance] addActiveBuddies:buddyName forAccount:account.accountID];
            //the same notice a message sent from another device gives: no alert, already read
            [[MLNotificationQueue currentQueue] postNotificationName:kMonalNewMessageNotice object:account userInfo:@{
                @"message": scheduledMessage,
                @"showAlert": @NO,
                @"contact": possiblyUnknownContact,
            }];
            return scheduledMessage;
        }
    }

    //handle fallback body of incoming reactions
    //(only ignore the fallback body, if it covers the whole body, else ignore the reaction and show the body as normal message)
    BOOL isReaction = [messageNode check:@"{urn:xmpp:reactions:0}reactions"];
    if(isReaction && [messageNode check:@"{urn:xmpp:fallback:0}fallback<for=urn:xmpp:reactions:0>/body"])
    {
        NSString* fallbackBody = decrypted != nil ? decrypted : [messageNode findFirst:@"body#"];
        NSNumber* start = [messageNode findFirst:@"{urn:xmpp:fallback:0}fallback<for=urn:xmpp:reactions:0>/body@start"];
        NSNumber* end = [messageNode findFirst:@"{urn:xmpp:fallback:0}fallback<for=urn:xmpp:reactions:0>/body@end"];
        //XEP-0426 requests us to count unicode codepoints, not grapheme clusters, UTF-16 code units or UTF-8 bytecounts
        NSUInteger fallbackBodyLengthInCodepoints = [fallbackBody lengthOfBytesUsingEncoding:NSUTF32LittleEndianStringEncoding] / 4;
        if((start == nil || start.unsignedIntValue == 0) && (end == nil || (fallbackBody != nil && end.unsignedIntValue == fallbackBodyLengthInCodepoints)))
            DDLogInfo(@"Ignoring fallback body on reaction...");
        else
        {
            DDLogWarn(@"Ignoring reaction with fallback body! The fallback body will be handled like a normal message.");
            isReaction = NO;
        }
    }
    
    BOOL possiblyUpdatedStanzaId = NO;
    
    //handle message retraction (XEP-0424)
    if([messageNode check:@"{urn:xmpp:message-retract:1}retract"])
    {
        NSString* idToRetract = [messageNode findFirst:@"{urn:xmpp:message-retract:1}retract@id"];
        NSNumber* historyIdToRetract = nil;
        if(idToRetract!=nil && possiblyUnknownContact.isMuc && [[account.mucProcessor getRoomFeaturesForMuc:possiblyUnknownContact.contactJid] containsObject:@"urn:xmpp:message-moderate:1"] && [messageNode findFirst:@"{urn:xmpp:message-retract:1}retract/{urn:xmpp:message-moderate:1}moderated"])
        {
            DDLogInfo(@"Moderated retraction of muc message having stanza id %@ in muc %@", idToRetract, messageNode.fromUser);
            historyIdToRetract = [[DataLayer sharedInstance] getRetractionHistoryIDForModeratedStanzaId:idToRetract from:messageNode.fromUser andAccount:account.accountID];
        }
        else if(idToRetract!=nil)
        {
            //this checks for everything spelled out in the business rules of XEP-0424
            DDLogInfo(@"Message retraction of message having message id %@ for jid %@", idToRetract, messageNode.fromUser);
            historyIdToRetract = [[DataLayer sharedInstance] getRetractionHistoryIDForMessageId:idToRetract from:messageNode.fromUser participantJid:participantJid occupantId:occupantId andAccount:account.accountID];
        }
        
        if(historyIdToRetract != nil)
        {
            [[DataLayer sharedInstance] retractMessageHistory:historyIdToRetract];
            
            //update ui
            DDLogInfo(@"Sending out kMonalDeletedMessageNotice notification for historyId %@", historyIdToRetract);
            [[MLNotificationQueue currentQueue] postNotificationName:kMonalDeletedMessageNotice object:account userInfo:@{
                @"historyId": historyIdToRetract,
                @"contact": possiblyUnknownContact,
            }];
        }
        else
            DDLogWarn(@"Could not find history ID for idToRetract '%@' from '%@' on account %@", idToRetract, messageNode.fromUser, account.accountID);
    }
    //handle retraction tombstone in MAM (XEP-0424)
    else if([outerMessageNode check:@"{urn:xmpp:mam:2}result"] && [messageNode check:@"{urn:xmpp:message-retract:1}retracted@id"])
    {
        //ignore tombstones if not supported by server (someone probably faked them)
        if(
            (!possiblyUnknownContact.isMuc && [account.connectionProperties.accountDiscoFeatures containsObject:@"urn:xmpp:message-retract:1#tombstone"]) ||
            (possiblyUnknownContact.isMuc && [[account.mucProcessor getRoomFeaturesForMuc:possiblyUnknownContact.contactJid] containsObject:@"urn:xmpp:message-retract:1#tombstone"])
        )
        {
            //first add an empty message into our history db...
            NSNumber* historyIdToRetract = [[DataLayer sharedInstance]
                        addMessageToChatBuddy:buddyName
                                withInboundDir:inbound
                                    forAccount:account.accountID
                                    withBody:@""
                                actuallyfrom:actualFrom
                                  occupantId:occupantId
                                participantJid:participantJid
                                        sent:YES
                                        unread:NO
                                    messageId:messageId
                            serverMessageId:stanzaid
                                messageType:kMessageTypeText
                            andOverrideDate:[messageNode findFirst:@"{urn:xmpp:delay}delay@stamp|datetime"]
                                    encrypted:NO
                        displayMarkerWanted:NO
                                usingHistoryId:historyIdToUse
                            checkForDuplicates:[messageNode check:@"{urn:xmpp:sid:0}origin-id"] || (stanzaid != nil)
            ];
            
            if(historyIdToRetract == nil)
                DDLogError(@"Tried to process retraction tombstone by adding empty message to history at id %@, but a duplicate message with stanzaid=%@ and messageId=%@ and originId=%@ was already there: that should never happen!", historyIdToUse, stanzaid, messageId, [messageNode findFirst:@"{urn:xmpp:sid:0}origin-id"]);
            else
            {
                //...then retract this message (e.g. mark as retracted)
                [[DataLayer sharedInstance] retractMessageHistory:historyIdToRetract];
                
                //update ui
                DDLogInfo(@"Sending out kMonalDeletedMessageNotice notification for historyId %@", historyIdToRetract);
                [[MLNotificationQueue currentQueue] postNotificationName:kMonalDeletedMessageNotice object:account userInfo:@{
                    @"historyId": historyIdToRetract,
                    @"contact": possiblyUnknownContact,
                }];
            }
        }
        else
            DDLogWarn(@"Got faked tombstone without server supporting them, ignoring it!");
    }
    //handle incoming reactions
    else if(isReaction)
    {
        NSString* reactionId = [messageNode findFirst:@"{urn:xmpp:reactions:0}reactions@id"];
        NSOrderedSet* reactions = [NSOrderedSet orderedSetWithArray:[messageNode find:@"{urn:xmpp:reactions:0}reactions<id=%@>/reaction#", reactionId]];

        //we want to either use the jid OR the occupant-id, but never both (even if we are a channel admin)
        NSString* jidToUse = nil;
        NSString* occupantIdToUse = nil;
        NSString* actualFromToUse = nil;
        if(possiblyUnknownContact.isMuc)
        {
            if([kMucTypeChannel isEqualToString:[[DataLayer sharedInstance] getMucTypeOfRoom:messageNode.fromUser andAccount:account.accountID]])
            {
                occupantIdToUse = occupantId;
                actualFromToUse = actualFrom;
            }
            else
                jidToUse = participantJid;
        }
        else
            jidToUse = messageNode.fromUser;
        
        //if occupant-id isn't supported, simply ignore the reaction (should only matter for mucs)
        if(jidToUse == nil && occupantIdToUse == nil)
            DDLogWarn(@"Ignoring incoming reaction: neither participantJid nor occupant-id provided!");
        else if(reactionId == nil)
            DDLogError(@"Received reaction without id attribute, implementation error in sender!");
        else
        {
            DDLogDebug(@"Searching for history ID of messageIdOrStanzaId=%@, inChat=%@", reactionId, possiblyUnknownContact);
            NSNumber* historyId = [[DataLayer sharedInstance] getReactionHistoryIDForMessageIdOrStanzaId:reactionId inChat:possiblyUnknownContact];
            if(historyId != nil)
            {
                DDLogInfo(@"Found history ID '%@' for reactions '%@' from '%@' in chat %@", historyId, reactions, messageNode.fromUser, possiblyUnknownContact);
                NSDate* reactionDate = [messageNode findFirst:@"{urn:xmpp:delay}delay@stamp|datetime"];
                if(reactionDate == nil)
                    reactionDate = [NSDate date];
                [[DataLayer sharedInstance] setReactions:reactions fromJid:jidToUse orOccupantId:occupantIdToUse forHistoryId:historyId withDate:reactionDate andActualFrom:(possiblyUnknownContact.isMuc ? actualFromToUse : nil)];
                
                DDLogInfo(@"Sending out kMonalUpdatedMessageNotice notification for historyId %@", historyId);
                id<MLContactProtocol> reactingContact = nil;
                if(jidToUse != nil)     //this is a non-anon muc or an 1:1 chat
                    reactingContact = [MLContact createContactFromJid:jidToUse andAccountID:account.accountID]; 
                else                    //this is a channel-type muc
                    reactingContact = [MLChannelContact
                        createChannelContactFromOccupantId:occupantIdToUse
                        withNick:nilDefault(actualFromToUse, occupantIdToUse)
                        inMuc:possiblyUnknownContact
                    ];
                NSArray<MLReactionsEntry*>* reactions = [[DataLayer sharedInstance] getReactionsForHistoryId:historyId];
                MLReactionsEntry* changedReactions = nil;
                for(MLReactionsEntry* reactionsEntry in reactions)
                    if([reactionsEntry.contact isEqual:reactingContact])
                        changedReactions = reactionsEntry;
                [[MLNotificationQueue currentQueue] postNotificationName:kMonalUpdatedMessageNotice object:account userInfo:@{
                    @"message": [MLMessage createMessageFromHistoryID:historyId],
                    @"showAlert": @(inbound),
                    @"contact": possiblyUnknownContact,
                    @"LMCReplaced": @NO,
                    @"reactionsUpdate": @YES,
                    @"reactions": reactions,
                    @"reactingContact": reactingContact,
                    @"changedReactions": nilWrapper(changedReactions),
                }];
            }
            else
                DDLogWarn(@"Could not find history ID for reactions '%@' from '%@' in chat %@", reactions, messageNode.fromUser, possiblyUnknownContact); 
        }
    }
    //ignore encrypted body messages coming from our own device id (most probably a muc reflection)
    else if(([messageNode check:@"body#"] || decrypted) && !sentByOwnOmemoDevice)
    {
        BOOL unread = YES;
        BOOL showAlert = YES;
        
        //if incoming or mam catchup we DO want an alert, otherwise we don't
        //this will set unread=NO for MLhistory mssages, too (which is desired)
        if(
            !inbound ||
            ([outerMessageNode check:@"{urn:xmpp:mam:2}result"] && ![[outerMessageNode findFirst:@"{urn:xmpp:mam:2}result@queryid"] hasPrefix:@"MLcatchup:"])
        )
        {
            DDLogVerbose(@"Setting showAlert to NO");
            showAlert = NO;
            unread = NO;
        }
        
        NSString* messageType = kMessageTypeText;
        BOOL encrypted = NO;
        NSString* body = [messageNode findFirst:@"body#"];
        if(decrypted)
        {
            body = decrypted;
            encrypted = YES;
        }
        body = [body stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        
        //messages with oob tag are filetransfers (but only if they are https urls)
        NSString* lowercaseBody = [body lowercaseString];
        if(body && [body isEqualToString:[messageNode findFirst:@"{jabber:x:oob}x/url#"]] && [lowercaseBody hasPrefix:@"https://"])
            messageType = kMessageTypeFiletransfer;
        //messages without whitespace are potentially special ones
        else if([body rangeOfCharacterFromSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].location == NSNotFound)
        {
            if([lowercaseBody hasPrefix:@"geo:"])
                messageType = kMessageTypeGeo;
            //encrypted messages having one single string prefixed with "aesgcm:" are filetransfers, too (xep-0454)
            else if(encrypted && [lowercaseBody hasPrefix:@"aesgcm://"])
                messageType = kMessageTypeFiletransfer;
            else if([lowercaseBody hasPrefix:@"https://"])
                messageType = kMessageTypeUrl;
        }
        //isaCloud: a sticker without an OOB link (XEP-0449, sent by other apps) is a file message: its https file sharing url (XEP-0447) is the file.
        //Only when there is no valid OOB file (that case is handled above) and never for encrypted messages (docs/analise-xep0449-conformidade.md)
        if(!encrypted && messageType != kMessageTypeFiletransfer && [messageNode check:@"{urn:xmpp:stickers:0}sticker"])
        {
            NSString* sharedFileUrl = [MLFiletransfer isaCloudFileSharingUrlOfMessageNode:messageNode];
            if(sharedFileUrl != nil)
            {
                body = sharedFileUrl;
                messageType = kMessageTypeFiletransfer;
            }
        }
        //messages from the bare muc jid are classified as status messages
        if(possiblyUnknownContact.isMuc && [@"" isEqualToString:actualFrom])
            messageType = kMessageTypeStatus;
        DDLogInfo(@"Got message of type: %@", messageType);
        
        if(body)
        {
            BOOL LMCReplaced = NO;
            NSNumber* historyId = nil;
            
            //handle LMC
            if([messageNode check:@"{urn:xmpp:message-correct:0}replace"])
            {
                NSString* messageIdToReplace = [messageNode findFirst:@"{urn:xmpp:message-correct:0}replace@id"];
                if(messageIdToReplace == nil)
                    DDLogWarn(@"Ignoring LMC message not carrying a replacement id, spec vialoation!");
                else
                {
                    DDLogVerbose(@"Message id to LMC-replace: %@", messageIdToReplace);
                    //this checks if this message is from the same jid as the message it tries to do the LMC for (e.g. inbound can only correct inbound and outbound only outbound)
                    historyId = [[DataLayer sharedInstance] getLMCHistoryIDForMessageId:messageIdToReplace from:messageNode.fromUser occupantId:occupantId participantJid:participantJid andAccount:account.accountID];
                    DDLogVerbose(@"History id to LMC-replace: %@", historyId);
                    //now check if the LMC is allowed (we use historyIdToUse for MLhistory mam queries to only check LMC for the 3 messages coming before this ID in this converastion)
                    //historyIdToUse will be nil, for messages going forward in time which means (check for the newest 3 messages in this conversation)
                    if(historyId != nil && [[DataLayer sharedInstance] checkLMCEligible:historyId encrypted:encrypted historyBaseID:historyIdToUse])
                    {
                        [[DataLayer sharedInstance] updateMessageHistory:historyId withText:body];
                        LMCReplaced = YES;
                    }
                    else
                        historyId = nil;
                }
            }
            
            //handle normal messages or LMC messages that can not be found
            //(this will update stanzaid in database, too, if deduplication detects a duplicate/reflection)
            if(historyId == nil)
            {
                historyId = [[DataLayer sharedInstance]
                             addMessageToChatBuddy:buddyName
                                    withInboundDir:inbound
                                        forAccount:account.accountID
                                          withBody:[body copy]
                                      actuallyfrom:actualFrom
                                        occupantId:occupantId
                                    participantJid:participantJid
                                              sent:YES
                                            unread:unread
                                         messageId:messageId
                                   serverMessageId:stanzaid
                                       messageType:messageType
                                   andOverrideDate:[messageNode findFirst:@"{urn:xmpp:delay}delay@stamp|datetime"]
                                         encrypted:encrypted
                               displayMarkerWanted:[messageNode check:@"{urn:xmpp:chat-markers:0}markable"]
                                    usingHistoryId:historyIdToUse
                                checkForDuplicates:[messageNode check:@"{urn:xmpp:sid:0}origin-id"] || (stanzaid != nil)
                ];
            }
            
            //isaCloud: a file message with the XEP-0449 sticker marker is a sticker: store it before the MLMessage is created (see isSticker)
            if(historyId != nil && messageType == kMessageTypeFiletransfer && [messageNode check:@"{urn:xmpp:stickers:0}sticker"])
                [[DataLayer sharedInstance] setStickerForHistoryId:historyId];

            //isaCloud: a reply carries the id of the message it quotes: XEP-0461 (element urn:xmpp:reply:0) wins, and the element of the older
            //apps (urn:isacloud:quote:0, for photos, GIFs and stickers) is read when there is no reply (see isacloud_quote_id)
            if(historyId != nil)
            {
                NSString* quotedId = nil;
                if([messageNode check:@"{urn:xmpp:reply:0}reply"])
                    quotedId = [messageNode findFirst:@"{urn:xmpp:reply:0}reply@id"];
                if(quotedId == nil && [messageNode check:@"{urn:isacloud:quote:0}isacloud-quote"])
                    quotedId = [messageNode findFirst:@"{urn:isacloud:quote:0}isacloud-quote@id"];
                if(quotedId != nil && quotedId.length > 0)
                    [[DataLayer sharedInstance] setQuotedMessageIdForHistoryId:historyId quotedId:quotedId];
            }

            //isaCloud: a poll (urn:fluux:poll:0) of a group or channel: its definition is kept as JSON with the message (see Polls.swift). The body stays,
            //it is the fallback text of the poll. Polls exist only in MUCs: in 1:1 chats the text is shown as it is
            if(historyId != nil && possiblyUnknownContact.isMuc && [messageNode check:@"{urn:fluux:poll:0}poll"])
            {
                NSString* pollJSON = [ISACloudPolls pollJSONFromFields:[MLMessageProcessor pollFieldsFromMessageNode:messageNode]];
                if(pollJSON != nil)
                {
                    [[DataLayer sharedInstance] setPollJSON:pollJSON forHistoryId:historyId];
                    //isaCloud: a closing that came before its poll (older pages of the history, MAM) is already in the database: it is adopted now
                    [MLMessageProcessor adoptEarlierPollClosingsForPollHistoryId:historyId messageId:messageId inChat:buddyName forAccount:account];
                }
                else
                    DDLogWarn(@"Ignoring poll %@ without a title or with less than two options", messageId);
            }

            //isaCloud: the closing of a poll (<poll-closed>) is kept with its message. The poll it closes is marked as closed only if the closing
            //comes from its creator and matches it (title and emojis), see processPollClosedNode:... below
            if(historyId != nil && possiblyUnknownContact.isMuc && [messageNode check:@"{urn:fluux:poll:0}poll-closed"])
            {
                BOOL appliedToPoll = [MLMessageProcessor processPollClosedNode:messageNode historyId:historyId inChat:buddyName forAccount:account participantJid:participantJid occupantId:occupantId actualFrom:actualFrom];
                //isaCloud: a closing received from others, applied to its poll (or a repeated one), is not kept as a message: the poll shows its tally, one card per poll, without a notification.
                //Our own closing (inbound NO, reflected by the room) stays: xmpp.m reads its JSON by message id to send it again
                if(appliedToPoll && inbound)
                {
                    [[DataLayer sharedInstance] deleteMessageHistoryLocally:historyId];
                    historyId = nil;
                }
            }

            if(historyId != nil)
                message = [MLMessage createMessageFromHistoryID:historyId];
            if(message != nil && historyId != nil)      //check historyId to make static analyzer happy
            {
                DDLogVerbose(@"Added or LMC-replaced message in history db: %@", message);
                
                //send receive markers if requested, but DON'T do so for MLhistory messages (and don't do so for channel type mucs)
                if(
                    [[HelperTools defaultsDB] boolForKey:@"SendReceivedMarkers"] &&
                    [messageNode check:@"{urn:xmpp:receipts}request"] &&
                    ![messageNode.fromUser isEqualToString:account.connectionProperties.identity.jid] &&
                    !isMLhistory
                )
                {
                    //ignore unknown groupchats or channel-type mucs or stanzas from the groupchat itself (e.g. not from a participant having a full jid)
                    if(
                        //1:1 with user in our contact list that subscribed us (e.g. is allowed to see us)
                        (!possiblyUnknownContact.isMuc  && possiblyUnknownContact.isSubscribedFrom) ||
                        //muc group message from a user of this group
                        ([possiblyUnknownContact.mucType isEqualToString:kMucTypeGroup] && messageNode.fromResource)
                    )
                    {
                        XMPPMessage* receiptNode = [XMPPMessage new];
                        //the message type is needed so that the store hint is accepted by the server --> mirror the incoming type
                        receiptNode.attributes[@"type"] = [messageNode findFirst:@"/@type"];
                        receiptNode.attributes[@"to"] = messageNode.fromUser;
                        if([messageNode check:@"{urn:xmpp:receipts}request"])
                            [receiptNode setReceipt:messageId];
                        [receiptNode setStoreHint];
                        [account send:receiptNode];
                    }
                }

                //check if we have an outgoing message sent from another client on our account
                //if true we can mark all messages from this buddy as already read by us (using the other client)
                //this only holds rue for non-MLhistory messages of course
                //WARNING: kMonalMessageDisplayedNotice goes to chatViewController, kMonalDisplayedMessagesNotice goes to MLNotificationManager and activeChatsViewController/chatViewController
                //e.g.: kMonalMessageDisplayedNotice means "remote party read our message" and kMonalDisplayedMessagesNotice means "we read a message"
                if(body && stanzaid && !inbound && !isMLhistory)
                {
                    DDLogInfo(@"Got outgoing message to contact '%@' sent by another client, removing all notifications for unread messages of this contact", buddyName);
                    NSArray* unread = [[DataLayer sharedInstance] markMessagesAsReadForBuddy:buddyName andAccount:account.accountID tillStanzaId:stanzaid wasOutgoing:NO];
                    DDLogDebug(@"Marked as read: %@", unread);
                    
                    //remove notifications of all remotely read messages (indicated by sending a response message)
                    [[MLNotificationQueue currentQueue] postNotificationName:kMonalDisplayedMessagesNotice object:account userInfo:@{@"messagesArray":unread}];
                    
                    //update unread count in active chats list
                    if([unread count])
                    {
                        [possiblyUnknownContact updateUnreadCount];
                        [[MLNotificationQueue currentQueue] postNotificationName:kMonalContactRefresh object:account userInfo:@{
                            @"contact": possiblyUnknownContact,
                        }];
                    }
                }
                
                [[DataLayer sharedInstance] addActiveBuddies:buddyName forAccount:account.accountID];
                
                if(LMCReplaced)
                {
                    DDLogInfo(@"Sending out kMonalUpdatedMessageNotice notification for historyId %@", historyId);
                    [[MLNotificationQueue currentQueue] postNotificationName:kMonalUpdatedMessageNotice object:account userInfo:@{
                        @"message": message,
                        @"showAlert": @(showAlert),
                        @"contact": possiblyUnknownContact,
                        @"LMCReplaced": @YES,
                        @"correctedText": body,
                        @"reactionsUpdate": @NO,
                    }];
                }
                else
                {
                    DDLogInfo(@"Sending out kMonalNewMessageNotice notification for historyId %@", historyId);
                    [[MLNotificationQueue currentQueue] postNotificationName:kMonalNewMessageNotice object:account userInfo:@{
                        @"message": message,
                        @"showAlert": @(showAlert),
                        @"contact": possiblyUnknownContact,
                    }];
                }
                
                //try to automatically determine content type of filetransfers
                if(messageType == kMessageTypeFiletransfer && [[HelperTools defaultsDB] boolForKey:@"AutodownloadFiletransfers"])
                    [MLFiletransfer checkMimeTypeAndSizeForHistoryID:historyId];
            }
            else
                possiblyUpdatedStanzaId = YES;
        }
    }
    else if(!inbound)
        possiblyUpdatedStanzaId = YES;
    
    if(possiblyUpdatedStanzaId)
    {
        //just try to use the probably reflected message to update the stanzaid of our message in the db
        //messageId is always a proper origin-id in this case, because inbound == NO and Monal uses origin-ids
        NSNumber* historyId = [[DataLayer sharedInstance] hasMessageForStanzaId:stanzaid orMessageID:messageId withInboundDir:inbound occupantId:occupantId andJid:buddyName onAccount:account.accountID];
        if(historyId != nil)
        {
            //don't use `message = ...` because we don't want to return an MLMessage object as "new" message
            //if we only updated the stanzaid in our db
            MLMessage* updatedMessage = [MLMessage createMessageFromHistoryID:historyId];
            DDLogInfo(@"Sending out kMonalUpdatedMessageNotice notification for historyId %@", historyId);
                [[MLNotificationQueue currentQueue] postNotificationName:kMonalUpdatedMessageNotice object:account userInfo:@{
                    @"message": updatedMessage,
                    @"showAlert": @(NO),
                    @"contact": possiblyUnknownContact,
                    @"LMCReplaced": @NO,
                    @"stanzaId": nilWrapper(stanzaid),
                    @"reactionsUpdate": @NO,
                }];
            if(stanzaid)
                DDLogDebug(@"Managed to update stanzaid of message (or stanzaid already known): %@", updatedMessage);
            else
                DDLogWarn(@"MUC reflection without a stanzaid! This likely means that the MUC server doesn't support stanzaids. message: %@", updatedMessage);
        }
    }
    
    //handle message receipts
    if(
        [messageNode check:@"{urn:xmpp:receipts}received@id"] &&
        [messageNode.toUser isEqualToString:account.connectionProperties.identity.jid]
    )
    {
        NSString* msgId = [messageNode findFirst:@"{urn:xmpp:receipts}received@id"];
        
        //save in DB
        [[DataLayer sharedInstance] setMessageId:msgId andJid:messageNode.fromUser received:YES];
        
        //Post notice
        [[MLNotificationQueue currentQueue] postNotificationName:kMonalMessageReceivedNotice object:self userInfo:@{
            kMessageId:msgId,
            @"jid": messageNode.fromUser,
        }];
    }
    
    //handle chat-markers in groupchats slightly different
    if([messageNode check:@"{urn:xmpp:chat-markers:0}displayed@id"] && ownNick != nil)
    {
        //ignore unknown groupchats or channel-type mucs or stanzas from the groupchat itself (e.g. not from a participant having a full jid)
        if(possiblyUnknownContact.isMuc && [possiblyUnknownContact.mucType isEqualToString:kMucTypeGroup] && messageNode.fromResource)
        {
            //incoming chat markers from own account (muc echo, muc "carbon")
            //WARNING: kMonalMessageDisplayedNotice goes to chatViewController, kMonalDisplayedMessagesNotice goes to MLNotificationManager and activeChatsViewController/chatViewController
            //e.g.: kMonalMessageDisplayedNotice means "remote party read our message" and kMonalDisplayedMessagesNotice means "we read a message"
            if(!inbound)
            {
                DDLogInfo(@"Got OWN muc display marker in %@ for stanzaid: %@", buddyName, [messageNode findFirst:@"{urn:xmpp:chat-markers:0}displayed@id"]);
                NSArray* unread = [[DataLayer sharedInstance] markMessagesAsReadForBuddy:buddyName andAccount:account.accountID tillStanzaId:[messageNode findFirst:@"{urn:xmpp:chat-markers:0}displayed@id"] wasOutgoing:NO];
                DDLogDebug(@"Marked as read: %@", unread);
                
                //remove notifications of all remotely read messages (indicated by sending a display marker)
                [[MLNotificationQueue currentQueue] postNotificationName:kMonalDisplayedMessagesNotice object:account userInfo:@{@"messagesArray":unread}];
                
                //update unread count in active chats list
                if([unread count])
                {
                    [possiblyUnknownContact updateUnreadCount];
                    [[MLNotificationQueue currentQueue] postNotificationName:kMonalContactRefresh object:account userInfo:@{
                        @"contact": possiblyUnknownContact,
                    }];
                }
            }
            //incoming chat markers from participant
            //this will mark groupchat messages as read as soon as one of the participants sends a displayed chat-marker
            //WARNING: kMonalMessageDisplayedNotice goes to chatViewController, kMonalDisplayedMessagesNotice goes to MLNotificationManager and activeChatsViewController/chatViewController
            //e.g.: kMonalMessageDisplayedNotice means "remote party read our message" and kMonalDisplayedMessagesNotice means "we read a message"
            else
            {
                DDLogInfo(@"Got remote muc display marker from %@ for stanzaid: %@", messageNode.from, [messageNode findFirst:@"{urn:xmpp:chat-markers:0}displayed@id"]);
                NSArray* unread = [[DataLayer sharedInstance] markMessagesAsReadForBuddy:buddyName andAccount:account.accountID tillStanzaId:[messageNode findFirst:@"{urn:xmpp:chat-markers:0}displayed@id"] wasOutgoing:YES];
                DDLogDebug(@"Marked as displayed: %@", unread);
                for(MLMessage* msg in unread)
                    [[MLNotificationQueue currentQueue] postNotificationName:kMonalMessageDisplayedNotice object:account userInfo:@{@"message":msg, kMessageId:msg.messageId}];
            }
        }
    }
    else if([messageNode check:@"{urn:xmpp:chat-markers:0}displayed@id"])
    {
        //incoming chat markers from contact
        //WARNING: kMonalMessageDisplayedNotice goes to chatViewController, kMonalDisplayedMessagesNotice goes to MLNotificationManager and activeChatsViewController/chatViewController
        //e.g.: kMonalMessageDisplayedNotice means "remote party read our message" and kMonalDisplayedMessagesNotice means "we read a message"
        if(inbound)
        {
            DDLogInfo(@"Got remote display marker from %@ for message id: %@", messageNode.fromUser, [messageNode findFirst:@"{urn:xmpp:chat-markers:0}displayed@id"]);
            NSArray* unread = [[DataLayer sharedInstance] markMessagesAsReadForBuddy:messageNode.fromUser andAccount:account.accountID tillStanzaId:[messageNode findFirst:@"{urn:xmpp:chat-markers:0}displayed@id"] wasOutgoing:YES];
            DDLogDebug(@"Marked as displayed: %@", unread);
            for(MLMessage* msg in unread)
                [[MLNotificationQueue currentQueue] postNotificationName:kMonalMessageDisplayedNotice object:account userInfo:@{@"message":msg, kMessageId:msg.messageId}];
        }
        //incoming chat markers from own account (carbon copy)
        //WARNING: kMonalMessageDisplayedNotice goes to chatViewController, kMonalDisplayedMessagesNotice goes to MLNotificationManager and activeChatsViewController/chatViewController
        //e.g.: kMonalMessageDisplayedNotice means "remote party read our message" and kMonalDisplayedMessagesNotice means "we read a message"
        else
        {
            DDLogInfo(@"Got OWN display marker to %@ for message id: %@", messageNode.toUser, [messageNode findFirst:@"{urn:xmpp:chat-markers:0}displayed@id"]);
            NSArray* unread = [[DataLayer sharedInstance] markMessagesAsReadForBuddy:messageNode.toUser andAccount:account.accountID tillStanzaId:[messageNode findFirst:@"{urn:xmpp:chat-markers:0}displayed@id"] wasOutgoing:NO];
            DDLogDebug(@"Marked as read: %@", unread);
            
            //remove notifications of all remotely read messages (indicated by sending a display marker)
            [[MLNotificationQueue currentQueue] postNotificationName:kMonalDisplayedMessagesNotice object:account userInfo:@{@"messagesArray":unread}];
            
            //update unread count in active chats list
            if([unread count])
            {
                [possiblyUnknownContact updateUnreadCount];
                [[MLNotificationQueue currentQueue] postNotificationName:kMonalContactRefresh object:account userInfo:@{
                    @"contact": possiblyUnknownContact,
                }];
            }
        }
    }
    
    //handle typing notifications but ignore them in appex or for mam fetches (*any* mam fetches are ignored here, chatstates should *never* be in a mam archive!)
    if(![HelperTools isAppExtension] && ![outerMessageNode check:@"{urn:xmpp:mam:2}result"])
    {
        //only use "is typing" messages when not older than 2 minutes (always allow "not typing" messages)
        if(
            [messageNode check:@"{http://jabber.org/protocol/chatstates}*"] &&
            [[DataLayer sharedInstance] checkCap:@"http://jabber.org/protocol/chatstates" forUser:messageNode.fromUser onAccountID:account.accountID]
        )
        {
            //deduce state
            BOOL composing = NO;
            if([@"active" isEqualToString:[messageNode findFirst:@"{http://jabber.org/protocol/chatstates}*$"]])
                composing = NO;
            else if([@"composing" isEqualToString:[messageNode findFirst:@"{http://jabber.org/protocol/chatstates}*$"]])
                composing = YES;
            else if([@"paused" isEqualToString:[messageNode findFirst:@"{http://jabber.org/protocol/chatstates}*$"]])
                composing = NO;
            else if([@"inactive" isEqualToString:[messageNode findFirst:@"{http://jabber.org/protocol/chatstates}*$"]])
                composing = NO;
            
            //handle state
            if(
                (
                    composing &&
                    (
                        ![messageNode check:@"{urn:xmpp:delay}delay@stamp"] ||
                        [[NSDate date] timeIntervalSinceDate:[messageNode findFirst:@"{urn:xmpp:delay}delay@stamp|datetime"]] < 120
                    )
                ) ||
                !composing
            )
            {
                [[MLNotificationQueue currentQueue] postNotificationName:kMonalLastInteractionUpdatedNotice object:self userInfo:@{
                    @"jid": messageNode.fromUser,
                    @"accountID": account.accountID,
                    @"isTyping": composing ? @YES : @NO
                }];
                //send "not typing" notifications (kMonalLastInteractionUpdatedNotice) 60 seconds after the last isTyping was received
                @synchronized(_typingNotifications) {
                    //copy needed values into local variables to not retain self by our timer block
                    NSString* jid = messageNode.fromUser;
                    //abort old timer on new isTyping or isNotTyping message
                    if(_typingNotifications[messageNode.fromUser])
                    {
                        ((monal_void_block_t) _typingNotifications[messageNode.fromUser])();
                        [_typingNotifications removeObjectForKey:messageNode.fromUser];
                    }
                    //start a new timer for every isTyping message
                    if(composing)
                    {
                        _typingNotifications[messageNode.fromUser] = createTimer(60, (^{
                            [[MLNotificationQueue currentQueue] postNotificationName:kMonalLastInteractionUpdatedNotice object:[[NSDate date] initWithTimeIntervalSince1970:0] userInfo:@{
                                @"jid": jid,
                                @"accountID": account.accountID,
                                @"isTyping": @NO
                            }];
                        }));
                    }
                }
            }
        }
    }

    return message;
}


//isaCloud: the fields of the <poll> element of a message (urn:fluux:poll:0), as ISACloudPolls.pollJSONFromFields: wants them. Empty when there is no poll element
+(NSDictionary*) pollFieldsFromMessageNode:(MLXMLNode*) messageNode
{
    NSMutableDictionary* fields = [NSMutableDictionary new];
    NSArray* pollNodes = [messageNode find:@"{urn:fluux:poll:0}poll"];
    if(pollNodes.count == 0)
        return fields;
    MLXMLNode* pollNode = pollNodes.firstObject;
    NSString* title = [pollNode findFirst:@"title#"];
    if(title != nil)
        fields[@"title"] = title;
    NSString* description = [pollNode findFirst:@"description#"];
    if(description != nil)
        fields[@"description"] = description;
    fields[@"allowMultiple"] = @([self isTrueXMLBoolean:pollNode.attributes[@"allow-multiple"]]);
    fields[@"hideResults"] = @([self isTrueXMLBoolean:pollNode.attributes[@"hide-results"]]);
    if(pollNode.attributes[@"deadline"] != nil)
        fields[@"deadline"] = pollNode.attributes[@"deadline"];
    NSMutableArray* options = [NSMutableArray new];
    for(MLXMLNode* option in [pollNode find:@"option"])
        [options addObject:@{
            @"emoji": option.attributes[@"emoji"] ?: @"",
            @"label": option.data ?: @"",
        }];
    fields[@"options"] = options;
    return fields;
}

//isaCloud: the fields of the <poll-closed> element of a message (urn:fluux:poll:0), as ISACloudPolls.closedJSONFromFields: wants them. Empty when there is none
+(NSDictionary*) pollClosedFieldsFromMessageNode:(MLXMLNode*) messageNode
{
    NSMutableDictionary* fields = [NSMutableDictionary new];
    NSArray* closedNodes = [messageNode find:@"{urn:fluux:poll:0}poll-closed"];
    if(closedNodes.count == 0)
        return fields;
    MLXMLNode* closedNode = closedNodes.firstObject;
    if(closedNode.attributes[@"message-id"] != nil)
        fields[@"messageId"] = closedNode.attributes[@"message-id"];
    NSString* title = [closedNode findFirst:@"title#"];
    if(title != nil)
        fields[@"title"] = title;
    NSString* description = [closedNode findFirst:@"description#"];
    if(description != nil)
        fields[@"description"] = description;
    NSMutableArray* tally = [NSMutableArray new];
    for(MLXMLNode* line in [closedNode find:@"tally"])
        [tally addObject:@{
            @"emoji": line.attributes[@"emoji"] ?: @"",
            @"label": line.attributes[@"label"] ?: @"",
            @"count": line.attributes[@"count"] ?: @"",
            @"voters": line.attributes[@"voters"] ?: @"",
        }];
    fields[@"tally"] = tally;
    return fields;
}

+(BOOL) isTrueXMLBoolean:(NSString* _Nullable) value
{
    return [value isEqualToString:@"true"] || [value isEqualToString:@"1"];
}

//isaCloud: the closing of a poll from a group or channel. The closing is kept with its message; the poll it closes gets its closed-at only when
//(1) the poll is in this chat and not closed yet, (2) the closing comes from the creator of the poll, (3) title and emojis match the poll.
//A closing that does not match is kept, but the poll stays open. The voters of the closing are NOT compared with the reactions (they are nicks)
+(BOOL) processPollClosedNode:(MLXMLNode*) messageNode historyId:(NSNumber*) historyId inChat:(NSString*) chat forAccount:(xmpp*) account participantJid:(NSString* _Nullable) participantJid occupantId:(NSString* _Nullable) occupantId actualFrom:(NSString* _Nullable) actualFrom
{
    NSDictionary* fields = [self pollClosedFieldsFromMessageNode:messageNode];
    NSString* closedJSON = [ISACloudPolls closedJSONFromFields:fields];
    if(closedJSON == nil)
    {
        DDLogWarn(@"Ignoring poll-closed without a message-id or a title in chat %@", chat);
        return NO;
    }
    [[DataLayer sharedInstance] setPollClosedJSON:closedJSON forHistoryId:historyId];

    //the poll is looked up by its client id (message-id), in this chat only: a stanza id would not match here
    NSNumber* pollHistoryId = [[DataLayer sharedInstance] historyIdOfPollMessageId:fields[@"messageId"] inChat:chat forAccount:account.accountID];
    if(pollHistoryId == nil)
    {
        DDLogInfo(@"Poll %@ closed in %@ is not in our database (yet), nothing to mark", fields[@"messageId"], chat);
        return NO;
    }
    MLMessage* poll = [MLMessage createMessageFromHistoryID:pollHistoryId];

    //the creator: the participant jid in groups, else the occupant id, else the nick (see PollRules.sameCreator)
    BOOL sameCreator = [ISACloudPolls isClosingFromParticipantJid:participantJid occupantId:occupantId nick:actualFrom creatorOfPollWithParticipantJid:poll.participantJid occupantId:poll.occupantId nick:poll.actualFrom];
    if(!sameCreator)
    {
        DDLogWarn(@"Ignoring poll-closed for poll %@ from someone else than its creator", fields[@"messageId"]);
        return NO;
    }
    if(![ISACloudPolls isClosedJSON:closedJSON matchingPollJSON:poll.poll])
    {
        DDLogWarn(@"Ignoring poll-closed for poll %@: title or emojis do not match the poll", fields[@"messageId"]);
        return NO;
    }
    if(poll.pollClosedAt != nil)
    {
        DDLogInfo(@"Poll %@ is already closed, dropping the repeated closing", fields[@"messageId"]);
        return YES;
    }

    NSDate* stamp = [messageNode findFirst:@"{urn:xmpp:delay}delay@stamp|datetime"];
    if(stamp == nil)
        stamp = [NSDate date];
    //isaCloud: the original (and its duplicates) keep the closed JSON too, so the tally shows in the poll itself
    [[DataLayer sharedInstance] setPollClosedJSON:closedJSON closedAt:@((long long)([stamp timeIntervalSince1970] * 1000)) forPollMessageId:fields[@"messageId"] inChat:chat forAccount:account.accountID];
    DDLogInfo(@"Poll %@ in %@ closed by its creator", fields[@"messageId"], chat);

    //isaCloud: the cached poll takes its closed JSON and closed-at at once, and the chat draws its card again (ChatView, kMonalUpdatedMessageNotice with pollUpdate)
    poll.pollClosed = closedJSON;
    poll.pollClosedAt = stamp;
    DDLogInfo(@"Sending out kMonalUpdatedMessageNotice notification for the closed poll %@", pollHistoryId);
    [[MLNotificationQueue currentQueue] postNotificationName:kMonalUpdatedMessageNotice object:account userInfo:@{
        @"message": poll,
        @"showAlert": @NO,
        @"contact": poll.chatContact,
        @"LMCReplaced": @NO,
        @"reactionsUpdate": @NO,
        @"pollUpdate": @YES,
    }];
    return YES;
}

//isaCloud: a poll that arrives after its closing (MAM pages the newer closing first, see processPollClosedNode:...). The closings of this poll
//that are already in the database are checked now, as if they had come now: the oldest valid one closes the poll (when it is open), every valid
//one of ours is kept, every valid one received is removed from the history (the poll shows the tally)
+(void) adoptEarlierPollClosingsForPollHistoryId:(NSNumber*) pollHistoryId messageId:(NSString*) messageId inChat:(NSString*) chat forAccount:(xmpp*) account
{
    NSArray<NSNumber*>* closingIds = [[DataLayer sharedInstance] pollClosingHistoryIdsForPollMessageId:messageId inChat:chat forAccount:account.accountID];
    if(closingIds.count == 0)
        return;
    MLMessage* poll = [MLMessage createMessageFromHistoryID:pollHistoryId];
    if(poll == nil || poll.poll == nil)
        return;

    BOOL adopted = NO;
    for(NSNumber* closingId in closingIds)
    {
        MLMessage* closing = [MLMessage createMessageFromHistoryID:closingId];
        if(closing == nil || closing.pollClosed == nil)
            continue;
        NSDictionary* closedFields = [ISACloudPolls closedFieldsFromJSON:closing.pollClosed];
        if(closedFields == nil || ![messageId isEqualToString:closedFields[@"messageId"]])
        {
            DDLogWarn(@"Closing %@ in %@ is not a closing of poll %@, skipping it", closingId, chat, messageId);
            continue;
        }
        if(![ISACloudPolls isClosingFromParticipantJid:closing.participantJid occupantId:closing.occupantId nick:closing.actualFrom creatorOfPollWithParticipantJid:poll.participantJid occupantId:poll.occupantId nick:poll.actualFrom])
        {
            DDLogWarn(@"Closing %@ for poll %@ is not from its creator, skipping it", closingId, messageId);
            continue;
        }
        if(![ISACloudPolls isClosedJSON:closing.pollClosed matchingPollJSON:poll.poll])
        {
            DDLogWarn(@"Closing %@ for poll %@: title or emojis do not match the poll, skipping it", closingId, messageId);
            continue;
        }

        //the first valid closing (the oldest, the list is sorted by time) closes the poll, when it is open
        if(!adopted && poll.pollClosedAt == nil)
        {
            NSNumber* closedAtMillis = @((long long)([closing.timestamp timeIntervalSince1970] * 1000));
            [[DataLayer sharedInstance] setPollClosedJSON:closing.pollClosed closedAt:closedAtMillis forPollMessageId:messageId inChat:chat forAccount:account.accountID];
            poll.pollClosed = closing.pollClosed;
            poll.pollClosedAt = closing.timestamp;
            adopted = YES;
            DDLogInfo(@"Poll %@ adopted the earlier closing %@", messageId, closingId);
        }

        //a closing received from others is not kept as a message (see processMessage:), ours stays for xmpp.m
        if(closing.inbound)
        {
            [[DataLayer sharedInstance] deleteMessageHistoryLocally:closingId];
            DDLogInfo(@"Sending out kMonalDeletedMessageNotice notification for historyId %@", closingId);
            [[MLNotificationQueue currentQueue] postNotificationName:kMonalDeletedMessageNotice object:account userInfo:@{
                @"historyId": closingId,
                @"contact": poll.chatContact,
            }];
        }
    }

    if(adopted)
    {
        DDLogInfo(@"Sending out kMonalUpdatedMessageNotice notification for the closed poll %@", pollHistoryId);
        [[MLNotificationQueue currentQueue] postNotificationName:kMonalUpdatedMessageNotice object:account userInfo:@{
            @"message": poll,
            @"showAlert": @NO,
            @"contact": poll.chatContact,
            @"LMCReplaced": @NO,
            @"reactionsUpdate": @NO,
            @"pollUpdate": @YES,
        }];
    }
}
@end
