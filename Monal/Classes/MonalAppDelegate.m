
//
//  SworIMAppDelegate.m
//  SworIM
//
//  Created by Anurodh Pokharel on 11/16/08.
//  Copyright __MyCompanyName__ 2008. All rights reserved.
//

//#define START_CLEAN

#import <BackgroundTasks/BackgroundTasks.h>
#import "MonalAppDelegate.h"
#import "MetricsCollector.h"
#import <monalxmpp/MLConstants.h>
#import <monalxmpp/HelperTools.h>
#import "MLNotificationManager.h"
#import <monalxmpp/DataLayer.h>
#import <monalxmpp/MLImageManager.h>
#import "ActiveChatsViewController.h"
#import <monalxmpp/IPC.h>
#import <monalxmpp/MLProcessLock.h>
#import <monalxmpp/MLSQLite.h>
#import <monalxmpp/MLFileTransfer.h>
#import <monalxmpp/xmpp.h>
#import <monalxmpp/MLNotificationQueue.h>
#import "MLSettingsAboutViewController.h"
#import <monalxmpp/MLMucProcessor.h>
#import "MBProgressHUD.h"
#import <monalxmpp/MLVoIPProcessor.h>
#import <monalxmpp/MLUDPLogger.h>
#import "MLCrashReporter.h"
#import <Monal-Swift.h>

@import NotificationBannerSwift;
@import UserNotifications;

#import <monalxmpp/MLXMPPManager.h>

#import <AVKit/AVKit.h>

#import "MLBasePaser.h"
#import <monalxmpp/MLXMLNode.h>
#import <monalxmpp/XMPPStanza.h>
#import <monalxmpp/XMPPDataForm.h>
#import "XMPPIQ.h"
#import <monalxmpp/XMPPPresence.h>
#import "XMPPMessage.h"
#import "chatViewController.h"
#import <monalxmpp/monalxmpp-Swift.h>

@import Intents;

//isaCloud: the chats toolbar spinner means only "the app cannot connect": it shows when the app is in the foreground and some active account
//stayed for ISACLOUD_SYNC_INDICATOR_DELAY seconds without kStateBound (catchup, stanza processing and file transfers have their own indicators).
//Decision of 04/11/2026, see docs/decisoes.md ("Spinner só quando não conecta").
//HOW TO REVERT: set to 0 (the original Monal behaviour comes back: spinner while accounts are not idle or a file transfer runs)
//(ActiveChatsViewController.m uses the same switch for the accessibility label)
#define ISACLOUD_SYNC_INDICATOR_ONLY_WHEN_CONNECTING 1
#define ISACLOUD_SYNC_INDICATOR_DELAY                5.0
//isaCloud: the pulsing dot after the "Chats" title means "updating": some active account is connecting or catching up (the light channels too).
//It shows only if that lasts ISACLOUD_CATCHUP_DOT_DELAY seconds and then stays at least ISACLOUD_CATCHUP_DOT_MIN_SHOWN seconds (no flicker);
//the "cannot connect" spinner replaces it. See docs/decisoes.md ("Bolinha de atualização").
#define ISACLOUD_CATCHUP_DOT_DELAY                   0.5
#define ISACLOUD_CATCHUP_DOT_MIN_SHOWN               0.8

//the normal graceful timeout when putting the app into the background
#define GRACEFUL_TIMEOUT                    20.0
//reducing the BGPROCESS_ and BGREFRESH_GRACEFUL_TIMEOUT to 5 seconds probably gives us more background shots than consuming 60 seconds per shot
//afaik apple uses a total time budget and this will split it into more shots
#define BGREFRESH_GRACEFUL_TIMEOUT           5.0
#define BGPROCESS_GRACEFUL_TIMEOUT           5.0
//wakeup timeout gets triggered by notification interactions
//isaCloud: C36, 20 s -> 15 s. For a push wakeup iOS warned at ~26 s, took the run time away at ~31 s and suspended the app
//~4 s later (runningboardd, 21/11/2026). With 20 s the disconnect, the freeze and the release of the process lock had ~11 s,
//and a disconnect behind a big backlog did not make it (0xdead10cc on locks/MainApp). 15 s keeps most of the catchup time.
#define WAKEUP_TIMEOUT                      15.0

//reduced timeouts
#define REDUCED_GRACEFUL_TIMEOUT             5.0
#define REDUCED_BGREFRESH_GRACEFUL_TIMEOUT   5.0
#define REDUCED_BGPROCESS_GRACEFUL_TIMEOUT   5.0
#define REDUCED_WAKEUP_TIMEOUT               5.0

//isaCloud: C43, a wakeup that took longer than (wakeup timeout - MIN(this, wakeup timeout / 2)) before connecting doesn't connect anymore
#define ISACLOUD_WAKEUP_MIN_CONNECT_TIME     5.0

typedef void (^pushCompletion)(UIBackgroundFetchResult result);
typedef NS_ENUM(NSUInteger, MLGracefulTimeoutType) {
    MLGracefulTimeoutTypeNormal,
    MLGracefulTimeoutTypeBGRefresh,
    MLGracefulTimeoutTypeBGProcess,
    MLGracefulTimeoutTypeWakeup,
};

@interface MonalAppDelegate()
{
    NSMutableDictionary* _wakeupCompletions;
    UIBackgroundTaskIdentifier _bgTask;
    monal_void_block_t _backgroundTimer;
    BOOL _shutdownPending;
    BOOL _wasFrozen;
    NotificationBannerQueue* _bannerQueue;
    NSTimer* _isaCloudSpinnerTimer;     //isaCloud: pending 5 s timer before showing the "not connecting" spinner (main thread only)
    BOOL _isaCloudSpinnerShown;         //isaCloud: last state set on the chats toolbar spinner by the isaCloud rule (main thread only)
    NSTimer* _isaCloudCatchupDotTimer;      //isaCloud: re-checks the "updating" dot while it is wanted or shown (main thread only)
    NSDate* _isaCloudCatchupDotWantedSince; //isaCloud: since when the accounts are connecting or catching up (nil: they are not)
    NSDate* _isaCloudCatchupDotShownAt;     //isaCloud: when the dot appeared (nil: hidden)
}

//these all need to be atomic to not fall into an "asm load -> arc free -> use-after-free pointer usage" race condition
@property (atomic, strong) BGTask* bgProcessing;
@property (atomic, strong) BGTask* bgRefreshing;
@property (atomic, strong) MLContact* contactToOpen;
@property (atomic, strong) monal_id_block_t completionToCall;
@property (atomic, strong) monal_void_block_t _Nullable backgroundURLSessionCompletionHandler;

@end

@implementation MonalAppDelegate

-(id) init
{
    //someone (suspect: AppKit) resets our exception handler between the call to [MonalAppDelegate initialize] and [MonalAppDelegate init]
    [HelperTools installExceptionHandler];
    
    self = [super init];
    _bgTask = UIBackgroundTaskInvalid;
    _wakeupCompletions = [NSMutableDictionary new];
    DDLogVerbose(@"Setting _shutdownPending to NO...");
    _shutdownPending = NO;
    _wasFrozen = NO;
    _showOneClickButton = YES;
    _bannerQueue = [[NotificationBannerQueue alloc] initWithMaxBannersOnScreenSimultaneously:1];
    
    //register BGTasks as early as possible to make sure a subsequent app termination
    //without proper "bootup" won't crash on unknown bgtask identifiers
    DDLogInfo(@"calling MonalAppDelegate configureBackgroundTasks");
    [self configureBackgroundTasks];
    
    MLAssert([HelperTools deviceUUIDAccessibleOrAllowedEmpty:YES] == YES, @"device UUID should always be accessible or empty when opening the app!");
    
    return self;
}

#pragma mark -  APNS notification

-(void) application:(UIApplication*) application didRegisterForRemoteNotificationsWithDeviceToken:(NSData*) deviceToken
{
    NSString* token = [HelperTools stringFromToken:deviceToken];
    DDLogInfo(@"APNS token string: %@", token);
    [[MLXMPPManager sharedInstance] setPushToken:token];
}

-(void) application:(UIApplication*) application didFailToRegisterForRemoteNotificationsWithError:(NSError*) error
{
    DDLogError(@"APNS push reg error %@", error);
    [[MLXMPPManager sharedInstance] removeToken];
    [MLXMPPManager sharedInstance].apnsError = error;
}

#pragma mark - notification actions

-(void) updateUnread
{
    DDLogInfo(@"Updating unread called");
    //make sure unread badge matches application badge
    NSNumber* unreadMsgCnt = [[DataLayer sharedInstance] countUnreadMessages];
    [HelperTools dispatchAsync:YES reentrantOnQueue:dispatch_get_main_queue() withBlock:^{
        NSInteger unread = 0;
        if(unreadMsgCnt != nil)
            unread = [unreadMsgCnt integerValue];
        DDLogInfo(@"Updating unread badge to: %ld", (long)unread);
        [[UNUserNotificationCenter currentNotificationCenter] setBadgeCount:unread withCompletionHandler:nil];
    }];
}

#pragma mark - app life cycle

-(BOOL) application:(UIApplication*) application willFinishLaunchingWithOptions:(NSDictionary*) launchOptions
{
    //resume logging and other core tasks
    [HelperTools signalResumption];
    
    DDLogInfo(@"App launching with options: %@", launchOptions);
    
    //init IPC and ProcessLock
    [IPC initializeForProcess:@"MainApp"];
    [MLProcessLock initializeForProcess:@"MainApp"];
    
    //lock process and disconnect an already running NotificationServiceExtension
    [MLProcessLock lock];
    [[IPC sharedInstance] sendMessage:@"Monal.disconnectAll" withData:nil to:@"NotificationServiceExtension"];
    
#ifdef START_CLEAN
    //clear old db files so opening the database will copy over the seed db we prepared for our test
    NSFileManager* fileManager = [NSFileManager defaultManager];
    NSString* writableDBPath = [[HelperTools getContainerURLForPathComponents:@[@"sworim.sqlite"]] path];
    for(NSString* suffix in @[@"", @"-wal", @"-shm", @"-journal"])
        [fileManager removeItemAtPath:[writableDBPath stringByAppendingString:suffix] error:nil];
#endif
    
    // Remove stale promises left in the DB that weren't consumed last time we ran the app
    //(this is what opens the database: an imported one can take seconds to migrate, so the cleanups below start only after it)
    [MLPromise removeStalePromises];
    
#ifndef START_CLEAN
    //do MLFiletransfer cleanup tasks (do this in a new thread to parallelize it with our ping to the appex and don't slow down app startup)
    //this will also migrate our old image cache to new MLFiletransfer cache
    //BUT: don't do this if we are sending the sharesheet outbox
    //isaCloud: both cleanups below query the database, so they have to start after removeStalePromises above: running them while
    //the migration recreates its tables made MLSQLite throw on a background thread and the app aborted (seen with an imported
    //database on an iPhone 11, where the migration takes long enough for the race to hit)
    if(launchOptions[UIApplicationLaunchOptionsURLKey] == nil || ![launchOptions[UIApplicationLaunchOptionsURLKey] isEqual:kMonalOpenURL])
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_BACKGROUND, 0), ^{
            //isaCloud: sharedInstance blocks until the migrations above are done, so this cleanup can not run
            //against a database that is being migrated (it did, and MLSQLite threw "database is locked" on a
            //background thread without a handler, aborting the app)
            [DataLayer sharedInstance];
            [MLFiletransfer doStartupCleanup];
        });
    
    //do image manager cleanup in a new thread to not slow down app startup
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_BACKGROUND, 0), ^{
        [DataLayer sharedInstance];     //isaCloud: see the comment above
        [[MLImageManager sharedInstance] cleanupHashes];
    });
#endif

    //only proceed with launching if the NotificationServiceExtension is *not* running
    if([MLProcessLock checkRemoteRunning:@"NotificationServiceExtension"])
    {
        DDLogInfo(@"NotificationServiceExtension is running, waiting for its termination");
        [MLProcessLock waitForRemoteTermination:@"NotificationServiceExtension" withLoopHandler:^{
            [[IPC sharedInstance] sendMessage:@"Monal.disconnectAll" withData:nil to:@"NotificationServiceExtension"];
        }];
    }
    
    return YES;
}

//isaCloud: C31, marks the outgoing messages that stayed unsent as failed. It used to run at the launch, together with connectIfNecessary,
//and crashed once there (SIGSEGV in the first 200 ms). Now it runs after the given delay on a background queue and, while the app is
//frozen (no database work then), it is scheduled again for the same delay.
-(void) isaCloudScheduleStaleMessagesCleanupAfter:(NSTimeInterval) delay
{
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_BACKGROUND, 0), ^{
        if([HelperTools isaCloudSuspendedFast])
        {
            [self isaCloudScheduleStaleMessagesCleanupAfter:15.0];
            return;
        }
        NSUInteger stale = [[DataLayer sharedInstance] markStaleOutgoingMessagesAsFailedBefore:[NSDate dateWithTimeIntervalSinceNow:-60]];
        if(stale > 0)
            DDLogWarn(@"isaCloud: marked %lu message(s) that stayed unsent as failed", (unsigned long)stale);
    });
}

-(BOOL) application:(UIApplication*) application didFinishLaunchingWithOptions:(NSDictionary*) launchOptions
{
    //isaCloud: sets the batch of "Novidades do isaCloud" (the news of the chats list) for this launch, once per launch
    [IsaCloudChangelog recordLaunch];

    //this will use the cached values in defaultsDB, if possible
    [[MLXMPPManager sharedInstance] setPushToken:nil];
    [MetricsCollector launchStage:@"xmpp_manager"];
    
    //isaCloud: device metrics for the resource evaluation (samples + MetricKit), exported from the Debug screen
    [MetricsCollector start];
    [MetricsCollector launchStage:@"metrics_start"];

    //isaCloud: takes over a transcription model that finished downloading while the app was closed (its session delivers it as soon as it exists)
    (void)[TranscriptionModelManager shared];
    
    //isaCloud: a message that was on its way when the app died keeps sent=0 and nobody would retry it (the sending indicator would
    //stay forever): mark it as failed so the chat offers the retry button. Anything younger than a minute may still be in flight.
    //isaCloud: C31, it runs 15 s after the launch (see isaCloudScheduleStaleMessagesCleanupAfter:), not together with connectIfNecessary
    [self isaCloudScheduleStaleMessagesCleanupAfter:15.0];

    //isaCloud fediverse: the friends of the fediverse start once, here (only the main app runs this, never the notification extension)
    [FediverseLauncher start];
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(handleScheduleBackgroundTaskNotification:) name:kScheduleBackgroundTask object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(nowIdle:) name:kMonalIdle object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(filetransfersNowIdle:) name:kMonalFiletransfersIdle object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(nowNotIdle:) name:kMonalNotIdle object:nil];
    if(ISACLOUD_SYNC_INDICATOR_ONLY_WHEN_CONNECTING)     //isaCloud: the spinner also follows connection state changes now
    {
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(handleSpinner) name:kMonalAccountStatusChanged object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(handleSpinner) name:kMonalConnectivityChange object:nil];
    }

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(showConnectionStatus:) name:kXMPPError object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(updateUnread) name:kMonalNewMessageNotice object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(updateUnread) name:kMonalUpdateUnread object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(prepareForFreeze:) name:kMonalWillBeFreezed object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(handleFiletransferEventsFinished) name:kMonalFiletransferEventsFinished object:nil];
    [MetricsCollector launchStage:@"observers"];
    
    UNUserNotificationCenter* center = [UNUserNotificationCenter currentNotificationCenter];
    center.delegate = self;
    
    //create notification categories with actions
    UNNotificationAction* replyAction = [UNTextInputNotificationAction
        actionWithIdentifier:@"REPLY_ACTION"
        title:NSLocalizedString(@"Reply", @"")
        options:UNNotificationActionOptionNone
        icon:[UNNotificationActionIcon iconWithSystemImageName:@"arrowshape.turn.up.left"] 
        textInputButtonTitle:NSLocalizedString(@"Send", @"")
        textInputPlaceholder:NSLocalizedString(@"Your answer", @"")
    ];
    UNNotificationAction* markAsReadAction = [UNNotificationAction
        actionWithIdentifier:@"MARK_AS_READ_ACTION"
        title:NSLocalizedString(@"Mark as read", @"")
        options:UNNotificationActionOptionNone
        icon:[UNNotificationActionIcon iconWithSystemImageName:@"checkmark.bubble"]
    ];
    UNNotificationAction* approveSubscriptionAction = [UNNotificationAction
        actionWithIdentifier:@"APPROVE_SUBSCRIPTION_ACTION"
        title:NSLocalizedString(@"Approve new contact", @"")
        options:UNNotificationActionOptionNone
        icon:[UNNotificationActionIcon iconWithSystemImageName:@"person.crop.circle.badge.checkmark"]
    ];
    UNNotificationAction* denySubscriptionAction = [UNNotificationAction
        actionWithIdentifier:@"DENY_SUBSCRIPTION_ACTION"
        title:NSLocalizedString(@"Deny new contact", @"")
        options:UNNotificationActionOptionNone
        icon:[UNNotificationActionIcon iconWithSystemImageName:@"person.crop.circle.badge.minus"]
    ];
    UNNotificationAction* blockSubscriptionAction = [UNNotificationAction
        actionWithIdentifier:@"BLOCK_SUBSCRIPTION_ACTION"
        title:NSLocalizedString(@"Block new contact", @"")
        options:UNNotificationActionOptionNone
        icon:[UNNotificationActionIcon iconWithSystemImageName:@"person.crop.circle.badge.xmark"]
    ];
    
    UNAuthorizationOptions authOptions = UNAuthorizationOptionBadge | UNAuthorizationOptionSound | UNAuthorizationOptionAlert | UNAuthorizationOptionProvidesAppNotificationSettings;
