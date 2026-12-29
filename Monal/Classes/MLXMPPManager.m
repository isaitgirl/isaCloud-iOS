//
//  MLXMPPManager.m
//  Monal
//
//  Created by Anurodh Pokharel on 6/27/13.
//
//

#import <UserNotifications/UserNotifications.h>

#import <monalxmpp/MLConstants.h>
#import <monalxmpp/MLXMPPManager.h>
#import <monalxmpp/MLConnectTiming.h>     //isaCloud: medição do tempo de conexão
#import <monalxmpp/DataLayer.h>
#import <monalxmpp/HelperTools.h>
#import <monalxmpp/xmpp.h>
#import <monalxmpp/XMPPMessage.h>
#import <monalxmpp/XMPPIQ.h>
#import <monalxmpp/MLIQProcessor.h>
#import <monalxmpp/MLNotificationQueue.h>
#import "MLNotificationManager.h"
#import <monalxmpp/MLOMEMO.h>
#import <monalxmpp/monalxmpp-Swift.h>

@import Network;
@import MobileCoreServices;
@import SAMKeychain;
@import Intents;

@class MLIQProcessor;

static const int pingFreqencyMinutes = 5;       //about the same Conversations uses
#define FIRST_LOGIN_TIMEOUT 30.0

//isaCloud: when the network comes back (or changes), reconnect accounts that are not bound yet instead of pinging them:
//xmpp ignores pings below kStateInitStarted, so a login attempt started without network only recovered after the 12 s login timeout.
//Set to 0 to go back to Monal's behaviour (always ping).
#define ISACLOUD_RECONNECT_UNBOUND_ON_NETWORK_CHANGE 1

//isaCloud: repeated nw_path updates without a real change no longer reconnect (see isaCloudPathSignature), so there is no cooldown:
//a real change (e.g. cellular -> wifi a few seconds later) must reconnect at once, or the attempt hangs on the dead path until the 12 s login timeout

@interface MLXMPPManager()
{
    nw_path_monitor_t _path_monitor;
    BOOL _hasConnectivity;
    NSMutableArray* _connectedXMPP;
    NSString* _isaCloudLastPathSignature;   //isaCloud: see isaCloudPathSignature()
    BOOL _isaCloudSawFirstPath;             //isaCloud: the first nw_path update after launch was already handled
}
@end

//isaCloud: what matters to an ongoing connection in a nw_path: status, interface types in use, cost flags and IP families.
//The iOS sends nw_path updates every second or so while nothing of this changes (e.g. with the Xcode/devicectl tunnel up),
//and reconnecting on each one killed login attempts that were going fine (05/11/2026)
static NSString* isaCloudPathSignature(nw_path_t path)
{
    return [NSString stringWithFormat:@"status=%d wifi=%d cellular=%d wired=%d other=%d expensive=%d constrained=%d ipv4=%d ipv6=%d",
        (int)nw_path_get_status(path),
        nw_path_uses_interface_type(path, nw_interface_type_wifi),
        nw_path_uses_interface_type(path, nw_interface_type_cellular),
        nw_path_uses_interface_type(path, nw_interface_type_wired),
        nw_path_uses_interface_type(path, nw_interface_type_other),
        nw_path_is_expensive(path),
        nw_path_is_constrained(path),
        nw_path_has_ipv4(path),
        nw_path_has_ipv6(path)];
}

//isaCloud: see ISACLOUD_RECONNECT_UNBOUND_ON_NETWORK_CHANGE
static void isaCloudPingOrReconnect(xmpp* account, BOOL networkCameBack, BOOL leaveUnboundAlone)
{
#if ISACLOUD_RECONNECT_UNBOUND_ON_NETWORK_CHANGE
    xmppState state = account.accountState;
    if(state > kStateLoggedOut && state < kStateBound)
    {
        //isaCloud: no real network change (see isaCloudPathSignature) or the first path update after launch:
        //the running attempt was started with this same network, let it finish (the 12 s login timeout covers a stalled one).
        //No ping either: it would be ignored while the login is still running
        if(leaveUnboundAlone)
        {
            DDLogInfo(@"network update without a real change, letting the current attempt of %@ finish (state %ld)", account, (long)state);
            return;
        }
        DDLogInfo(@"network changed and %@ is not bound yet (state %ld), reconnecting now instead of pinging", account, (long)state);
        [MLConnectTiming setReason:@"network" forAccount:account.accountID];
        [account reconnect:0];
        return;
    }
#endif
    [account sendPing:SHORT_PING];
}

@implementation MLXMPPManager

