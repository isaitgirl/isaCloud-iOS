//
//  xmpp.h
//  Monal
//
//  Created by Anurodh Pokharel on 6/29/13.
//
//

#import <Foundation/Foundation.h>
#import <monalxmpp/MLConstants.h>

#import <monalxmpp/HelperTools.h>

#import <monalxmpp/MLMessage.h>
#import <monalxmpp/MLContact.h>

#import <monalxmpp/MLXMPPConnection.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM (NSInteger, xmppState) {
    kStateLoggedOut = -1,
    kStateDisconnected,		// has connected once
    kStateReconnecting,
    kStateConnected,
    kStateHasStream,
    kStateLoggedIn,
    kStateBinding,
    kStateBound,
    kStateInitStarted,		//initializing session (smacks resume and non-smacks resume)
    kStateCatchupDone,		//is operating normally
};

typedef NS_ENUM (NSInteger, xmppRegistrationState) {
    kStateRequestingForm = -1,
    kStateSubmittingForm,
    kStateFormResponseReceived,
    kStateRegistered
};

typedef NS_ENUM (NSInteger, xmppPipeliningState) {
    kPipelinedNothing = -1,
    kPipelinedAuth,
    kPipelinedResumeOrBind
};

FOUNDATION_EXPORT NSString* const kFileName;
FOUNDATION_EXPORT NSString* const kContentType;
FOUNDATION_EXPORT NSString* const kData;

@class AnyPromise;
@class MLPubSub;
@class MLXMLNode;
@class XMPPDataForm;
@class XMPPStanza;
@class XMPPIQ;
@class XMPPMessage;
@class XMPPPresence;
@class MLOMEMO;
@class MLMessageProcessor;
@class MLMucProcessor;

@class RTCSessionDescription;
@class RTCIceCandidate;

typedef void (^xmppCompletion)(BOOL success, NSString* _Nullable message);
typedef void (^xmppDataCompletion)(NSData *captchaImage, NSDictionary *hiddenFields);
typedef void (^monal_iq_handler_t)(XMPPIQ* _Nullable);
//isaCloud circles: completion of the circle commands (docs/contrato-circulos.md, section 6). result holds the fields the command returns (empty when it returns none), errorText is the text for the user
typedef void (^isaCloud_circle_completion_t)(NSDictionary<NSString*, NSString*>* _Nullable result, NSString* _Nullable errorText);

@interface xmpp : NSObject <NSStreamDelegate>

@property (nonatomic, readonly) BOOL idle;
//isaCloud: connected and still catching up (smacks replay or mam catchup, including the gap fill of light channels); read on the main thread for the "updating" dot
@property (nonatomic, readonly) BOOL isaCloudCatchingUp;
@property (nonatomic, readonly) BOOL parseQueueFrozen;

@property (nonatomic, strong) MLXMPPConnection* connectionProperties;
@property (nonatomic, readonly) MLContact* contact;

//reg
@property (nonatomic, strong) NSString* regUser;
@property (nonatomic, strong) NSString* regPass;
@property (nonatomic, strong) NSString* regCode;
@property (nonatomic, strong) NSDictionary* regHidden;

// state attributes
@property (nonatomic, strong) NSString* statusMessage;

// DB info
@property (nonatomic, strong) NSNumber* accountID;

@property (nonatomic, readonly) xmppState accountState;
@property (nonatomic, readonly) BOOL reconnectInProgress;
@property (nonatomic, readonly) BOOL isDoingFullReconnect;
@property (atomic, assign) BOOL hasSeenOmemoDeviceListAfterOwnDeviceid;

// discovered properties
@property (nonatomic, strong) NSArray* discoveredServersList;
@property (nonatomic, strong) NSMutableArray* usableServersList;

@property (nonatomic, strong) MLOMEMO* omemo;
@property (nonatomic, strong) MLPubSub* pubsub;
@property (nonatomic, strong) MLMucProcessor* mucProcessor;

//calculated
@property (nonatomic, strong) NSDate* connectedTime;
@property (nonatomic, strong, readonly) MLXMLNode* capsIdentity;
@property (nonatomic, strong, readonly) NSSet* capsFeatures;
@property (nonatomic, strong, readonly) NSString* capsHash;
@property (nullable, nonatomic, strong, readonly) NSArray* supportedChannelBindingTypes;

//for statistics
@property (nonatomic, strong) NSNumber* lastHandledInboundStanza;
@property (nonatomic, strong) NSNumber* lastHandledOutboundStanza;
@property (nonatomic, strong) NSNumber* lastOutboundStanza;