#if TARGET_OS_MACCATALYST
    authOptions |= UNAuthorizationOptionProvisional;
#endif
    UNNotificationCategory* messageCategory = [UNNotificationCategory
        categoryWithIdentifier:@"message"
        actions:@[replyAction, markAsReadAction]
        intentIdentifiers:@[]
        options:UNNotificationCategoryOptionNone
    ];
    UNNotificationCategory* reactionCategory = [UNNotificationCategory
        categoryWithIdentifier:@"reaction"
        actions:@[]
        intentIdentifiers:@[]
        options:UNNotificationCategoryOptionNone
    ];
    UNNotificationCategory* somethingRegardingAContactCategory = [UNNotificationCategory
        categoryWithIdentifier:@"somethingRegardingAContact"
        actions:@[]
        intentIdentifiers:@[]
        options:UNNotificationCategoryOptionNone
    ];
    UNNotificationCategory* subscriptionCategory = [UNNotificationCategory
        categoryWithIdentifier:@"subscription"
        actions:@[approveSubscriptionAction, denySubscriptionAction, blockSubscriptionAction]
        intentIdentifiers:@[]
        options:UNNotificationCategoryOptionCustomDismissAction
    ];
    
    [center getNotificationSettingsWithCompletionHandler:^(UNNotificationSettings* settings) {
        DDLogInfo(@"Current notification settings: %@", settings);
    }];

    //request auth to show notifications and register our notification categories created above
    [center requestAuthorizationWithOptions:authOptions completionHandler:^(BOOL granted, NSError* error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            DDLogInfo(@"Got local notification authorization response: granted=%@, error=%@", bool2str(granted), error);
            BOOL oldGranted = [[HelperTools defaultsDB] boolForKey:@"notificationsGranted"];
            [[HelperTools defaultsDB] setBool:granted forKey:@"notificationsGranted"];
            if(granted == YES)
            {
                if(!oldGranted)
                {
                    //this is only needed for better UI (settings --> noifications should reflect the proper state)
                    //both invalidations are needed because we don't know the timing of this notification granting handler
                    DDLogInfo(@"Invalidating all account states...");
                    [[DataLayer sharedInstance] invalidateAllAccountStates];        //invalidate states for account objects not yet created
                    [[MLXMPPManager sharedInstance] reconnectAll];                  //invalidate for account objects already created
                }
                
                //activate push
                DDLogInfo(@"Registering for APNS...");
                [[UIApplication sharedApplication] registerForRemoteNotifications];
                [self->_voipProcessor voipRegistration];
            }
            else
            {
                //delete apns push token --> push will not be registered on our xmpp server anymore
                DDLogWarn(@"Notifications disabled --> deleting APNS push token from user defaults!");
                NSString* oldToken = [[HelperTools defaultsDB] objectForKey:@"pushToken"];
                [[MLXMPPManager sharedInstance] removeToken];
                
                if((oldToken != nil && oldToken.length != 0) || oldGranted)
                {
                    //this is only needed for better UI (settings --> noifications should reflect the proper state)
                    //both invalidations are needed because we don't know the timing of this notification granting handler
                    DDLogInfo(@"Invalidating all account states...");
                    [[DataLayer sharedInstance] invalidateAllAccountStates];        //invalidate states for account objects not yet created
                    [[MLXMPPManager sharedInstance] reconnectAll];                  //invalidate for account objects already created
                }
            }
        });
    }];
    [center setNotificationCategories:[NSSet setWithObjects:messageCategory, reactionCategory, somethingRegardingAContactCategory, subscriptionCategory , nil]];
    [MetricsCollector launchStage:@"notifications"];

    UINavigationBarAppearance* appearance = [UINavigationBarAppearance new];
    [appearance configureWithTransparentBackground];
    appearance.backgroundColor = [UIColor systemBackgroundColor];
    
    [[UINavigationBar appearance] setScrollEdgeAppearance:appearance];
    [[UINavigationBar appearance] setStandardAppearance:appearance];
#if TARGET_OS_MACCATALYST
    self.window.windowScene.titlebar.titleVisibility = UITitlebarTitleVisibilityHidden;
#endif
    [[UINavigationBar appearance] setPrefersLargeTitles:YES];
    [MetricsCollector launchStage:@"appearance"];

    //handle message notifications by initializing the MLNotificationManager
    [MLNotificationManager sharedInstance];
    
    // Play audio even if phone is in silent mode
    [HelperTools configureDefaultAudioSession];
    self.audioState = MLAudioStateNormal;
    [MetricsCollector launchStage:@"audio_session"];
    
    DDLogInfo(@"App started: %@", [HelperTools appBuildVersionInfoFor:MLVersionTypeLog]);
    
    //init background/foreground status
    //this has to be done here to make sure we have the correct state when he app got started through notification quick actions
    //NOTE: the connectedXMPP array does not exist at this point --> calling this methods only updates the state without messing with the accounts themselves
    if([UIApplication sharedApplication].applicationState==UIApplicationStateBackground)
        [[MLXMPPManager sharedInstance] nowBackgrounded];
    else
        [[MLXMPPManager sharedInstance] nowForegrounded];
    
    @synchronized(self) {
        DDLogVerbose(@"Setting _shutdownPending to NO...");
        _shutdownPending = NO;
    }
    [self addBackgroundTask];
    [MetricsCollector launchStage:@"background_task"];
    
    //should any accounts connect?
    [self connectIfNecessaryWithOptions:launchOptions];
    [MetricsCollector launchStage:@"connect"];
    
    //handle IPC messages (this should be done *after* calling connectIfNecessary to make sure any disconnectAll messages are handled properly
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(incomingIPC:) name:kMonalIncomingIPC object:nil];
    
#if TARGET_OS_MACCATALYST
    //handle catalyst foregrounding/backgrounding of window
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(windowHandling:) name:@"NSWindowDidResignKeyNotification" object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(windowHandling:) name:@"NSWindowDidBecomeKeyNotification" object:nil];
#endif
    
    //initialize callkit (mus be done after connectIfNecessary to make sure the list of accounts is already populated when a voip push comes in)
    _voipProcessor = [MLVoIPProcessor new];

    /*
    NSDictionary* options = launchOptions[UIApplicationLaunchOptionsUserActivityDictionaryKey];
    if(options != nil && [@"INSendMessageIntent" isEqualToString:options[UIApplicationLaunchOptionsUserActivityTypeKey]])
    {
        NSUserActivity* userActivity = options[@"UIApplicationLaunchOptionsUserActivityKey"];
        DDLogError(@"intent: %@", userActivity.interaction);
    }
    */
    
    //isaCloud: ends the main-thread part of the launch (the rest is the first list render)
    [MetricsCollector launchMark:@"app_delegate"];
    return YES;
}

-(void) updateAppIconIfNeeded
{
//     if([UIApplication sharedApplication].supportsAlternateIcons)
//     {
//         NSString* iconName = nil;
//         if([UIApplication sharedApplication].alternateIconName == nil)
//             iconName = @"AlphaAppIcon-Christmas";
//         DDLogInfo(@"We support alternating app icon sets, switching from '%@' to '%@'...", [UIApplication sharedApplication].alternateIconName, iconName);
//         [[UIApplication sharedApplication] setAlternateIconName:iconName completionHandler:^(NSError* _Nullable error) {
//             if(error == nil)
//                 DDLogInfo(@"Successfully switched app icon to '%@'", iconName);
//             else
//                 DDLogError(@"Error switching app icon to '%@': %@", iconName, error);
//         }];
//     }
//     else
//         DDLogWarn(@"Can not switch app icon: not supported!");
}

-(BOOL) application:(UIApplication*) application continueUserActivity:(NSUserActivity*) userActivity restorationHandler:(void (^)(NSArray<id<UIUserActivityRestoring>>* restorableObjects)) restorationHandler
{
    DDLogDebug(@"Got continueUserActivity call...");
    if([userActivity.interaction.intent isKindOfClass:[INStartCallIntent class]])
    {
        DDLogInfo(@"INStartCallIntent interaction: %@", userActivity.interaction);
        INStartCallIntent* intent = (INStartCallIntent*)userActivity.interaction.intent;
        if(intent.contacts.firstObject != nil)
        {
            INPersonHandle* contactHandle = intent.contacts.firstObject.personHandle;
            DDLogInfo(@"INStartCallIntent with contact: %@", contactHandle.value);
            NSArray<MLContact*>* contacts = [[DataLayer sharedInstance] contactListWithJid:contactHandle.value];
            if([contacts count] == 0)
            {
                [self.activeChats showCallContactNotFoundAlert:contactHandle.value];
                return NO;
            }
            //don't display account picker or open call ui if we have an already active call with any of the possible contacts
            //the call ui will be brought into foreground by applicationWillEnterForeground: independently of this
            for(MLContact* contact in contacts)
                if([self.voipProcessor getActiveCallWithContact:contact] != nil)
                    return YES;
            MLCallType callType = MLCallTypeAudio;      //default is audio call
            if(intent.callCapability == INCallCapabilityVideoCall)
                callType = MLCallTypeVideo;
            if([contacts count] > 1)
                [self.activeChats presentAccountPickerForContacts:contacts andCallType:callType];
            else
                [self.activeChats callContact:contacts.firstObject withCallType:callType];
            return YES;
        }
    }
    else if([userActivity.interaction.intent isKindOfClass:[INSendMessageIntent class]])
    {
        DDLogError(@"Got INSendMessageIntent: %@", (INSendMessageIntent*)userActivity.interaction.intent);
    }
    return NO;
}

-(id) application:(UIApplication*) application handlerForIntent:(INIntent*) intent
{
    DDLogError(@"Got intent: %@", intent);
    return nil;
}

-(void) application:(UIApplication*) application handleEventsForBackgroundURLSession:(NSString*) identifier completionHandler:(monal_void_block_t) completionHandler
{
    //isaCloud: the download of the transcription models has a session of its own, with its own completion handler (see TranscriptionModelManager)
    if([kIsaCloudTranscriptionURLSessionIdentifier isEqualToString:identifier])
    {
        [[TranscriptionModelManager shared] handleEventsForBackgroundURLSessionWithIdentifier:identifier completionHandler:completionHandler];
        return;
    }
    MLAssert([kBackgroundURLSessionIdentifier isEqualToString:identifier], @"BackgroundURLSession identifier unknown!", @{@"identifier": identifier});

    //resume upload etc.
    [HelperTools createBackgroundURLSession];
    self.backgroundURLSessionCompletionHandler = completionHandler;
}

-(void) handleFiletransferEventsFinished
{
    //we don't want to call this while in the process of freezing our accounts
    if(_wasFrozen)
        return;
    
    dispatch_async(dispatch_get_main_queue(), ^{
        if(self.backgroundURLSessionCompletionHandler != nil)
        {
            self.backgroundURLSessionCompletionHandler();
            self.backgroundURLSessionCompletionHandler = nil;
        }
    });
}

#if TARGET_OS_MACCATALYST
-(void) windowHandling:(NSNotification*) notification
{
    if([notification.name isEqualToString:@"NSWindowDidResignKeyNotification"])
    {
        DDLogInfo(@"Window lost focus (key window)...");
        [self updateUnread];
        if(NSProcessInfo.processInfo.isLowPowerModeEnabled)
        {
            DDLogInfo(@"LowPowerMode is active: nowReallyBackgrounded to reduce power consumption");
            [self nowReallyBackgrounded];
        }
        else
            [[MLXMPPManager sharedInstance] noLongerInFocus];
    }
    else if([notification.name isEqualToString:@"NSWindowDidBecomeKeyNotification"])
    {
        //resume logging and other core tasks
        [HelperTools signalResumption];
        
        DDLogInfo(@"Window got focus (key window)...");
        [MLProcessLock lock];
        @synchronized(self) {
            DDLogVerbose(@"Setting _shutdownPending to NO...");
            _shutdownPending = NO;
        }
        
        //cancel already running background timer, we are now foregrounded again
        [self stopBackgroundTimer];
            
        [self addBackgroundTask];
        [[MLXMPPManager sharedInstance] nowForegrounded];
    }
}
#endif

-(void) incomingIPC:(NSNotification*) notification
{
    NSDictionary* message = notification.userInfo;
    //another process tells us to disconnect all accounts
    //this could happen if we are connecting (or even connected) in the background and the NotificationServiceExtension got started
    //BUT: only do this if we are in background (we should never receive this if we are foregrounded)
    MLAssert(![message[@"name"] isEqualToString:@"Monal.disconnectAll"], @"Got 'Monal.disconnectAll' while in mainapp. This should NEVER happen!", message);
    if([message[@"name"] isEqualToString:@"Monal.connectIfNecessary"])
    {
        DDLogInfo(@"Got connectIfNecessary IPC message");
        //(re)connect all accounts
        [self connectIfNecessaryWithOptions:nil];
    }
}

-(void) applicationDidBecomeActive:(UIApplication*) application
{
    [HelperTools isaCloudSpin:@"app became active"];
    [self updateAppIconIfNeeded];
    
    //isaCloud: remove push placeholders left in Notification Center (see HelperTools isaCloudPushPlaceholderContent)
    [HelperTools removeIsaCloudPushPlaceholdersAfter:0];
    
    if(ISACLOUD_SYNC_INDICATOR_ONLY_WHEN_CONNECTING)
        [self handleSpinner];        //isaCloud: handleSpinner also hides the spinner when there are no accounts
    else if([[MLXMPPManager sharedInstance] connectedXMPP].count > 0)   //isaCloud: was "if" before the ISACLOUD_SYNC_INDICATOR_ONLY_WHEN_CONNECTING branch
        [self handleSpinner];
    else
    {
        //hide spinner
        [self.activeChats setSyncIndicatorVisible:NO];
    }

    //report pending crashes
    [MLCrashReporter reportPendingCrashes];
}

-(void) setActiveChats:(UIViewController*) activeChats
{
    DDLogDebug(@"Active chats did load...");
    _activeChats = (ActiveChatsViewController*)activeChats;
    [_activeChats setCatchupDotVisible:_isaCloudCatchupDotShownAt != nil];     //isaCloud: the list may come after the dot was decided
    [self openChatOfContact:self.contactToOpen withCompletion:self.completionToCall];
}

#pragma mark - handling urls

/**
 xmpp:romeo@montague.net?message;subject=Test%20Message;body=Here%27s%20a%20test%20message
 xmpp:coven@chat.shakespeare.lit?join;password=cauldronburn
 
 xmpp:example.com?register;preauth=3c7efeafc1bb10d034
 xmpp:romeo@example.com?register;preauth=3c7efeafc1bb10d034
 xmpp:contact@example.com?roster;preauth=3c7efeafc1bb10d034
 xmpp:contact@example.com?roster;preauth=3c7efeafc1bb10d034;ibr=y
         
 @link https://xmpp.org/extensions/xep-0147.html
 @link https://docs.modernxmpp.org/client/invites/
 */