-(void) defaultSettings
{
    [self upgradeBoolUserSettingsIfUnset:@"Sound" toDefault:YES];
    [self upgradeObjectUserSettingsIfUnset:@"AlertSoundFile" toDefault:@"alert2"];

    // upgrade ShowGeoLocation
    [self upgradeBoolUserSettingsIfUnset:@"ShowGeoLocation" toDefault:YES];

    // upgrade SendLastUserInteraction
    [self upgradeBoolUserSettingsIfUnset:@"SendLastUserInteraction" toDefault:YES];

    // upgrade SendLastChatState
    [self upgradeBoolUserSettingsIfUnset:@"SendLastChatState" toDefault:YES];

    // upgrade received and displayed markers
    [self upgradeBoolUserSettingsIfUnset:@"SendReceivedMarkers" toDefault:YES];
    [self upgradeBoolUserSettingsIfUnset:@"SendDisplayedMarkers" toDefault:YES];
    
    //upgrade url preview
    [self upgradeBoolUserSettingsIfUnset:@"ShowURLPreview" toDefault:YES];
    
    //upgrade message autodeletion and migrate old "3 days" setting
    NSNumber* oldAutodelete = [[HelperTools defaultsDB] objectForKey:@"AutodeleteAllMessagesAfter3Days"];
    if(oldAutodelete != nil && [oldAutodelete boolValue])
    {
        [self upgradeIntegerUserSettingsIfUnset:@"AutodeleteInterval" toDefault:259200];
        [self removeObjectUserSettingsIfSet:@"AutodeleteAllMessagesAfter3Days"];
    }
    else
        [self upgradeIntegerUserSettingsIfUnset:@"AutodeleteInterval" toDefault:0];
    
    //upgrade default omemo on
    [self upgradeBoolUserSettingsIfUnset:@"OMEMODefaultOn" toDefault:YES];
    
    //upgrade special omemo settings
    [self upgradeBoolUserSettingsIfUnset:@"allowMixedTrustInGroups" toDefault:YES];
    [self upgradeBoolUserSettingsIfUnset:@"allowUnverifiedCalls" toDefault:YES];
    
    // upgrade udp logger
    [self upgradeBoolUserSettingsIfUnset:@"udpLoggerEnabled" toDefault:NO];
    [self upgradeObjectUserSettingsIfUnset:@"udpLoggerHostname" toDefault:@""];
    [self upgradeObjectUserSettingsIfUnset:@"udpLoggerPort" toDefault:@""];
    [self upgradeObjectUserSettingsIfUnset:@"udpLoggerKey" toDefault:@""];

    // upgrade Message Settings / Privacy
    [self upgradeIntegerUserSettingsIfUnset:@"NotificationPrivacySetting" toDefault:NotificationPrivacySettingOptionDisplayNameAndMessage];

    // upgrade filetransfer settings
    [self upgradeBoolUserSettingsIfUnset:@"AutodownloadFiletransfers" toDefault:YES];

    //upgrade syncErrorsDisplayed list
    [self upgradeObjectUserSettingsIfUnset:@"syncErrorsDisplayed" toDefault:@{}];

    [self upgradeFloatUserSettingsToInteger:@"AutodownloadFiletransfersMobileMaxSize"];
    [self upgradeFloatUserSettingsToInteger:@"AutodownloadFiletransfersWifiMaxSize"];
    [self upgradeIntegerUserSettingsIfUnset:@"AutodownloadFiletransfersMobileMaxSize" toDefault:5*1024*1024];     // 5 MiB
    [self upgradeIntegerUserSettingsIfUnset:@"AutodownloadFiletransfersWifiMaxSize" toDefault:32*1024*1024];     // 32 MiB

    // upgrade default image quality
    [self upgradeFloatUserSettingsIfUnset:@"ImageUploadQuality" toDefault:(float)0.80];

    // remove old settings from shareSheet outbox
    [self removeObjectUserSettingsIfSet:@"lastRecipient"];
    [self removeObjectUserSettingsIfSet:@"lastAccount"];
    // remove HasSeenIntro bool
    [self removeObjectUserSettingsIfSet:@"HasSeenIntro"];

    // add default pushserver
    [self upgradeObjectUserSettingsIfUnset:@"selectedPushServer" toDefault:[HelperTools getSelectedPushServerBasedOnLocale]];
    
    //upgrade background image settings
    NSString* bgImage = [[HelperTools defaultsDB] objectForKey:@"BackgroundImage"];
    //image was selected, but it was no custom image --> remove it
    if(bgImage != nil && [@"CUSTOM" isEqualToString:bgImage])
        [self removeObjectUserSettingsIfSet:@"BackgroundImage"];
    [self removeObjectUserSettingsIfSet:@"ChatBackgrounds"];

    // add STUN / TURN settings
    [self upgradeBoolUserSettingsIfUnset:@"webrtcAllowP2P" toDefault:YES];
    [self upgradeBoolUserSettingsIfUnset:@"webrtcUseFallbackTurn" toDefault:YES];
    
    //jabber:iq:version
    [self upgradeBoolUserSettingsIfUnset:@"allowVersionIQ" toDefault:YES];
    
    //default value for sanbox is no (e.g. production)
    [self upgradeBoolUserSettingsIfUnset:@"isSandboxAPNS" toDefault:NO];
    
    //anti spam/privacy setting, but default to yes (current behavior, conversations behavior etc.)
    [self upgradeBoolUserSettingsIfUnset:@"allowNonRosterContacts" toDefault:YES];
    [self upgradeBoolUserSettingsIfUnset:@"allowCallsFromNonRosterContacts" toDefault:YES];
    
    //isaCloud: group and channel invites from people who are not in the contacts are discarded unless this is on (on by default since build 140:
    //every invite waits as a pending request the user accepts or declines). The key is read by the settings screen and by MLMucProcessor, so it
    //needs a value before any of them runs (defaultsDB without a value crashes, C18).
    //Up to build 139 the default was off, so existing installs had NO stored: turn it on once for them (the marker keeps a later choice of the user)
    if(![[HelperTools defaultsDB] boolForKey:@"isacloudInvitesFromStrangersDefaultOnMigrated"])
    {
        [[HelperTools defaultsDB] setBool:YES forKey:@"isacloudShowInvitesFromStrangers"];
        [[HelperTools defaultsDB] setBool:YES forKey:@"isacloudInvitesFromStrangersDefaultOnMigrated"];
        [[HelperTools defaultsDB] synchronize];
    }
    [self upgradeBoolUserSettingsIfUnset:@"isacloudShowInvitesFromStrangers" toDefault:YES];
    
    //mac catalyst will not show a soft-keyboard when setting focus, ios will
    //--> only automatically set focus on macos and make this configurable
#if TARGET_OS_MACCATALYST
    [self upgradeBoolUserSettingsIfUnset:@"showKeyboardOnChatOpen" toDefault:YES];
#else
    [self upgradeBoolUserSettingsIfUnset:@"showKeyboardOnChatOpen" toDefault:NO];
#endif
    
#ifdef IS_ALPHA
    [self upgradeBoolUserSettingsIfUnset:@"useDnssecForAllConnections" toDefault:YES];
#else
    [self upgradeBoolUserSettingsIfUnset:@"useDnssecForAllConnections" toDefault:NO];
#endif

    [self removeObjectUserSettingsIfSet:@"autogeneratedPassword"];
    
    
    NSTimeZone* timeZone = [NSTimeZone localTimeZone];
    DDLogVerbose(@"Current timezone name: '%@'...", [timeZone name]);
    if([[timeZone name] containsString:@"Europe"])
        [self upgradeBoolUserSettingsIfUnset:@"useInlineSafari" toDefault:NO];
    else
        [self upgradeBoolUserSettingsIfUnset:@"useInlineSafari" toDefault:YES];

    //isaCloud: isaCloud Meet links open in the external browser by default (the user can switch back to the chat during the call)
    [self upgradeBoolUserSettingsIfUnset:@"isaCloudMeetOpenExternally" toDefault:YES];

    //isaCloud: skip the onboarding cards (welcome, features, privacy settings) and go straight to the WelcomeLogIn view
    [self upgradeBoolUserSettingsIfUnset:@"hasCompletedOnboarding" toDefault:YES];
    
    //isaCloud: "imageCompressionMode" replaces uploadImagesOriginal: "never" for those who had the original images on, "always" otherwise
    //(the old key is kept, nothing reads it anymore)
    if([[HelperTools defaultsDB] objectForKey:@"imageCompressionMode"] == nil)
    {
        [[HelperTools defaultsDB] setObject:([[HelperTools defaultsDB] boolForKey:@"uploadImagesOriginal"] ? @"never" : @"always") forKey:@"imageCompressionMode"];
        [[HelperTools defaultsDB] synchronize];
    }

    //isaCloud: "videoCompressionMode" must exist before the Anexos screen reads it (defaultsDB throws on a missing key, see C18)
    if([[HelperTools defaultsDB] objectForKey:@"videoCompressionMode"] == nil)
    {
        [[HelperTools defaultsDB] setObject:@"480" forKey:@"videoCompressionMode"];
        [[HelperTools defaultsDB] synchronize];
    }

    //isaCloud: "mirrorFrontCameraPhotos" must exist before the Anexos screen reads it (defaultsDB throws on a missing key, see C18)
    [self upgradeBoolUserSettingsIfUnset:@"mirrorFrontCameraPhotos" toDefault:YES];

    //isaCloud: "gifProvider" must exist before the Anexos screen reads it (defaultsDB throws on a missing key, see C18)
    if([[HelperTools defaultsDB] objectForKey:@"gifProvider"] == nil)
    {
        [[HelperTools defaultsDB] setObject:@"giphy" forKey:@"gifProvider"];
        [[HelperTools defaultsDB] synchronize];
    }

    [self upgradeBoolUserSettingsIfUnset:@"uploadImagesOriginal" toDefault:NO];
    
    [self upgradeBoolUserSettingsIfUnset:@"hardlinkFiletransfersIntoDocuments" toDefault:YES];
    
    [self upgradeBoolUserSettingsIfUnset:@"showAdvancedUI" toDefault:NO];
    
    //isaCloud: reactions as round bubbles over the corner of the message bubble (Settings > User Interface > Appearance), off: capsules in the footer
    [self upgradeBoolUserSettingsIfUnset:@"reactionsAboveMessages" toDefault:NO];

    //isaCloud: text size inside the chats, a step relative to the system text size (0 = Padrão, the system's own size; see ChatTextSize)
    [self upgradeIntegerUserSettingsIfUnset:@"chatTextSizeStep" toDefault:0];

    //isaCloud: colours of the messages the user sends ("#RRGGBB"; empty = the isaCloud default, see IsaCloudBubbleColors)
    [self upgradeObjectUserSettingsIfUnset:@"ownBubbleColorHex" toDefault:@""];
    [self upgradeObjectUserSettingsIfUnset:@"ownBubbleTextColorHex" toDefault:@""];
    
    [self upgradeBoolUserSettingsIfUnset:@"showNewChatView" toDefault:YES];
    
    [self upgradeBoolUserSettingsIfUnset:@"debugDtmfSending" toDefault:NO];
    
    [self upgradeBoolUserSettingsIfUnset:@"debugNSNotifications" toDefault:NO];
    
    [self upgradeBoolUserSettingsIfUnset:@"preventLeaksBeforeAuth" toDefault:NO];
    
    [self upgradeBoolUserSettingsIfUnset:@"showNotificationsForReactions" toDefault:YES];
    
    //isaCloud: must exist before the notification settings screen reads it (@defaultsDB throws on a missing key, see C18)
    [self upgradeBoolUserSettingsIfUnset:@"isaCloudCallsBreakDoNotDisturb" toDefault:NO];
    
    [self upgradeBoolUserSettingsIfUnset:@"reducedBackgroundActivity" toDefault:NO];
    [self upgradeBoolUserSettingsIfUnset:@"reducedLowPowerBackgroundActivity" toDefault:NO];
    
    [self upgradeBoolUserSettingsIfUnset:@"showSyncErrorNotificationForIncomingPush" toDefault:YES];
    
// //always show onboarding on simulator for now
// #if TARGET_OS_SIMULATOR
//     [[HelperTools defaultsDB] setBool:NO forKey:@"hasCompletedOnboarding"];
// #endif
}

