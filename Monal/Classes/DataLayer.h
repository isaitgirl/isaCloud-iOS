//
//  DataLayer.h
//  SworIM
//
//  Created by Anurodh Pokharel on 3/28/09.
//  Copyright 2009 __MyCompanyName__. All rights reserved.
//

#import <Foundation/Foundation.h>
#import <monalxmpp/MLConstants.h>
#import <monalxmpp/XMPPPresence.h>
#import <monalxmpp/MLMessage.h>
#import <monalxmpp/MLContact.h>
#import <monalxmpp/MLPromise.h>
#import <monalxmpp/MLContactSoftwareVersionInfo.h>

NS_ASSUME_NONNULL_BEGIN

//isaCloud: a room's occupants can have hats (XEP-0317); posted on the main thread when the hats of an occupant change, userInfo has "room"
extern NSString* const kMonalMucHatsUpdated;
//isaCloud: an avatar of a person who is not our contact was fetched or removed (userInfo: owner, see getRemoteAvatarInfoForOwner:)
extern NSString* const kMonalRemoteAvatarUpdated;

@class MLSQLite;

@interface DataLayer : NSObject

extern NSString* const kAccountID;
extern NSString* const kAccountState;
extern NSString* const kDomain;
extern NSString* const kEnabled;
extern NSString* const kNeedsPasswordMigration;
extern NSString* const kPlainActivated;
//isaCloud supervision: the account is supervised (column isacloud_supervised, migration 13 of +migrateISACloudDB:); key of addAccountWithDictionary:
extern NSString* const kIsaCloudSupervised;

extern NSString* const kServer;
extern NSString* const kPort;
extern NSString* const kResource;
extern NSString* const kDirectTLS;
extern NSString* const kRosterName;

extern NSString* const kUsername;

extern NSString* const kMessageTypeStatus;
extern NSString* const kMessageTypeMessageDraft;
extern NSString* const kMessageTypeText;
extern NSString* const kMessageTypeGeo;
extern NSString* const kMessageTypeUrl;
extern NSString* const kMessageTypeFiletransfer;

+(DataLayer*) sharedInstance;
-(NSString* _Nullable) exportDB;
-(void) clearAvatarHashCache;
-(void) createTransaction:(monal_void_block_t) block;
-(void) addEndTransactionTrigger:(monal_void_block_t) trigger withLocation:(NSString*) location;
-(BOOL) vacuum;

//Roster
-(NSString *) getRosterVersionForAccount:(NSNumber*) accountID;
-(void) setRosterVersion:(NSString *) version forAccount: (NSNumber*) accountID;

// Buddy Commands
-(BOOL) addContact:(NSString*) contact  forAccount:(NSNumber*) accountID nickname:(NSString* _Nullable) nickName;
-(void) removeBuddy:(NSString*) buddy forAccount:(NSNumber*) accountID;
-(BOOL) clearBuddies:(NSNumber*) accountID;
-(NSDictionary* _Nullable) contactDictionaryForUsername:(NSString*) username forAccount: (NSNumber*) accountID;

/**
 should be called when a new session needs to be established
 */
-(BOOL) resetContactsForAccount:(NSNumber*) accountID;

-(NSMutableArray<MLContact*>*) searchContactsWithString:(NSString*) search;

-(NSArray<MLContact*>*) contactList;
-(NSArray<MLContact*>*) contactListWithJid:(NSString*) jid;
-(NSArray<MLContact*>*) possibleGroupMembersForAccount:(NSNumber*) accountID;
-(NSArray<NSString*>*) resourcesForContact:(MLContact* _Nonnull)contact ;
-(MLContactSoftwareVersionInfo* _Nullable) getSoftwareVersionInfoForContact:(NSString*)contact resource:(NSString*)resource andAccount:(NSNumber*)account;
-(void) setSoftwareVersionInfoForContact:(NSString*)contact
                                resource:(NSString*)resource
                              andAccount:(NSNumber*)account
                                withSoftwareInfo:(MLContactSoftwareVersionInfo*) newSoftwareInfo;

#pragma mark Ver string and Capabilities

-(BOOL) checkCap:(NSString*) cap forUser:(NSString*) user onAccountID:(NSNumber*) accountID;
-(BOOL) checkCap:(NSString*) cap forUser:(NSString*) user andResource:(NSString*) resource onAccountID:(NSNumber*) accountID;
-(NSString*) getVerForUser:(NSString*) user andResource:(NSString*) resource onAccountID:(NSNumber*) accountID;
-(void) setVer:(NSString*) ver forUser:(NSString*) user andResource:(NSString*) resource onAccountID:(NSNumber*) accountID;
-(NSSet* _Nullable) getCapsforVer:(NSString*) ver onAccountID:(NSNumber*) accountID;
-(void) setCaps:(NSSet*) caps forVer:(NSString*) ver onAccountID:(NSNumber*) accountID;

#pragma mark  presence functions
-(void) setResourceOnline:(XMPPPresence*) presenceObj forAccount:(NSNumber*) accountID;
-(void) setOnlineBuddy:(XMPPPresence*) presenceObj forAccount:(NSNumber*) accountID;
-(void) setOfflineBuddy:(XMPPPresence*) presenceObj forAccount:(NSNumber*) accountID;

-(void) setBuddyStatus:(XMPPPresence*) presenceObj forAccount:(NSNumber*) accountID;
-(NSString*) buddyStatus:(NSString*) buddy forAccount:(NSNumber*) accountID;

-(void) setBuddyState:(XMPPPresence*) presenceObj forAccount:(NSNumber*) accountID;
-(NSString*) buddyState:(NSString*) buddy forAccount:(NSNumber*) accountID;

-(BOOL) hasContactRequestForContact:(MLContact*) contact;
-(NSMutableArray*) allContactRequests;
-(void) addContactRequest:(MLContact *) requestor;
-(void) deleteContactRequest:(MLContact *) requestor; 

