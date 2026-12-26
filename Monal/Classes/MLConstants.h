//
//  MLConstants.h
//  Monal
//
//  Created by Anurodh Pokharel on 7/13/13.
//
//

#import <Foundation/Foundation.h>
#import <TargetConditionals.h>
#import <monalxmpp/MLHandler.h>

@import CocoaLumberjack;
#define LOG_FLAG_STDERR         (1 << 5)
#define LOG_FLAG_STDOUT         (1 << 6)
#define LOG_LEVEL_STDERR        (DDLogLevelVerbose | LOG_FLAG_STDERR)
#define LOG_LEVEL_STDOUT        (LOG_LEVEL_STDERR | LOG_FLAG_STDOUT)
//behave like DDLogError and flush log on DDLogStderr
#define DDLogStderr(frmt, ...)  do { LOG_MAYBE(NO,  ddLogLevel, LOG_FLAG_STDERR,  0, nil, __PRETTY_FUNCTION__, frmt, ##__VA_ARGS__); [DDLog flushLog]; } while(0)
#define DDLogStdout(frmt, ...)  LOG_MAYBE(NO,  ddLogLevel, LOG_FLAG_STDOUT,  0, nil, __PRETTY_FUNCTION__, frmt, ##__VA_ARGS__)
#define DDLogWithLevel(level, frmt, ...)  LOG_MAYBE(NO,  ddLogLevel, level,  0, nil, __PRETTY_FUNCTION__, frmt, ##__VA_ARGS__)
static const DDLogLevel ddLogLevel = LOG_LEVEL_STDOUT;
#import <monalxmpp/MLLogFileManager.h>

@import PromiseKit;
#define PMKHangEnum(promise)                (((NSNumber*)PMKHang(promise)).integerValue)
#define PMKHangBool(promise)                (((NSNumber*)PMKHang(promise)).boolValue)
#define PMKHangInt(promise)                 (((NSNumber*)PMKHang(promise)).intValue)
#define PMKHangDouble(promise)              (((NSNumber*)PMKHang(promise)).doubleValue)

//isaCloud: the local "incoming call" notification (CallKit refused the call in the appex) is repeated every
//kIsaCloudCallRepeatInterval seconds, kIsaCloudCallRepeatCount times, because iOS cuts its sound when a temporary banner goes away
#define kIsaCloudCallRepeatCount 5
#define kIsaCloudCallRepeatInterval 8.0
#define kIsaCloudCallMaxRingSeconds 45.0

//configure app group constants
#ifdef IS_ALPHA
    #define kAppGroup @"group.monalalpha"
    #define kMonalOpenURL [NSURL URLWithString:@"monalAlphaOpen://"]
    #define kBackgroundProcessingTask @"im.monal.alpha.process"
    #define kBackgroundRefreshingTask @"im.monal.alpha.refresh"
    #define kBackgroundURLSessionIdentifier @"im.monal.alpha.backgroundHttpFetch"
    #define kIsaCloudTranscriptionURLSessionIdentifier @"im.monal.alpha.transcriptionModels"
#else
    //isaCloud: own identifiers, so isaCloud and Monal can be installed side by side
    //the app group follows the ISACLOUD_BUNDLE_ID build setting (Info.plist key IsaCloudAppGroup), e.g. for the .dev build
    #define kAppGroup ((NSString*)([[NSBundle mainBundle] objectForInfoDictionaryKey:@"IsaCloudAppGroup"] ?: @"group.br.com.isacloud.messenger"))
    //isaCloud: the scheme is per build (isacloudOpenDev for the .dev build), so both apps do not claim the same link
    #define kMonalOpenURL [NSURL URLWithString:[NSString stringWithFormat:@"%@://", (NSString*)([[NSBundle mainBundle] objectForInfoDictionaryKey:@"IsaCloudOpenScheme"] ?: @"isacloudOpen")]]
    #define kBackgroundProcessingTask @"br.com.isacloud.messenger.process"
    #define kBackgroundRefreshingTask @"br.com.isacloud.messenger.refresh"
    #define kBackgroundURLSessionIdentifier @"br.com.isacloud.messenger.backgroundHttpFetch"
    #define kIsaCloudTranscriptionURLSessionIdentifier @"br.com.isacloud.messenger.transcriptionModels"
#endif

#define kMonalKeychainName @"Monal"
#define kMonalTmpKeychainName @"Monal.tmp"
#define kMonalHtTokenKeychainName @"Monal.HT"
#define kMonalDeviceUUIDKeychainName @"Monal.deviceUUID"
#define kDeviceUUIDKeychainAccount @"deviceUUIDKeychainAccount"
//isaCloud: keychain service of the host links of the video conferences (account = room id), see IsaCloudConference.swift
#define kIsaCloudMeetKeychainName @"IsaCloudMeet"