-(void) upgradeFloatUserSettingsToInteger:(NSString*) settingsName
{
    if([[HelperTools defaultsDB] objectForKey:settingsName] == nil)
        return;
    NSInteger value = (NSInteger)[[HelperTools defaultsDB] floatForKey:settingsName];
    [[HelperTools defaultsDB] setInteger:value forKey:settingsName];
    [[HelperTools defaultsDB] synchronize];
}

-(void) upgradeBoolUserSettingsIfUnset:(NSString*) settingsName toDefault:(BOOL) defaultVal
{
    NSNumber* currentSettingVal = [[HelperTools defaultsDB] objectForKey:settingsName];
    if(currentSettingVal == nil)
    {
        [[HelperTools defaultsDB] setBool:defaultVal forKey:settingsName];
        [[HelperTools defaultsDB] synchronize];
    }
}

-(void) upgradeIntegerUserSettingsIfUnset:(NSString*) settingsName toDefault:(NSInteger) defaultVal
{
    NSNumber* currentSettingVal = [[HelperTools defaultsDB] objectForKey:settingsName];
    if(currentSettingVal == nil)
    {
        [[HelperTools defaultsDB] setInteger:defaultVal forKey:settingsName];
        [[HelperTools defaultsDB] synchronize];
    }
}

-(void) upgradeFloatUserSettingsIfUnset:(NSString*) settingsName toDefault:(float) defaultVal
{
    NSNumber* currentSettingVal = [[HelperTools defaultsDB] objectForKey:settingsName];
    if(currentSettingVal == nil)
    {
        [[HelperTools defaultsDB] setFloat:defaultVal forKey:settingsName];
        [[HelperTools defaultsDB] synchronize];
    }
}

-(void) upgradeObjectUserSettingsIfUnset:(NSString*) settingsName toDefault:(nullable id) defaultVal
{
    NSNumber* currentSettingVal = [[HelperTools defaultsDB] objectForKey:settingsName];
    if(currentSettingVal == nil)
    {
        [[HelperTools defaultsDB] setObject:defaultVal forKey:settingsName];
        [[HelperTools defaultsDB] synchronize];
    }
}

-(void) removeObjectUserSettingsIfSet:(NSString*) settingsName
{
    NSObject* currentSettingsVal = [[HelperTools defaultsDB] objectForKey:settingsName];
    if(currentSettingsVal != nil)
    {
        DDLogInfo(@"Removing defaultsDB Entry %@", settingsName);
        [[HelperTools defaultsDB] removeObjectForKey:settingsName];
        [[HelperTools defaultsDB] synchronize];
    }
}

+(MLXMPPManager*) sharedInstance
{
    static dispatch_once_t once;
    static MLXMPPManager* sharedInstance;
    dispatch_once(&once, ^{
        sharedInstance = [MLXMPPManager new] ;
    });
    return sharedInstance;
}

-(id) init
{
    self = [super init];

    _connectedXMPP = [NSMutableArray new];
    _hasConnectivity = NO;
    _isBackgrounded = NO;
    _isNotInFocus = NO;
    _onMobile = NO;
    _isConnectBlocked = NO;
    
    [self defaultSettings];
    [self setPushToken:nil];       //load push settings from defaultsDB (can be overwritten later on in mainapp, but *not* in appex)

    //set up regular ping
    dispatch_queue_t q_background = dispatch_queue_create_with_target("im.monal.activityLog", DISPATCH_QUEUE_SERIAL, dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_BACKGROUND, 0));
    _pinger = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, q_background);

    dispatch_source_set_timer(_pinger,
                              DISPATCH_TIME_NOW,
                              60ull * NSEC_PER_SEC * pingFreqencyMinutes,
                              60ull * NSEC_PER_SEC);        //allow for better battery optimizations

    dispatch_source_set_event_handler(_pinger, ^{
        for(xmpp* xmppAccount in [self connectedXMPP])
        {
            if(xmppAccount.accountState >= kStateInitStarted)
            {
                DDLogInfo(@"sending idle ping");
                [xmppAccount sendPing:LONG_PING];        //long ping timeout because this is a background/interval ping
            }
        }
    });

    dispatch_source_set_cancel_handler(_pinger, ^{
        DDLogInfo(@"pinger canceled");
    });

    dispatch_resume(_pinger);

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(handleSentMessage:) name:kMonalSentMessageNotice object:nil];

    //this processes the sharesheet outbox only, the handler in the NotificationServiceExtension will do more interesting things
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(catchupFinished:) name:kMonalFinishedCatchup object:nil];

    _path_monitor = nw_path_monitor_create();
    nw_path_monitor_set_queue(_path_monitor, q_background);
    nw_path_monitor_set_update_handler(_path_monitor, ^(nw_path_t path) {
        DDLogVerbose(@"*** nw_path_monitor: update_handler called");
        DDLogDebug(@"*** nw_path_monitor: nw_path_is_constrained=%@", bool2str(nw_path_is_constrained(path)));
        DDLogDebug(@"*** nw_path_monitor: nw_path_is_expensive=%@", bool2str(nw_path_is_expensive(path)));
        self->_onMobile = nw_path_is_constrained(path) || nw_path_is_expensive(path);
        DDLogDebug(@"*** nw_path_monitor: on 'mobile' --> %@", bool2str(self->_onMobile));
        //isaCloud: tell real network changes from repeated updates (see isaCloudPathSignature)
        NSString* isaCloudSignature = isaCloudPathSignature(path);
        BOOL isaCloudPathChanged = ![isaCloudSignature isEqualToString:self->_isaCloudLastPathSignature];
        BOOL isaCloudFirstPath = !self->_isaCloudSawFirstPath;
        self->_isaCloudLastPathSignature = isaCloudSignature;
        self->_isaCloudSawFirstPath = YES;
        DDLogInfo(@"nw_path update: %@ (changed=%@, first=%@)", isaCloudSignature, bool2str(isaCloudPathChanged), bool2str(isaCloudFirstPath));
        if(nw_path_get_status(path) == nw_path_status_satisfied && !self->_hasConnectivity)
        {
            DDLogVerbose(@"reachable again");
            self->_hasConnectivity = YES;
            
            //handle all accounts in parallel and then wait for completion
            dispatch_queue_t queue = dispatch_queue_create("im.monal.connectivity-change.reachable-again", DISPATCH_QUEUE_CONCURRENT);
            for(xmpp* xmppAccount in [self connectedXMPP])
            {
                dispatch_async(queue, ^{
                    if(![HelperTools isAppExtension])
                    {
                        //try to send a ping. if it fails, it will reconnect
                        DDLogVerbose(@"manager pinging %@", xmppAccount);
                        //isaCloud: the first update after launch is not the network coming back: the launch attempts already use it
                        //isaCloud: reconnect unbound accounts instead of pinging (see ISACLOUD_RECONNECT_UNBOUND_ON_NETWORK_CHANGE)
                        isaCloudPingOrReconnect(xmppAccount, YES, isaCloudFirstPath);     //short ping timeout to quickly check if connectivity is still okay
                    }
                    else
                    {
                        //don't reconnect if appex has frozen our queues!
                        if(!xmppAccount.parseQueueFrozen)
                        {
                            [MLConnectTiming setReason:@"network" forAccount:xmppAccount.accountID];     //isaCloud: medição (motivo da tentativa)
                            [xmppAccount reconnect:0];      //try to immediately reconnect, don't bother pinging
                        }
                        else
                            DDLogDebug(@"Not trying to reconnect %@ in 0s, parse queue frozen!", xmppAccount);
                    }
                });
            }
            dispatch_barrier_sync(queue, ^{
                DDLogVerbose(@"All accounts updated (inside barrier)");
            });
            
            [[MLNotificationQueue currentQueue] postNotificationName:kMonalConnectivityChange object:self userInfo:@{@"reachable": @YES}];
        }
        else if(nw_path_get_status(path) != nw_path_status_satisfied && self->_hasConnectivity)
        {
            DDLogVerbose(@"NOT reachable");
            self->_hasConnectivity = NO;
            
            //this will automatically start the app if connectivity gets restored
            //always force as soon as possible to make sure any missed pushes get compensated for
            //don't queue this notification because it should be handled immediately
            DDLogVerbose(@"scheduling background fetching task to start app in background once our connectivity gets restored");
            [[NSNotificationCenter defaultCenter] postNotificationName:kScheduleBackgroundTask object:nil userInfo:@{@"force": @YES}];
            
            [[MLNotificationQueue currentQueue] postNotificationName:kMonalConnectivityChange object:self userInfo:@{@"reachable": @NO}];
        }
        else if(nw_path_get_status(path) == nw_path_status_satisfied)
        {
            DDLogVerbose(@"still reachable");
            
            //when switching from wifi to mobile (or back) we sometimes don't have any unreachable state in between
            //--> reconnect directly because switching from wifi to mobile will cut the connection a few seconds after the switch anyways
            //NOTE: wait for 1 sec before reconnecting to compensate for multiple nw_path updates in a row
            //also: handle all accounts in parallel and then wait for completion
            dispatch_queue_t queue = dispatch_queue_create("im.monal.connectivity-change.still-reachable", DISPATCH_QUEUE_CONCURRENT);
            for(xmpp* xmppAccount in [self connectedXMPP])
            {
                dispatch_async(queue, ^{
                    //don't reconnect if appex has frozen our queues!
                    if(!xmppAccount.parseQueueFrozen)
                    {
                        [NSThread sleepForTimeInterval:1];
                        //isaCloud: reconnect unbound accounts instead of pinging (see ISACLOUD_RECONNECT_UNBOUND_ON_NETWORK_CHANGE)
                        isaCloudPingOrReconnect(xmppAccount, NO, !isaCloudPathChanged);     //short ping timeout to quickly check if connectivity is still okay
                    }
                    else
                        DDLogDebug(@"Not pinging %@ after 1s, parse queue frozen!", xmppAccount);
                });
            }
            dispatch_barrier_sync(queue, ^{
                DDLogVerbose(@"All accounts updated (inside barrier)");
            });
            
            [[MLNotificationQueue currentQueue] postNotificationName:kMonalConnectivityChange object:self userInfo:@{@"reachable": @YES}];
        }
        else
            DDLogVerbose(@"nothing changed, still NOT reachable");
    });
    nw_path_monitor_start(_path_monitor);
    
    //trigger iq invalidations and idle timers from a background thread because timeouts aren't time critical
    //we use this to decrement the timeout value of an iq handler / idle timer every second until it reaches zero
    dispatch_async(dispatch_queue_create_with_target("im.monal.timeouts", DISPATCH_QUEUE_SERIAL, dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_BACKGROUND, 0)), ^{
        while(YES) {
            for(xmpp* account in [MLXMPPManager sharedInstance].connectedXMPP)
                [account updateIqHandlerTimeouts];
            
            //needed to not crash the app with an obscure EXC_BREAKPOINT while deleting something in a currently open chat
            //the crash report then contains: message at /usr/lib/system/libdispatch.dylib: API MISUSE: Resurrection of an object
            //(triggered by [HelperTools dispatchAsync:reentrantOnQueue:withBlock:] in it's call to dispatch_get_current_queue())
            dispatch_async(dispatch_get_main_queue(), ^{
                //isaCloud: C20, no automatic deletion while the app is frozen (it would write to the database next to the extension's catch-up)
                if([HelperTools isaCloudSuspendedFast])
                    return;
                NSInteger autodeleteInterval = [[HelperTools defaultsDB] integerForKey:@"AutodeleteInterval"];
                if(autodeleteInterval > 0)
                {
                    NSNumber* deletionCount = [[DataLayer sharedInstance] autoDeleteMessagesAfterInterval:(NSTimeInterval)autodeleteInterval];
                    //make sure our ui updates after a deletion
                    if(deletionCount.integerValue > 0)
                        [[MLNotificationQueue currentQueue] postNotificationName:kMonalRefresh object:nil userInfo:nil];
                }
            });
            
            [NSThread sleepForTimeInterval:1];
        }
    });
    
    return self;
}