#pragma mark Contact info

-(void) setFullName:(NSString*) fullName forContact:(NSString*) contact andAccount:(NSNumber*) accountID;

-(void) setAvatarHash:(NSString*) hash forContact:(NSString*) contact andAccount:(NSNumber*) accountID;
-(NSString*) getAvatarHashForContact:(NSString*) buddy andAccount:(NSNumber*) accountID;

-(BOOL) saveMessageDraft:(NSString*) buddy forAccount:(NSNumber*) accountID withComment:(NSString*) comment;
-(NSString* _Nullable) loadMessageDraft:(NSString*) buddy forAccount:(NSNumber*) accountID;
-(NSDictionary* _Nullable) getDraftMessageDictionaryForJid:(NSString*) jid onAccount:(NSNumber*) accountID;

#pragma mark - MUC

-(BOOL) initMuc:(NSString*) room forAccountID:(NSNumber*) accountID andMucNick:(NSString* _Nullable) mucNick;
-(void) cleanupParticipantsListFor:(NSString*) room onAccountID:(NSNumber*) accountID;
-(void) cleanupMembersListFor:(NSString*) room andType:(NSString*) type onAccountID:(NSNumber*) accountID;
-(void) addMember:(NSDictionary*) member toMuc:(NSString*) room forAccountID:(NSNumber*) accountID;
-(void) removeMember:(NSDictionary*) member fromMuc:(NSString*) room forAccountID:(NSNumber*) accountID;
-(void) addParticipant:(NSDictionary*) participant toMuc:(NSString*) room forAccountID:(NSNumber*) accountID;
-(void) removeParticipant:(NSDictionary*) participant fromMuc:(NSString*) room forAccountID:(NSNumber*) accountID;
-(void) addVoiceRequestBy:(NSString*) jid occupyingNick:(NSString* _Nullable) nick inRoom:(MLContact*) contact;
-(void) removeVoiceRequestBy:(NSString*) jid inRoom:(MLContact*) contact;
-(NSArray*) getVoiceRequestsForRoom:(MLContact*) contact;
-(NSDictionary* _Nullable) getParticipantForNick:(NSString*) nick inRoom:(NSString*) room forAccountID:(NSNumber*) accountID;
-(NSDictionary* _Nullable) getParticipantForOccupant:(NSString*) occupant inRoom:(NSString*) room forAccountID:(NSNumber*) accountID;
//isaCloud: hats of an occupant (dictionaries with "uri" and "title"), saved in the database and replaced by every presence of the occupant
-(void) setMucHats:(NSArray<NSDictionary<NSString*, NSString*>*>*) hats forRoom:(NSString*) room nick:(NSString*) nick forAccountID:(NSNumber*) accountID;
-(NSArray<NSDictionary<NSString*, NSString*>*>*) getMucHatsForRoom:(NSString*) room nick:(NSString*) nick forAccountID:(NSNumber*) accountID;
//isaCloud: avatars of people we have no PEP avatar from. "owner" is the bare jid (members of groups) or room|occupant-id (participants of channels).
//Returns @{hash, fetched_hash, failed_hash, failed_at, fail_count} (strings as NSNull when unset) or nil when the owner is unknown
-(NSDictionary* _Nullable) getRemoteAvatarInfoForOwner:(NSString*) owner forAccountID:(NSNumber*) accountID;
//saves the hash seen in a presence (empty string: no avatar), returns YES if it differs from the one saved before
-(BOOL) noteRemoteAvatarHash:(NSString*) hash forOwner:(NSString*) owner forAccountID:(NSNumber*) accountID;
-(void) setRemoteAvatarFetchedHash:(NSString* _Nullable) hash forOwner:(NSString*) owner forAccountID:(NSNumber*) accountID;
//remembers a failed attempt for this hash and returns how many attempts failed in a row
-(NSInteger) setRemoteAvatarFailedForHash:(NSString*) hash forOwner:(NSString*) owner forAccountID:(NSNumber*) accountID;
-(NSArray<NSDictionary<NSString*, id>*>*) getMembersAndParticipantsOfMuc:(NSString*) room forAccountID:(NSNumber*) accountID;
-(NSString* _Nullable) getOwnAffiliationInGroupOrChannel:(MLContact*) contact;
-(NSString* _Nullable) getOwnRoleInGroupOrChannel:(MLContact*) contact;
-(void) addMucFavorite:(NSString*) room forAccountID:(NSNumber*) accountID andMucNick:(NSString* _Nullable) mucNick;
-(NSString*) lastStanzaIdForMuc:(NSString* _Nonnull) room andAccount:(NSNumber* _Nonnull) accountID;
-(void) setLastStanzaId:(NSString*) lastStanzaId forMuc:(NSString* _Nonnull) room andAccount:(NSNumber* _Nonnull) accountID;
-(BOOL) isBuddyMuc:(NSString*) buddy forAccount:(NSNumber*) accountID;

-(NSString* _Nullable) ownNickNameforMuc:(NSString*) room forAccount:(NSNumber*) accountID;
-(BOOL) updateOwnNickName:(NSString*) nick forMuc:(NSString*) room forAccount:(NSNumber*) accountID;

-(BOOL) updateOwnOccupantID:(NSString* _Nullable) occupantID forMuc:(NSString*) room onAccountID:(NSNumber*) accountID;
-(NSString* _Nullable) getOwnOccupantIdForMuc:(NSString*) room onAccountID:(NSNumber*) accountID;

-(BOOL) updateMucSubject:(NSString*) subject forAccount:(NSNumber*) accountID andRoom:(NSString*) room;
-(NSString*) mucSubjectforAccount:(NSNumber*) accountID andRoom:(NSString*) room;