-(id) initWithServer:(nonnull MLXMPPServer*) server andIdentity:(nonnull MLXMPPIdentity*) identity andAccountID:(NSNumber*) accountID;

-(void) freezeParseQueue;
-(void) unfreezeParseQueue;
-(void) freeze;
//isaCloud: a frozen account has its receive queue suspended (see freeze/unfreeze)
-(BOOL) isFrozen;
-(void) unfreeze;

-(void) connect;
-(void) disconnect;
-(void) disconnect:(BOOL) explicitLogout;
-(void) reconnect;
-(void) reconnect:(double) wait;
-(void) resetAccountState;

-(void) setPubSubNotificationsForNodes:(NSArray* _Nonnull) nodes persistState:(BOOL) persistState;

-(void) accountStatusChanged;

/**
 send a message to a contact with xmpp id
 */
-(void) retractMessage:(MLMessage*) msg;
-(void) moderateMessage:(MLMessage*) msg withReason:(NSString*) reason;
-(void) sendMessage:(NSString*) message toContact:(MLContact*) contact isEncrypted:(BOOL) encrypt isUpload:(BOOL) isUpload andMessageId:(NSString*) messageId;
-(void) sendMessage:(NSString*) message toContact:(MLContact*) contact isEncrypted:(BOOL) encrypt isUpload:(BOOL) isUpload andMessageId:(NSString*) messageId withLMCId:(NSString* _Nullable) LMCId;
-(void) sendChatState:(BOOL) isTyping toContact:(nonnull MLContact*) contact;
-(void) sendReactions:(NSOrderedSet*) reactions forMessage:(MLMessage*) message;

//isaCloud: circles (namespace urn:xmpp:isacloud:circle:0, docs/contrato-circulos.md). YES when the server of the account announces the feature in its disco#info
-(BOOL) supportsCircles;
//isaCloud: the domain where the rooms of the circles live (rooms-host of the disco#info form), nil when the server does not say it
-(NSString* _Nullable) isaCloudCirclesRoomsHost;
//isaCloud: reads our circles from the server and replaces the cache with them (no-op without the feature). Only one read runs at a time.
-(void) isaCloudRefreshCircles;
//isaCloud supervision: YES when the server announces urn:xmpp:isacloud:circle:0#supervision in the disco#info of the account's domain (contract, section 13.1)
-(BOOL) supportsSupervision;
//isaCloud circles: YES when the server announces urn:xmpp:isacloud:circle:0#invite-link in the disco#info of the account's domain
-(BOOL) supportsInviteLink;
//isaCloud circles: YES when the server announces urn:xmpp:isacloud:circle:0#invite-label in the disco#info of the account's domain
-(BOOL) supportsInviteLabel;
//isaCloud: raise by one whenever the app starts to read something new from the server's disco#info. A resumable session saved with a
//lower generation is dropped once (isaCloudDropResumeIfDiscoIncomplete), so the new session does the disco again. 1: supervision. 2: invite link. 3: invite label. 4: fediverse friends (urn:xmpp:isacloud:fediverse:0).
#define ISACLOUD_DISCO_GENERATION 4