-(void) dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    if(_pinger)
        dispatch_source_cancel(_pinger);
}

//this returns a copy to iterate on without the need of a synchronized block while iterating
-(NSArray*) connectedXMPP
{
    @synchronized(_connectedXMPP) {
        return [[NSArray alloc] initWithArray:_connectedXMPP];
    }
}

-(void) catchupFinished:(NSNotification*) notification
{
    xmpp* account = notification.object;
    DDLogInfo(@"### MAM/SMACKS CATCHUP FINISHED FOR ACCOUNT NO %@ ###", account.accountID);
}

-(BOOL) allAccountsIdle
{
    for(xmpp* xmppAccount in [self connectedXMPP])
        if(!xmppAccount.idle)
            return NO;
    return YES;
}

#pragma mark - app state

-(void) noLongerInFocus
{
    _isBackgrounded = NO;
    _isNotInFocus = YES;
}

-(void) nowBackgrounded
{
    DDLogInfo(@"App now backgrounded...");
    
    _isBackgrounded = YES;
    _isNotInFocus = YES;
    
    for(xmpp* xmppAccount in [self connectedXMPP])
        [xmppAccount setClientInactive];
}

-(void) nowForegroundedAtLaunch
{
    DDLogInfo(@"App now foregrounded (launch), only updating flags...");
    _isBackgrounded = NO;
    _isNotInFocus = NO;

    //isaCloud: the app state is "background" during didFinishLaunching, so the accounts created there start with csi inactive,
    //and only the flags changed here: the server kept treating the app as inactive for the whole first foreground (no live channel messages
    //with the light channels, see docs/analise-canal-leve.md). setClientActive only dispatches async to the receive queue: it does not wait for it.
    for(xmpp* xmppAccount in [self connectedXMPP])
        [xmppAccount setClientActive];
}

-(void) nowForegrounded
{
    DDLogInfo(@"App now foregrounded...");
    
    _isBackgrounded = NO;
    _isNotInFocus = NO;
    
    //*** we don't need to check for a running service extension here because the appdelegate does this already for us ***
    
    for(xmpp* xmppAccount in [self connectedXMPP])
    {
        [self ensureConnectFor:xmppAccount];
        [xmppAccount setClientActive];
    }
    
    //we are in foreground now (or at least we have been for a few seconds)
    //--> clear sync error notifications so that they can appear again
    //wait some time to make sure all xmpp class instances have been created
    createTimer(1, (^{
        [HelperTools clearSyncErrorsOnAppForeground];
    }));
}

#pragma mark - Connection related

-(BOOL) isAccountForIdConnected:(NSNumber*) accountID
{
    xmpp* account = [self getEnabledAccountForID:accountID];
    if(account.accountState >= kStateInitStarted)
        return YES;
    return NO;
}

-(NSDate *) connectedTimeFor:(NSNumber*) accountID
{
    xmpp* account = [self getEnabledAccountForID:accountID];
    return account.connectedTime;
}

-(xmpp* _Nullable) getEnabledAccountForID:(NSNumber*) accountID
{
    for(xmpp* xmppAccount in [self connectedXMPP])
    {
        //using stringWithFormat: makes sure this REALLY is a string
        if(xmppAccount.accountID.intValue == accountID.intValue)
            return xmppAccount;
    }
    return nil;
}

-(void) ensureConnectFor:(xmpp*) existing
{
    if(self.isConnectBlocked)
    {
        DDLogWarn(@"connect blocked, ignoring");
        return;
    }
    DDLogInfo(@"existing account, calling unfreeze");
    [existing unfreeze];
    if(existing.accountState<kStateReconnecting)
    {
        DDLogInfo(@"disconnected existing account, reconnecting.");
        [MLConnectTiming setReason:@"foreground" forAccount:existing.accountID];     //isaCloud: medição (motivo da tentativa)
        [existing connect];
    }
    else
    {
        DDLogInfo(@"connected(?) existing account, just pinging.");
        [existing sendPing:SHORT_PING];     //short ping timeout to quickly check if connectivity is still okay
    }
}