-(NSSet*) listMucsForAccount:(NSNumber*) accountID;
-(BOOL) deleteMuc:(NSString*) room forAccountID:(NSNumber*) accountID;

-(void) updateMucTypeTo:(NSString*) type forRoom:(NSString*) room andAccount:(NSNumber*) accountID;
-(NSString*) getMucTypeOfRoom:(NSString*) room andAccount:(NSNumber*) accountID;

//isaCloud: days of MAM history to catch up on connect for public channels (0 = whole archive, default 7)
-(NSInteger) mamCatchupDaysForMuc:(NSString*) room andAccount:(NSNumber*) accountID;
-(void) setMamCatchupDays:(NSInteger) days forMuc:(NSString*) room andAccount:(NSNumber*) accountID;

//isaCloud muc-light: raw per room setting of a light channel: nil = automatic, @1 = forced on, @0 = forced off (migration 10 of +migrateISACloudDB:)
-(NSNumber* _Nullable) mucLightSettingForMuc:(NSString*) room andAccount:(NSNumber*) accountID;
//isaCloud muc-light: sets the raw per room setting, nil = automatic
-(void) setMucLightSetting:(NSNumber* _Nullable) value forMuc:(NSString*) room andAccount:(NSNumber*) accountID;
//isaCloud muc-light: effective value: an explicit setting wins, automatic means YES only for a room of type channel
-(BOOL) isMucLight:(NSString*) room forAccount:(NSNumber*) accountID;
//isaCloud muc-light: start of the current gap (the app was inactive with light rooms since then), nil if there is no gap
-(NSDate* _Nullable) mucLightGapStartForAccount:(NSNumber*) accountID;
//isaCloud muc-light: sets the start of the gap, nil clears it
-(void) setMucLightGapStart:(NSDate* _Nullable) date forAccount:(NSNumber*) accountID;
//isaCloud muc-light: starts a gap now, unless there already is one (keeps the older start)
//isaCloud muc-light: the highest history id of this chat, nil if it has no messages
-(NSNumber* _Nullable) maxHistoryIdForContact:(NSString*) buddy forAccount:(NSNumber*) accountID;
/**
 isaCloud muc-light: number of messages of this chat with a history id > h0 (the ones a gap fill fetched). Only for the log.
 */
-(NSNumber* _Nullable) isaCloudCountOfMessagesForContact:(NSString*) buddy forAccount:(NSNumber*) accountID afterHistoryId:(NSNumber*) h0;

/**
 isaCloud muc-light: after a gap fill from the archive, puts the chat back in time order. L_out = the live messages of this chat that arrived
 during the gap (ids <= h0 with a timestamp >= gapStart, later than some message fetched by the fill). If there are none, nothing moves.
 Otherwise T = the oldest timestamp of L_out, and S = L_out plus every message of this chat with id > h0 and timestamp >= T (the fetched
 ones). Every row of S is copied to a new history id at the end, in (timestamp, message_history_id) order, so the result is
 [old rows] [fetched rows older than T] [S in time order]. Copies every column (isaCloud ones too), moves filetransfer_info and reactions,
 updates the search index and deletes the old rows. All in ONE write transaction.
 Returns an array of @[oldHistoryId, newHistoryId] pairs for ALL moved rows, in the order they were copied (empty if nothing had to move).
 The rows that came in live are the pairs with oldHistoryId <= h0; the caller knows h0.
 */
-(NSArray<NSArray<NSNumber*>*>*) isaCloudMoveLiveMessagesAfterGapFillInChat:(NSString*) buddy forAccount:(NSNumber*) accountID gapStart:(NSDate*) gapStart maxHistoryIdBeforeFill:(NSNumber*) h0;

/**
 Calls with YES if contact  has already been added to the database for this account
 */
-(BOOL) isContactInList:(NSString*) buddy forAccount:(NSNumber*) accountID;

#pragma mark - account commands
-(NSNumber*) accountCnts;
-(NSArray*) accountList;
-(NSNumber*) enabledAccountCnts;
-(NSArray*) enabledAccountList;
-(BOOL) isAccountEnabled:(NSNumber*) accountID;
-(BOOL) doesAccountExistUser:(NSString*) user andDomain:(NSString *) domain;
-(NSNumber* _Nullable) accountIDForUser:(NSString*) user andDomain:(NSString *) domain;

-(NSMutableDictionary* _Nullable) detailsForAccount:(NSNumber*) accountID;

-(BOOL) updateAccounWithDictionary:(NSDictionary *) dictionary;
-(NSNumber* _Nullable) addAccountWithDictionary:(NSDictionary *) dictionary;


-(BOOL) removeAccount:(NSNumber*) accountID;

/**
 password migration
 */
-(BOOL) disableAccountForPasswordMigration:(NSNumber*) accountID;
-(NSArray*) accountListNeedingPasswordMigration;

-(BOOL) isPlainActivatedForAccount:(NSNumber*) accountID;
-(BOOL) deactivatePlainForAccount:(NSNumber*) accountID;

#pragma mark isaCloud: supervision (columns isacloud_supervised and isacloud_safety_tips_seen of account, migration 13 of +migrateISACloudDB:)
//isaCloud supervision: the marker of the account (set at the registration through the invite link); after every successful read of the circles it follows the server (IsaCloudSupervision syncSupervisionMarker), so it is also turned off when the supervision is removed. Alone, it decides only until the first read (right after the registration, or without connection)
-(BOOL) isaCloudIsSupervisedForAccount:(NSNumber*) accountID;
-(void) isaCloudSetSupervised:(BOOL) supervised forAccount:(NSNumber*) accountID;
//isaCloud supervision: the "Before you chat" reminder was understood by the person (per account; a new row of the account shows it again)
-(BOOL) isaCloudSafetyTipsSeenForAccount:(NSNumber*) accountID;
-(void) isaCloudSetSafetyTipsSeen:(BOOL) seen forAccount:(NSNumber*) accountID;