//isaCloud circles: the commands of section 6.1 of the contract (XEP-0050, one round trip with the form filled in).
//Every completion runs on the main queue, and on success the cache of the circles is read again.
//create: returns circle and room
-(void) isaCloudCreateCircleNamed:(NSString*) name icon:(NSString*) icon completion:(isaCloud_circle_completion_t) completion;
//invite (a new person): returns uri, landing-url, expire and invite
-(void) isaCloudInviteNewPersonToCircle:(NSString*) circle completion:(isaCloud_circle_completion_t) completion;
//isaCloud supervision: the same invite, with supervised YES for a supervised account (only the owner; contract, section 13.2)
-(void) isaCloudInviteNewPersonToCircle:(NSString*) circle supervised:(BOOL) supervised completion:(isaCloud_circle_completion_t) completion;
//isaCloud invite label: the same invite, with the description of the invite (label, up to 60 characters; nil or empty means no label)
-(void) isaCloudInviteNewPersonToCircle:(NSString*) circle supervised:(BOOL) supervised label:(NSString* _Nullable) label completion:(isaCloud_circle_completion_t) completion;
//isaCloud supervision: unsupervise (only the current guardian): returns nothing
-(void) isaCloudUnsupervise:(NSString*) jid completion:(isaCloud_circle_completion_t) completion;
//isaCloud supervision: delete the supervised account (only the current guardian, contract section 13.9): returns nothing; the account and its data are gone for good
-(void) isaCloudDeleteSupervised:(NSString*) jid completion:(isaCloud_circle_completion_t) completion;
//isaCloud supervision: reset-password (only the current guardian): returns reset-url and expire (ISO 8601); changing the password signs the account out of all devices (contract, section 13.4)
-(void) isaCloudResetPasswordFor:(NSString*) jid completion:(isaCloud_circle_completion_t) completion;
//isaCloud supervision: transfer-supervision (only the current guardian) to another member of the origin circle: returns nothing
-(void) isaCloudTransferSupervisionOf:(NSString*) jid to:(NSString*) guardian completion:(isaCloud_circle_completion_t) completion;
//invite-existing (an account that already exists): returns invite and expire
-(void) isaCloudInviteContact:(NSString*) jid toCircle:(NSString*) circle completion:(isaCloud_circle_completion_t) completion;
//cancel-invite: returns nothing
-(void) isaCloudCancelInvite:(NSString*) invite ofCircle:(NSString*) circle completion:(isaCloud_circle_completion_t) completion;
//isaCloud circles: the landing link of a pending invite of a new person again (urn:xmpp:isacloud:circle:0#invite-link, same permission as cancel)
-(void) isaCloudInviteLink:(NSString*) invite ofCircle:(NSString*) circle completion:(isaCloud_circle_completion_t) completion;
//rename: returns nothing; name and icon are optional (nil leaves them as they are)
-(void) isaCloudRenameCircle:(NSString*) circle name:(NSString* _Nullable) name icon:(NSString* _Nullable) icon completion:(isaCloud_circle_completion_t) completion;
//set-role (admin or member): returns nothing
-(void) isaCloudSetRole:(NSString*) role ofMember:(NSString*) jid inCircle:(NSString*) circle completion:(isaCloud_circle_completion_t) completion;
//transfer (the owner hands the circle to another member): returns nothing
-(void) isaCloudTransferCircle:(NSString*) circle to:(NSString*) jid completion:(isaCloud_circle_completion_t) completion;
//remove: returns nothing; alsoContacts YES removes the contacts between the person and the members too (scope all-contacts)
-(void) isaCloudRemoveMember:(NSString*) jid fromCircle:(NSString*) circle alsoContacts:(BOOL) alsoContacts completion:(isaCloud_circle_completion_t) completion;
//leave: returns nothing; alsoContacts YES also removes the contacts with the members (scope all-contacts)
-(void) isaCloudLeaveCircle:(NSString*) circle alsoContacts:(BOOL) alsoContacts completion:(isaCloud_circle_completion_t) completion;
//delete: returns nothing; alsoContacts YES also removes the contacts between the members (scope all-contacts)
-(void) isaCloudDeleteCircle:(NSString*) circle alsoContacts:(BOOL) alsoContacts completion:(isaCloud_circle_completion_t) completion;