//this is in seconds
#if TARGET_OS_MACCATALYST
	#define SHORT_PING 4.0
	#define LONG_PING 8.0
    #define MUC_PING 600
    #define BGFETCH_DEFAULT_INTERVAL 3600*1
#else
	#define SHORT_PING 4.0
	#define LONG_PING 8.0
    #define MUC_PING 1800
    #define BGFETCH_DEFAULT_INTERVAL 3600*3
#endif

#define OMEMO_DEVICE_CLEANUP_GRACE_PERIOD 90

// #define defineBlockType(name, returntype, ...) \
//     typedef returntype (^name)(__VA_ARGS__); \
//     name _Nonnull castTo_##name(id _Nonnull block) { return block; }
// 
// #ifndef blocktypes
//     defineBlockType(monal_new_void_block_t, void, void);
// #endif

@class MLContact;
@class MLDelayableTimer;

//some typedefs used throughout the project
typedef void (^contactCompletion)(MLContact* _Nonnull selectedContact) NS_SWIFT_UNAVAILABLE("To be redefined in swift.");
typedef void (^accountCompletion)(NSInteger accountRow) NS_SWIFT_UNAVAILABLE("To be redefined in swift.");
typedef void (^monal_void_block_t)(void) NS_SWIFT_UNAVAILABLE("To be redefined in swift.");
typedef void (^monal_id_block_t)(id _Nonnull) NS_SWIFT_UNAVAILABLE("To be redefined in swift.");
typedef id _Nullable (^monal_id_returning_void_block_t)(void) NS_SWIFT_UNAVAILABLE("To be redefined in swift.");
typedef id _Nullable (^monal_id_returning_id_block_t)(id _Nonnull) NS_SWIFT_UNAVAILABLE("To be redefined in swift.");
typedef void (^monal_upload_completion_t)(NSString* _Nullable url, NSString* _Nullable mimeType, NSNumber* _Nullable size, NSError* _Nullable error) NS_SWIFT_UNAVAILABLE("To be redefined in swift.");

typedef NS_ENUM(NSUInteger, MLAudioState) {
    MLAudioStateNormal,
    MLAudioStateCall,
};

//some useful macros
#define weakify(var)                        __weak __typeof__(var) AHKWeak_##var = var
#define strongify(var)                      _Pragma("clang diagnostic push") _Pragma("clang diagnostic ignored \"-Wshadow\"") __strong __typeof__(var) var = AHKWeak_##var; _Pragma("clang diagnostic pop")
#define nilWrapper(var)                     ({id _var=(id)(var); _var == nil ? [NSNull null] : _var;})
#define nilExtractor(var)                   ({id _var=(id)(var); _var == [NSNull null] ? nil : _var;})
#define nilDefault(var, def)                ({id _var=(id)(var); _var == nil || _var == [NSNull null] ? (id)(def) : _var;})
#define nilDefaultEnum(var, def)            (((NSNumber*)nilDefault(var, def)).integerValue)
#define nilDefaultBool(var, def)            (((NSNumber*)nilDefault(var, def)).boolValue)
#define nilDefaultInt(var, def)             (((NSNumber*)nilDefault(var, def)).intValue)
#define nilDefaultDouble(var, def)          (((NSNumber*)nilDefault(var, def)).doubleValue)
#define emptyDefault(var, eq, def)          ({id _var=(id)(var); _var == nil || _var == [NSNull null] || [_var isEqual:(eq)] ? (def) : _var;})
#define updateIfIdNotEqual(a, b)            if((a) != (b) && ![(a) isEqual:(b)]) (a) = (b)
#define updateIfPrimitiveNotEqual(a, b)     if((a) != (b)) (a) = (b)
#define var                                 __auto_type 
#define let                                 const __auto_type
#define bool2str(b)                         ((b) ? @"YES" : @"NO")
#define callLocationMethod(call)            [call withLocation:[NSString stringWithFormat:@"%@:%d in %s", [HelperTools sanitizeFilePath:(char*)__FILE__], __LINE__, (char*)__func__]]

#define min(a, b) \
    ({ __typeof__ (a) _a = (a); \
    __typeof__ (b) _b = (b); \
    _a < _b ? _a : _b; })
#define max(a, b) \
    ({ __typeof__ (a) _a = (a); \
    __typeof__ (b) _b = (b); \
    _a > _b ? _a : _b; })

//make sure we don't define this twice
#ifndef STRIP_PARENTHESES
    //see https://stackoverflow.com/a/62984543/3528174
    #define STRIP_PARENTHESES(X) __ESC(__ISH X)
    #define __ISH(...) __ISH __VA_ARGS__
    #define __ESC(...) __ESC_(__VA_ARGS__)
    #define __ESC_(...) __VAN ## __VA_ARGS__
    #define __VAN__ISH