-(BOOL) isPasswordAutogeneratedForAccount:(NSNumber*) accountID;
-(BOOL) setPasswordAutogenerated:(BOOL) passwordAutogenerated forAccount:(NSNumber*) accountID;

-(NSMutableDictionary* _Nullable) readStateForAccount:(NSNumber*) accountID;
-(void) persistState:(NSDictionary*) state forAccount:(NSNumber*) accountID;

#pragma mark - message Commands
/**
 returns messages with the provided local id number
 */
-(NSNumber*) getAutodecrementHistoryId;
-(NSNumber*) getNewestHistoryEntryIdForAccount:(NSNumber*) accountID withMuc:(BOOL) muc;

-(NSNumber* _Nullable) hasMessageForStanzaId:(NSString*) stanzaId orMessageID:(NSString*) messageId withInboundDir:(BOOL) inbound occupantId:(NSString* _Nullable) occupantId andJid:(NSString*) jid onAccount:(NSNumber*) accountID;

/*
 adds a specified message to the database
 */
-(NSNumber*) addMessageToChatBuddy:(NSString*) buddyName withInboundDir:(BOOL) inbound forAccount:(NSNumber*) accountID withBody:(NSString*) message actuallyfrom:(NSString*) actualfrom occupantId:(NSString* _Nullable) occupantId participantJid:(NSString*_Nullable) participantJid sent:(BOOL) sent unread:(BOOL) unread messageId:(NSString*) messageid serverMessageId:(NSString*) stanzaid messageType:(NSString*) messageType andOverrideDate:(NSDate*) messageDate encrypted:(BOOL) encrypted displayMarkerWanted:(BOOL) displayMarkerWanted usingHistoryId:(NSNumber* _Nullable) historyId checkForDuplicates:(BOOL) checkForDuplicates;

/*
 Marks a message as sent. When the server acked it
 */
-(void) setMessageId:(NSString*_Nonnull) messageid andJid:(NSString*) jid sent:(BOOL) sent;

/**
 Marked when the client on the other end replies with a recived message
 */
-(void) setMessageId:( NSString* _Nonnull ) messageid andJid:(NSString*) jid received:(BOOL) received;
/**
 if the server replies with an error for a message, store it
 */
-(void) setMessageId:(NSString* _Nonnull) messageid andJid:(NSString*) jid errorType:(NSString *_Nonnull) errorType errorReason:(NSString *_Nonnull)errorReason;
-(BOOL) isReflectedGroupMessage:(NSString* _Nonnull) messageid andJid:(NSString* _Nonnull) jid;     //isaCloud

/// isaCloud: marks as failed the outgoing messages older than `before` that never got confirmed (a crash in the middle of sending
/// left them with sent=0 and nobody would retry them, so the chat showed the sending indicator forever). Returns how many changed.
-(NSUInteger) markStaleOutgoingMessagesAsFailedBefore:(NSDate* _Nonnull) before;
-(void) clearErrorOfMessageId:(NSString* _Nonnull) messageid;

/**
 sets a preview info for a specified message
 */
-(void) setMessageId:(NSString*_Nonnull) messageid previewText:(NSString *) text andPreviewImage:(NSString *) image;
-(void) setMessageId:(NSString*) messageid stanzaId:(NSString *) stanzaId;
-(void) setMessageHistoryId:(NSNumber*) historyId messageType:(NSString*) messageType;

-(NSDictionary*) getFiletransferInfoForHistoryId:(NSNumber*) historyId;
//isaCloud: makes sure the filetransfer_info row of a filetransfer message exists (an empty one, mime type and size are filled in later)
-(void) ensureFiletransferInfoForHistoryId:(NSNumber*) historyId;
-(void) setFiletransferInfoForHistoryId:(NSNumber*) historyId withMimeType:(NSString*) mimeType andSize:(NSNumber*) size;

-(void) clearMessages:(NSNumber*) accountID;
-(void) clearMessagesWithBuddy:(NSString*) buddy onAccount:(NSNumber*) accountID;
-(NSNumber*) autoDeleteMessagesAfterInterval:(NSTimeInterval)interval;
-(void) retractMessageHistory:(NSNumber *) messageNo;
-(void) deleteMessageHistoryLocally:(NSNumber*) messageNo;
-(void) updateMessageHistory:(NSNumber*) messageNo withText:(NSString*) newText;
-(NSNumber* _Nullable) getLMCHistoryIDForMessageId:(NSString*) messageid from:(NSString*) from occupantId:(NSString* _Nullable) occupantId participantJid:(NSString* _Nullable) participantJid andAccount:(NSNumber*) accountID;
-(NSNumber* _Nullable) getRetractionHistoryIDForMessageId:(NSString*) messageid from:(NSString*) from participantJid:(NSString* _Nullable) participantJid occupantId:(NSString* _Nullable) occupantId andAccount:(NSNumber*) accountID;
-(NSNumber* _Nullable) getRetractionHistoryIDForModeratedStanzaId:(NSString*) stanzaId from:(NSString*) from andAccount:(NSNumber*) accountID;

-(NSNumber* _Nullable) getReactionHistoryIDForMessageIdOrStanzaId:(NSString*) someId inChat:(MLContact*) contact;
-(void) setReactions:(NSOrderedSet*) reactions fromJid:(NSString* _Nullable) jid orOccupantId:(NSString* _Nullable) occupantId forHistoryId:(NSNumber*) historyId withDate:(NSDate*) date andActualFrom:(NSString* _Nullable) actualFrom;
-(NSArray<MLReactionsEntry*>*) getReactionsForHistoryId:(NSNumber*) historyId;