//isaCloud fediverse: YES when the server announces urn:xmpp:isacloud:fediverse:0 in the disco#info of the account's domain
-(BOOL) supportsFediverse;
//isaCloud fediverse: the text that goes to the log in place of a stanza of the feature (nil for every other stanza)
-(NSString* _Nullable) isaCloudFediverseLogText:(MLXMLNode*) stanza;
//isaCloud fediverse: the completions of the calls below run on the main queue. errorCode is nil on success; otherwise an element name of the contract (section 8), "no-connection" or "generic"
//link: address, api, discoverable (NSNumber BOOL), linked (NSDate, optional) and, only when the server has partners, peers (a dictionary with
//accepted, NSNumber BOOL, and domains, an array of strings). An empty dictionary means not linked
-(void) isaCloudFediverseLinkWithCompletion:(void (^)(NSDictionary* _Nullable link, NSString* _Nullable errorCode)) completion;
//session: session, url and expires (NSDate, optional)
-(void) isaCloudFediverseStart:(NSString*) address discoverable:(BOOL) discoverable completion:(void (^)(NSDictionary* _Nullable session, NSString* _Nullable errorCode)) completion;
-(void) isaCloudFediverseFinish:(NSString*) session code:(NSString*) code completion:(void (^)(NSDictionary* _Nullable link, NSString* _Nullable errorCode)) completion;
//salt, and the raw codes (32 bytes each, count of them, in the order of the server)
-(void) isaCloudFediverseDirectoryWithCompletion:(void (^)(NSString* _Nullable salt, NSData* _Nullable hashes, NSString* _Nullable errorCode)) completion;
-(void) isaCloudFediverseAsk:(NSArray<NSString*>*) addresses completion:(void (^)(NSString* _Nullable errorCode)) completion;
//questions: the addresses that ask us. matches: dictionaries with jid, address and, only for a friend from a partner server, peer (its domain)
-(void) isaCloudFediverseInboxWithCompletion:(void (^)(NSArray<NSString*>* _Nullable questions, NSArray<NSDictionary*>* _Nullable matches, NSString* _Nullable errorCode)) completion;
-(void) isaCloudFediverseConfirm:(NSArray<NSString*>*) addresses completion:(void (^)(NSString* _Nullable errorCode)) completion;
//peersAccepted: the option of the partner servers (NSNumber BOOL), or nil to leave it as it is
-(void) isaCloudFediverseSetDiscoverable:(BOOL) discoverable peersAccepted:(NSNumber* _Nullable) peersAccepted completion:(void (^)(NSDictionary* _Nullable link, NSString* _Nullable errorCode)) completion;
-(void) isaCloudFediverseUnlinkWithCompletion:(void (^)(NSString* _Nullable errorCode)) completion;
//isaCloud: scheduled messages (namespace urn:isacloud:schedule:0, docs/analise-mensagem-agendada.md). The server keeps the message until `date`
//and sends it itself; the text is kept here too, to show it and to put it in the history when its copy comes back (see MLMessageProcessor)
//YES when the server of the account announces the feature (the disco#info of the account's domain)
-(BOOL) supportsScheduledMessages;
//schedules a text message to a 1:1 chat; the completion gets the id of the server (nil on error) and the text to show
-(void) scheduleMessage:(NSString*) text toContact:(MLContact*) contact isEncrypted:(BOOL) encrypt at:(NSDate*) date messageId:(NSString*) messageId withCompletion:(void (^)(NSString* _Nullable serverId, NSString* _Nullable errorText)) completion;
//asks the server for the messages still pending (to the contact, or all when contact is nil); the local copies that the server does not have anymore are deleted
//each item is a dictionary with the keys serverId, at (NSDate) and to (the bare jid)
-(void) listScheduledFor:(MLContact* _Nullable) contact withCompletion:(void (^)(NSArray<NSDictionary*>* _Nullable items, NSString* _Nullable errorText)) completion;
//cancels a pending scheduled message by its server id; the local copy is deleted when the server accepts it
-(void) cancelScheduledWithServerId:(NSString*) serverId withCompletion:(void (^)(NSString* _Nullable errorText)) completion;

/**
 crafts a  ping and sends it
 */
-(void) sendPing:(double) timeout;

/**
 ack any stanzas we have
 */
-(void) sendLastAck;


/**
 Adds the stanza to the output Queue
 */
-(void) send:(MLXMLNode*) stanza;
-(AnyPromise*) sendIq:(XMPPIQ*) iq;
-(void) sendIq:(XMPPIQ*) iq withResponseHandler:(monal_iq_handler_t) resultHandler andErrorHandler:(monal_iq_handler_t) errorHandler;
-(void) sendIq:(XMPPIQ*) iq withHandler:(MLHandler* _Nullable) handler;

/**
 removes a contact from the roster
 */
-(void) removeFromRoster:(MLContact*) contact;

//isaCloud: refuses only the contact's request of us (sends "unsubscribed" and deletes the request), the contact stays in our roster
-(void) rejectSubscriptionOf:(MLContact*) contact;

/**
 adds a new contact to the roster
 */
-(void) addToRoster:(MLContact*) contact withPreauthToken:(NSString* _Nullable) preauthToken;

-(void) updateRosterItem:(MLContact*) contact withName:(NSString*) name;

-(AnyPromise*) checkJidType:(NSString*) jid;

/**
 join a room on the conference server
 */
-(void) joinMuc:(NSString* _Nonnull) room;

/**
 leave specific room. the nick name is the name used in the room.
 it is arbitrary and it may not match any other hame.
 */
-(void) leaveMuc:(NSString* _Nonnull) room;
//isaCloud: leave the room but keep it in the buddylist, its bookmark is republished with autojoin=false
-(void) leaveMucKeepingBookmark:(NSString* _Nonnull) room;

/*
 notifies the server client is in foreground
 */
-(void) setClientActive;

/*
 notifies the server client is in foreground
 */
-(void) setClientInactive;

/*
 HTTP upload
*/
 -(void) requestHTTPSlotWithParams:(NSDictionary *)params andCompletion:(void(^)(NSString *url,  NSError *error)) completion;