-(void) handleXMPPURL:(NSURL*) url
{
    //make sure we have the active chats ui loaded and accessible
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_BACKGROUND, 0), ^{
        while(self.activeChats == nil)
            usleep(100000);
        dispatch_async(dispatch_get_main_queue(), ^{
            //remove everything from our view queue (including currently displayed views)
            //and add intro screens back to the queue, if needed, followed by the view handling the xmpp uri action
            [self.activeChats resetViewQueue];
            [self.activeChats dismissCompleteViewChainWithAnimation:NO andCompletion:^{
                [self.activeChats segueToIntroScreensIfNeeded];
                
                BOOL registerNeeded = [MLXMPPManager sharedInstance].connectedXMPP.count == 0;
                NSURLComponents* components = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
                DDLogVerbose(@"URI path '%@'", components.path);
                DDLogVerbose(@"URI query '%@'", components.query);
                
                NSString* jid = components.path;
                NSDictionary* jidParts = [HelperTools splitJid:jid];
                BOOL isRegister = NO;
                BOOL isRoster = NO;
                BOOL isMucJoin = NO;
                BOOL isIbr = NO;
                BOOL isaCloudSupervised = NO;
                NSString* preauthToken = nil;
                NSMutableDictionary<NSNumber*, NSData*>* omemoFingerprints = [NSMutableDictionary new];
                //someone had the really superior (NOT!) idea to split uri query parts by ';' instead of the standard '&'
                //making all existing uri libs useless, see: https://xmpp.org/extensions/xep-0147.html
                //blame this author: Peter Saint-Andre
                NSArray* queryItems = [components.query componentsSeparatedByString:@";"];
                for(NSString* item in queryItems)
                {
                    NSArray* itemParts = [item componentsSeparatedByString:@"="];
                    NSString* name = itemParts[0];
                    NSString* value = @"";
                    //rejoin parts, only the first '=' is a real separator
                    if([itemParts count] > 1)
                        value = [[itemParts subarrayWithRange:NSMakeRange(1, itemParts.count - 1)] componentsJoinedByString:@"="];
                    DDLogVerbose(@"URI part '%@' = '%@'", name, value);
                    if([name isEqualToString:@"register"])
                        isRegister = YES;
                    if([name isEqualToString:@"roster"])
                        isRoster = YES;
                    if([name isEqualToString:@"join"])
                        isMucJoin = YES;
                    if([name isEqualToString:@"ibr"] && [value isEqualToString:@"y"])
                        isIbr = YES;
                    if([name isEqualToString:@"preauth"])
                        preauthToken = [value copy];
                    //isaCloud supervision: the invite link asks for a generated password that is never shown to the user
                    if([name isEqualToString:@"isacloud-supervised"] && [value isEqualToString:@"1"])
                        isaCloudSupervised = YES;
                    if([name hasPrefix:@"omemo-sid-"])
                    {
                        NSNumber* sid = [NSNumber numberWithUnsignedInteger:(NSUInteger)[[name substringFromIndex:10] longLongValue]];
                        NSData* fingerprint = [HelperTools signalIdentityWithHexKey:value];
                        omemoFingerprints[sid] = fingerprint;
                    }
                }
                
                if(!jidParts[@"host"])
                {
                    DDLogError(@"Ignoring xmpp: uri without host jid part!");
                    return;
                }
                
                if(isRegister || (isRoster && registerNeeded))
                {
                    //isaCloud supervision: rules A and B are checked before the register screen opens (nothing is sent to the server)
                    NSString* supervisionRefusal = [IsaCloudSupervision canAddAccountWithSupervised:isaCloudSupervised];
                    if(supervisionRefusal != nil)
                    {
                        DDLogWarn(@"isaCloud supervision: register link refused (supervised link: %d)", isaCloudSupervised);
                        UIAlertController* refusalAlert = [UIAlertController alertControllerWithTitle:NSLocalizedString(@"Could not add the account", @"") message:supervisionRefusal preferredStyle:UIAlertControllerStyleAlert];
                        [refusalAlert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"Close", @"") style:UIAlertActionStyleCancel handler:^(UIAlertAction* action __unused) {
                        }]];
                        [self.activeChats presentViewController:refusalAlert animated:YES completion:nil];
                        return;
                    }

                    NSString* username = nilDefault(jidParts[@"node"], @"");
                    NSString* host = jidParts[@"host"];
                    
                    if(isRoster)
                    {
                        //isRoster variant does not specify a predefined username for the new account, register does (but this is still optional)
                        username = @"";
                        //isRoster variant without ibr does not specify a host to register on, too
                        if(!isIbr)
                            host = @"";
                    }
                    
                    //make sure we don't show the 1-click button if we got a dedicated host and/or username to register on/with
                    self.showOneClickButton = ![@"" isEqualToString:host];
                        
                    //show register view and, if isRoster, add contact as usual after register (e.g. call this method again)
                    weakify(self);
                    [self.activeChats showRegisterWithUsername:username onHost:host withToken:preauthToken isaCloudSupervised:isaCloudSupervised usingCompletion:^(NSNumber* accountID) {
                        strongify(self);
                        DDLogVerbose(@"Got accountID for newly registered account: %@", accountID);
                        xmpp* account = [[MLXMPPManager sharedInstance] getEnabledAccountForID:accountID];
                        DDLogInfo(@"Got newly registered account: %@", account);
                        
                        //this should never happen
                        MLAssert(account != nil, @"Can not use account after register!", (@{
                            @"components": components,
                            @"username": username,
                            @"host": host,
                        }));
                        
                        //add given jid to our roster if in roster mode (e.g. the jid is not the jid we just registered as like in register mode)
                        //isaCloud: do not handle the link again here, the view queue lost the add contact screen after the register,
                        //so add the inviting contact directly to the newly registered account and open its chat
                        if(account != nil && isRoster)      //silence memory warning despite assertion above
                        {
                            if([HelperTools splitJid:jid][@"host"] == nil)
                            {
                                DDLogError(@"isaCloud: can not add inviting contact after register, no host in jid!");
                                return;
                            }
                            DDLogInfo(@"isaCloud: adding inviting contact '%@' directly after register", jid);
                            MLContact* inviter = [MLContact createContactFromJid:jid andAccountID:accountID];
                            [[MLXMPPManager sharedInstance] addContact:inviter withPreauthToken:preauthToken];
                            [self.activeChats presentChatWithContact:inviter];
                        }
                    }];
                }
                //I know this if is moot, but I wanted to preserve the different cases:
                //either we already have one or more accounts and the xmpp: uri is of type subscription (ibr does not matter here,
                //because we already have an account) or muc join
                //OR the xmpp: uri is a normal xmpp uri having only a jid we should add as our new contact (preauthToken will be nil in this case)
                else if((!registerNeeded && (isRoster || isMucJoin)) || !registerNeeded)
                {
                    if([MLXMPPManager sharedInstance].connectedXMPP.count == 1)
                    {
                        //the add contacts ui will check if the contact is already present on the selected account
                        xmpp* account = [[MLXMPPManager sharedInstance].connectedXMPP firstObject];
                        [self.activeChats showAddContactWithJid:jid preauthToken:preauthToken prefillAccount:account andOmemoFingerprints:omemoFingerprints];
                    }
                    else
                        //the add contacts ui will check if the contact is already present on the selected account
                        [self.activeChats showAddContactWithJid:jid preauthToken:preauthToken prefillAccount:nil andOmemoFingerprints:omemoFingerprints];
                }
                else
                {
                    DDLogError(@"No account available to handle xmpp: uri!");
                    
                    UIAlertController* messageAlert = [UIAlertController alertControllerWithTitle:NSLocalizedString(@"Error adding contact or channel", @"") message:NSLocalizedString(@"No account available to handle 'xmpp:' URI!", @"") preferredStyle:UIAlertControllerStyleAlert];
                    [messageAlert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"Close", @"") style:UIAlertActionStyleCancel handler:^(UIAlertAction* action __unused) {
                    }]];
                    [self.activeChats presentViewController:messageAlert animated:YES completion:nil];
                }
            }];
        });
    });
}

-(BOOL) application:(UIApplication*) app openURL:(NSURL*) url options:(NSDictionary<UIApplicationOpenURLOptionsKey, id>*) options
{
    DDLogInfo(@"Got openURL for '%@' with options: %@", url, options);
    if([url.scheme isEqualToString:@"xmpp"])                //for xmpp uris
    {
        [self handleXMPPURL:url];
        return YES;
    }
    else if([url.scheme isEqualToString:kMonalOpenURL.scheme])      //app opened via sharesheet
    {
        //make sure our outbox content is sent (if the mainapp is still connected and also was in foreground while the sharesheet was used)
        //and open the chat the newest outbox entry was sent to
        //make sure activechats ui is properly initialized when calling this
        createQueuedTimer(0.5, dispatch_get_main_queue(), (^{
            DDLogInfo(@"Got %@ url, trying to send all outboxes...", kMonalOpenURL);
            [self sendAllOutboxes];
        }));
        return YES;
    }
    return NO;
}

#pragma mark  - user notifications

-(void) application:(UIApplication*) application didReceiveRemoteNotification:(NSDictionary*) userInfo fetchCompletionHandler:(void (^)(UIBackgroundFetchResult result)) completionHandler
{
    DDLogVerbose(@"got didReceiveRemoteNotification: %@", userInfo);
    [self incomingWakeupWithCompletionHandler:completionHandler];
}

-(void) userNotificationCenter:(UNUserNotificationCenter*) center willPresentNotification:(UNNotification*) notification withCompletionHandler:(void (^)(UNNotificationPresentationOptions options)) completionHandler
{
    DDLogInfo(@"userNotificationCenter:willPresentNotification:withCompletionHandler called");
    //show local notifications while the app is open and ignore remote pushes
    if([notification.request.trigger isKindOfClass:[UNPushNotificationTrigger class]]) {
        completionHandler(UNNotificationPresentationOptionNone);
    } else {
        completionHandler(UNNotificationPresentationOptionList | UNNotificationPresentationOptionBanner);
    }
}

-(void) userNotificationCenter:(UNUserNotificationCenter*) center didReceiveNotificationResponse:(UNNotificationResponse*) response withCompletionHandler:(void (^)(void)) completionHandler
{
    DDLogVerbose(@"notification action '%@' triggered for %@", response.actionIdentifier, response.notification.request.content.userInfo);
    //isaCloud: local notification posted by the NotificationServiceExtension when CallKit refused an incoming call: open the call
    NSString* callPayload = response.notification.request.content.userInfo[@"isaCloudIncomingCallPayload"];
    if([callPayload isKindOfClass:[NSString class]])
    {
        NSDictionary* callInfo = [HelperTools unserializeData:[HelperTools dataWithBase64EncodedString:callPayload]];
        XMPPMessage* callMessage = callInfo[@"messageNode"];
        if(callMessage == nil)
        {
            DDLogError(@"isaCloud call fallback: no call data in notification, ignoring");
            if(completionHandler)
                completionHandler();
            return;
        }
        //use the delay stamp of the propose if there is one, else the time the notification was delivered
        NSDate* callDate = [callMessage findFirst:@"{urn:xmpp:delay}delay@stamp|datetime"];
        if(callDate == nil)
            callDate = response.notification.date;
        if([[NSDate date] timeIntervalSinceDate:callDate] > 60.0)
        {
            DDLogWarn(@"isaCloud call fallback: call too old, ignoring");
            if(completionHandler)
                completionHandler();
            return;
        }

        DDLogInfo(@"isaCloud call fallback: notification tapped, handing incoming call to MLVoIPProcessor");
        //the call screen takes over: no more repeats of the notification
        NSString* tappedJmiid = [callMessage findFirst:@"{urn:xmpp:jingle-message:0}propose@id"];
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            [HelperTools isaCloudRemoveCallNotificationsForJmiid:tappedJmiid];
        });
        //same path as a call received in the mainapp: MLVoIPProcessor does the tie breaking and shows the call screen
        [[MLNotificationQueue currentQueue] postNotificationName:kMonalIncomingVoipCall object:nil userInfo:callInfo];
        //make sure our accounts connect so the call can be answered
        [self incomingWakeupWithCompletionHandler:^(UIBackgroundFetchResult result __unused) {
            completionHandler();
        }];
        return;
    }

    if([response.notification.request.content.categoryIdentifier isEqualToString:@"reaction"])
    {
        MLContact* fromContact = [HelperTools unserializeData:response.notification.request.content.userInfo[@"contact"]];
        MLAssert(fromContact, @"fromContact should not be nil");
        //TODO: use message to scroll to this message when opening chat, see below
        MLMessage* message = [HelperTools unserializeData:response.notification.request.content.userInfo[@"message"]];
        MLAssert(message, @"message should not be nil");
        xmpp* account = fromContact.account;
        //this can happen if that account got disabled
        if(account == nil)
        {
            //call completion handler directly (we did not handle anything and no connectIfNecessary was called)
            if(completionHandler)
                completionHandler();
            return;
        }
        
        //add our completion handler to handler queue
        [self incomingWakeupWithCompletionHandler:^(UIBackgroundFetchResult result __unused) {
            completionHandler();
        }];
        
        //make sure we have an active buddy for this chat
        [[DataLayer sharedInstance] addActiveBuddies:fromContact.contactJid forAccount:fromContact.accountID];
        
        if([response.actionIdentifier isEqualToString:@"com.apple.UNNotificationDefaultActionIdentifier"])     //open chat of this contact
        {
            //TODO: use message to scroll to this message when opening chat
            [self openChatOfContact:fromContact];
        }
        else
            unreachable(@"Unexpected notification action!");
    }
    else if([response.notification.request.content.categoryIdentifier isEqualToString:@"message"])
    {
        MLContact* fromContact = [HelperTools unserializeData:response.notification.request.content.userInfo[@"contact"]];
        MLAssert(fromContact, @"fromContact should not be nil");
        MLMessage* message = [HelperTools unserializeData:response.notification.request.content.userInfo[@"message"]];
        MLAssert(message, @"message should not be nil");
        xmpp* account = fromContact.account;
        //this can happen if that account got disabled
        if(account == nil)
        {
            //call completion handler directly (we did not handle anything and no connectIfNecessary was called)
            if(completionHandler)
                completionHandler();
            return;
        }
        
        //add our completion handler to handler queue
        [self incomingWakeupWithCompletionHandler:^(UIBackgroundFetchResult result __unused) {
            completionHandler();
        }];
        
        //make sure we have an active buddy for this chat
        [[DataLayer sharedInstance] addActiveBuddies:fromContact.contactJid forAccount:fromContact.accountID];
        
        //handle message actions
        if([response.actionIdentifier isEqualToString:@"REPLY_ACTION"])
        {
            DDLogInfo(@"REPLY_ACTION triggered...");
            UNTextInputNotificationResponse* textResponse = (UNTextInputNotificationResponse*) response;
            if(!textResponse.userText.length)
            {
                DDLogWarn(@"User tried to send empty text response!");
                return;
            }
            
            //mark messages as read because we are replying
            NSArray* unread = [[DataLayer sharedInstance] markMessagesAsReadForBuddy:fromContact.contactJid andAccount:fromContact.accountID tillStanzaId:message.messageId wasOutgoing:NO];
            DDLogDebug(@"Marked as read: %@", unread);
            
            //remove notifications of all read messages (this will cause the MLNotificationManager to update the app badge, too)
            [[MLNotificationQueue currentQueue] postNotificationName:kMonalDisplayedMessagesNotice object:account userInfo:@{
                @"messagesArray": unread
            }];
            
            //update unread count in active chats list
            [fromContact refresh];      //this will make sure the unread count is correct
            [[MLNotificationQueue currentQueue] postNotificationName:kMonalContactRefresh object:account userInfo:@{
                @"contact": fromContact
            }];
            
            BOOL encrypted = [[DataLayer sharedInstance] shouldEncryptForJid:fromContact.contactJid andAccountID:fromContact.accountID];
            MLMessage* newMLMessage = [[MLXMPPManager sharedInstance] sendMessageAndAddToHistory:textResponse.userText havingType:kMessageTypeText toContact:fromContact isEncrypted:encrypted uploadInfo:nil];
            if(newMLMessage)
                DDLogInfo(@"REPLY_ACTION success=YES, messageIdSentObject=%@", newMLMessage.messageDBId);
            else
                DDLogInfo(@"REPLY_ACTION success=NO");
        }
        else if([response.actionIdentifier isEqualToString:@"MARK_AS_READ_ACTION"])
        {
            DDLogInfo(@"MARK_AS_READ_ACTION triggered...");
            NSArray* unread = [[DataLayer sharedInstance] markMessagesAsReadForBuddy:fromContact.contactJid andAccount:fromContact.accountID tillStanzaId:message.messageId wasOutgoing:NO];
            DDLogDebug(@"Marked as read: %@", unread);
            
            //publish MDS display marker and optionally send displayed marker for last unread message (XEP-0333)
            DDLogDebug(@"Sending MDS (and possibly XEP-0333 displayed marker) for messages: %@", unread);
            [account sendDisplayMarkerForMessages:unread];
            
            //remove notifications of all read messages (this will cause the MLNotificationManager to update the app badge, too)
            [[MLNotificationQueue currentQueue] postNotificationName:kMonalDisplayedMessagesNotice object:account userInfo:@{
                @"messagesArray": unread
            }];
            
            //update unread count in active chats list
            [fromContact refresh];      //this will make sure the unread count is correct
            [[MLNotificationQueue currentQueue] postNotificationName:kMonalContactRefresh object:account userInfo:@{
                @"contact": fromContact
            }];
        }
        else if([response.actionIdentifier isEqualToString:@"com.apple.UNNotificationDefaultActionIdentifier"])     //open chat of this contact
        {
            //TODO: use message to scroll to this message when opening chat
            [self openChatOfContact:fromContact];
        }
        else
            unreachable(@"Unexpected notification action!");
    }
    else if([response.notification.request.content.categoryIdentifier isEqualToString:@"subscription"])
    {
        MLContact* fromContact = [HelperTools unserializeData:response.notification.request.content.userInfo[@"contact"]];
        MLAssert(fromContact, @"fromContact should not be nil");
        xmpp* account = fromContact.account;
        //this can happen if that account got disabled
        if(account == nil)
        {
            //call completion handler directly (we did not handle anything and no connectIfNecessary was called)
            if(completionHandler)
                completionHandler();
            return;
        }
        
        //add our completion handler to handler queue
        [self incomingWakeupWithCompletionHandler:^(UIBackgroundFetchResult result __unused) {
            completionHandler();
        }];
        
        //handle subscription actions
        if([response.actionIdentifier isEqualToString:@"APPROVE_SUBSCRIPTION_ACTION"])
        {
            DDLogInfo(@"APPROVE_SUBSCRIPTION_ACTION triggered...");
            [[MLXMPPManager sharedInstance] addContact:fromContact];
            [self openChatOfContact:fromContact];
        }
        else if([response.actionIdentifier isEqualToString:@"DENY_SUBSCRIPTION_ACTION"])
        {
            DDLogInfo(@"DENY_SUBSCRIPTION_ACTION triggered...");
            //isaCloud: only refuses the request (see rejectContactRequest:), the contact is not removed from our roster if we added them
            [[MLXMPPManager sharedInstance] rejectContactRequest:fromContact];
        }
        else if([response.actionIdentifier isEqualToString:UNNotificationDismissActionIdentifier])
        {
            //isaCloud: dismissing the notification does nothing: the request stays in the contacts list until the user answers it there
            DDLogInfo(@"Subscription notification dismissed, request kept in the contacts list");
        }
        else if([response.actionIdentifier isEqualToString:@"BLOCK_SUBSCRIPTION_ACTION"])
        {
            DDLogInfo(@"BLOCK_SUBSCRIPTION_ACTION triggered...");
            [[MLXMPPManager sharedInstance] removeContact:fromContact];
            [[MLXMPPManager sharedInstance] block:YES contact:fromContact];
        }
        else if([response.actionIdentifier isEqualToString:@"com.apple.UNNotificationDefaultActionIdentifier"])     //open chat of this contact
            [self openChatOfContact:fromContact];
        else
            unreachable(@"Unexpected notification action!");
    }
    else if([response.notification.request.content.categoryIdentifier isEqualToString:@"somethingRegardingAContact"])
    {
        MLContact* fromContact = [HelperTools unserializeData:response.notification.request.content.userInfo[@"contact"]];
        MLAssert(fromContact, @"fromContact should not be nil");
        xmpp* account = fromContact.account;
        //this can happen if that account got disabled
        if(account == nil)
        {
            //call completion handler directly (we did not handle anything and no connectIfNecessary was called)
            if(completionHandler)
                completionHandler();
            return;
        }
        
        //add our completion handler to handler queue
        [self incomingWakeupWithCompletionHandler:^(UIBackgroundFetchResult result __unused) {
            completionHandler();
        }];
        
        if([response.actionIdentifier isEqualToString:@"com.apple.UNNotificationDefaultActionIdentifier"])     //open chat of this contact
            [self openChatOfContact:fromContact];
        else
            unreachable(@"Unexpected notification action!");
    }
    else
    {
        //call completion handler directly (we did not handle anything and no connectIfNecessary was called)
        if(completionHandler)
            completionHandler();
    }
}