-(NSDate* _Nullable) returnTimestampForQuote:(NSNumber*) historyID;
-(BOOL) checkLMCEligible:(NSNumber*) historyID encrypted:(BOOL) encrypted historyBaseID:(NSNumber* _Nullable) historyBaseID;

#pragma mark - message history

-(NSNumber*) lastMessageHistoryIdForContact:(NSString*) buddy forAccount:(NSNumber*) accountID;
-(NSMutableArray<MLMessage*>*) messagesForContact:(NSString*) buddy forAccount:(NSNumber*) accountID beforeMsgHistoryID:(NSNumber* _Nullable) msgHistoryID;
-(NSMutableArray<MLMessage*>*) messagesForContact:(NSString*) buddy forAccount:(NSNumber*) accountID;
//isaCloud: the messages of a chat from a few before the message `historyId` (context) up to, not including, `beforeHistoryId`, oldest first; used to open a chat at a message
//found by the search. Returns nil, if there are more than `limit` of them (the chat view would be too heavy)
-(NSMutableArray<MLMessage*>* _Nullable) messagesForContact:(NSString*) buddy forAccount:(NSNumber*) accountID aroundMsgHistoryID:(NSNumber*) historyId beforeMsgHistoryID:(NSNumber*) beforeHistoryId limit:(NSUInteger) limit;
//isaCloud: the id of the oldest unread message received in a chat (nil if there is none). If there are more than `maxMessages` messages from it to the newest one,
//the id of the `maxMessages`-th newest message is returned instead, so that a group or channel with many unread messages does not open too far back
-(NSNumber* _Nullable) firstUnreadHistoryIdForBuddy:(NSString*) buddy forAccount:(NSNumber*) accountID maxMessages:(NSUInteger) maxMessages;
//isaCloud: marks a message as a sticker (XEP-0449), see the isacloud_sticker column (migration 5 of +migrateISACloudDB:)
-(void) setStickerForHistoryId:(NSNumber*) historyId;
//isaCloud: YES if the outbound message with this messageid (our own id, the one sent in the stanza) was sent as a sticker
-(BOOL) isStickerMessageId:(NSString*) messageId forAccount:(NSNumber*) accountID;
//isaCloud: stores the id of the message a reply quotes, of any type (see the isacloud_quote_id column, migration 6 of +migrateISACloudDB:)
-(void) setQuotedMessageIdForHistoryId:(NSNumber*) historyId quotedId:(NSString*) quotedId;
//isaCloud: the id of the message quoted by our outbound message with this messageid, of any type (nil when it quotes nothing); used when sending and resending it
-(NSString* _Nullable) quotedMessageIdForOutboundMessageId:(NSString*) messageId forAccount:(NSNumber*) accountID;
//isaCloud: the mime type of our outbound file message with this messageid (filetransfer_info), nil if unknown; the sticker's file is found in the cache with it (XEP-0449)
-(NSString* _Nullable) mimeTypeOfOutboundFiletransferMessageId:(NSString*) messageId forAccount:(NSNumber*) accountID;
//isaCloud: the history id of the message in this chat whose messageid or stanzaid is `quotedId` (nil if it is not in the database)
-(NSNumber* _Nullable) historyIdOfQuotedMessageId:(NSString*) quotedId inChat:(NSString*) buddy forAccount:(NSNumber*) accountID;
//isaCloud: polls (urn:fluux:poll:0), columns isacloud_poll, isacloud_poll_closed and isacloud_poll_closed_at (migration 9 of +migrateISACloudDB:).
//The JSON strings are built by ISACloudPolls (Polls.swift); the closed-at value is epoch millis
-(void) setPollJSON:(NSString*) pollJSON forHistoryId:(NSNumber*) historyId;
-(void) setPollClosedJSON:(NSString*) closedJSON forHistoryId:(NSNumber*) historyId;
-(void) setPollClosedAt:(NSNumber*) closedAtMillis forHistoryId:(NSNumber*) historyId;
//isaCloud: sets the closed JSON and the closed-at of the poll message `messageId` in this chat, on the original and on its duplicates (every row with the poll JSON).
//Pass nil for both to reopen it (used when sending the closing fails). Nothing happens if messageId, buddy or accountID is nil
-(void) setPollClosedJSON:(NSString* _Nullable) closedJSON closedAt:(NSNumber* _Nullable) closedAtMillis forPollMessageId:(NSString*) messageId inChat:(NSString*) buddy forAccount:(NSNumber*) accountID;
//isaCloud: the poll JSON / closed JSON of our outbound message with this messageid (nil if it has none); used when sending it, resends too.
//The closed JSON is only returned for a message without poll JSON: the original poll keeps its tally too, but it must not carry the <poll-closed> when it is resent
-(NSString* _Nullable) pollJSONForOutboundMessageId:(NSString*) messageId forAccount:(NSNumber*) accountID;
-(NSString* _Nullable) pollClosedJSONForOutboundMessageId:(NSString*) messageId forAccount:(NSNumber*) accountID;
//isaCloud: the history id of the poll message (one with a poll JSON) whose messageid is `messageId` in this chat (a group or channel); nil if unknown.
//Only the client id (messageid) is matched: <poll-closed message-id=…> carries that one, not the stanza id
-(NSNumber* _Nullable) historyIdOfPollMessageId:(NSString*) messageId inChat:(NSString*) buddy forAccount:(NSNumber*) accountID;
//isaCloud: the history ids of the closings (rows with a closed JSON and no poll JSON) of the poll `messageId` in this chat, oldest first.
//The JSON is matched by text, so the caller decodes each one and checks its messageId
-(NSArray<NSNumber*>*) pollClosingHistoryIdsForPollMessageId:(NSString*) messageId inChat:(NSString*) buddy forAccount:(NSNumber*) accountID;
-(NSDictionary*) messageDataForHistoryID:(NSNumber*) historyID;
//isaCloud: like messageDataForHistoryID:, but nil instead of an assertion if the message does not exist (anymore), e.g. after removing its account
-(NSDictionary* _Nullable) optionalMessageDataForHistoryID:(NSNumber*) historyID;