#endif

// https://clang-analyzer.llvm.org/faq.html#unlocalized_string
__attribute__((annotate("returns_localized_nsstring")))
static inline NSString* _Nonnull LocalizationNotNeeded(NSString* _Nonnull s)
{
    return s;
}

#define kServerDoesNotFollowXep0440Error @"__incomplete XEP-0388 support, XEP-0440 MUST be implemented and this mandates that servers MUST at least implement tls-server-end-point__"

//some xmpp related constants
#define kId @"id"
#define kMessageId @"kMessageId"

//all other constants needed
#define kMonalConnectivityChange @"kMonalConnectivityChange"
#define kMonalCallRemoved @"kMonalCallRemoved"
#define kMonalCallAdded @"kMonalCallAdded"
#define kMonalIncomingJMIStanza @"kMonalIncomingJMIStanza"
#define kMonalIncomingVoipCall @"kMonalIncomingVoipCall"
#define kMonalIncomingSDP @"kMonalIncomingSDP"
#define kMonalIncomingICECandidate @"kMonalIncomingICECandidate"
#define kMonalWillBeFreezed @"kMonalWillBeFreezed"
#define kMonalFrozen @"kMonalFrozen"
#define kMonalUnfrozen @"kMonalUnfrozen"
//isaCloud: C21, the app announced a freeze (kMonalWillBeFreezed) but came back without being suspended (no kMonalUnfrozen then)
#define kIsaCloudFreezeEndedWithoutSuspension @"kIsaCloudFreezeEndedWithoutSuspension"
#define kMonalFiletransferEventsFinished @"kMonalFiletransferEventsFinished"
#define kMonalNewMessageNotice @"kMonalNewMessageNotice"
#define kMonalUpdatedMessageNotice @"kMonalUpdatedMessageNotice"
#define kMonalMucSubjectChanged @"kMonalMucSubjectChanged"
#define kMonalContactHistoryCleared @"kMonalContactHistoryCleared"
#define kMonalDeletedMessageNotice @"kMonalDeletedMessageNotice"
#define kMonalDisplayedMessagesNotice @"kMonalDisplayedMessagesNotice"
#define kMLMessageSentToContact @"kMLMessageSentToContact"
#define kMonalSentMessageNotice @"kMonalSentMessageNotice"
#define kMonalMessageFiletransferUpdateNotice @"kMonalMessageFiletransferUpdateNotice"
#define kMonalAccountDiscoDone @"kMonalAccountDiscoDone"
//isaCloud muc-light: the light channel setting of a room was changed in the details (userInfo: accountID, contact)
#define kIsaCloudMucLightChanged @"kIsaCloudMucLightChanged"
//isaCloud muc-light: live messages of a light channel were moved to new history ids after a gap fill (userInfo: contact, oldIds, newIds)
#define kIsaCloudMessagesMovedNotice @"kIsaCloudMessagesMovedNotice"

#define kMonalNewPresenceNotice @"kMonalNewPresenceNotice"
#define kMonalLastInteractionUpdatedNotice @"kMonalLastInteractionUpdatedNotice"
#define kMonalMessageReceivedNotice @"kMonalMessageReceivedNotice"
#define kMonalMessageDisplayedNotice @"kMonalMessageDisplayedNotice"
#define kMonalMessageErrorNotice @"kMonalMessageErrorNotice"
#define kMonalReceivedMucInviteNotice @"kMonalReceivedMucInviteNotice"
#define kXMPPError @"kXMPPError"
#define kScheduleBackgroundTask @"kScheduleBackgroundTask"
#define kMonalUpdateUnread @"kMonalUpdateUnread"

#define kMLIsLoggedInNotice @"kMLIsLoggedInNotice"
#define kMLResourceBoundNotice @"kMLResourceBoundNotice"
#define kMLSessionInitNotice @"kMLSessionInitNotice"
#define kMonalFinishedCatchup @"kMonalFinishedCatchup"
#define kMonalFinishedOmemoBundleFetch @"kMonalFinishedOmemoBundleFetch"
#define kMonalOmemoStateUpdated @"kMonalOmemoStateUpdated"
#define kMonalUpdateBundleFetchStatus @"kMonalUpdateBundleFetchStatus"
#define kMonalOmemoFetchingStateUpdate @"kMonalOmemoFetchingStateUpdate"
#define kMonalIdle @"kMonalIdle"
#define kMonalFiletransfersIdle @"kMonalFiletransfersIdle"
#define kMonalNotIdle @"kMonalNotIdle"