-(void) connectAccount:(NSNumber*) accountID
{
    NSDictionary* account = [[DataLayer sharedInstance] detailsForAccount:accountID];
    if(!account)
        DDLogError(@"Expected account settings in db for accountID: %@", accountID);
    else
        [self connectAccountWithDictionary:account];
}

-(void) connectAccountWithDictionary:(NSDictionary*) account
{
    xmpp* existing = [self getEnabledAccountForID:[account objectForKey:kAccountID]];
    if(existing)
    {
        if(![account[@"enabled"] boolValue])
        {
            DDLogInfo(@"existing but disabled account, ignoring");
            return;
        }
        [self ensureConnectFor:existing];
        return;
    }
    DDLogVerbose(@"connecting account %@@%@",[account objectForKey:kUsername], [account objectForKey:kDomain]);

    NSError* error;
    NSString* jid = [NSString stringWithFormat:@"%@@%@", account[kUsername], account[kDomain]];
    NSString* password = [SAMKeychain passwordForService:kMonalKeychainName account:((NSNumber*)account[kAccountID]).stringValue error:&error];
    if(error)
    {
        DDLogError(@"Keychain error: %@", error);
        
        // Disable account because login will not be possible
        [[DataLayer sharedInstance] disableAccountForPasswordMigration:account[kAccountID]];
        [self disconnectAccount:account[kAccountID] withExplicitLogout:YES];
        
        //show notifications for disabled accounts to warn user if in appex
        if([HelperTools isAppExtension])
        {
            UNMutableNotificationContent* content = [UNMutableNotificationContent new];
            content.title = NSLocalizedString(@"Account disabled", @"");;
            content.subtitle = jid;
            content.body = NSLocalizedString(@"You restored an iCloud backup of Monal, please open the app to reenable this account.", @"");
            content.sound = [UNNotificationSound defaultSound];
            content.categoryIdentifier = @"simple";
            UNNotificationRequest* request = [UNNotificationRequest requestWithIdentifier:[NSString stringWithFormat:@"disabled::%@", jid] content:content trigger:nil];
            error = [HelperTools postUserNotificationRequest:request];
            if(error)
                DDLogError(@"Error posting account disabled notification: %@", error);
        }
        
        return;
    }
    MLXMPPIdentity* identity = [[MLXMPPIdentity alloc] initWithJid:jid password:password andResource:[account objectForKey:kResource]];
    MLXMPPServer* server = [[MLXMPPServer alloc] initWithHost:[account objectForKey:kServer] andPort:[account objectForKey:kPort] andDirectTLS:[[account objectForKey:kDirectTLS] boolValue]];
    xmpp* xmppAccount = [[xmpp alloc] initWithServer:server andIdentity:identity andAccountID:[account objectForKey:kAccountID]];
    xmppAccount.statusMessage = [account objectForKey:@"statusMessage"];

    @synchronized(_connectedXMPP) {
        [_connectedXMPP addObject:xmppAccount];
    }

    if(![account[@"enabled"] boolValue])
    {
        DDLogInfo(@"existing but disabled account, not connecting");
        return;
    }
    if(!self.isConnectBlocked)
    {
        DDLogInfo(@"starting connect");
        [MLConnectTiming setReason:@"launch" forAccount:xmppAccount.accountID];     //isaCloud: medição (motivo da tentativa)
        [xmppAccount connect];
    }
    else
        DDLogWarn(@"connect blocked, not connecting newly created xmpp* instance");
}

-(void) disconnectAccount:(NSNumber*) accountID withExplicitLogout:(BOOL) explicitLogout
{
    xmpp* account;
    @synchronized(_connectedXMPP) {
        for(xmpp* xmppAccount in _connectedXMPP)
            if(xmppAccount.accountID.intValue == accountID.intValue)
            {
                account = xmppAccount;
                break;
            }
    }
    
    if(account)
    {
        DDLogVerbose(@"got account and cleaning up.. ");
        [account disconnect:explicitLogout];
        DDLogVerbose(@"done cleaning up account ");
        
        @synchronized(_connectedXMPP) {
            [_connectedXMPP removeObject:account];
            DDLogVerbose(@"removed account from _connectedXMPP");
        }
    }
}


-(void) reconnectAll
{
    NSArray* allAccounts = [[DataLayer sharedInstance] accountList];        //this will also "disconnect" disabled account, just to make sure
    for(NSDictionary* account in allAccounts)
    {
        DDLogVerbose(@"Forcefully disconnecting account %@ (%@@%@)", [account objectForKey:kAccountID], [account objectForKey:@"username"], [account objectForKey:@"domain"]);
        xmpp* xmppAccount = [self getEnabledAccountForID:[account objectForKey:kAccountID]];
        if(xmppAccount != nil)
            [xmppAccount disconnect:YES];
    }
    createTimer(2.0, (^{
        [self connectIfNecessary];
    }));
}

-(void) disconnectAll
{
    DDLogVerbose(@"manager disconnecAll");
    dispatch_queue_t queue = dispatch_queue_create("im.monal.disconnect", DISPATCH_QUEUE_CONCURRENT);
    for(xmpp* xmppAccount in [self connectedXMPP])
    {
        //disconnect to prevent endless loops trying to connect
        dispatch_async(queue, ^{
            //isaCloud: a frozen account already has its receive queue suspended and disconnecting there used to trip an assert
            if([xmppAccount isFrozen])
            {
                DDLogWarn(@"manager: account %@ is frozen, skipping disconnect", xmppAccount.accountID);
                return;
            }
            DDLogVerbose(@"manager disconnecting: %@", xmppAccount.accountID);
            [xmppAccount disconnect];
            DDLogVerbose(@"manager disconnected: %@", xmppAccount.accountID);
        });
    }
    dispatch_barrier_sync(queue, ^{
        DDLogVerbose(@"manager disconnecAll done (inside barrier)");
    });
    DDLogVerbose(@"manager disconnecAll done");
}

-(void) resetAllAccountStates
{
    //make sure now account transitions from enabled to disabled while resetting everything
    //(accounts transitioned, will still be present in connectedXMPP and thus resetted by [xmppAccount resetAccountState], too)
    @synchronized(_connectedXMPP) {
        //reset disabled accounts
        NSMutableDictionary* newState = [xmpp invalidateState:nil];
        for(NSDictionary* account in [[DataLayer sharedInstance] accountList])
            if(![account[kEnabled] boolValue])
                [[DataLayer sharedInstance] persistState:newState forAccount:account[kAccountID]];

        //reset enabled accounts
        for(xmpp* xmppAccount in [self connectedXMPP])
            [xmppAccount resetAccountState];
    }
}

-(void) connectIfNecessary
{
    DDLogVerbose(@"manager connectIfNecessary");
    [HelperTools isaCloudSetShuttingDown:NO];       //isaCloud: C32, the app connects again: timeout transactions may run
    NSArray* enabledAccountList = [[DataLayer sharedInstance] enabledAccountList];
    for(NSDictionary* account in enabledAccountList)
        [self connectAccountWithDictionary:account];
    DDLogVerbose(@"manager connectIfNecessary done");
}

-(void) updatePassword:(NSString*) password forAccount:(NSNumber*) accountID
{
    @synchronized(kSAMKeychainErrorDomain) {
        [SAMKeychain setAccessibilityType:kSecAttrAccessibleAfterFirstUnlock];
        [SAMKeychain setPassword:password forService:kMonalKeychainName account:accountID.stringValue];
    }
    xmpp* xmpp = [self getEnabledAccountForID:accountID];
    [xmpp.connectionProperties.identity updatPassword:password];
}

-(BOOL) isValidPassword:(NSString*) password forAccount:(NSNumber*) accountID
{
    return [password isEqualToString:[SAMKeychain passwordForService:kMonalKeychainName account:accountID.stringValue]];
}

// This used to be used for Quicksy, but is no longer. It may be used in One-Click registration in the future.
-(NSString*) getPasswordForAccount:(NSNumber*) accountID
{
    return [SAMKeychain passwordForService:kMonalKeychainName account:accountID.stringValue];
}

#pragma mark -  XMPP commands
-(MLMessage*) sendMessageAndAddToHistory:(NSString*) message havingType:(NSString*) messageType toContact:(MLContact*) contact isEncrypted:(BOOL) encrypted uploadInfo:(NSDictionary* _Nullable) uploadInfo
{
    return [self sendMessageAndAddToHistory:message havingType:messageType toContact:contact isEncrypted:encrypted uploadInfo:uploadInfo quotedMessageId:nil];
}