-(MLMessage*) lastMessageForContact:(NSString*) contact forAccount:(NSNumber*) accountID;
-(NSString*) lastStanzaIdForAccount:(NSNumber*) accountID;
-(void) setLastStanzaId:(NSString*) lastStanzaId forAccount:(NSNumber*) accountID;

-(NSArray<MLMessage*>*) markMessagesAsReadForBuddy:(NSString*) buddy andAccount:(NSNumber*) accountID tillStanzaId:(NSString* _Nullable) stanzaId wasOutgoing:(BOOL) outgoing;

-(NSNumber*) addMessageHistoryTo:(NSString*) to forAccount:(NSNumber*) accountID withMessage:(NSString*) message actuallyFrom:(NSString*) actualfrom withOccupantId:(NSString* _Nullable) occupantId andId:(NSString*) messageId encrypted:(BOOL) encrypted messageType:(NSString*) messageType mimeType:(NSString* _Nullable) mimeType size:(NSNumber* _Nullable) size;

#pragma mark active contacts
-(NSMutableArray<MLContact*>*) activeContactsWithPinned:(BOOL) pinned;
//isaCloud: one grouped pass instead of one count query per chat (the per-chat count cost 4.8 ms each, 650 ms for 135 chats)
-(NSSet<NSString*>*) chatsWithUnreadMessages;
-(NSArray<MLContact*>*) activeContactDict;
-(void) removeActiveBuddy:(NSString*) buddyname forAccount:(NSNumber*) accountID;
-(void) addActiveBuddies:(NSString*) buddyname forAccount:(NSNumber*) accountID;
-(BOOL) isActiveBuddy:(NSString*) buddyname forAccount:(NSNumber*) accountID;
-(BOOL) updateActiveBuddy:(NSString*) buddyname setTime:(NSString*)timestamp forAccount:(NSNumber*) accountID;

#pragma mark isaCloud: local note to self
//isaCloud: a note only on this device, in the notes to self of the account, stored as an unread incoming message so it counts
//like any unread chat and moves the notes to the top of the list. Never sent. The text is not logged (it can hold the host link
//of a video conference, a credential).
-(NSNumber* _Nullable) isaCloudAddLocalUnreadNote:(NSString*) text toSelfChat:(NSString*) ownJid forAccount:(NSNumber*) accountID;

#pragma mark isaCloud: scheduled messages (table isacloud_scheduled_message, migration 11 of +migrateISACloudDB:)
//isaCloud: our copy of the scheduled messages (the text is not on the server, see docs/analise-mensagem-agendada.md, section 4). The methods that change
//the table post kMonalIsaCloudScheduledMessagesUpdated. The dictionaries have the columns of the table as keys (scheduled_at is epoch seconds)
//the rows of one account, of one chat (buddy nil = all the chats), oldest schedule first
-(NSArray<NSDictionary*>*) scheduledMessagesForAccount:(NSNumber*) accountID buddy:(NSString* _Nullable) buddy;
//the row of one message of one chat (nil if there is none)
-(NSDictionary* _Nullable) scheduledMessageForMessageId:(NSString*) messageId account:(NSNumber*) accountID buddy:(NSString*) buddy;
-(void) addScheduledMessageForAccount:(NSNumber*) accountID buddy:(NSString*) buddy messageId:(NSString*) messageId serverId:(NSString*) serverId body:(NSString*) body encrypted:(BOOL) encrypted scheduledAt:(NSDate*) scheduledAt;
-(void) deleteScheduledMessageWithServerId:(NSString*) serverId forAccount:(NSNumber*) accountID;
-(void) deleteScheduledMessageWithMessageId:(NSString*) messageId forAccount:(NSNumber*) accountID;
//removes the copies of the chat (or of all chats) that are not in serverIds and whose time has already passed
-(void) deleteScheduledMessagesForAccount:(NSNumber*) accountID buddy:(NSString* _Nullable) buddy notOnServer:(NSArray<NSString*>*) serverIds;

#pragma mark isaCloud: archived state
//isaCloud: archived chats stay in buddylist and activechats (pinned and lastMessageTime survive) and only leave the lists; see migration 7 of +migrateISACloudDB:
-(BOOL) isArchivedBuddy:(NSString*) buddy forAccount:(NSNumber*) accountID;
-(void) archiveBuddy:(NSString*) buddy forAccount:(NSNumber*) accountID;
-(void) unarchiveBuddy:(NSString*) buddy forAccount:(NSNumber*) accountID;