-(XMPPIQ*) prepareIQForMAMQueryMostRecentForContact:(MLContact*) contact before:(NSString*) before;
-(AnyPromise*) setMAMQueryMostRecentForContact:(MLContact*) contact before:(NSString* _Nullable) before;
-(void) setMAMPrefs:(NSString*) preference;
-(void) getMAMPrefs;

/**
 enable APNS push with provided tokens
 */
-(void) enablePush;
-(void) disablePush;
-(AnyPromise*) pingPushserver;

-(void) mamFinishedFor:(NSString*) archiveJid;

/**
 query a user's software version
 */
-(void) getEntitySoftWareVersion:(NSString*) user;

/**
 isaCloud: query a contact resource's local time (XEP-0202), completion gets its timezone or nil (not supported, error or timeout)
 */
-(void) getEntityTime:(NSString*) fullJid withCompletion:(void (^)(NSTimeZone* _Nullable timezone)) completion;

/**
 XEP-0191 blocking
 */
-(void) setBlocked:(BOOL) blocked forJid:(NSString*) jid;
-(void) fetchBlocklist;
-(void) updateLocalBlocklistCache:(NSSet<NSString*>*) blockedJids;


#pragma mark - account management

-(AnyPromise*) changePassword:(NSString*) newPass;

-(void) requestRegFormWithToken:(NSString* _Nullable) token andCompletion:(xmppDataCompletion) completion andErrorCompletion:(xmppCompletion) errorCompletion;
-(void) registerUser:(NSString*) username withPassword:(NSString*) password captcha:(NSString* _Nullable) captcha andHiddenFields:(NSDictionary* _Nullable) hiddenFields withCompletion:(xmppCompletion _Nullable) completion;

-(void) publishRosterName:(NSString* _Nullable) rosterName;

#pragma mark - internal stuff for processors

-(BOOL) shouldTriggerSyncErrorForImportantUnackedOutgoingStanzas;
-(void) addMessageToMamPageArray:(NSDictionary*) messageDictionary;
-(NSMutableArray*) getOrderedMamPageFor:(NSString*) mamQueryId;
-(void) bindResource:(NSString*) resource;
-(void) earlyInitSession;
-(void) initSession;
-(void) sendDisplayMarkerForMessages:(NSArray<MLMessage*>*) unread;
-(void) publishAvatar:(UIImage*) image;
-(void) sendPresence;       //isaCloud: also used after publishing the avatar
//isaCloud: who may see the avatar of this account: the key of the shared defaults holds YES for "everybody" (access model "open"),
//NO or missing for "only the contacts" (access model "presence", the default). It is changed in the account settings (XMPPEdit).
+(NSString*) avatarPublicDefaultsKeyForAccountID:(NSNumber*) accountID;
-(NSString*) avatarAccessModel;
//isaCloud: puts the avatar nodes of the server in line with the chosen visibility, without publishing the image again
-(void) applyAvatarVisibility;
-(void) fetchAvatarVisibilityWithCompletion:(monal_id_block_t) completion;
-(void) publishStatusMessage:(NSString*) message;
-(void) delayIncomingMessageStanzasForArchiveJid:(NSString*) archiveJid;
//isaCloud muc-light: sends the list of light channels to the server (only if it advertises urn:xmpp:isacloud:muc-light:0). Coalesced: at most once a second.
-(void) isaCloudSendMucLightEnable;
//isaCloud muc-light: fills the gap of the light channels from their archive (main app, active, bound, feature on). Safe to call at any time.
-(void) isaCloudFillMucLightGapsIfNeeded;
//isaCloud muc-light: asks the server what it deferred of the light channels (logs, and fills the rooms the app did not know about)
-(void) isaCloudQueryDeferredMucLight;

+(NSMutableDictionary*) invalidateState:(NSDictionary* _Nullable) dic;
-(void) updateIqHandlerTimeouts;
//isaCloud: C32, called at the start of the shutdown (before the accounts are disconnected): stops new timeout transactions and waits (max 1 s) for the one running
+(void) isaCloudBeginShutdownAndWaitForTimeouts;

-(void) addReconnectionHandler:(MLHandler*) handler;

-(void) removeFromServerWithCompletion:(void (^)(NSString* _Nullable error)) completion;

-(void) queryExternalServicesOn:(NSString*) jid;
-(void) queryExternalServiceCredentialsFor:(NSDictionary*) service completion:(monal_id_block_t) completion;

-(void) createInvitationWithCompletion:(monal_id_block_t) completion;

-(void) markCapsQueryCompleteFor:(NSString*) ver;

-(void) updateMdsData:(NSDictionary*) mdsData;

@end

NS_ASSUME_NONNULL_END