-(void) userNotificationCenter:(UNUserNotificationCenter*) center openSettingsForNotification:(UNNotification*) notification
{
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_BACKGROUND, 0), ^{
        while(self.activeChats == nil)
            usleep(100000);
        dispatch_async(dispatch_get_main_queue(), ^{
            [(ActiveChatsViewController*)self.activeChats showNotificationSettings];
        });
    });
}

-(void) openChatOfContact:(MLContact* _Nullable) contact
{
    return [self openChatOfContact:contact withCompletion:nil];
}

-(void) openChatOfContact:(MLContact* _Nullable) contact withCompletion:(monal_id_block_t _Nullable) completion
{
    if(contact != nil)
        self.contactToOpen = contact;
    if(completion != nil)
        self.completionToCall = completion;
    
    if(self.activeChats != nil && self.contactToOpen != nil)
    {
        // the timer makes sure the view is properly initialized when opning the chat
        createQueuedTimer(0.5, dispatch_get_main_queue(), (^{
            if(self.contactToOpen != nil)
            {
                DDLogDebug(@"Opening chat for contact %@", [contact contactJid]);
                // open new chat
                [(ActiveChatsViewController*)self.activeChats presentChatWithContact:self.contactToOpen andCompletion:self.completionToCall];
            }
            else
                DDLogDebug(@"self.contactToOpen changed to nil, not opening chat for contact %@", [contact contactJid]);
            self.contactToOpen = nil;
            self.completionToCall = nil;
        }));
    }
    else
        DDLogDebug(@"Not opening chat for contact %@", [contact contactJid]);
}

-(UIInterfaceOrientationMask) application:(UIApplication*) application supportedInterfaceOrientationsForWindow:(UIWindow*) window
{
    return self.orientationLock;
}

#pragma mark - memory
-(void) applicationDidReceiveMemoryWarning:(UIApplication*) application
{
    DDLogWarn(@"Got memory warning!");
}

#pragma mark - backgrounding

-(void) startBackgroundTimer:(double) timeout
{
    //cancel old background timer if still running and start a new one
    //this timer will fire after timeout seconds in background and disconnect gracefully (e.g. when fully idle the next time)
    if(_backgroundTimer)
        _backgroundTimer();
    _backgroundTimer = createTimer(timeout, ^{
        //mark timer as *not* running
        self->_backgroundTimer = nil;
        //retry background check (now handling idle state because no running background timer is blocking it)
        dispatch_async(dispatch_get_main_queue(), ^{
            [self checkIfBackgroundTaskIsStillNeeded];
        });
    });
}

-(void) stopBackgroundTimer
{
    if(_backgroundTimer)
        _backgroundTimer();
    _backgroundTimer = nil;
    
    //stop bg processing/refreshing tasks (we are foregrounded now)
    //this will prevent scenarious where one of these tasks times out after the user puts the app into background again
    //in this case a possible syncError notification would be suppressed in checkIfBackgroundTaskIsStillNeeded
    //but since the user openend the app, we want these errors not being suppressed
    @synchronized(self) {
        if(self.bgProcessing != nil)
        {
            DDLogDebug(@"Stopping bg processing task, we are foregrounded now");
            [HelperTools flushLogsWithTimeout:0.1];
            BGTask* task = self.bgProcessing;
            self.bgProcessing = nil;
            [task setTaskCompletedWithSuccess:YES];
            return;
        }
    }
    @synchronized(self) {
        if(self.bgRefreshing != nil)
        {
            DDLogDebug(@"Stopping bg refreshing task, we are foregrounded now");
            [HelperTools flushLogsWithTimeout:0.1];
            BGTask* task = self.bgRefreshing;
            self.bgRefreshing = nil;
            [task setTaskCompletedWithSuccess:YES];
            return;
        }
    }
}

-(UIViewController*) getTopViewController
{
    UIViewController* topViewController = self.window.rootViewController;
    while(topViewController.presentedViewController)
        topViewController = topViewController.presentedViewController;
    return topViewController;
}

/// isaCloud: see MonalAppDelegate.h
-(BOOL) isaCloudWasFrozen
{
    return _wasFrozen;
}

-(void) prepareForFreeze:(NSNotification*) notification
{
    //isaCloud C51: a second shutdown path (e.g. a late wakeup timer after the UIKit task expiration already froze us) can post
    //kMonalWillBeFreezed again, with no task keeping us alive: nothing may touch the database or the accounts then
    //(the C46 write barrier would itself be the write lock held when iOS suspends us, 0xdead10cc)
    if([HelperTools isAppSuspended])
    {
        DDLogWarn(@"isaCloud C51: prepareForFreeze while already frozen, skipping it");
        return;
    }
    //isaCloud: C21, start recording the database accesses now: a crash can happen before signalSuspension runs (see HelperTools)
    [HelperTools isaCloudArmDbAccessRecording];
    for(xmpp* account in [MLXMPPManager sharedInstance].connectedXMPP)
        [account freeze];
    //isaCloud C46/C41: no write or checkpoint may still be running when the tasks end; isaCloudSuspendedFast is already set above, so the timers and the wal hook start nothing new after this barrier
    [MLSQLite isaCloudQuiesceForFreeze];
    [MLProcessLock unlock];
    _wasFrozen = YES;
}

-(void) applicationWillEnterForeground:(UIApplication*) application
{
    //resume logging and other core tasks
    [HelperTools signalResumption];
    [HelperTools isaCloudSetShuttingDown:NO];       //isaCloud: C32, the app is in the foreground again: timeout transactions may run

    DDLogInfo(@"Entering FG");
    [MLProcessLock lock];
    
    @synchronized(self) {
        DDLogVerbose(@"Setting _shutdownPending to NO...");
        _shutdownPending = NO;
    }
    
    //only show loading HUD if we really got freezed before
    MBProgressHUD* loadingHUD;
    if(_wasFrozen)
    {
        loadingHUD = [MBProgressHUD showHUDAddedTo:[self getTopViewController].view animated:YES];
        loadingHUD.label.text = NSLocalizedString(@"Refreshing...", @"");
        loadingHUD.mode = MBProgressHUDModeIndeterminate;
        loadingHUD.removeFromSuperViewOnHide = YES;
        
        _wasFrozen = NO;
    }
    
    //make sure the progress HUD is displayed before freezing the main thread
    //only proceed with foregrounding if the NotificationServiceExtension is not running
    [[IPC sharedInstance] sendMessage:@"Monal.disconnectAll" withData:nil to:@"NotificationServiceExtension"];
    if([MLProcessLock checkRemoteRunning:@"NotificationServiceExtension"])
    {
        DDLogInfo(@"NotificationServiceExtension is running, waiting for its termination");
        [MLProcessLock waitForRemoteTermination:@"NotificationServiceExtension" withLoopHandler:^{
            [[IPC sharedInstance] sendMessage:@"Monal.disconnectAll" withData:nil to:@"NotificationServiceExtension"];
        }];
    }
    
    //cancel already running background timer, we are now foregrounded again
    [self stopBackgroundTimer];
    
    [self addBackgroundTask];
    [[MLXMPPManager sharedInstance] nowForegrounded];           //NOTE: this will unfreeze all queues in our accounts
    
    //make sure we call the NSURLSession callback that was delayed by app freeze
    [self handleFiletransferEventsFinished];
    
    //open call ui using first call if at least one call is present
    NSArray<MLCall*>* activeCalls = self.voipProcessor.activeCalls;
    for(MLCall* call in activeCalls)
    {
        [self.activeChats presentCall:call];
        break;
    }
    
    //isaCloud: log the database state seen on foreground, to diagnose a chat list that misses a new 1:1 message
    NSNumber* unread = [[DataLayer sharedInstance] countUnreadMessages];
    NSNumber* maxId = [[DataLayer sharedInstance] isaCloudMaxMessageHistoryId];
    DDLogInfo(@"isaCloud list: foreground refresh, database unread=%@, max history id=%@", unread, maxId);

    //trigger view updates (this has to be done because the NotificationServiceExtension could have updated the database some time ago)
    //this must be done *after* [[MLXMPPManager sharedInstance] nowForegrounded] to make sure an already open chat view
    //knows it is now foregrounded (we obviously don't mark messages as read if a chat view is in background while still loaded/"visible")
    [[MLNotificationQueue currentQueue] postNotificationName:kMonalRefresh object:nil userInfo:nil];
    
    if(loadingHUD != nil)
        loadingHUD.hidden = YES;
}

-(void) nowReallyBackgrounded
{
    [self addBackgroundTask];
    [[MLXMPPManager sharedInstance] nowBackgrounded];
    [self startBackgroundTimer:[self getGracefulTimeoutFor:MLGracefulTimeoutTypeNormal]];
    dispatch_async(dispatch_get_main_queue(), ^{
        [self checkIfBackgroundTaskIsStillNeeded];
    });
}

-(void) applicationDidEnterBackground:(UIApplication*) application
{
    [HelperTools isaCloudSpin:@"app entered background"];
    UIApplicationState state = [application applicationState];
    if(state == UIApplicationStateInactive)
        DDLogInfo(@"Screen lock / incoming call");
    else if(state == UIApplicationStateBackground)
        DDLogInfo(@"Entering BG");
    
    [self updateUnread];
    if(ISACLOUD_SYNC_INDICATOR_ONLY_WHEN_CONNECTING)
    {
        [self isaCloudCancelSpinnerTimerAndHide];     //isaCloud: no spinner in the background
        [self isaCloudHideCatchupDot];                //isaCloud: and no "updating" dot
    }
#if TARGET_OS_MACCATALYST
    if(NSProcessInfo.processInfo.isLowPowerModeEnabled)
    {
        DDLogInfo(@"LowPowerMode is active: nowReallyBackgrounded to reduce power consumption");
        [self nowReallyBackgrounded];
    }
    else
        [[MLXMPPManager sharedInstance] noLongerInFocus];
#else
    [self nowReallyBackgrounded];
#endif
}

-(void) applicationWillTerminate:(UIApplication*) application
{
    @synchronized(self) {
        [HelperTools activateTerminationLogging];       //activate logging during shutdown
        DDLogVerbose(@"Setting _shutdownPending to YES...");
        _shutdownPending = YES;
        DDLogWarn(@"|~~| T E R M I N A T I N G |~~|");
        [HelperTools scheduleBackgroundTask:YES];       //make sure delivery will be attempted, if needed (force as soon as possible)
        DDLogInfo(@"|~~| 33%% |~~|");
        [[MLXMPPManager sharedInstance] nowBackgrounded];
        DDLogInfo(@"|~~| 66%% |~~|");
        [HelperTools updateSyncErrorsWithDeleteOnly:NO andWaitForCompletion:YES];
        DDLogInfo(@"|~~| 99%% |~~|");
        if(!_wasFrozen)     //ignore disconnect if we are already frozen
            [[MLXMPPManager sharedInstance] disconnectAll];
        DDLogInfo(@"|~~| T E R M I N A T E D |~~|");
        [HelperTools activateTerminationLogging];       //ensure our flush is really successful
        [HelperTools flushLogsWithTimeout:0.025];
    }
}

#pragma mark - error feedback

-(void) showConnectionStatus:(NSNotification*) notification
{
    //this will show an error banner but only if our app is foregrounded
    DDLogWarn(@"Got xmpp error %@", notification);
    //isaCloud: quiet errors (see +[HelperTools postQuietError:...]) never show a banner
    if([notification.userInfo[@"isQuiet"] boolValue])
    {
        DDLogWarn(@"Not showing error banner: quiet error");
        return;
    }
    //isaCloud: soft notices (see +[HelperTools isaCloudPostNotice:forAccount:]) get a neutral info banner instead of the red one, and only then
    if([notification.userInfo[@"isaCloudNotice"] boolValue])
    {
        if(![HelperTools isNotInFocus])
        {
            dispatch_async(dispatch_get_main_queue(), ^{
                xmpp* xmppAccount = notification.object;
                //ignore notices of unknown accounts
                if(xmppAccount == nil)
                    return;
                FloatingNotificationBanner* banner = [[MonalFloatingNotificationBanner alloc]
                    initWithTitle:xmppAccount.connectionProperties.identity.jid
                    subtitle:notification.userInfo[@"message"]
                    style:BannerStyleInfo
                    colors:nil
                ];
                banner.duration = 6.0;
                BannerPosition position = BannerPositionTop;
#if TARGET_OS_MACCATALYST
                //move to bottom, because otherwise the window chrome will cover our text
                position = BannerPositionBottom;
#endif
                [banner showWithQueuePosition:QueuePositionBack bannerPosition:position queue:self->_bannerQueue on:nil];
            });
        }
        else
            DDLogWarn(@"Not showing notice banner: app not in focus!");
        return;
    }
    //isaCloud: minor (non-severe) errors never show a banner, only the log: they are technical messages the person can do nothing about
    //(the screens that wait for them, like login or registration, listen for kXMPPError by themselves)
    //(this replaces the old rule "the same minor error of the same account at most once every 10 minutes", see docs/decisoes.md)
    if(![notification.userInfo[@"isSevere"] boolValue])
    {
        DDLogWarn(@"Not showing error banner: minor error: %@", notification.userInfo[@"message"]);
        return;
    }
    if(![HelperTools isNotInFocus])
    {
        dispatch_async(dispatch_get_main_queue(), ^{
            xmpp* xmppAccount = notification.object;
            //ignore errors with unknown accounts
            //(possibly meaning an account we currently try to create --> the creating ui will take care of this already)
            if(xmppAccount == nil)
                return;
            if(![notification.userInfo[@"isSevere"] boolValue])
                DDLogError(@"Minor XMPP Error(%@): %@", xmppAccount.connectionProperties.identity.jid, notification.userInfo[@"message"]);
            FloatingNotificationBanner* banner = [[MonalFloatingNotificationBanner alloc]
                initWithTitle:xmppAccount.connectionProperties.identity.jid
                subtitle:notification.userInfo[@"message"]
                style:([notification.userInfo[@"isSevere"] boolValue] ? BannerStyleDanger : BannerStyleWarning)
                colors:nil
            ];
            banner.duration = 10.0;     //show for 10 seconds to make sure users can read it
            BannerPosition position = BannerPositionTop;
#if TARGET_OS_MACCATALYST
            //move to bottom, because otherwise the window chrome will cover our text
            position = BannerPositionBottom;
#endif
            [banner showWithQueuePosition:QueuePositionBack bannerPosition:position queue:self->_bannerQueue on:nil];
        });
    }
    else
        DDLogWarn(@"Not showing error banner: app not in focus!");
}