#pragma mark isaCloud: pending group and channel invites
//isaCloud: invites to groups and channels wait here until the user accepts or declines them (table isacloud_pending_invites, migration 8 of +migrateISACloudDB:).
//Every room is stored in lowercase (bare jid). The methods that change the table post kMonalIsaCloudPendingInvitesUpdated (see MLMucProcessor).
//all the pending invites of the enabled accounts, newest first; the dictionaries have the columns of the table as keys
-(NSArray<NSDictionary*>*) isaCloudPendingInvites;
-(NSDictionary* _Nullable) isaCloudPendingInviteForRoom:(NSString*) room andAccount:(NSNumber*) accountID;
-(NSUInteger) isaCloudPendingInviteCountForAccount:(NSNumber*) accountID;
//the pending invites of the enabled accounts (the badge of the contacts button)
-(NSUInteger) isaCloudPendingInviteCount;
//isaCloud: YES when the chat already has the line "your group history starts here" (kIsaCloudHistoryStartMessageId)
-(BOOL) isaCloudHasHistoryStartLineInChat:(NSString*) buddyName onAccount:(NSNumber*) accountID;
//isaCloud: YES when the last message stored in the chat has this messageid (used to show the undecryptable line only once in a row)
-(BOOL) isaCloudLastMessageInChat:(NSString*) buddyName onAccount:(NSNumber*) accountID hasMessageId:(NSString*) messageId;
//isaCloud: YES when the chat already has a message with one of these ids, in any direction (a copy sent by this account is stored as sent, the other copy as received)
-(BOOL) isaCloudHasMessageWithId:(NSArray<NSString*>*) messageIds inChat:(NSString*) buddyName onAccount:(NSNumber*) accountID;
+(BOOL) isaCloudHasMessageWithId:(NSArray<NSString*>*) messageIds inChat:(NSString*) buddyName onAccount:(NSNumber*) accountID inDatabase:(MLSQLite*) db;
//isaCloud: removes the false "could not be opened" lines of the chats of each account with itself ("Notas para si mesmo"), written by an older build
+(void) isaCloudRemoveFalseUndecryptableLinesInDatabase:(MLSQLite*) db;
//isaCloud: stores the device id in flags, inserting the row when a model database has none (the Monal model of 07/11/2026 has no device_id)
+(void) isaCloudStoreDeviceId:(NSString*) deviceId inDatabase:(MLSQLite*) db;
//isaCloud: adds the autodecrement flag of message_history when it is missing (the Monal model of 07/11/2026 has none); existing values are kept
+(void) isaCloudAddMissingAutodecrementFlagInDatabase:(MLSQLite*) db;
//isaCloud transcriptions: creates the table isacloud_transcription and its index when missing (migration 16 of +migrateISACloudDB: and every start after the ladder)
+(void) isaCloudCreateTranscriptionTableInDatabase:(MLSQLite*) db;
//isaCloud transcriptions: the saved transcription of a message as dictionary with the keys body, model, duration_ms and created_at, or nil
-(NSDictionary* _Nullable) isaCloudTranscriptionForHistoryId:(NSNumber*) historyId;
//isaCloud transcriptions: saves (or replaces) the transcription of a message in one transaction; NO when the message does not exist or was retracted
-(BOOL) isaCloudSaveTranscription:(NSString*) body model:(NSString*) model durationMs:(NSNumber*) durationMs forHistoryId:(NSNumber*) historyId;
//isaCloud transcriptions: removes the transcription of a message (retraction)
-(void) isaCloudDeleteTranscriptionForHistoryId:(NSNumber*) historyId;
-(void) isaCloudSavePendingInviteForRoom:(NSString*) room account:(NSNumber*) accountID invitedBy:(NSString*) invitedBy password:(NSString* _Nullable) password receivedAt:(NSNumber*) receivedAtMillis mediated:(BOOL) mediated;
//YES if there was a pending invite for the room
-(BOOL) isaCloudDeletePendingInviteForRoom:(NSString*) room andAccount:(NSNumber*) accountID;
-(void) isaCloudSetPendingInviteRoomName:(NSString* _Nullable) name isChannel:(NSNumber* _Nullable) isChannel forRoom:(NSString*) room andAccount:(NSNumber*) accountID;
//isaCloud circles: sets the circle data of a pending invite (circle_id, circle_name, circle_icon, circle_expires as epoch seconds); all nil for a plain invite
-(void) isaCloudSetPendingInviteCircle:(NSString* _Nullable) circleId name:(NSString* _Nullable) name icon:(NSString* _Nullable) icon expires:(NSNumber* _Nullable) expires forRoom:(NSString*) room andAccount:(NSNumber*) accountID;

#pragma mark isaCloud: circles (tables isacloud_circles and isacloud_circles_meta, migration 12 of +migrateISACloudDB:)
//isaCloud: replaces the cache of the circles of the account with what the server gave (a circle that is not in the list is removed), and the invites left
//each dictionary has the keys circle_id, name, icon, role, room, members (array of {jid, role}) and pending (array of {id, kind, jid, invited_by, expires})
-(void) isaCloudReplaceCircles:(NSArray<NSDictionary*>*) circles invitesLeft:(NSNumber* _Nullable) left forAccount:(NSNumber*) accountID;
//isaCloud: the circles of the account, with members and pending already decoded (same keys as isaCloudReplaceCircles:, plus account_id)
-(NSArray<NSDictionary*>*) isaCloudCirclesForAccount:(NSNumber*) accountID;
//isaCloud: the circles of the account where this jid is a member (filter by the id of the circle, never by its name)
-(NSArray<NSDictionary*>*) isaCloudCirclesForContact:(NSString*) jid andAccount:(NSNumber*) accountID;
//isaCloud: the circle whose room is this one (nil when the room is not a circle of the account)
-(NSDictionary* _Nullable) isaCloudCircleForRoom:(NSString*) room andAccount:(NSNumber*) accountID;
//isaCloud: how many invites the server said the account can still send, the ones not waiting for an answer yet (nil when it did not say)
-(NSNumber* _Nullable) isaCloudCirclesInvitesLeftForAccount:(NSNumber*) accountID;



#pragma mark count unread
-(NSNumber*) countUserUnreadMessages:(NSString* _Nullable) buddy forAccount:(NSNumber* _Nullable) accountID;
//isaCloud: YES if one of the newest unread text messages of this chat contains one of the given names (case insensitive)
-(BOOL) hasUnreadMentionInMuc:(NSString*) buddy forAccount:(NSNumber*) accountID withNames:(NSArray<NSString*>*) names;
-(NSNumber*) countUnreadMessages;
//isaCloud: highest message_history_id stored in the db (diagnostics for the chat list)
-(NSNumber* _Nullable) isaCloudMaxMessageHistoryId;

-(void) muteContact:(MLContact*) contact;
-(void) unMuteContact:(MLContact*) contact;
-(BOOL) isMutedJid:(NSString*) jid onAccount:(NSNumber*) accountID;