//isaCloud: see the header. The quoted id is stored before the message is sent, like the sticker flag, so that the stanza carries it
-(MLMessage*) sendMessageAndAddToHistory:(NSString*) message havingType:(NSString*) messageType toContact:(MLContact*) contact isEncrypted:(BOOL) encrypted uploadInfo:(NSDictionary* _Nullable) uploadInfo quotedMessageId:(NSString* _Nullable) quotedMessageId
{
    return [self sendMessageAndAddToHistory:message havingType:messageType toContact:contact isEncrypted:encrypted uploadInfo:uploadInfo quotedMessageId:quotedMessageId pollJSON:nil closedJSON:nil];
}

//isaCloud: the same, with the JSON of a poll or of its closing (see Polls.swift). Both are stored before the message is sent, like the quoted id
-(MLMessage*) sendMessageAndAddToHistory:(NSString*) message havingType:(NSString*) messageType toContact:(MLContact*) contact isEncrypted:(BOOL) encrypted uploadInfo:(NSDictionary* _Nullable) uploadInfo quotedMessageId:(NSString* _Nullable) quotedMessageId pollJSON:(NSString* _Nullable) pollJSON closedJSON:(NSString* _Nullable) closedJSON
{
    NSString* msgid = [[NSUUID UUID] UUIDString];
    xmpp* account = contact.account;

    MLAssert(message != nil, @"Message should not be nil");
    MLAssert(account != nil, @"Account should not be nil");
    MLAssert(contact != nil, @"Contact should not be nil");
    MLAssert(uploadInfo == nil || messageType == kMessageTypeFiletransfer, @"You must use message type = filetransfer if you supply an uploadInfo!");
    
    NSString* occupantId = [[DataLayer sharedInstance] getOwnOccupantIdForMuc:contact.contactJid onAccountID:contact.accountID];
    //just generate a random occupantId if the server doesn't support occupant ids
    //this makes our MLChannelContact happy and should not have any negative side effects
    //(LMC and retraction were already blocked if no occupantId was given and will now just never match our made up occupantId)
    //reactions are always blocked if the occupantId room feature isn't present
    if(occupantId == nil)
        occupantId = [[NSUUID UUID] UUIDString];
    
    // Save message to history
    NSNumber* messageDBId = [[DataLayer sharedInstance]
        addMessageHistoryTo:contact.contactJid
                   forAccount:contact.accountID
                  withMessage:message
                 actuallyFrom:(contact.isMuc ? contact.accountNickInGroup : account.connectionProperties.identity.jid)
               withOccupantId:(contact.isMuc ? occupantId : nil)
                        andId:msgid
                    encrypted:encrypted
                  messageType:messageType
                     mimeType:uploadInfo[@"mimeType"]
                         size:uploadInfo[@"size"]
    ];
    // Send message
    if(messageDBId != nil)
    {
        DDLogVerbose(@"Message added to history with id %ld", (long)[messageDBId intValue]);

        //isaCloud: a sticker is a file message with the XEP-0449 marker (see sendMessage:... below and isSticker)
        if([uploadInfo[@"isSticker"] boolValue])
            [[DataLayer sharedInstance] setStickerForHistoryId:messageDBId];

        //isaCloud: the reply quotes a message of any type: its id is sent with the message (see xmpp sendMessage:)
        if(quotedMessageId != nil)
            [[DataLayer sharedInstance] setQuotedMessageIdForHistoryId:messageDBId quotedId:quotedMessageId];

        //isaCloud: the poll of this message, or the closing of a poll (see xmpp sendMessage:...)
        if(pollJSON != nil)
            [[DataLayer sharedInstance] setPollJSON:pollJSON forHistoryId:messageDBId];
        if(closedJSON != nil)
            [[DataLayer sharedInstance] setPollClosedJSON:closedJSON forHistoryId:messageDBId];

        // MLMessage object that will be returned by the method
        MLMessage* newMLMessage = [MLMessage createMessageFromHistoryID:messageDBId];
        if (!newMLMessage)
        {
            DDLogError(@"Could not find message for history ID %@!", messageDBId);
            return nil;
        }

        DDLogInfo(@"Sending message...");
        [self sendMessage:message toContact:contact isEncrypted:encrypted isUpload:(uploadInfo != nil) messageId:msgid withCompletionHandler:nil];
        DDLogVerbose(@"Notifying active chats of change for contact %@", contact);
        [[MLNotificationQueue currentQueue] postNotificationName:kMLMessageSentToContact object:self userInfo:@{@"contact":contact}];
        
        //create and donate interaction to allow for share suggestions
        [[MLNotificationManager sharedInstance] donateInteractionForOutgoingDBId:messageDBId];

        return newMLMessage;
    }
    else
    {
        DDLogError(@"Could not add message to history!");
        return nil;
    }
}

//isaCloud: see the header. The body is the fallback text of the poll, the poll JSON is stored with the message before it is sent
-(MLMessage* _Nullable) sendPollAndAddToHistory:(NSString*) pollJSON toContact:(MLContact*) contact isEncrypted:(BOOL) encrypted
{
    NSString* fallbackBody = [ISACloudPolls fallbackBodyForPollJSON:pollJSON];
    if(fallbackBody == nil)
    {
        DDLogError(@"Not sending the poll: its JSON is not valid");
        return nil;
    }
    return [self sendMessageAndAddToHistory:fallbackBody havingType:kMessageTypeText toContact:contact isEncrypted:encrypted uploadInfo:nil quotedMessageId:nil pollJSON:pollJSON closedJSON:nil];
}

//isaCloud: see the header. The closing is built from the reactions the poll has now (voters: {reactions, nick?}). The poll is marked as closed
//(closed JSON and closed-at) in our database BEFORE the closing is sent, so the chat shows it as closed and it takes no more votes at once.
//If the closing cannot be sent, the mark is undone
-(MLMessage* _Nullable) closePollAndAddToHistory:(MLMessage*) pollMessage voters:(NSArray<NSDictionary*>*) voters isEncrypted:(BOOL) encrypted
{
    MLAssert(pollMessage.messageDBId != nil, @"A poll to close must be in the database", (@{@"pollMessage": pollMessage}));
    NSString* closedJSON = pollMessage.poll != nil && pollMessage.messageId != nil ? [ISACloudPolls closedJSONForPollJSON:pollMessage.poll messageId:pollMessage.messageId voters:voters] : nil;
    NSString* fallbackBody = closedJSON != nil ? [ISACloudPolls fallbackBodyForClosedJSON:closedJSON] : nil;
    if(fallbackBody == nil)
    {
        DDLogError(@"Not closing the poll: %@ is not a valid poll", pollMessage.messageId);
        return nil;
    }
    //isaCloud: the poll is closed in our database and in memory first, so it takes no more votes while the closing goes out
    NSDate* closedAt = [NSDate date];
    NSNumber* closedAtMillis = @((long long)([closedAt timeIntervalSince1970] * 1000));
    [[DataLayer sharedInstance] setPollClosedJSON:closedJSON closedAt:closedAtMillis forPollMessageId:pollMessage.messageId inChat:pollMessage.buddyName forAccount:pollMessage.accountID];
    pollMessage.pollClosed = closedJSON;
    pollMessage.pollClosedAt = closedAt;

    MLMessage* closing = [self sendMessageAndAddToHistory:fallbackBody havingType:kMessageTypeText toContact:pollMessage.chatContact isEncrypted:encrypted uploadInfo:nil quotedMessageId:nil pollJSON:nil closedJSON:closedJSON];
    if(closing == nil)
    {
        //isaCloud: the closing was not sent, so the poll is open again
        DDLogError(@"Closing of poll %@ could not be sent, reopening it", pollMessage.messageId);
        [[DataLayer sharedInstance] setPollClosedJSON:nil closedAt:nil forPollMessageId:pollMessage.messageId inChat:pollMessage.buddyName forAccount:pollMessage.accountID];
        pollMessage.pollClosed = nil;
        pollMessage.pollClosedAt = nil;
    }
    //isaCloud: the chat draws the poll again, closed or open (ChatView, kMonalUpdatedMessageNotice with pollUpdate)
    [[MLNotificationQueue currentQueue] postNotificationName:kMonalUpdatedMessageNotice object:pollMessage.chatContact.account userInfo:@{
        @"message": pollMessage,
        @"showAlert": @NO,
        @"contact": pollMessage.chatContact,
        @"LMCReplaced": @NO,
        @"reactionsUpdate": @NO,
        @"pollUpdate": @YES,
    }];
    return closing;
}