#pragma mark - mac menu
-(void) buildMenuWithBuilder:(id<UIMenuBuilder>) builder
{
    [super buildMenuWithBuilder:builder];
    //monal
    UIKeyCommand* preferencesCommand = [UIKeyCommand commandWithTitle:NSLocalizedString(@"Preferences...", @"") image:nil action:@selector(showSettings) input:@"," modifierFlags:UIKeyModifierCommand propertyList:nil];

    UIMenu* preferencesMenu = [UIMenu menuWithTitle:@"" image:nil identifier:@"im.monal.preferences" options:UIMenuOptionsDisplayInline children:@[preferencesCommand]];
    [builder insertSiblingMenu:preferencesMenu afterMenuForIdentifier:UIMenuAbout];

    //file
    UIKeyCommand* newCommand = [UIKeyCommand commandWithTitle:NSLocalizedString(@"New Message", @"") image:nil action:@selector(showNew) input:@"N" modifierFlags:UIKeyModifierCommand propertyList:nil];

    UIMenu* newMenu = [UIMenu menuWithTitle:@"" image:nil identifier:@"im.monal.new" options:UIMenuOptionsDisplayInline children:@[newCommand]];
    [builder insertChildMenu:newMenu atStartOfMenuForIdentifier:UIMenuFile];

    UIKeyCommand* detailsCommand = [UIKeyCommand commandWithTitle:NSLocalizedString(@"Details...", @"") image:nil action:@selector(showDetails) input:@"I" modifierFlags:UIKeyModifierCommand propertyList:nil];

    UIMenu* detailsMenu = [UIMenu menuWithTitle:@"" image:nil identifier:@"im.monal.detail" options:UIMenuOptionsDisplayInline children:@[detailsCommand]];
    [builder insertSiblingMenu:detailsMenu afterMenuForIdentifier:@"im.monal.new"];

    UICommand* deleteCommand = [UICommand commandWithTitle:NSLocalizedString(@"Archive Conversation", @"") image:nil action:@selector(deleteConversation) propertyList:nil];

    UIMenu* deleteMenu = [UIMenu menuWithTitle:@"" image:nil identifier:@"im.monal.delete" options:UIMenuOptionsDisplayInline children:@[deleteCommand]];
    [builder insertSiblingMenu:deleteMenu afterMenuForIdentifier:@"im.monal.detail"];

    [builder removeMenuForIdentifier:UIMenuHelp];

    [builder replaceChildrenOfMenuForIdentifier:UIMenuAbout fromChildrenBlock:^NSArray<UIMenuElement *> * _Nonnull(NSArray<UIMenuElement *> * _Nonnull items) {
        UICommand* itemCommand = (UICommand*)items.firstObject;
        UICommand* aboutCommand = [UICommand commandWithTitle:itemCommand.title image:nil action:@selector(aboutWindow) propertyList:nil];
        NSArray* menuItems = @[aboutCommand];
        return menuItems;
    }];
}

-(void) aboutWindow
{
    UIStoryboard* settingStoryBoard = [UIStoryboard storyboardWithName:@"Settings" bundle:nil];
    MLSettingsAboutViewController* settingAboutViewController = [settingStoryBoard instantiateViewControllerWithIdentifier:@"SettingsAboutViewController"];
    UINavigationController* navigationController = [[UINavigationController alloc] initWithRootViewController:settingAboutViewController];
    [self.window.rootViewController presentViewController:navigationController animated:NO completion:nil];
}

-(void) showNew
{
    [self.activeChats showContacts];
}

-(void) deleteConversation
{
    [self.activeChats deleteConversation];
}

-(void) showSettings
{
    [self.activeChats showSettings];
}

-(void) showDetails
{
    [self.activeChats showDetails];
}

#pragma mark - background tasks

-(double) getGracefulTimeoutFor:(MLGracefulTimeoutType) type
{
    if([[HelperTools defaultsDB] boolForKey:@"reducedBackgroundActivity"] || ([[NSProcessInfo processInfo] isLowPowerModeEnabled] && [[HelperTools defaultsDB] boolForKey:@"reducedLowPowerBackgroundActivity"]))
    {
        DDLogInfo(@"Returning reduced graceful timeout: reducedBackgroundActivity = %@, isLowPowerModeEnabled = %@, reducedLowPowerBackgroundActivity = %@", bool2str([[HelperTools defaultsDB] boolForKey:@"reducedBackgroundActivity"]), bool2str([[NSProcessInfo processInfo] isLowPowerModeEnabled]), bool2str([[HelperTools defaultsDB] boolForKey:@"reducedLowPowerBackgroundActivity"]));
        if(type == MLGracefulTimeoutTypeNormal)
            return REDUCED_GRACEFUL_TIMEOUT;
        else if(type == MLGracefulTimeoutTypeBGRefresh)
            return REDUCED_BGREFRESH_GRACEFUL_TIMEOUT;
        else if(type == MLGracefulTimeoutTypeBGProcess)
            return REDUCED_BGPROCESS_GRACEFUL_TIMEOUT;
        else if(type == MLGracefulTimeoutTypeWakeup)
            return REDUCED_WAKEUP_TIMEOUT;
        else
            unreachable(@"Unexpected MLGracefulTimeoutType!");
    }
    
    DDLogInfo(@"Returning NORMAL graceful timeout: reducedBackgroundActivity = %@, isLowPowerModeEnabled = %@, reducedLowPowerBackgroundActivity = %@", bool2str([[HelperTools defaultsDB] boolForKey:@"reducedBackgroundActivity"]), bool2str([[NSProcessInfo processInfo] isLowPowerModeEnabled]), bool2str([[HelperTools defaultsDB] boolForKey:@"reducedLowPowerBackgroundActivity"]));
    if(type == MLGracefulTimeoutTypeNormal)
        return GRACEFUL_TIMEOUT;
    else if(type == MLGracefulTimeoutTypeBGRefresh)
            return BGREFRESH_GRACEFUL_TIMEOUT;
    else if(type == MLGracefulTimeoutTypeBGProcess)
        return BGPROCESS_GRACEFUL_TIMEOUT;
    else if(type == MLGracefulTimeoutTypeWakeup)
            return WAKEUP_TIMEOUT;
    else
        unreachable(@"Unexpected MLGracefulTimeoutType!");
    
}

//isaCloud: true if the app is in the foreground and some active account is not connected (below kStateBound)
-(BOOL) isaCloudAnyAccountNotConnected
{
    if([UIApplication sharedApplication].applicationState != UIApplicationStateActive)
        return NO;
    for(xmpp* account in [[MLXMPPManager sharedInstance] connectedXMPP])
    {
        if(account.accountState < kStateBound)
            return YES;
    }
    return NO;
}

//isaCloud: main thread only
-(void) isaCloudCancelSpinnerTimerAndHide
{
    if(_isaCloudSpinnerTimer == nil && !_isaCloudSpinnerShown)
        return;     //nothing pending and nothing shown: avoid touching the toolbar
    [_isaCloudSpinnerTimer invalidate];
    _isaCloudSpinnerTimer = nil;
    _isaCloudSpinnerShown = NO;
    [self.activeChats setSyncIndicatorVisible:NO];
}

//isaCloud: main thread only (scheduled from handleSpinner)
-(void) isaCloudSpinnerTimerFired:(NSTimer*) timer
{
    _isaCloudSpinnerTimer = nil;
    //show the spinner only if an account is still not connected after the delay
    _isaCloudSpinnerShown = [self isaCloudAnyAccountNotConnected];
    [self.activeChats setSyncIndicatorVisible:_isaCloudSpinnerShown];
    [self isaCloudCatchupDotTick:nil];      //isaCloud: the spinner replaces the "updating" dot
}

//isaCloud: true if the app is in the foreground and some active account is connecting or catching up (the light channels too)
-(BOOL) isaCloudAnyAccountUpdating
{
    if([UIApplication sharedApplication].applicationState != UIApplicationStateActive)
        return NO;
    for(xmpp* account in [[MLXMPPManager sharedInstance] connectedXMPP])
    {
        if(account.accountState < kStateBound || account.isaCloudCatchingUp)
            return YES;
    }
    return NO;
}

//isaCloud: main thread only. Decides the "updating" dot after the "Chats" title (see ISACLOUD_CATCHUP_DOT_DELAY):
//called by handleSpinner (account state, idle, connectivity, became active) and, while the dot is wanted or shown, by a short timer,
//because the end of a catchup does not always change the idle state (unacked stanzas can keep an account non-idle)
-(void) isaCloudCatchupDotTick:(NSTimer* _Nullable) timer
{
    NSDate* now = [NSDate date];
    BOOL wanted = !_isaCloudSpinnerShown && [self isaCloudAnyAccountUpdating];
    if(!wanted)
        _isaCloudCatchupDotWantedSince = nil;
    else if(_isaCloudCatchupDotWantedSince == nil)
        _isaCloudCatchupDotWantedSince = now;
    if(_isaCloudCatchupDotShownAt == nil && wanted && [now timeIntervalSinceDate:_isaCloudCatchupDotWantedSince] >= ISACLOUD_CATCHUP_DOT_DELAY)
    {
        _isaCloudCatchupDotShownAt = now;
        [self.activeChats setCatchupDotVisible:YES];
    }
    else if(_isaCloudCatchupDotShownAt != nil && !wanted && ([now timeIntervalSinceDate:_isaCloudCatchupDotShownAt] >= ISACLOUD_CATCHUP_DOT_MIN_SHOWN || _isaCloudSpinnerShown))
    {
        _isaCloudCatchupDotShownAt = nil;
        [self.activeChats setCatchupDotVisible:NO];
    }
    BOOL pending = wanted || _isaCloudCatchupDotShownAt != nil;
    if(pending && _isaCloudCatchupDotTimer == nil)
        _isaCloudCatchupDotTimer = [NSTimer scheduledTimerWithTimeInterval:0.25 target:self selector:@selector(isaCloudCatchupDotTick:) userInfo:nil repeats:YES];
    else if(!pending && _isaCloudCatchupDotTimer != nil)
    {
        [_isaCloudCatchupDotTimer invalidate];
        _isaCloudCatchupDotTimer = nil;
    }
}

//isaCloud: main thread only, hides the "updating" dot at once (the app leaves the foreground)
-(void) isaCloudHideCatchupDot
{
    [_isaCloudCatchupDotTimer invalidate];
    _isaCloudCatchupDotTimer = nil;
    _isaCloudCatchupDotWantedSince = nil;
    if(_isaCloudCatchupDotShownAt != nil)
    {
        _isaCloudCatchupDotShownAt = nil;
        [self.activeChats setCatchupDotVisible:NO];
    }
}

-(void) handleSpinner
{
    //show/hide spinner (dispatch *async* to main queue to allow for ui changes)
    dispatch_async(dispatch_get_main_queue(), ^{
        if(ISACLOUD_SYNC_INDICATOR_ONLY_WHEN_CONNECTING)
        {
            //isaCloud: the spinner means only "the app cannot connect": it appears after ISACLOUD_SYNC_INDICATOR_DELAY seconds
            //with some active account not connected, and disappears as soon as all active accounts are connected
            if(![self isaCloudAnyAccountNotConnected])
                [self isaCloudCancelSpinnerTimerAndHide];
            else if(!self->_isaCloudSpinnerShown && self->_isaCloudSpinnerTimer == nil)
                self->_isaCloudSpinnerTimer = [NSTimer scheduledTimerWithTimeInterval:ISACLOUD_SYNC_INDICATOR_DELAY target:self selector:@selector(isaCloudSpinnerTimerFired:) userInfo:nil repeats:NO];
            //isaCloud: the "updating" dot follows the same events (with the original Monal spinner it is not used: that spinner already shows the catchup)
            [self isaCloudCatchupDotTick:nil];
        }
        else
            [self.activeChats setSyncIndicatorVisible:!([[MLXMPPManager sharedInstance] allAccountsIdle] && [MLFiletransfer isIdle])];
    });
}

-(void) nowNotIdle:(NSNotification*) notification
{
    DDLogInfo(@"### SOME ACCOUNT CHANGED TO NON-IDLE STATE ###");
    [self handleSpinner];
}

-(void) nowIdle:(NSNotification*) notification
{
    DDLogInfo(@"### SOME ACCOUNT CHANGED TO IDLE STATE ###");
    [self handleSpinner];
    
    //dispatch *async* to main queue to avoid deadlock between receiveQueue ---sync--> im.monal.disconnect ---sync--> receiveQueue
    dispatch_async(dispatch_get_main_queue(), ^{
        [self checkIfBackgroundTaskIsStillNeeded];
    });
}

-(void) filetransfersNowIdle:(NSNotification*) notification
{
    DDLogInfo(@"### FILETRANSFERS CHANGED TO IDLE STATE ###");
    //isaCloud: refresh the spinner, too: it also depends on the filetransfers, and without this it stayed visible after the last transfer finished
    //(when the accounts had become idle before that) until the next account state change or the next foreground
    [self handleSpinner];
    //dispatch *async* to main queue to avoid deadlock between receiveQueue ---sync--> im.monal.disconnect ---sync--> receiveQueue
    dispatch_async(dispatch_get_main_queue(), ^{
        [self checkIfBackgroundTaskIsStillNeeded];
    });
}

//this method will either be called from an anonymous timer thread or from the main thread
-(void) checkIfBackgroundTaskIsStillNeeded
{
    if([[MLXMPPManager sharedInstance] allAccountsIdle] && [MLFiletransfer isIdle])
    {
        DDLogInfo(@"### ALL ACCOUNTS IDLE AND FILETRANSFERS COMPLETE NOW ###");
        
        //if we used a bg fetch/processing task, that means we did not get a push informing us about a waiting message
        //nor did the user interact with our app --> don't show possible sync warnings in this case (but delete old warnings if we are synced now)
        [HelperTools updateSyncErrorsWithDeleteOnly:(self.bgProcessing != nil || self.bgRefreshing != nil) andWaitForCompletion:YES];
        
        //use a synchronized block to disconnect only once
        @synchronized(self) {
            if(_backgroundTimer != nil || [_wakeupCompletions count] > 0 || _voipProcessor.pendingCallsCount > 0)
            {
                DDLogInfo(@"### ignoring idle state because background timer or wakeup completion timers or pending calls are still running ###");
                return;
            }
            if(_shutdownPending)
            {
                DDLogInfo(@"### ignoring idle state because a shutdown is already pending ###");
                return;
            }
            
            DDLogInfo(@"### checking if background is still needed ###");
            BOOL background = [HelperTools isInBackground];
            if(background)
            {
                DDLogInfo(@"### All accounts idle, disconnecting and stopping all background tasks ###");
                [xmpp isaCloudBeginShutdownAndWaitForTimeouts];     //isaCloud: C32, stops new timeout transactions before the disconnect
                DDLogVerbose(@"Setting _shutdownPending to YES...");
                _shutdownPending = YES;
                [HelperTools scheduleBackgroundTask:NO];            //request bg fetch execution in BGFETCH_DEFAULT_INTERVAL seconds
                [[MLXMPPManager sharedInstance] disconnectAll];     //disconnect all accounts to prevent TCP buffer leaking
                [HelperTools dispatchAsync:NO reentrantOnQueue:dispatch_get_main_queue() withBlock:^{
                    BOOL stopped = NO;
                    //make sure this will be done only once, even if we have an uikit bgtask and a bg fetch running simultaneously
                    BOOL willStop = (self->_bgTask != UIBackgroundTaskInvalid || self.bgProcessing != nil || self.bgRefreshing != nil);
                    if(willStop)
                    {
                        //notify about pending app freeze (don't queue this notification because it should be handled IMMEDIATELY and INLINE)
                        DDLogVerbose(@"Posting kMonalWillBeFreezed notification now...");
                        [[NSNotificationCenter defaultCenter] postNotificationName:kMonalWillBeFreezed object:nil];
                        //isaCloud C48: suspend the logger before ending the last task: the system may suspend us right away and the file logger flock()s the log file in the app group (0xdead10cc)
                        [HelperTools signalSuspension];
                    }
                    if(self->_bgTask != UIBackgroundTaskInvalid)
                    {
                        DDLogDebug(@"stopping UIKit _bgTask");
                        [HelperTools flushLogsWithTimeout:0.1];
                        UIBackgroundTaskIdentifier task = self->_bgTask;
                        self->_bgTask = UIBackgroundTaskInvalid;
                        [[UIApplication sharedApplication] endBackgroundTask:task];
                        stopped = YES;
                    }
                    if(self.bgProcessing != nil)
                    {
                        DDLogDebug(@"stopping backgroundProcessingTask");
                        [HelperTools flushLogsWithTimeout:0.1];
                        BGTask* task = self.bgProcessing;
                        self.bgProcessing = nil;
                        [task setTaskCompletedWithSuccess:YES];
                        stopped = YES;
                    }
                    if(self.bgRefreshing != nil)
                    {
                        DDLogDebug(@"stopping backgroundRefreshingTask");
                        [HelperTools flushLogsWithTimeout:0.1];
                        BGTask* task = self.bgRefreshing;
                        self.bgRefreshing = nil;
                        [task setTaskCompletedWithSuccess:YES];
                        stopped = YES;
                    }
                    if(!stopped)
                    {
                        DDLogError(@"no background tasks running, nothing to stop");
                        [HelperTools flushLogsWithTimeout:0.1];
                    }
                }];
            }
        }
    }
}