#define kMonalBackgroundChanged @"kMonalBackgroundChanged"
#define kMLMAMPref @"kMLMAMPref"

#define kMonalAccountStatusChanged @"kMonalAccountStatusChanged"

#define kMonalRefresh @"kMonalRefresh"
//isaCloud: the outbox of the share sheet; userInfo has contact and either uploading (NSNumber) or message (MLMessage) that was just sent
#define kMonalShareOutboxUpdate @"kMonalShareOutboxUpdate"
//isaCloud: the type and size of a file message became known; userInfo has the updated message
#define kMonalFiletransferInfoUpdated @"kMonalFiletransferInfoUpdated"
#define kMonalContactRefresh @"kMonalContactRefresh"
#define kMonalXmppUserSoftWareVersionRefresh @"kMonalXmppUserSoftWareVersionRefresh"
#define kMonalBlockListRefresh @"kMonalBlockListRefresh"
#define kMonalContactRemoved @"kMonalContactRemoved"
#define kMonalMucParticipantsAndMembersUpdated @"kMonalMucParticipantsAndMembersUpdated"
#define kMonalMucOwnAffiliationOrRoleChanged @"kMonalMucOwnAffiliationOrRoleChanged"
#define kMonalMucVoiceRequestsUpdated @"kMonalMucVoiceRequestsUpdated"
//isaCloud: the pending group and channel invites changed (saved, accepted, declined or removed); no userInfo, read them again from the DataLayer
#define kMonalIsaCloudPendingInvitesUpdated @"kMonalIsaCloudPendingInvitesUpdated"
//isaCloud: the scheduled messages changed (scheduled, cancelled, sent and put in the history, or removed); no userInfo, read them again from the DataLayer
#define kMonalIsaCloudScheduledMessagesUpdated @"kMonalIsaCloudScheduledMessagesUpdated"
//isaCloud: the circles of an account were read again from the server (replaced in the cache); no userInfo, read them again from the DataLayer
#define kMonalIsaCloudCirclesUpdated @"kMonalIsaCloudCirclesUpdated"
//isaCloud fediverse: a <changed/> of the fediverse came from our own account, so the inbox is read again; object is the account
#define kMonalIsaCloudFediverseChanged @"kMonalIsaCloudFediverseChanged"
//isaCloud fediverse: the account was removed from the app (userInfo accountID), so its local list of the fediverse goes away
#define kMonalIsaCloudAccountRemoved @"kMonalIsaCloudAccountRemoved"

#define kMucTypeGroup @"group"
#define kMucTypeChannel @"channel"

#define kMucRoleModerator @"moderator"
#define kMucRoleNone @"none"
#define kMucRoleParticipant @"participant"
#define kMucRoleVisitor @"visitor"

#define kMucAffiliationOwner @"owner"
#define kMucAffiliationAdmin @"admin"
#define kMucAffiliationMember @"member"
#define kMucAffiliationOutcast @"outcast"
#define kMucAffiliationNone @"none"
#define kMucActionShowProfile @"profile"
#define kMucActionReinvite @"reinvite"

#define kSystemSound @"SystemSound"

// max count of char's in a single message (both: sending and receiving)
#define kMonalChatMaxAllowedTextLen 2048
//isaCloud: message id of the line "your group history starts here", put where the old messages of a group could not be decrypted (MLMessageProcessor, ChatView)
#define kIsaCloudHistoryStartMessageId @"isaCloud-history-start"
//isaCloud: message id of the discreet line "a message could not be opened on this device", put in a 1:1 chat when a live message can't be decrypted
#define kIsaCloudUndecryptableMessageId @"isaCloud-undecryptable"

#if TARGET_OS_MACCATALYST
#define kMonalBackscrollingMsgCount 75
#else
#define kMonalBackscrollingMsgCount 50
#endif

//contact cells
#define kusernameKey @"username"
#define kfullNameKey @"fullName"
#define kaccountIDKey @"accountID"
#define kstateKey @"state"
#define kstatusKey @"status"

//info cells
#define kaccountNameKey @"accountName"
#define kinfoTypeKey @"type"
#define kinfoStatusKey @"status"

//use this to completely disable omemo in build
//#ifndef DISABLE_OMEMO
//#define DISABLE_OMEMO 1
//#endif

//build MLXMLNode query statistics (will only optimize MLXMLNode queries if *not* defined)
//#define QueryStatistics 1

#define geoPattern  @"^geo:(-?(?:90|[1-8][0-9]|[0-9])(?:\\.[0-9]{1,32})?),(-?(?:180|1[0-7][0-9]|[0-9]{1,2})(?:\\.[0-9]{1,32})?)(;.*)?([?].*)?$"