-(void) sendMessage:(NSString*) message toContact:(MLContact*) contact isEncrypted:(BOOL) encrypted isUpload:(BOOL) isUpload messageId:(NSString*) messageId withCompletionHandler:(void (^ _Nullable)(BOOL success, NSString* messageId)) completion
{
    BOOL success = NO;
    xmpp* account = contact.account;
    if(account)
    {
        success = YES;
        [account sendMessage:message toContact:contact isEncrypted:encrypted isUpload:isUpload andMessageId:messageId];
    }
    if(completion)
        completion(success, messageId);
}

-(void) sendChatState:(BOOL) isTyping toContact:(MLContact*) contact
{
    xmpp* account = contact.account;
    if(account)
        [account sendChatState:isTyping toContact:contact];
}

#pragma mark - login/register

-(NSNumber*) login:(NSString*) jid password:(NSString*) password
{
    NSArray* elements = [jid componentsSeparatedByString:@"@"];
    MLAssert([elements count] > 1, @"Got invalid jid", (@{@"jid": nilWrapper(jid), @"elements": elements}));
    NSString* domain = ((NSString*)[elements objectAtIndex:1]).lowercaseString;

    //THE FOLLOWING ARE OUTDATED THOUGHTS, WE CURRENTLY WANT TO ALLOW PLAIN AND ONLY BLOCK PLAIN FOR KNOWN PLAIN-OFF SERVERS
    //we don't want to set kPlainActivated (not even according to our preload list) and default to plain_activated=false,
    //because the error message will warn the user and direct them to the advanced account creation menu to activate PLAIN
    //if they still want to connect to this server
    //only exception: yax.im --> we don't want to suggest a server during account creation that has a scary warning
    //when logging in using another device afterwards
    //TODO: to be removed once yax.im and quicksy.im supports SASL2 and SSDP!!
    //TODO: use preload list and allow PLAIN for all others once enough domains are on this list
    //allow plain for all servers not on preload list, since prosody with SASL2 wasn't even released yet
    BOOL defaultPlainActivated = YES;
    BOOL plainActivated = ([domain isEqualToString:@"yax.im"] || [domain isEqualToString:@"quicksy.im"] || [domain isEqualToString:@"conversations.im"]) ? NO : defaultPlainActivated;

    return [self login:jid password:password hardcodedServer:nil hardcodedPort:nil forceDirectTLS:NO allowPlainAuth:plainActivated];
}

-(NSNumber*) addAccountForJid:(NSString*) jid hardcodedServer:(NSString*) hardcodedServer hardcodedPort:(NSString*) hardcodedPort forceDirectTLS:(BOOL) directTLS allowPlainAuth:(BOOL) plainActivated
{
    //check if it is a JID
    NSArray* elements = [jid componentsSeparatedByString:@"@"];
    MLAssert([elements count] > 1, @"Got invalid jid", (@{@"jid": nilWrapper(jid), @"elements": elements}));

    NSString* domain;
    NSString* user;
    user = ((NSString*)[elements objectAtIndex:0]).lowercaseString;
    domain = ((NSString*)[elements objectAtIndex:1]).lowercaseString;

    if([[DataLayer sharedInstance] doesAccountExistUser:user andDomain:domain])
        return nil;

    NSMutableDictionary* dic  = [NSMutableDictionary new];
    [dic setObject:domain forKey:kDomain];
    [dic setObject:user forKey:kUsername];
    [dic setObject:[HelperTools encodeRandomResource]  forKey:kResource];
    [dic setObject:@YES forKey:kEnabled];
    if(hardcodedServer != nil)
        [dic setObject:hardcodedServer forKey:kServer];
    if(hardcodedPort != nil)
        [dic setObject:hardcodedPort forKey:kPort];
    [dic setObject:@(directTLS) forKey:kDirectTLS];
    [dic setObject:@(plainActivated) forKey:kPlainActivated];

    NSNumber* accountID = [[DataLayer sharedInstance] addAccountWithDictionary:dic];
    if(accountID == nil)
        return nil;
    return accountID;
}

-(NSNumber*) login:(NSString*) jid password:(NSString*) password hardcodedServer:(NSString*) hardcodedServer hardcodedPort:(NSString*) hardcodedPort forceDirectTLS:(BOOL) directTLS allowPlainAuth:(BOOL) plainActivated
{
    NSNumber* accountID = [self addAccountForJid:jid hardcodedServer:hardcodedServer hardcodedPort:hardcodedPort forceDirectTLS:directTLS allowPlainAuth:plainActivated];
    if(accountID == nil)
        return nil;
    [self addNewAccountToKeychainAndConnectWithPassword:password andAccountID:accountID];
    return accountID;
}

-(void) addNewAccountToKeychainAndConnectWithPassword:(NSString*) password andAccountID:(NSNumber*) accountID
{
    if(accountID != nil && password != nil)
    {
        @synchronized(kSAMKeychainErrorDomain) {
            [SAMKeychain setAccessibilityType:kSecAttrAccessibleAfterFirstUnlock];
            [SAMKeychain setPassword:password forService:kMonalKeychainName account:accountID.stringValue];
        }
        [self connectAccount:accountID];
        //isaCloud: the new account has to show up on the avatar button of the chats right away, not only when its avatar arrives
        [[MLNotificationQueue currentQueue] postNotificationName:kMonalRefresh object:nil userInfo:nil];
    }
}

-(void) removeAccountForAccountID:(NSNumber*) accountID
{
    [self disconnectAccount:accountID withExplicitLogout:YES];
    [[DataLayer sharedInstance] removeAccount:accountID];
    //isaCloud: a removed account is not hidden in the chat list anymore (its saved state goes away too)
    [HelperTools setChatListAccount:accountID hidden:NO];
    [SAMKeychain deletePasswordForService:kMonalKeychainName account:accountID.stringValue];
    [HelperTools removeAllShareInteractionsForAccountID:accountID];
    //isaCloud fediverse: the local list of the fediverse of this account goes away with it (after the removal)
    [[MLNotificationQueue currentQueue] postNotificationName:kMonalIsaCloudAccountRemoved object:nil userInfo:@{@"accountID": accountID}];
    // trigger UI removal
    [[MLNotificationQueue currentQueue] postNotificationName:kMonalRefresh object:nil userInfo:nil];
}

#pragma mark - getting details

-(NSString*) getAccountNameForConnectedRow:(NSUInteger) row
{
    xmpp* account;
    @synchronized(_connectedXMPP) {
        if(row<[_connectedXMPP count] && row>=0)
            account = [_connectedXMPP objectAtIndex:row];
    }
    if(account)
        return account.connectionProperties.identity.jid;
    return @"";
}

$$class_handler(retryPasswordChangeInvalidation, $$ID(xmpp*, account), $$ID(NSString*, uuid), $$PROMISE(promise))
    NSString* jid = account.connectionProperties.identity.jid;
    DDLogError(@"Could not change the password of '%@': logout was forced", jid);
    [SAMKeychain deletePasswordForService:kMonalTmpKeychainName account:uuid];
    NSString* errorMessage = [NSString stringWithFormat:NSLocalizedString(@"Could not change the password of '%@', the account was forced to log out.", @""), jid];
    [promise reject:[HelperTools getNSErrorFrom:nil withDescription:errorMessage]];
$$

$$class_handler(retryPasswordChange, $$ID(xmpp*, account), $$ID(NSString*, uuid), $$PROMISE(promise))
    NSString* newPass = [SAMKeychain passwordForService:kMonalTmpKeychainName account:uuid];
    XMPPIQ* iqNode = [[XMPPIQ alloc] initWithType:kiqSetType];
    [iqNode setiqTo:account.connectionProperties.identity.domain];
    [iqNode changePasswordForUser:account.connectionProperties.identity.user newPassword:newPass];
    [account sendIq:iqNode withHandler:$newHandlerWithInvalidation(MLIQProcessor, handlePasswordChange, handlePasswordChangeInvalidation, $ID(uuid), $PROMISE(promise))];