-(void) addBackgroundTask
{
    [HelperTools dispatchAsync:NO reentrantOnQueue:dispatch_get_main_queue() withBlock:^{
        [self updateBackgroundState];       //make sure we are in the correct state
        
        //don't start uikit bg task if it's already running
        if(self->_bgTask != UIBackgroundTaskInvalid)
            DDLogVerbose(@"Not starting UIKit background task, already running: %d", (int)self->_bgTask);
        else
        {
            DDLogInfo(@"Starting UIKit background task...");
            //indicate we want to do work even if the app is put into background
            self->_bgTask = [[UIApplication sharedApplication] beginBackgroundTaskWithExpirationHandler:^(void) {
                DDLogWarn(@"BG WAKE EXPIRING");
                [HelperTools flushLogsWithTimeout:0.1];
                [self updateBackgroundState];       //make sure we are in the correct state
                
                @synchronized(self) {
                    //ui background tasks expire at the same time as background processing/refreshing tasks
                    //--> we have to check if a background processing/refreshing task is running and don't disconnect, if so
                    BOOL stopped = NO;
                    //isaCloud C45: this warning only comes when nothing else keeps us running (BGTasks report an unlimited backgroundTimeRemaining),
                    //so a BGTask still registered here lost its own expiration warning (cancelled before its launch handler ran):
                    //complete it and shut down now, otherwise we would be suspended holding the MainApp lock (0xdead10cc)
                    if(self.bgProcessing != nil)
                    {
                        DDLogWarn(@"isaCloud C45: UIKit task expiring with a bg processing task still registered, completing it and shutting down");
                        BGTask* staleTask = self.bgProcessing;
                        self.bgProcessing = nil;
                        [staleTask setTaskCompletedWithSuccess:NO];
                    }
                    if(self.bgRefreshing != nil)
                    {
                        DDLogWarn(@"isaCloud C45: UIKit task expiring with a bg refreshing task still registered, completing it and shutting down");
                        BGTask* staleTask = self.bgRefreshing;
                        self.bgRefreshing = nil;
                        [staleTask setTaskCompletedWithSuccess:NO];
                    }
                    if(self.bgProcessing == nil && self.bgRefreshing == nil)
                    {
                        DDLogVerbose(@"Setting _shutdownPending to YES...");
                        self->_shutdownPending = YES;
                        DDLogDebug(@"self.bgProcessing == nil && self.bgRefreshing == nil --> disconnecting and ending background task");
                        
                        //this has to be before account disconnects, to detect which accounts are not idle (e.g. have a sync error)
                        [HelperTools updateSyncErrorsWithDeleteOnly:NO andWaitForCompletion:YES];
                        
                        //schedule a BGProcessingTaskRequest to process this further as soon as possible
                        //(if we end up here, the graceful shuttdown did not work out because we are not idle --> we need more cpu time)
                        [HelperTools scheduleBackgroundTask:YES];      //force as soon as possible
                        
                        //disconnect all accounts to prevent TCP buffer leaking
                        [xmpp isaCloudBeginShutdownAndWaitForTimeouts];     //isaCloud: C32, stops new timeout transactions before the disconnect
                        [[MLXMPPManager sharedInstance] disconnectAll];
                        
                        //notify about pending app freeze (don't queue this notification because it should be handled IMMEDIATELY and INLINE)
                        DDLogVerbose(@"Posting kMonalWillBeFreezed notification now...");
                        [[NSNotificationCenter defaultCenter] postNotificationName:kMonalWillBeFreezed object:nil];
                        
                        stopped = YES;
                    }
                    else
                        DDLogDebug(@"self.bgProcessing != nil || self.bgRefreshing != nil --> not disconnecting");
                    
                    //isaCloud C51: this is our last warning before the suspension: finish the push wakeups still pending too, otherwise
                    //their timers fire later and run a second shutdown with no task left (0xdead10cc in the C46 write barrier)
                    NSMutableArray* isaCloudPendingWakeupHandlers = [NSMutableArray new];
                    if(stopped && self->_wakeupCompletions.count > 0)
                    {
                        DDLogWarn(@"isaCloud C51: UIKit task expiring, finishing %lu pending wakeup(s): %@", (unsigned long)self->_wakeupCompletions.count, [self->_wakeupCompletions allKeys]);
                        for(NSString* wakeupId in [self->_wakeupCompletions allKeys])
                        {
                            NSDictionary* entry = self->_wakeupCompletions[wakeupId];
                            monal_void_block_t cancelTimer = entry[@"timer"];
                            if(cancelTimer != nil)
                                cancelTimer();
                            if(entry[@"handler"] != nil)
                                [isaCloudPendingWakeupHandlers addObject:entry[@"handler"]];
                        }
                        [self->_wakeupCompletions removeAllObjects];
                    }
                    DDLogDebug(@"stopping UIKit _bgTask");
                    [HelperTools flushLogsWithTimeout:0.1];
                    //isaCloud C48: suspend the logger before ending the last task (see checkIfBackgroundTaskIsStillNeeded)
                    if(stopped)
                        [HelperTools signalSuspension];
                    for(void (^handler)(UIBackgroundFetchResult) in isaCloudPendingWakeupHandlers)
                        handler(UIBackgroundFetchResultFailed);
                    UIBackgroundTaskIdentifier task = self->_bgTask;
                    self->_bgTask = UIBackgroundTaskInvalid;
                    [[UIApplication sharedApplication] endBackgroundTask:task];
                }
            }];
            //isaCloud: C30, records the stack of every thread if the main thread stops answering while this task runs
            [HelperTools isaCloudStartHangWatchdogWhile:^BOOL{
                return self->_bgTask != UIBackgroundTaskInvalid;
            }];
        }
    }];
}

-(void) handleBackgroundProcessingTask:(BGTask*) task
{
    //isaCloud: the push placeholder is also removed when we wake up in background, not only when the app opens (see HelperTools isaCloudPushPlaceholderContent)
    [HelperTools removeIsaCloudPushPlaceholdersAfter:0];
    DDLogInfo(@"RUNNING BGPROCESSING SETUP HANDLER");
    
    self.bgProcessing = task;
    weakify(task);
    task.expirationHandler = ^{
        strongify(task);
        DDLogWarn(@"*** BGPROCESSING EXPIRED ***");
        [HelperTools flushLogsWithTimeout:0.1];
        
        DDLogVerbose(@"Dispatching to main queue...");
        [self runOnMainQueue:^{
            if([NSThread isMainThread]) [self updateBackgroundState];       //make sure we are in the correct state (only the main thread may ask UIApplication)
            BOOL background = [HelperTools isInBackground];
            DDLogVerbose(@"Waiting for @synchronized(self)...");
            @synchronized(self) {
                //isaCloud C45: the UIKit task expiration may have completed this task already (see addBackgroundTask)
                if(task == nil || self.bgProcessing != task)
                {
                    DDLogInfo(@"isaCloud C45: bg processing task already finished elsewhere, ignoring its expiration");
                    return;
                }
                DDLogVerbose(@"Now entered @synchronized(self) block...");
                //ui background tasks expire at the same time as background fetching tasks
                //--> we have to check if an ui bg task is running and don't disconnect, if so
                BOOL stopped = NO;
                if(background && self->_voipProcessor.pendingCallsCount == 0 && self->_bgTask == UIBackgroundTaskInvalid)
                {
                    DDLogVerbose(@"Setting _shutdownPending to YES...");
                    self->_shutdownPending = YES;
                    DDLogDebug(@"_bgTask == UIBackgroundTaskInvalid --> disconnecting and ending background task");
                    
                    //this has to be before account disconnects, to detect which accounts are not idle (e.g. have a sync error)
                    [HelperTools updateSyncErrorsWithDeleteOnly:YES andWaitForCompletion:YES];
                    
                    //schedule a new BGProcessingTaskRequest to process this further as soon as possible
                    //(if we end up here, the graceful shuttdown did not work out because we are not idle --> we need more cpu time)
                    [HelperTools scheduleBackgroundTask:YES];      //force as soon as possible
                    
                    //disconnect all accounts to prevent TCP buffer leaking
                    [xmpp isaCloudBeginShutdownAndWaitForTimeouts];     //isaCloud: C32, stops new timeout transactions before the disconnect
                    [[MLXMPPManager sharedInstance] disconnectAll];
                    
                    //notify about pending app freeze (don't queue this notification because it should be handled IMMEDIATELY and INLINE)
                    DDLogVerbose(@"Posting kMonalWillBeFreezed notification now...");
                    [[NSNotificationCenter defaultCenter] postNotificationName:kMonalWillBeFreezed object:nil];
                    
                    stopped = YES;
                }
                else
                    DDLogDebug(@"!background || _bgTask != UIBackgroundTaskInvalid --> not disconnecting");
                
                DDLogDebug(@"stopping backgroundProcessingTask: %@", task);
                [HelperTools flushLogsWithTimeout:0.1];
                //isaCloud C48: suspend the logger before ending the last task (see checkIfBackgroundTaskIsStillNeeded)
                if(stopped)
                    [HelperTools signalSuspension];
                self.bgProcessing = nil;
                //only signal success, if we are not in background anymore (otherwise we *really* expired without being idle)
                [task setTaskCompletedWithSuccess:!background];
            }
        } withTimeout:1.0];
    };
    
    //isaCloud C45: the BGTask can be cancelled by the system before this handler even runs (its expiration warning is then lost),
    //so also hold a UIKit background task: its expiration handler is our last warning before the suspension and releases the MainApp lock
    DDLogInfo(@"isaCloud C45: starting UIKit background task alongside the bg processing task");
    [self addBackgroundTask];

    //only proceed with our BGTASK if the NotificationServiceExtension is not running
    [MLProcessLock lock];
    [[IPC sharedInstance] sendMessage:@"Monal.disconnectAll" withData:nil to:@"NotificationServiceExtension"];
    if([MLProcessLock checkRemoteRunning:@"NotificationServiceExtension"])
    {
        DDLogInfo(@"NotificationServiceExtension is running, waiting for its termination");
        [MLProcessLock waitForRemoteTermination:@"NotificationServiceExtension" withLoopHandler:^{
            [[IPC sharedInstance] sendMessage:@"Monal.disconnectAll" withData:nil to:@"NotificationServiceExtension"];
        }];
    }
    
    //we allow ui bgtasks alongside "modern" bgtasks to extend our runtime in case the "modern" background tasks only provde a few seconds of bgtime
//     if(self->_bgTask != UIBackgroundTaskInvalid)
//     {
//         DDLogDebug(@"stopping UIKit _bgTask, not needed when running a bg task");
//         [DDLog flushLog];
//         UIBackgroundTaskIdentifier task = self->_bgTask;
//         self->_bgTask = UIBackgroundTaskInvalid;
//         [[UIApplication sharedApplication] endBackgroundTask:task];
//     }
    
    if(self.bgRefreshing != nil)
    {
        DDLogDebug(@"stopping bg refreshing task, not needed when running a (longer running) bg processing task");
        [HelperTools flushLogsWithTimeout:0.1];
        BGTask* refreshingTask = self.bgRefreshing;
        self.bgRefreshing = nil;
        [refreshingTask setTaskCompletedWithSuccess:YES];
    }
    
    if(![[MLXMPPManager sharedInstance] hasConnectivity])
        DDLogError(@"BGTASK has *no* connectivity? That's strange!");
    
    [self startBackgroundTimer:[self getGracefulTimeoutFor:MLGracefulTimeoutTypeBGProcess]];
    @synchronized(self) {
        DDLogVerbose(@"Setting _shutdownPending to NO...");
        _shutdownPending = NO;
    }
    //don't use *self* connectIfNecessary, because we don't need an additional UIKit bg task, this one is already a bg task
    [[MLXMPPManager sharedInstance] connectIfNecessary];
    
    //request another execution in BGFETCH_DEFAULT_INTERVAL seconds
    [HelperTools scheduleBackgroundTask:NO];
    
    DDLogInfo(@"BGPROCESSING SETUP HANDLER COMPLETED SUCCESSFULLY...");
}

-(void) handleBackgroundRefreshingTask:(BGTask*) task
{
    //isaCloud: the push placeholder is also removed when we wake up in background, not only when the app opens (see HelperTools isaCloudPushPlaceholderContent)
    [HelperTools removeIsaCloudPushPlaceholdersAfter:0];
    DDLogInfo(@"RUNNING BGREFRESHING SETUP HANDLER");
    
    self.bgRefreshing = task;
    weakify(task);
    task.expirationHandler = ^{
        strongify(task);
        DDLogWarn(@"*** BGREFRESHING EXPIRED ***");
        [HelperTools flushLogsWithTimeout:0.1];
        
        DDLogVerbose(@"Dispatching to main queue...");
        [self runOnMainQueue:^{
            if([NSThread isMainThread]) [self updateBackgroundState];       //make sure we are in the correct state (only the main thread may ask UIApplication)
            BOOL background = [HelperTools isInBackground];
            DDLogVerbose(@"Waiting for @synchronized(self)...");
            @synchronized(self) {
                //isaCloud C45: the UIKit task expiration may have completed this task already (see addBackgroundTask)
                if(task == nil || self.bgRefreshing != task)
                {
                    DDLogInfo(@"isaCloud C45: bg refreshing task already finished elsewhere, ignoring its expiration");
                    return;
                }
                DDLogVerbose(@"Now entered @synchronized(self) block...");
                //ui background tasks expire at the same time as background fetching tasks
                //--> we have to check if an ui bg task is running and don't disconnect, if so
                BOOL stopped = NO;
                if(background && self->_voipProcessor.pendingCallsCount == 0 && self->_bgTask == UIBackgroundTaskInvalid)
                {
                    DDLogVerbose(@"Setting _shutdownPending to YES...");
                    self->_shutdownPending = YES;
                    DDLogDebug(@"_bgTask == UIBackgroundTaskInvalid --> disconnecting and ending background task");
                    
                    //this has to be before account disconnects, to detect which accounts are not idle (e.g. have a sync error)
                    [HelperTools updateSyncErrorsWithDeleteOnly:YES andWaitForCompletion:YES];
                    
                    //schedule a new BGProcessingTaskRequest to process this further as soon as possible
                    //(if we end up here, the graceful shuttdown did not work out because we are not idle --> we need more cpu time)
                    [HelperTools scheduleBackgroundTask:YES];      //force as soon as possible
                    
                    //disconnect all accounts to prevent TCP buffer leaking
                    [xmpp isaCloudBeginShutdownAndWaitForTimeouts];     //isaCloud: C32, stops new timeout transactions before the disconnect
                    [[MLXMPPManager sharedInstance] disconnectAll];
                    
                    //notify about pending app freeze (don't queue this notification because it should be handled IMMEDIATELY and INLINE)
                    DDLogVerbose(@"Posting kMonalWillBeFreezed notification now...");
                    [[NSNotificationCenter defaultCenter] postNotificationName:kMonalWillBeFreezed object:nil];
                    
                    stopped = YES;
                }
                else
                    DDLogDebug(@"!background || _bgTask != UIBackgroundTaskInvalid --> not disconnecting");
                
                DDLogDebug(@"stopping backgroundProcessingTask: %@", task);
                [HelperTools flushLogsWithTimeout:0.1];
                //isaCloud C48: suspend the logger before ending the last task (see checkIfBackgroundTaskIsStillNeeded)
                if(stopped)
                    [HelperTools signalSuspension];
                self.bgRefreshing = nil;
                //only signal success, if we are not in background anymore (otherwise we *really* expired without being idle)
                [task setTaskCompletedWithSuccess:!background];
            }
        } withTimeout:1.0];
    };
    
    //isaCloud C45: the BGTask can be cancelled by the system before this handler even runs (its expiration warning is then lost),
    //so also hold a UIKit background task: its expiration handler is our last warning before the suspension and releases the MainApp lock
    DDLogInfo(@"isaCloud C45: starting UIKit background task alongside the bg refreshing task");
    [self addBackgroundTask];

    //only proceed with our BGTASK if the NotificationServiceExtension is not running
    [MLProcessLock lock];
    [[IPC sharedInstance] sendMessage:@"Monal.disconnectAll" withData:nil to:@"NotificationServiceExtension"];
    if([MLProcessLock checkRemoteRunning:@"NotificationServiceExtension"])
    {
        DDLogInfo(@"NotificationServiceExtension is running, waiting for its termination");
        [MLProcessLock waitForRemoteTermination:@"NotificationServiceExtension" withLoopHandler:^{
            [[IPC sharedInstance] sendMessage:@"Monal.disconnectAll" withData:nil to:@"NotificationServiceExtension"];
        }];
    }
    
    //we allow ui bgtasks alongside "modern" bgtasks to extend our runtime in case the "modern" background tasks only provde a few seconds of bgtime
//     if(self->_bgTask != UIBackgroundTaskInvalid)
//     {
//         DDLogDebug(@"stopping UIKit _bgTask, not needed when running a bg task");
//         [DDLog flushLog];
//         UIBackgroundTaskIdentifier task = self->_bgTask;
//         self->_bgTask = UIBackgroundTaskInvalid;
//         [[UIApplication sharedApplication] endBackgroundTask:task];
//     }
    
    if(![[MLXMPPManager sharedInstance] hasConnectivity])
    {
        DDLogError(@"BGTASK has *no* connectivity? That's strange!");
    }
    
    [self startBackgroundTimer:[self getGracefulTimeoutFor:MLGracefulTimeoutTypeBGRefresh]];
    @synchronized(self) {
        DDLogVerbose(@"Setting _shutdownPending to NO...");
        _shutdownPending = NO;
    }
    //don't use *self* connectIfNecessary, because we don't need an additional UIKit bg task, this one is already a bg task
    [[MLXMPPManager sharedInstance] connectIfNecessary];
    
    //request another execution in BGFETCH_DEFAULT_INTERVAL seconds
    [HelperTools scheduleBackgroundTask:NO];
    
    DDLogInfo(@"BGREFRESHING SETUP HANDLER COMPLETED SUCCESSFULLY...");
}