-(void) setMucAlertOnMentionOnly:(NSString*) jid onAccount:(NSNumber*) accountID;
-(void) setMucAlertOnAll:(NSString*) jid onAccount:(NSNumber*) accountID;
-(BOOL) isMucAlertOnMentionOnly:(NSString*) jid onAccount:(NSNumber*) accountID;

-(void) blockJid:(NSString*) jid withAccountID:(NSNumber*) accountID;
-(void) unBlockJid:(NSString*) jid withAccountID:(NSNumber*) accountID;
-(BOOL) isBlockedContact:(MLContact*) contact;
-(void) updateLocalBlocklistCache:(NSSet<NSString*>*) blockedJids forAccountID:(NSNumber*) accountID;
-(NSArray<NSString*>*) blockedJidsForAccount:(NSNumber*) accountID;

-(BOOL) isPinnedChat:(NSNumber*) accountID andBuddyJid:(NSString*) buddyJid;
-(void) pinChat:(NSNumber*) accountID andBuddyJid:(NSString*) buddyJid;
-(void) unPinChat:(NSNumber*) accountID andBuddyJid:(NSString*) buddyJid;

-(BOOL) shouldEncryptForJid:(NSString *) jid andAccountID:(NSNumber*) account;
-(void) encryptForJid:(NSString*) jid andAccountID:(NSNumber*) accountID;
-(void) disableEncryptForJid:(NSString*) jid andAccountID:(NSNumber*) accountID;

-(NSMutableArray<MLFiletransferInfo*>*) allAttachmentsFromContact:(NSString*) contact forAccount:(NSNumber*) accountID;

-(NSDate* _Nullable) lastInteractionOfJid:(NSString* _Nonnull) jid forAccountID:(NSNumber* _Nonnull) accountID;
-(NSDate* _Nullable) lastInteractionOfJid:(NSString* _Nonnull) jid andResource:(NSString* _Nonnull) resource forAccountID:(NSNumber* _Nonnull) accountID;
-(void) setLastInteraction:(NSDate*) lastInteractionTime forJid:(NSString* _Nonnull) jid andResource:(NSString*) resource onAccountID:(NSNumber* _Nonnull) accountID;
-(void) resetGlobalLastInteractionForJid:(NSString* _Nonnull) jid onAccountID:(NSNumber* _Nonnull) accountID;

-(NSDictionary *) getSubscriptionForContact:(NSString*) contact andAccount:(NSNumber*) accountID;
-(void) setSubscription:(NSString *)sub andAsk:(NSString*) ask forContact:(NSString*) contact andAccount:(NSNumber*) accountID;
-(void) setGroups:(NSSet*) groups forContact:(NSString*) contact inAccount:(NSNumber*) accountID;

#pragma mark History Message Search
/*
 search message by keyword in message, buddy_name, messageType.
 */
//isaCloud: full text search in the messages (every word a prefix, accents and case do not matter), newest first; see MLMessageSearch
-(NSArray<NSNumber*>*) searchMessageHistoryIdsForQuery:(NSString*) query limit:(NSUInteger) limit offset:(NSUInteger) offset;

-(NSArray* _Nullable) searchResultOfHistoryMessageWithKeyWords:(NSString* _Nonnull) keyword
                                             accountID:(NSNumber*  _Nonnull) accountID;

/*
 search message by keyword in message, buddy_name, messageType.
 */
-(NSArray*) searchResultOfHistoryMessageWithKeyWords:(NSString*) keyword betweenContact:(MLContact* _Nonnull) contact;

-(void) invalidateAllAccountStates;

-(NSString*) lastUsedPushServerForAccount:(NSNumber*) accountID;
-(void) updateUsedPushServer:(NSString*) pushServer forAccount:(NSNumber*) accountID;
-(void) markReachedMamArchiveTopForContact:(MLContact*) contact;
-(void) activateExplicitOmemoTrustForContact:(MLContact*) contact;



-(void) deleteDelayedMessageStanzasForAccount:(NSNumber*) accountID;
-(void) addDelayedMessageStanza:(MLXMLNode*) stanza forArchiveJid:(NSString*) archiveJid andAccountID:(NSNumber*) accountID;
-(MLXMLNode* _Nullable) getNextDelayedMessageStanzaForArchiveJid:(NSString*) archiveJid andAccountID:(NSNumber*) accountID;

-(void) addShareSheetPayload:(NSDictionary*) payload;
-(NSArray*) getShareSheetPayload;
//isaCloud: YES while the share sheet outbox still has a file (photo, video, document, contact) for this chat, i.e. while it is uploaded
-(BOOL) hasShareSheetUploadForJid:(NSString*) jid onAccount:(NSNumber*) accountID;
-(void) deleteShareSheetPayloadWithId:(NSNumber*) payloadId;
//isaCloud: removes every share sheet item still waiting to be sent (debug screen); returns how many were removed
-(NSUInteger) clearShareSheetOutbox;

-(NSNumber*) addIdleTimerWithTimeout:(NSNumber*) timeout andHandler:(MLHandler*) handler onAccountID:(NSNumber*) accountID;
-(void) delIdleTimerWithId:(NSNumber* _Nullable) timerId;
-(void) cleanupIdleTimerOnAccountID:(NSNumber*) accountID;
-(BOOL) decrementIdleTimersForAccount:(xmpp*) account;
-(BOOL) hasIdleTimersForAccount:(NSNumber*) accountID;      //isaCloud

-(void) addPromise:(MLPromise*) promise;
-(void) removePromise:(MLPromise*) promise;
-(void) removeAllPromises;
-(MLPromise*) getPromise:(MLPromise*) promise;

-(NSDictionary*) getFiletransferState;
-(void) setFiletransferState:(NSDictionary*) state;

@end

NS_ASSUME_NONNULL_END