$$

#pragma mark - contact

//this handler will simply retry the removeContact: call
$$class_handler(handleRemoveContact, $$ID(MLContact*, contact))
    [[MLXMPPManager sharedInstance] removeContact:contact];
$$

//isaCloud: this handler will simply retry the rejectContactRequest: call
$$class_handler(handleRejectContactRequest, $$ID(MLContact*, contact))
    [[MLXMPPManager sharedInstance] rejectContactRequest:contact];
$$

//isaCloud: declines a contact request. If we already added or asked this contact, only their request of us is refused (they stay in the roster).
//Otherwise the contact is removed completely, like before.
-(void) rejectContactRequest:(MLContact*) contact
{
    xmpp* account = contact.account;
    if(account)
    {
        //queue reject for execution once bound (e.g. on catchup done)
        if(account.accountState < kStateInitStarted)
        {
            [account addReconnectionHandler:$newHandler(self, handleRejectContactRequest, $ID(contact))];
            return;
        }

        //we never added or asked this contact: there is nothing of ours to keep, so remove it completely
        if(!contact.isSubscribedTo && ![contact.ask isEqualToString:kAskSubscribe])
        {
            [self removeContact:contact];
            return;
        }

        //we added or asked this contact: refuse only their request, the contact stays in our roster
        [account rejectSubscriptionOf:contact];

        //notify the UI
        [[MLNotificationQueue currentQueue] postNotificationName:kMonalContactRefresh object:account userInfo:@{
            @"contact": contact
        }];
    }
}

-(void) removeContact:(MLContact*) contact
{
    xmpp* account = contact.account;
    if(account)
    {
        //queue remove contact for execution once bound (e.g. on catchup done)
        if(account.accountState < kStateInitStarted)
        {
            [account addReconnectionHandler:$newHandler(self, handleRemoveContact, $ID(contact))];
            return;
        }
        
        if(contact.isMuc)
            [account leaveMuc:contact.contactJid];
        else
            [account removeFromRoster:contact];
        
        //remove from DB
        [[DataLayer sharedInstance] removeBuddy:contact.contactJid forAccount:contact.accountID];
        [contact removeShareInteractions];
        
        //notify the UI
        [[MLNotificationQueue currentQueue] postNotificationName:kMonalContactRemoved object:account userInfo:@{
            @"contact": [MLContact createContactFromJid:contact.contactJid andAccountID:contact.accountID]
        }];
    }
}

//isaCloud: this handler will simply retry the leaveMucKeepingInList: call
$$class_handler(handleLeaveMucKeepingInList, $$ID(MLContact*, contact))
    [[MLXMPPManager sharedInstance] leaveMucKeepingInList:contact];
$$

//isaCloud: leaves a group or channel but keeps its buddylist entry and bookmark (autojoin=false), unlike removeContact:
-(void) leaveMucKeepingInList:(MLContact*) contact
{
    xmpp* account = contact.account;
    if(account && contact.isMuc)
    {
        //queue leave for execution once bound (e.g. on catchup done)
        if(account.accountState < kStateInitStarted)
        {
            [account addReconnectionHandler:$newHandler(self, handleLeaveMucKeepingInList, $ID(contact))];
            return;
        }
        
        //the buddylist entry is kept: leaveKeepingBookmark: notifies the UI
        [account leaveMucKeepingBookmark:contact.contactJid];
        [contact removeShareInteractions];
    }
}

-(void) addContact:(MLContact*) contact
{
    [self addContact:contact withPreauthToken:nil];
}

//this handler will simply retry the addContact:withPreauthToken: call
$$class_handler(handleAddContact, $$ID(MLContact*, contact), $_ID(NSString*, preauthToken))
    [[MLXMPPManager sharedInstance] addContact:contact withPreauthToken:preauthToken];
$$
-(void) addContact:(MLContact*) contact withPreauthToken:(NSString* _Nullable) preauthToken
{
    xmpp* account = contact.account;
    if(account)
    {
        //queue add contact for execution once bound (e.g. on catchup done)
        if(account.accountState < kStateInitStarted)
        {
            [account addReconnectionHandler:$newHandler(self, handleAddContact, $ID(contact), $ID(preauthToken))];
            return;
        }
        
        if(contact.isMuc)
            [account joinMuc:contact.contactJid];
        else
        {
            [account addToRoster:contact withPreauthToken:preauthToken];
            
#ifndef DISABLE_OMEMO
            // Request omemo devicelist
            [account.omemo subscribeAndFetchDevicelistIfNoSessionExistsForJid:contact.contactJid];
#endif// DISABLE_OMEMO
        }
        
        //notify the UI
        [[MLNotificationQueue currentQueue] postNotificationName:kMonalContactRefresh object:self userInfo:@{
            @"contact": [MLContact createContactFromJid:contact.contactJid andAccountID:contact.accountID]
        }];
    }
}

-(void) getEntitySoftWareVersionForContact:(MLContact*) contact andResource:(NSString*) resource
{
    xmpp* account = contact.account;
    
    NSString* xmppId = @"";
    if ((resource == nil) || ([resource length] == 0)) {
        xmppId = [NSString stringWithFormat:@"%@",contact.contactJid];
    } else {
        xmppId = [NSString stringWithFormat:@"%@/%@",contact.contactJid, resource];
    }
    
    [account getEntitySoftWareVersion:xmppId];
}

-(void) block:(BOOL) isBlocked contact:(MLContact*) contact
{
    DDLogVerbose(@"Blocking %@: %@", contact, bool2str(isBlocked));
    xmpp* account = contact.account;
    [account setBlocked:isBlocked forJid:contact.contactJid];
}

-(void) block:(BOOL) isBlocked fullJid:(NSString*) fullJid onAccount:(NSNumber*) accountID
{
    DDLogVerbose(@"Blocking %@ on account %@: %@", fullJid, accountID, bool2str(isBlocked));
    xmpp* account = [self getEnabledAccountForID:accountID];
    [account setBlocked:isBlocked forJid:fullJid];
}

#pragma mark message signals

-(void) handleSentMessage:(NSNotification*) notification
{
    XMPPMessage* msg = notification.userInfo[@"message"];
    DDLogInfo(@"message %@, %@ sent, setting status accordingly", msg.id, msg.toUser);
    [[DataLayer sharedInstance] setMessageId:msg.id andJid:msg.toUser sent:YES];
}

#pragma mark - APNS

-(void) setPushToken:(NSString* _Nullable) token
{
    if(token && ![token isEqualToString:_pushToken])
    {
        _pushToken = token;
        [[HelperTools defaultsDB] setObject:_pushToken forKey:@"pushToken"];
        //this will be used by XMPPIQ setPushEnableWithNode and DataLayerMigrations
        //save it when the token changes, to keep token and type in sync
        [[HelperTools defaultsDB] setBool:[HelperTools isSandboxAPNS] forKey:@"isSandboxAPNS"];
    }
    else    //use saved one if we are in NSE appex --> we can't get a new token and the old token might still be valid
        _pushToken = [[HelperTools defaultsDB] objectForKey:@"pushToken"];

    //check node and secret values
    if(
        _pushToken &&
        _pushToken.length
    )
    {
        DDLogInfo(@"push token valid, current push settings: token=%@, isSandboxAPNS=%@", _pushToken, [[HelperTools defaultsDB] boolForKey:@"isSandboxAPNS"] ? @"YES" : @"NO");
        self.hasAPNSToken = YES;
    }
    else
    {
        self.hasAPNSToken = NO;
        DDLogWarn(@"push token invalid, current push settings: token=%@, isSandboxAPNS=%@", _pushToken, [[HelperTools defaultsDB] boolForKey:@"isSandboxAPNS"] ? @"YES" : @"NO");
    }

    //only try to enable push if we have a node and secret value
    if(self.hasAPNSToken)
        for(xmpp* xmppAccount in [self connectedXMPP])
            [xmppAccount enablePush];
}

-(void) removeToken
{
    DDLogWarn(@"APNS removing push token");

    [[HelperTools defaultsDB] removeObjectForKey:@"pushToken"];
    self.hasAPNSToken = NO;
    for(xmpp* xmppAccount in [self connectedXMPP])
        [xmppAccount disablePush];
}

@end