-(void) configureBackgroundTasks
{
    [[BGTaskScheduler sharedScheduler] registerForTaskWithIdentifier:kBackgroundProcessingTask usingQueue:dispatch_get_main_queue() launchHandler:^(BGTask *task) {
        //resume logging and other core tasks
        [HelperTools signalResumption];
        [self updateBackgroundState];       //make sure we are in the correct state
        
        DDLogDebug(@"RUNNING BGPROCESSING LAUNCH HANDLER");
        DDLogInfo(@"BG time available: %f", [UIApplication sharedApplication].backgroundTimeRemaining);
        if(![HelperTools isInBackground])
        {
            DDLogDebug(@"Already in foreground, stopping bgtask");
            [task setTaskCompletedWithSuccess:YES];
            return;
        }
        @synchronized(self) {
            if(self.bgProcessing != nil)
            {
                DDLogDebug(@"Already running a bg processing task, stopping second bg processing task");
                [task setTaskCompletedWithSuccess:YES];
                return;
            }
        }
        [self handleBackgroundProcessingTask:task];
    }];
    
    [[BGTaskScheduler sharedScheduler] registerForTaskWithIdentifier:kBackgroundRefreshingTask usingQueue:dispatch_get_main_queue() launchHandler:^(BGTask *task) {
        //resume logging and other core tasks
        [HelperTools signalResumption];
        [self updateBackgroundState];       //make sure we are in the correct state
        
        DDLogDebug(@"RUNNING BGREFRESHING LAUNCH HANDLER");
        DDLogInfo(@"BG time available: %f", [UIApplication sharedApplication].backgroundTimeRemaining);
        if(![HelperTools isInBackground])
        {
            DDLogDebug(@"Already in foreground, stopping bgtask");
            [task setTaskCompletedWithSuccess:YES];
            return;
        }
        @synchronized(self) {
            if(self.bgProcessing != nil)
            {
                DDLogDebug(@"Already running bg processing task, stopping new bg refreshing task");
                [task setTaskCompletedWithSuccess:YES];
                return;
            }
        }
        @synchronized(self) {
            if(self.bgRefreshing != nil)
            {
                DDLogDebug(@"Already running a bg refreshing task, stopping second bg refreshing task");
                [task setTaskCompletedWithSuccess:YES];
                return;
            }
        }
        [self handleBackgroundRefreshingTask:task];
    }];
}

-(void) handleScheduleBackgroundTaskNotification:(NSNotification*) notification
{
    BOOL force = YES;
    if(notification.userInfo)
        force = [notification.userInfo[@"force"] boolValue];
    [HelperTools scheduleBackgroundTask:force];
}

-(void) connectIfNecessaryWithOptions:(NSDictionary*) options
{
    static NSUInteger applicationState;
    static monal_void_block_t cancelEmergencyTimer;
    static monal_void_block_t cancelCurrentTimer = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        applicationState = [UIApplication sharedApplication].applicationState;
        cancelEmergencyTimer = createTimer(16.0, (^{
            DDLogError(@"Emergency: crashlogs are still blocking connect after 16 seconds, connecting anyways!");
            if(cancelCurrentTimer != nil)
                cancelCurrentTimer();
            [MLXMPPManager sharedInstance].isConnectBlocked = NO;
            [[MLXMPPManager sharedInstance] connectIfNecessary];
        }));
    });
    //this method is called by didFinishLaunchingWithOptions: and our ipc handler (but this is currently unused)
    //we block the reconnect while the crash reports have not been processed yet, to avoid a crash loop preventing
    //the user from sending the crash report
    NSInteger count = [HelperTools pendingCrashreportCount];
    if(count > 0 && options == nil && applicationState != UIApplicationStateBackground)
    {
        [MLXMPPManager sharedInstance].isConnectBlocked = YES;
        DDLogWarn(@"Blocking connect of connectIfNecessary: crash reports still pending: %ld, retrying in 1 second...", count);
        cancelCurrentTimer = createTimer(1.0, (^{ [self connectIfNecessaryWithOptions:options]; }));
    }
    else
    {
        [MLXMPPManager sharedInstance].isConnectBlocked = NO;
        DDLogInfo(@"Now unblocking connect of connectIfNecessary (applicationState%@UIApplicationStateBackground, count=%ld, options=%@)...",
                    applicationState == UIApplicationStateBackground ? @"==" : @"!=",
                    count,
                    options
        );
        cancelEmergencyTimer();
    }
    [[MLXMPPManager sharedInstance] connectIfNecessary];
}

-(void) incomingWakeupWithCompletionHandler:(void (^)(UIBackgroundFetchResult result)) completionHandler
{
    //isaCloud: the push placeholder is also removed when we wake up in background, not only when the app opens (see HelperTools isaCloudPushPlaceholderContent)
    [HelperTools removeIsaCloudPushPlaceholdersAfter:0];
    //resume logging and other core tasks
    [HelperTools signalResumption];
    [self updateBackgroundState];       //make sure we are in the correct state
    
    if(![HelperTools isInBackground])
    {
        DDLogWarn(@"Ignoring incomingWakeupWithCompletionHandler: because app is in FG!");
        completionHandler(UIBackgroundFetchResultNoData);
        return;
    }
    //we need the wakeup completion handling even if a uikit bgtask or bgprocessing or bgrefreshing is running because we want to keep
    //the connection for a few seconds to allow message receipts to come in instead of triggering the appex
    
    NSString* completionId = [[NSUUID UUID] UUIDString];
    CFAbsoluteTime isaCloudWakeupStart = CFAbsoluteTimeGetCurrent();
    double isaCloudWakeupTimeout = [self getGracefulTimeoutFor:MLGracefulTimeoutTypeWakeup];
    DDLogInfo(@"got incomingWakeupWithCompletionHandler with ID %@", completionId);
    [HelperTools isaCloudSpin:@"background push woke the app (%@)", completionId];
    
    //isaCloud: C43, arm the timer before the work that can block (process lock, IPC write, waiting for the appex):
    //the iOS deadline is already running, so the timer must be able to shut us down even if that work takes long
    //register push completion handler and associated timer
    @synchronized(self) {
        _wakeupCompletions[completionId] = @{
            @"handler": completionHandler,
            @"timer": createTimer(isaCloudWakeupTimeout, (^{
                DDLogWarn(@"### Wakeup timer triggered for ID %@ ###", completionId);
                [self runOnMainQueue:^{
                    if([NSThread isMainThread]) [self updateBackgroundState];       //make sure we are in the correct state (only the main thread may ask UIApplication)
                    //isaCloud C51: the UIKit task expiration may already have finished this wakeup (it froze the app and called the
                    //completion handler): then there is nothing left to do
                    @synchronized(self) {
                        if(self->_wakeupCompletions[completionId] == nil)
                        {
                            DDLogInfo(@"isaCloud C51: wakeup %@ already finished by another path, timer does nothing", completionId);
                            return;
                        }
                    }
                    //isaCloud C51: read outside the @synchronized(self): signalSuspension holds its own lock while posting kMonalFrozen
                    BOOL isaCloudAlreadyFrozen = [HelperTools isAppSuspended];
                    //only state is read/written under the lock. Nothing that waits for the main thread (HelperTools, MLXMPPManager, NotificationCenter) may run while holding self
                    BOOL stopped = NO;
                    BOOL shouldDisconnect = NO;
                    @synchronized(self) {
                        DDLogInfo(@"Handling wakeup completion %@", completionId);
                        BOOL background = [HelperTools isInBackground];
                        
                        //we have to check if an ui bg task or background processing/refreshing task is running and don't disconnect, if so
                        if(isaCloudAlreadyFrozen)
                            DDLogInfo(@"isaCloud C51: wakeup %@ timer fired after another path already froze the app, only calling the completion handler", completionId);
                        else if(background && self->_voipProcessor.pendingCallsCount == 0 && self->_bgTask == UIBackgroundTaskInvalid && self.bgProcessing == nil && self.bgRefreshing == nil)
                        {
                            DDLogVerbose(@"Setting _shutdownPending to YES...");
                            self->_shutdownPending = YES;
                            DDLogDebug(@"background && _bgTask == UIBackgroundTaskInvalid && self.bgProcessing == nil && self.bgRefreshing == nil --> disconnecting and feeding wakeup completion");
                            shouldDisconnect = YES;
                        }
                        else
                            DDLogDebug(@"NOT (background && _bgTask == UIBackgroundTaskInvalid && self.bgProcessing == nil && self.bgRefreshing == nil) --> not disconnecting");
                    }
                    
                    if(shouldDisconnect)
                    {
                        //this has to be before account disconnects, to detect which accounts are/are not idle (e.g. don't have/have a sync error)
                        BOOL wasIdle = [[MLXMPPManager sharedInstance] allAccountsIdle] && [MLFiletransfer isIdle];
                        [HelperTools updateSyncErrorsWithDeleteOnly:NO andWaitForCompletion:YES];
                        
                        //isaCloud (C17): we left the lock above, so the state may have changed meanwhile (the app came to the foreground
                        //or a new wakeup registered its own timer and reconnected): check again right before disconnecting and freezing
                        BOOL stillShuttingDown = NO;
                        //isaCloud C51: read before the lock (see above), a freeze that happened meanwhile must not be repeated
                        BOOL isaCloudFrozenNow = [HelperTools isAppSuspended];
                        @synchronized(self) {
                            stillShuttingDown = self->_shutdownPending && [HelperTools isInBackground] && self->_wakeupCompletions.count == 1 && self->_wakeupCompletions[completionId] != nil && !isaCloudFrozenNow;
                        }
                        if(stillShuttingDown)
                        {
                            //schedule a new BGProcessingTaskRequest to process this further as soon as possible, if we are not idle
                            //(if we end up here, the graceful shuttdown did not work out because we are not idle --> we need more cpu time)
                            //isaCloud (C17): async, this block may run on a background thread while the main thread is busy
                            BOOL scheduleProcessing = !wasIdle;
                            [HelperTools dispatchAsync:YES reentrantOnQueue:dispatch_get_main_queue() withBlock:^{
                                [HelperTools scheduleBackgroundTask:scheduleProcessing];
                            }];
                            
                            //disconnect all accounts to prevent TCP buffer leaking
                            [xmpp isaCloudBeginShutdownAndWaitForTimeouts];     //isaCloud: C32, stops new timeout transactions before the disconnect
                            [[MLXMPPManager sharedInstance] disconnectAll];
                            
                            //notify about pending app freeze (don't queue this notification because it should be handled IMMEDIATELY and INLINE)
                            DDLogVerbose(@"Posting kMonalWillBeFreezed notification now...");
                            [[NSNotificationCenter defaultCenter] postNotificationName:kMonalWillBeFreezed object:nil];
                            
                            stopped = YES;
                        }
                        else
                            DDLogWarn(@"Wakeup %@: state changed while preparing the shutdown (foregrounded or new wakeup), not disconnecting", completionId);
                    }
                    
                    //call completion (should be done *after* the idle state check because it could freeze the app)
                    DDLogInfo(@"Calling wakeup completion handler...");
                    [HelperTools flushLogsWithTimeout:0.1];
                    //isaCloud C51: only the path that removes the entry calls the completion handler (the UIKit task expiration may have called it already)
                    BOOL isaCloudOwnsCompletion = NO;
                    @synchronized(self) {
                        isaCloudOwnsCompletion = self->_wakeupCompletions[completionId] != nil;
                        [self->_wakeupCompletions removeObjectForKey:completionId];
                    }
                    //isaCloud C48: suspend the logger before the completion handler ends the task (see checkIfBackgroundTaskIsStillNeeded)
                    if(stopped)
                        [HelperTools signalSuspension];
                    if(isaCloudOwnsCompletion)
                        completionHandler(UIBackgroundFetchResultFailed);
                    else
                        DDLogInfo(@"isaCloud C51: wakeup %@ completion handler already called by another path", completionId);
                    
                    //trigger disconnect if we are idle and no timer is blocking us now
                    BOOL needsCheck = NO;
                    @synchronized(self) {
                        needsCheck = self->_bgTask != UIBackgroundTaskInvalid || self.bgProcessing != nil || self.bgRefreshing != nil;
                    }
                    if(needsCheck)
                        dispatch_async(dispatch_get_main_queue(), ^{
                            [self checkIfBackgroundTaskIsStillNeeded];
                        });
                } withTimeout:1.0];
            }))
        };
        DDLogInfo(@"Added timer %@ to wakeup completion list...", completionId);
    }
    
    //isaCloud C47: iOS does not always give a silent push its ~30 s (on 08/12/2026 dasd ended the push activity at once and we were
    //suspended 0.35 s later holding the MainApp lock): hold a UIKit background task too, its expiration handler is our last warning
    //before the suspension and freezes the accounts, releasing the MainApp lock (same idea as C45 for the BGTasks)
    DDLogInfo(@"isaCloud C47: starting UIKit background task alongside the push wakeup %@", completionId);
    [self addBackgroundTask];

    //only proceed with handling wakeup if the NotificationServiceExtension is not running
    [MLProcessLock lock];
    [[IPC sharedInstance] sendMessage:@"Monal.disconnectAll" withData:nil to:@"NotificationServiceExtension"];
    if([MLProcessLock checkRemoteRunning:@"NotificationServiceExtension"])
    {
        DDLogInfo(@"NotificationServiceExtension is running, waiting for its termination");
        [MLProcessLock waitForRemoteTermination:@"NotificationServiceExtension" withLoopHandler:^{
            //isaCloud: C43, the wakeup timer may fire while we wait here (the sleep spins the main runloop): once it froze the app,
            //don't write to the IPC database anymore (an open write transaction in a suspended app is a 0xdead10cc)
            BOOL isaCloudWakeupDone = NO;
            @synchronized(self) {
                isaCloudWakeupDone = self->_wakeupCompletions[completionId] == nil && self->_shutdownPending;
            }
            if(!isaCloudWakeupDone)
                [[IPC sharedInstance] sendMessage:@"Monal.disconnectAll" withData:nil to:@"NotificationServiceExtension"];
        }];
    }
    
    //isaCloud: C43, the IPC write and the wait for the appex can take long when iOS starves us (seen 22 s while iOS installed app updates).
    //If the wakeup timer already shut us down, connecting now would leave a connection running in a frozen app (0xdead10cc on locks/MainApp).
    //If too little of the wakeup time is left, the connection can't do anything useful: let the timer do the shutdown.
    double isaCloudElapsed = CFAbsoluteTimeGetCurrent() - isaCloudWakeupStart;
    double isaCloudConnectDeadline = isaCloudWakeupTimeout - fmin(ISACLOUD_WAKEUP_MIN_CONNECT_TIME, isaCloudWakeupTimeout / 2.0);
    BOOL isaCloudSkipConnect = NO;
    @synchronized(self) {
        if(self->_wakeupCompletions[completionId] == nil && self->_shutdownPending)
        {
            DDLogWarn(@"isaCloud C43: wakeup %@ already completed by its timer after %.1fs, not connecting", completionId, isaCloudElapsed);
            isaCloudSkipConnect = YES;
        }
        else if(isaCloudElapsed > isaCloudConnectDeadline)
        {
            DDLogWarn(@"isaCloud C43: wakeup %@ needed %.1fs before connecting, too late to connect, leaving it to the wakeup timer", completionId, isaCloudElapsed);
            isaCloudSkipConnect = YES;
        }
    }
    if(isaCloudSkipConnect)
        return;
    DDLogInfo(@"isaCloud C43: wakeup %@ connecting after %.1fs", completionId, isaCloudElapsed);

    //don't use *self* connectIfNecessary] because we already have a background task here
    //that gets stopped once we call the completionHandler
    [[MLXMPPManager sharedInstance] connectIfNecessary];
}

-(void) updateBackgroundState
{
    [HelperTools dispatchAsync:NO reentrantOnQueue:dispatch_get_main_queue() withBlock:^{
        if([UIApplication sharedApplication].applicationState==UIApplicationStateBackground)
            [[MLXMPPManager sharedInstance] nowBackgrounded];
        else
            [[MLXMPPManager sharedInstance] nowForegrounded];
    }];
}

//isaCloud: runs block on the main queue like before, but never waits for the main queue longer than timeout seconds.
//The expiration handlers of our background tasks used to wait synchronously for the main thread. When the main thread was busy
//(hundreds of MUC presences updating the UI) the freeze never ran in time and iOS suspended us with an open write transaction (0xdead10cc,
//seen on 02/11/2026). If the main queue is too slow we run the block on the calling thread instead.
//NOTE: only the main thread may ask UIApplication for its state, so blocks must not do that when [NSThread isMainThread] is NO.
-(void) runOnMainQueue:(monal_void_block_t) block withTimeout:(NSTimeInterval) timeout
{
    if([NSThread isMainThread])
    {
        block();
        return;
    }
    __block BOOL started = NO;
    NSObject* lock = [NSObject new];
    dispatch_semaphore_t finished = dispatch_semaphore_create(0);
    monal_void_block_t runOnce = ^{
        BOOL first;
        @synchronized(lock) {
            first = !started;
            started = YES;
        }
        if(first)
            block();
        dispatch_semaphore_signal(finished);
    };
    dispatch_async(dispatch_get_main_queue(), runOnce);
    if(dispatch_semaphore_wait(finished, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(timeout * NSEC_PER_SEC))) != 0)
    {
        //the main queue did not run our block in time: take over, unless it has already started the block
        BOOL first;
        @synchronized(lock) {
            first = !started;
            started = YES;
        }
        if(first)
        {
            DDLogWarn(@"Main queue did not run our block within %.1f seconds, running it on this thread instead...", timeout);
            block();
        }
        else
            dispatch_semaphore_wait(finished, DISPATCH_TIME_FOREVER);       //main queue is already progressing, wait for it
    }
}

#pragma mark - share sheet added

//send all sharesheet outboxes (this method will be called by AppDelegate if opened via monalOpen:// url)
//isaCloud: a share opens the app before the account finished connecting, and the upload slot request then fails with
//"your account got disconnected while requesting upload slot" (seen on 28/10/2026, with a photo shared from Fotos).
//Wait for the account to be bound and for the upload service to be known, then upload; give up waiting after ~30 s and let
//the upload fail through the normal error path, so a really broken connection still tells the person what happened.
//isaCloud: a C function (not a block) so the retry does not capture itself, which the compiler flags as a retain cycle
static void waitForAccountConnectionPoll(xmpp* account, NSUInteger tries, dispatch_block_t block)
{
    BOOL ready = account.accountState >= kStateBound && account.connectionProperties.uploadServer != nil;
    if(ready)
    {
        block();
        return;
    }
    if(tries > 120)     //~30 s
    {
        DDLogWarn(@"Outbox: account %@ not ready for upload after 30 s, trying anyway", account.accountID);
        block();
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        waitForAccountConnectionPoll(account, tries + 1, block);
    });
}

-(void) waitForAccountConnection:(xmpp*) account then:(dispatch_block_t) block
{
    if(account.accountState >= kStateBound && account.connectionProperties.uploadServer != nil)
    {
        block();
        return;
    }
    DDLogInfo(@"Outbox: waiting for account %@ to be ready for upload (state %d)", account.accountID, (int)account.accountState);
    waitForAccountConnectionPoll(account, 0, block);
}

#pragma mark - isaCloud: photo reduction of the outbox

//isaCloud: the share extension does not reduce photos (its time and memory budget is tight), so the outbox does it here, with the same rule
//as any other photo (MLFiletransfer decides). The reduced copy is passed as the "file" argument of the upload handler (the caller's arguments win
//over the bound ones); the temporary copy and the reduced copy are removed when the upload is over, with or without error.
-(void) uploadOutboxPayload:(NSDictionary*) payload toAccount:(xmpp*) account encrypted:(BOOL) encrypted completion:(monal_upload_completion_t) completion
{
    MLHandler* handler = payload[@"data"];
    NSMutableDictionary* callerArgs = [NSMutableDictionary dictionaryWithDictionary:@{ $ID(account), $BOOL(encrypted), $ID(completion) }];
    NSString* originalFile = [handler boundArgumentForName:@"file"];
    NSString* filename = [handler boundArgumentForName:@"userFacingFilename"];
    if(![payload[@"type"] isEqualToString:@"image"] || ![originalFile isKindOfClass:[NSString class]] || ![filename isKindOfClass:[NSString class]] ||
        ![MLFiletransfer imageFileNeedsCompression:[NSURL fileURLWithPath:originalFile] asFilename:filename])
    {
        //nothing to reduce: upload exactly as before
        [handler callWithArguments:callerArgs];
        return;
    }

    //the reduction runs in the background, so keep the app running until the upload of the photo is over
    UIApplication* application = [UIApplication sharedApplication];
    __block UIBackgroundTaskIdentifier bgTask = UIBackgroundTaskInvalid;
    void (^endBackgroundTask)(void) = ^{
        @synchronized(self) {
            if(bgTask != UIBackgroundTaskInvalid)
            {
                [application endBackgroundTask:bgTask];
                bgTask = UIBackgroundTaskInvalid;
            }
        }
    };
    bgTask = [application beginBackgroundTaskWithName:@"isaCloud outbox photo" expirationHandler:^{
        DDLogWarn(@"Outbox photo: background time expiring");
        endBackgroundTask();
    }];

    NSURL* originalUrl = [NSURL fileURLWithPath:originalFile];
    [MLFiletransfer compressImageFileIfNeeded:originalUrl asFilename:filename completion:^(NSURL* resultUrl) {
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            if([resultUrl isEqual:originalUrl])
            {
                //not reduced (or the reduction failed): the original goes out as it is
                endBackgroundTask();
                [handler callWithArguments:@{ $ID(account), $BOOL(encrypted), $ID(completion) }];
                return;
            }
            NSString* resizedFolder = [resultUrl.path stringByDeletingLastPathComponent];
            callerArgs[@"file"] = resultUrl.path;
            callerArgs[@"completion"] = ^(NSString* url, NSString* mimeType, NSNumber* size, NSError* error) {
                //the temporary copy (tmp.*) and the reduced copy are ours: remove them now that the upload is over
                NSString* tmpResult = @"not a tmp file, kept";
                if([originalFile.lastPathComponent hasPrefix:@"tmp."])
                {
                    NSError* tmpError = nil;
                    tmpResult = [[NSFileManager defaultManager] removeItemAtPath:originalFile error:&tmpError] ? @"removed" : [NSString stringWithFormat:@"not removed: %@", tmpError.localizedDescription];
                }
                NSError* folderError = nil;
                NSString* folderResult = [[NSFileManager defaultManager] removeItemAtPath:resizedFolder error:&folderError] ? @"removed" : [NSString stringWithFormat:@"not removed: %@", folderError.localizedDescription];
                DDLogInfo(@"Outbox photo cleanup after upload (error: %@): temporary copy %@ %@, reduced folder %@ %@", error ? @"yes" : @"no", originalFile.lastPathComponent, tmpResult, resizedFolder.lastPathComponent, folderResult);
                endBackgroundTask();
                completion(url, mimeType, size, error);
            };
            [handler callWithArguments:callerArgs];
        });
    }];
}

//isaCloud: a shared video is the "audiovisual" type, or a "file" whose mimeType is a video (the same way the chat tells them apart)
-(BOOL) isaCloudPayloadIsVideo:(NSDictionary*) payload
{
    if([payload[@"type"] isEqualToString:@"audiovisual"])
        return YES;
    if(![payload[@"type"] isEqualToString:@"file"] || ![payload[@"data"] isKindOfClass:[MLHandler class]])
        return NO;
    NSString* mimeType = [(MLHandler*)payload[@"data"] boundArgumentForName:@"mimeType"];
    return [mimeType isKindOfClass:[NSString class]] && [mimeType hasPrefix:@"video/"];
}

//isaCloud: the reason ("over_server_limit") when a shared video must not be uploaded (its file size is above the server limit), nil otherwise. No 5-minute rule here: the gallery's rule belongs to its 480p conversion
-(NSString* _Nullable) isaCloudRefusalReasonForPayload:(NSDictionary*) payload toAccount:(xmpp*) account
{
    if(![self isaCloudPayloadIsVideo:payload])
        return nil;
    NSString* file = [(MLHandler*)payload[@"data"] boundArgumentForName:@"file"];
    if(![file isKindOfClass:[NSString class]])
        return nil;
    //isaCloud: a shared video goes up as it is (no 480p conversion), so the size that counts is the file's own size, not the gallery estimate
    NSInteger uploadSize = account.connectionProperties.uploadSize;
    if(uploadSize <= 0)
        return nil;
    NSNumber* fileSize = [[NSFileManager defaultManager] attributesOfItemAtPath:file error:nil][NSFileSize];
    if(fileSize != nil && fileSize.longLongValue > uploadSize)
        return @"over_server_limit";
    return nil;
}

//isaCloud: the notice for a video or file the server refuses for its size (limit 0 = unknown); same texts as the chat
-(NSString*) isaCloudLimitMessageForVideo:(BOOL) isVideo limit:(NSInteger) limit
{
    if(limit > 0)
    {
        NSString* limitText = [MLFiletransfer serverLimitTextForBytes:limit];
        if(isVideo)
            return [NSString stringWithFormat:NSLocalizedString(@"This video is larger than the server limit (%@).", @"alert when a shared video does not fit the upload limit of the server; %@ is the limit"), limitText];
        return [NSString stringWithFormat:NSLocalizedString(@"This file is larger than the server limit (%@).", @"alert when a shared file does not fit the upload limit of the server; %@ is the limit"), limitText];
    }
    if(isVideo)
        return NSLocalizedString(@"This video is larger than the server limit.", @"alert when a shared video does not fit the upload limit of the server and the limit is not known");
    return NSLocalizedString(@"This file is larger than the server limit.", @"alert when a shared file does not fit the upload limit of the server and the limit is not known");
}

//isaCloud: a size refused by the server (code 1, see xmpp.m) gets the limit text, because trying again does not help; other errors keep the technical text
-(NSString*) isaCloudUploadErrorMessage:(NSError*) error forVideo:(BOOL) isVideo account:(xmpp*) account
{
    if([error.domain isEqualToString:@"MonalError"] && error.code == 1)
        return [self isaCloudLimitMessageForVideo:isVideo limit:account.connectionProperties.uploadSize];
    return [NSString stringWithFormat:NSLocalizedString(@"Error: %@", @""), error];
}

-(void) sendAllOutboxes
{
    //delay outbox sending until we have an active chats ui
    if(self.activeChats == nil)
    {
        createQueuedTimer(0.5, dispatch_get_main_queue(), (^{
            [self sendAllOutboxes];
        }));
        return;
    }
    
    [(ActiveChatsViewController*)self.activeChats dismissCompleteViewChainWithAnimation:YES andCompletion:^{
        //open the destination chat only once
        for(NSDictionary* payload in [[DataLayer sharedInstance] getShareSheetPayload])
        {
            DDLogInfo(@"Sending outbox entry: %@", payload);
            xmpp* account = [[MLXMPPManager sharedInstance] getEnabledAccountForID:payload[@"account_id"]];
            if(account == nil)
            {
                UIAlertController* messageAlert = [UIAlertController alertControllerWithTitle:NSLocalizedString(@"Sharing failed", @"") message:[NSString stringWithFormat:NSLocalizedString(@"Cannot share something with disabled/deleted account, destination: %@, internal account id: %@", @""), payload[@"recipient"], payload[@"account_id"]] preferredStyle:UIAlertControllerStyleAlert];
                [messageAlert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"Close", @"") style:UIAlertActionStyleCancel handler:^(UIAlertAction* action __unused) {
                }]];
                [self.activeChats presentViewController:messageAlert animated:YES completion:nil];
                [[DataLayer sharedInstance] deleteShareSheetPayloadWithId:payload[@"id"]];
                continue;
            }
            MLContact* contact = [MLContact createContactFromJid:payload[@"recipient"] andAccountID:account.accountID];
            
            monal_id_block_t cleanup = ^(NSDictionary* payload) {
                [[DataLayer sharedInstance] deleteShareSheetPayloadWithId:payload[@"id"]];
                [[MLNotificationQueue currentQueue] postNotificationName:kMonalRefresh object:nil userInfo:nil];
                if(self.activeChats.currentChatView != nil)
                {
                    [self.activeChats.currentChatView scrollToBottomAnimated:NO];
                    [self.activeChats.currentChatView hideUploadHUD];
                }
                [[MLNotificationQueue currentQueue] postNotificationName:kMonalShareOutboxUpdate object:nil userInfo:@{@"contact": contact, @"uploading": @NO}];
                //send next item (if there is one left)
                [self sendAllOutboxes];
            };
            
            monal_id_block_t sendItem = ^(id dummy __unused){
                BOOL encrypted = [[DataLayer sharedInstance] shouldEncryptForJid:contact.contactJid andAccountID:contact.accountID];
                NSDictionary* mapping = @{
                    @"text": kMessageTypeText,
                    @"url": kMessageTypeUrl,
                    @"geo": kMessageTypeGeo,
                    @"image": kMessageTypeFiletransfer,
                    @"file": kMessageTypeFiletransfer,
                    @"contact":kMessageTypeFiletransfer,
                    @"audiovisual":kMessageTypeFiletransfer,
                };
                NSString* messageType = mapping[nilDefault(payload[@"type"], @"<type key not present>")];

                if(!messageType)
                    unreachable(@"Outbox payload type unknown", payload);
                else if(![messageType isEqual:kMessageTypeFiletransfer])
                {
                    //the payload type is either "text", "url" or "geo"
                    MLMessage* newMLMessage = [[MLXMPPManager sharedInstance] sendMessageAndAddToHistory:payload[@"data"] havingType:messageType toContact:contact isEncrypted:encrypted uploadInfo:nil];
                    if(newMLMessage)
                        DDLogInfo(@"SHARESHEET_SEND_DATA success=YES, account=%@, messageIdSentObject=%@", account.accountID, newMLMessage.messageDBId);
                    else
                        DDLogInfo(@"SHARESHEET_SEND_DATA success=NO, account=%@", account.accountID);

                    if(newMLMessage)
                        [[MLNotificationQueue currentQueue] postNotificationName:kMonalShareOutboxUpdate object:nil userInfo:@{@"contact": contact, @"message": newMLMessage}];
                    cleanup(payload);
                }
                else
                {
                    //the payload type is either "image", "file", "contact" or "audiovisual"
                    DDLogInfo(@"Got %@ upload: %@", payload[@"type"], payload[@"data"]);
                    [self.activeChats.currentChatView showUploadHUD];
                    [[MLNotificationQueue currentQueue] postNotificationName:kMonalShareOutboxUpdate object:nil userInfo:@{@"contact": contact, @"uploading": @YES}];
                    [self waitForAccountConnection:account then:^{
                    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
                        //isaCloud: a video that does not fit the server limit is not uploaded (its file size, as it goes up)
                        NSString* refusalReason = [self isaCloudRefusalReasonForPayload:payload toAccount:account];
                        if(refusalReason != nil)
                        {
                            DDLogInfo(@"Shared video not uploaded, reason %@", refusalReason);
                            NSMutableDictionary* payloadCopy = [NSMutableDictionary dictionaryWithDictionary:payload];
                            dispatch_async(dispatch_get_main_queue(), ^{
                                cleanup(payloadCopy);
                                NSString* message = [self isaCloudLimitMessageForVideo:YES limit:account.connectionProperties.uploadSize];
                                UIAlertController* messageAlert = [UIAlertController alertControllerWithTitle:NSLocalizedString(@"Failed to share file", @"") message:message preferredStyle:UIAlertControllerStyleAlert];
                                [messageAlert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"Close", @"") style:UIAlertActionStyleCancel handler:^(UIAlertAction* action __unused) {
                                }]];
                                [self.activeChats presentViewController:messageAlert animated:YES completion:nil];
                            });
                            return;
                        }
                        [self uploadOutboxPayload:payload toAccount:account encrypted:encrypted completion:(^(NSString* url, NSString* mimeType, NSNumber* size, NSError* error) {
                            dispatch_async(dispatch_get_main_queue(), ^{
                                if(error != nil)
                                {
                                    DDLogError(@"Failed to upload outbox file: %@", error);
                                    NSMutableDictionary* payloadCopy = [NSMutableDictionary dictionaryWithDictionary:payload];
                                    cleanup(payloadCopy);

                                    //isaCloud: the message of a size refused by the server is the limit (see isaCloudUploadErrorMessage:forVideo:account:)
                                    UIAlertController* messageAlert = [UIAlertController alertControllerWithTitle:NSLocalizedString(@"Failed to share file", @"") message:[self isaCloudUploadErrorMessage:error forVideo:[self isaCloudPayloadIsVideo:payload] account:account] preferredStyle:UIAlertControllerStyleAlert];
                                    [messageAlert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"Close", @"") style:UIAlertActionStyleCancel handler:^(UIAlertAction* action __unused) {
                                    }]];
                                    [self.activeChats presentViewController:messageAlert animated:YES completion:nil];
                                }
                                else
                                {
                                    MLMessage* newMLMessage = [[MLXMPPManager sharedInstance] sendMessageAndAddToHistory:url havingType:messageType toContact:contact isEncrypted:encrypted uploadInfo:@{@"mimeType": mimeType, @"size": size}];
                                    if(newMLMessage)
                                        DDLogInfo(@"SHARESHEET_SEND_DATA success=YES, account=%@, messageIdSentObject=%@", account.accountID, newMLMessage.messageDBId);
                                    else
                                        DDLogInfo(@"SHARESHEET_SEND_DATA success=NO, account=%@", account.accountID);

                                    if(newMLMessage)
                                        [[MLNotificationQueue currentQueue] postNotificationName:kMonalShareOutboxUpdate object:nil userInfo:@{@"contact": contact, @"message": newMLMessage}];
                                    cleanup(payload);
                                }
                            });
                        })];
                    });
                    }];
                }
            };
            
            DDLogVerbose(@"Trying to open chat of outbox receiver: %@", contact);
            [[DataLayer sharedInstance] addActiveBuddies:contact.contactJid forAccount:contact.accountID];
            //don't use [self openChatOfContact:withCompletion:] because it's asynchronous and can only handle one contact at a time (e.g. until the asynchronous execution finished)
            //we can invoke the activeChats interface directly instead, because we already did the necessary preparations ourselves
            [(ActiveChatsViewController*)self.activeChats presentChatWithContact:contact andCompletion:sendItem];
            
            //only send one item at a time (this method will be invoked again when sending completed)
            break;
        }
    }];
}

@end
