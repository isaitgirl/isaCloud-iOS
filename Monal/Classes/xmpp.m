//
//  xmpp.m
//  Monal
//
//  Created by Anurodh Pokharel on 6/29/13.
//
//

#import <stdint.h>
#include <os/proc.h>

#import <CommonCrypto/CommonCrypto.h>
#import <CFNetwork/CFSocketStream.h>
#import <Security/SecureTransport.h>

#import <monalxmpp/monalxmpp-Swift.h>
#import <monalxmpp/xmpp.h>
#import "MLDNSLookup.h"
#import <monalxmpp/MLSignalStore.h>
#import <monalxmpp/MLPubSub.h>
#import <monalxmpp/MLOMEMO.h>

#import <monalxmpp/MLStream.h>
#import <monalxmpp/MLDelayedDealloc.h>
#import <monalxmpp/MLProcessLock.h>
#import <monalxmpp/DataLayer.h>
#import <monalxmpp/HelperTools.h>
#import <monalxmpp/MLXMPPManager.h>
#import <monalxmpp/MLConnectTiming.h>      //isaCloud: medição do tempo de cada conexão (só observa)
#import <monalxmpp/MLNotificationQueue.h>
#import <monalxmpp/SCRAM.h>
#import <monalxmpp/HT.h>
#import <monalxmpp/MLImageManager.h>
#import <monalxmpp/MLFileTransfer.h>      //isaCloud: <file-sharing/> of a sticker (XEP-0449), see sendMessage:... below

//XMPP objects
#import "MLBasePaser.h"
#import <monalxmpp/MLXMLNode.h>
#import <monalxmpp/XMPPStanza.h>
#import <monalxmpp/XMPPDataForm.h>
#import "XMPPIQ.h"
#import <monalxmpp/XMPPPresence.h>
#import "XMPPMessage.h"

//processors
#import "MLMessageProcessor.h"
#import "MLIQProcessor.h"
#import <monalxmpp/MLPubSubProcessor.h>
#import <monalxmpp/MLMucProcessor.h>

#import "MLHTTPRequest.h"
#import "AESGcm.h"

@import AVFoundation;
@import SAMKeychain;

#define kInputChunkSize 4096

//monal version 7.x, state counter: 020
#define STATE_VERSION 7020
#define CONNECT_TIMEOUT 12.0
#define IQ_TIMEOUT 60.0
NSString* const kQueueID = @"queueID";
NSString* const kStanza = @"stanza";

//use a dedicated scheme for thread local storage dict entries
#define kDebugPersistStateTriggers  @"im.monal:xmpp.m|debugPersistStateTriggers"
#define kPersistStateTriggersAdded  @"im.monal:xmpp.m|persistStateTriggerAdded"

static NSRegularExpression* fastTokenRemovalRegex;

@interface MLPubSub ()
-(id) initWithAccount:(xmpp*) account;
-(NSDictionary*) getInternalData;
-(void) setInternalData:(NSDictionary*) data;
-(void) invalidateQueue;
-(void) handleHeadlineMessage:(XMPPMessage*) messageNode;
@end

@interface MLMucProcessor ()
-(id) initWithAccount:(xmpp*) account;
-(NSDictionary*) getInternalState;
-(void) setInternalState:(NSDictionary*) state;
@end


@interface xmpp()
{
    //network (stream) related stuff
    NSMutableArray* _outputQueue;
    dispatch_queue_t _xmlParserFeedingQueue;
    // buffer for stanzas we can not (completely) write to the tcp socket
    BOOL _streamHasSpace;

    //parser and queue related stuff
    MLBasePaser* _baseParserDelegate;
    NSOperationQueue* _parseQueue;
    NSOperationQueue* _receiveQueue;
    NSOperationQueue* _sendQueue;

    //does not reset at disconnect
    BOOL _loggedInOnce;
    BOOL _isCSIActive;
    BOOL _isaCloudMucLightEnablePending;     //isaCloud muc-light: an enable list is waiting for its one second (memory only)
    BOOL _isaCloudCirclesRefreshing;         //isaCloud circles: a read of our circles is on its way (memory only)
    BOOL _isaCloudCirclesRefreshAgain;       //isaCloud circles: a change came during that read, read once more when it ends (memory only)
    
    //internal handlers and flags
    monal_void_block_t _pingDelayTimer;
    NSMutableArray* _timersToCancelOnDisconnect;
    NSMutableArray* _smacksAckHandler;
    NSMutableDictionary* _iqHandlers;
    NSMutableArray* _reconnectionHandlers;
    NSMutableSet* _runningCapsQueries;
    NSMutableDictionary* _runningMamQueries;
    BOOL _SRVDiscoveryDone;
    BOOL _startTLSComplete;
    BOOL _catchupDone;
    //isaCloud: throttled state saves during catchup (see isaCloudPersistStateThrottled)
    NSObject* _isaCloudPersistLock;
    //isaCloud: a resumed session never repeats disco, so a session whose disco did not finish is dropped once per process (one xmpp object per account, see isaCloudDropResumeIfDiscoIncomplete)
    BOOL _isaCloudDroppedResumeForDisco;
    CFAbsoluteTime _isaCloudLastPersist;
    BOOL _isaCloudPersistPending;
    BOOL _isaCloudPersistTimerScheduled;
    //isaCloud SPIN: measures the incoming backlog, state saves and how long our own iqs/messages wait for an answer
    NSMutableDictionary* _isaCloudSentAt;
    NSUInteger _isaCloudSpinStanzas;
    NSUInteger _isaCloudSpinPresences;
    NSUInteger _isaCloudSpinSaves;
    NSUInteger _isaCloudSpinSkipped;
    double _isaCloudSpinTotalMs;
    double _isaCloudSpinMaxMs;
    CFAbsoluteTime _isaCloudSpinWindowStart;
    CFAbsoluteTime _isaCloudBacklogStart;
    NSUInteger _isaCloudBacklogStanzas;
    BOOL _isaCloudFediverseRawOpen;         //isaCloud fediverse: the raw log is in the middle of an answer of the feature (only used on _xmlParserFeedingQueue)
    NSUInteger _isaCloudBacklogMax;
    BOOL _isaCloudThrottleActive;
    double _reconnectBackoffTime;
    BOOL _reconnectInProgress;
    BOOL _disconnectInProgres;
    NSObject* _stateLockObject;     //only used for @synchronized() blocks
    BOOL _lastIdleState;
    MLConnectTiming* _connectTiming;       //isaCloud: tentativa de conexão em medição (só observa)
    NSMutableDictionary* _mamPageArrays;
    NSString* _internalID;
    NSString* _logtag;
    NSMutableDictionary* _mdsData;
    
    //registration related stuff
    BOOL _registration;
    BOOL _registrationSubmission;
    NSString* _registrationToken;
    xmppDataCompletion _regFormCompletion;
    xmppCompletion _regFormErrorCompletion;
    xmppCompletion _regFormSubmitCompletion;
    
    //pipelining related stuff
    xmppPipeliningState _pipeliningState;
    
    //scram related stuff
    SCRAM* _scramHandler;
    HT* _htHandler;
    NSSet* _supportedSaslMechanisms;
    NSSet* _supportedFastMechanisms;
    NSSet* _supportedBin2InlinedFeatures;
    NSSet* _supportedChannelBindings;
    monal_void_block_t _blockToCallOnTCPOpen;
    NSString* _upgradeTask;
    NSString* _fastTokenRequested;
    BOOL _fast_used;
    
    //catchup statistics
    uint32_t _catchupStanzaCounter;
    NSDate* _catchupStartTime;
}

@property (nonatomic, assign) BOOL smacksRequestInFlight;

@property (nonatomic, assign) BOOL resuming;
@property (nonatomic, assign) BOOL smacksResumeInlined;
@property (atomic, strong) NSString* streamID;
@property (nonatomic, assign) BOOL isDoingFullReconnect;
@property (nonatomic, assign) BOOL bind2Inlined;

/**
 Array of NSDictionary with stanzas that have not been acked.
 NSDictionary {queueID, stanza}
 */
@property (atomic, strong) NSMutableArray* unAckedStanzas;

//these all need to be atomic to not fall into an "asm load -> arc free -> use-after-free pointer usage" race condition
@property (atomic, strong) MLDelayableTimer* delayedRealSessionInitTimer;
@property (atomic, strong) MLDelayableTimer* loginTimer;
@property (atomic, strong) MLDelayableTimer* pingTimer;
@property (atomic, strong) MLDelayableTimer* reconnectTimer;
@property (atomic, strong) NSMutableDictionary* inCatchup;
@property (atomic, strong) NSInputStream* iStream;
@property (atomic, strong) NSOutputStream* oStream;
@property (atomic, strong) XmlParserBridge* xmlParser;
@property (atomic, strong) NSDate* lastInteractionDate;
@property (atomic, strong) MLXMLNode* cachedStreamFeaturesBeforeAuth;
@property (atomic, strong) MLXMLNode* cachedStreamFeaturesAfterAuth;

@end

//isaCloud: C32, held while updateIqHandlerTimeouts writes its transaction; the shutdown waits for it (isaCloudBeginShutdownAndWaitForTimeouts)
static NSLock* _isaCloudTimeoutsLock = nil;

static NSLock* isaCloudTimeoutsLock(void)
{
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        _isaCloudTimeoutsLock = [NSLock new];
    });
    return _isaCloudTimeoutsLock;
}

@implementation xmpp

+(void) isaCloudBeginShutdownAndWaitForTimeouts
{
    //from now on updateIqHandlerTimeouts does not open a transaction
    [HelperTools isaCloudSetShuttingDown:YES];
    //a transaction that is already running holds the lock: wait for it, but not more than 1 s
    NSLock* lock = isaCloudTimeoutsLock();
    if([lock lockBeforeDate:[NSDate dateWithTimeIntervalSinceNow:1.0]])
        [lock unlock];
    else
        DDLogWarn(@"isaCloud C32: timeout transaction still running after 1 s, continuing shutdown");
}

+(void) initialize
{
    fastTokenRemovalRegex = [NSRegularExpression regularExpressionWithPattern:@"<token\\b(?=[^>]*\\bxmlns=['\"]urn:xmpp:fast:0['\"])\\b[^>]*/>" options:NSRegularExpressionCaseInsensitive error:nil];
}

-(id) initWithServer:(nonnull MLXMPPServer*) server andIdentity:(nonnull MLXMPPIdentity*) identity andAccountID:(NSNumber*) accountID
{
    //initialize ivars depending on provided arguments
    self = [super init];
    u_int32_t i = arc4random();
    _internalID = [HelperTools hexadecimalString:[NSData dataWithBytes: &i length: sizeof(i)]];
    _logtag = [NSString stringWithFormat:@"[%@:%@]", accountID, _internalID];
    DDLogVerbose(@"Creating account %@ with id %@", accountID, _internalID);
    self.accountID = accountID;
    self.connectionProperties = [[MLXMPPConnection alloc] initWithServer:server andIdentity:identity];
    
    //setup all other ivars
    [self setupObjects];
    
    // don't init omemo on ibr account creation
    if(accountID.intValue >= 0)
        self.omemo = [[MLOMEMO alloc] initWithAccount:self];
    
    //read persisted state to make sure we never operate stateless
    //WARNING: pubsub node registrations should only be made *after* the first readState call
    [self readState];
    
    //register devicelist and notification handler (MUST be done *after* reading state)
    //[self readState] needs a valid self.omemo to load omemo state,
    //but [self.omemo activate] needs a valid pubsub node registration loaded by [self readState]
    //--> split "init" method into "init" and "activate" methods
    if(self.omemo)
        [self.omemo activate];
    
    //we want to get automatic avatar updates (XEP-0084)
    [self.pubsub registerForNode:@"urn:xmpp:avatar:metadata" withHandler:$newHandler(MLPubSubProcessor, avatarHandler)];
    
    //we want to get automatic roster name updates (XEP-0172)
    [self.pubsub registerForNode:@"http://jabber.org/protocol/nick" withHandler:$newHandler(MLPubSubProcessor, rosterNameHandler)];
    
    //we want to get automatic bookmarks2 updates (XEP-0402)    
    [self.pubsub registerForNode:@"urn:xmpp:bookmarks:1" withHandler:$newHandler(MLPubSubProcessor, bookmarks2Handler)];
    
    //we support mds
    [self.pubsub registerForNode:@"urn:xmpp:mds:displayed:0" withHandler:$newHandler(MLPubSubProcessor, mdsHandler)];
    
    return self;
}

-(void) setupObjects
{
    //initialize _capsIdentity, _capsFeatures and _capsHash
    _capsIdentity = [[MLXMLNode alloc] initWithElement:@"identity" withAttributes:@{
        @"category": @"client",
#if TARGET_OS_MACCATALYST
        @"type": @"pc",
#else
        @"type": @"phone",
#endif
        @"name": @"isaCloud",
    } andChildren:@[] andData:nil];
    _capsFeatures = [HelperTools getOwnFeatureSet];
    NSString* client = [NSString stringWithFormat:@"%@/%@//%@", [_capsIdentity findFirst:@"/@category"], [_capsIdentity findFirst:@"/@type"], [_capsIdentity findFirst:@"/@name"]];
    [self setCapsHash:[HelperTools getEntityCapsHashForIdentities:@[client] andFeatures:_capsFeatures andForms:@[]]];
    
    //init pubsub as early as possible to allow other classes or other parts of this file to register pubsub nodes they are interested in
    self.pubsub = [[MLPubSub alloc] initWithAccount:self];
    
    //init muc processor
    self.mucProcessor = [[MLMucProcessor alloc] initWithAccount:self];
    
    _stateLockObject = [NSObject new];
    _isaCloudPersistLock = [NSObject new];
    _isaCloudLastPersist = 0;
    _isaCloudPersistPending = NO;
    _isaCloudPersistTimerScheduled = NO;
    _isaCloudSentAt = [NSMutableDictionary new];
    _isaCloudSpinWindowStart = 0;
    _isaCloudBacklogStart = 0;
    _isaCloudThrottleActive = NO;
    [self initSM3];
    self.isDoingFullReconnect = YES;
    
    _accountState = kStateLoggedOut;
    _registration = NO;
    _registrationSubmission = NO;
    _startTLSComplete = NO;
    _catchupDone = NO;
    _reconnectInProgress = NO;
    _disconnectInProgres = NO;
    _lastIdleState = NO;
    _outputQueue = [NSMutableArray new];
    _iqHandlers = [NSMutableDictionary new];
    _reconnectionHandlers = [NSMutableArray new];
    _mamPageArrays = [NSMutableDictionary new];
    _runningCapsQueries = [NSMutableSet new];
    _runningMamQueries = [NSMutableDictionary new];
    self.inCatchup = [NSMutableDictionary new];
    _mdsData = [NSMutableDictionary new];
    [self resetAuthPipelining];
    _timersToCancelOnDisconnect = [NSMutableArray new];
    _supportedSaslMechanisms = [NSSet new];
    _supportedFastMechanisms = [NSSet new];
    _supportedBin2InlinedFeatures = [NSSet new];
    _supportedChannelBindings = [NSSet new];

    _SRVDiscoveryDone = NO;
    _discoveredServersList = [NSMutableArray new];
    if(!_usableServersList)
        _usableServersList = [NSMutableArray new];
    _reconnectBackoffTime = 0;
    
    //do the stanza parsing in the low priority (=utility) global queue
    _xmlParserFeedingQueue = dispatch_queue_create_with_target([NSString stringWithFormat:@"im.monal.xmlparser%@", self->_logtag].UTF8String, DISPATCH_QUEUE_SERIAL, dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0));
    _parseQueue = [NSOperationQueue new];
    _parseQueue.name = [NSString stringWithFormat:@"parseQueue[%@:%@]", self.accountID, _internalID];
    _parseQueue.qualityOfService = NSQualityOfServiceUtility;
    _parseQueue.maxConcurrentOperationCount = 1;
    [_parseQueue addObserver:self forKeyPath:@"operationCount" options:NSKeyValueObservingOptionNew context:nil];
    
    _receiveQueue = [NSOperationQueue new];
    _receiveQueue.name = [NSString stringWithFormat:@"receiveQueue[%@:%@]", self.accountID, _internalID];
    _receiveQueue.qualityOfService = NSQualityOfServiceUserInitiated;
    _receiveQueue.maxConcurrentOperationCount = 1;
    [_receiveQueue addObserver:self forKeyPath:@"operationCount" options:NSKeyValueObservingOptionNew context:nil];

    _sendQueue = [NSOperationQueue new];
    _sendQueue.name = [NSString stringWithFormat:@"sendQueue[%@:%@]", self.accountID, _internalID];
    _sendQueue.qualityOfService = NSQualityOfServiceUserInitiated;
    _sendQueue.maxConcurrentOperationCount = 1;
    [_sendQueue addObserver:self forKeyPath:@"operationCount" options:NSKeyValueObservingOptionNew context:nil];
    
    _isCSIActive = YES;         //default value is yes if no csi state was set yet
    if([HelperTools isAppExtension])
    {
        DDLogVerbose(@"Called from extension: CSI inactive");
        _isCSIActive = NO;        //we are always inactive when called from an extension
    }
    else if([HelperTools isInBackground])
    {
        DDLogVerbose(@"Called in background: CSI inactive");
        _isCSIActive = NO;
    }
    self.lastInteractionDate = [NSDate date];     //better default than 1970
    
    self.statusMessage = @"";
}

-(void) dealloc
{
    DDLogInfo(@"Deallocating account %@ object %@", self.accountID, self);
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_parseQueue removeObserver:self forKeyPath:@"operationCount"];
    [_receiveQueue removeObserver:self forKeyPath:@"operationCount"];
    [_sendQueue removeObserver:self forKeyPath:@"operationCount"];
    [_parseQueue cancelAllOperations];
    [_receiveQueue cancelAllOperations];
    [_sendQueue cancelAllOperations];
    DDLogInfo(@"Done deallocating account %@ object %@", self.accountID, self);
}

-(void) resetAuthPipelining
{
    _pipeliningState = kPipelinedNothing;
    self.cachedStreamFeaturesBeforeAuth = nil;
    self.cachedStreamFeaturesAfterAuth = nil;
}

-(MLContact*) contact
{
    return [MLContact createContactFromJid:self.connectionProperties.identity.jid andAccountID:self.accountID];
}

-(void) setCapsHash:(NSString* _Nonnull) hash
{
    //check if the hash has changed and broadcast a new presence after updating the property
    if(![hash isEqualToString:_capsHash])
    {
        DDLogInfo(@"New caps hash: %@", hash);
        _capsHash = hash;
        //broadcast new version hash (will be ignored if we are not bound)
        if(_accountState >= kStateInitStarted)
            [self sendPresence];
    }
}

-(void) setPubSubNotificationsForNodes:(NSArray* _Nonnull) nodes persistState:(BOOL) persistState
{
    NSString* client = [NSString stringWithFormat:@"%@/%@//%@", [_capsIdentity findFirst:@"/@category"], [_capsIdentity findFirst:@"/@type"], [_capsIdentity findFirst:@"/@name"]];
    NSMutableSet* featuresSet = [[NSMutableSet alloc] initWithSet:[HelperTools getOwnFeatureSet]];
    for(NSString* pubsubNode in nodes)
    {
        DDLogInfo(@"Added additional caps feature for pubsub node: %@", pubsubNode);
        [featuresSet addObject:[NSString stringWithFormat:@"%@+notify", pubsubNode]];
    }
    _capsFeatures = featuresSet;
    [self setCapsHash:[HelperTools getEntityCapsHashForIdentities:@[client] andFeatures:_capsFeatures andForms:@[]]];
    
    //persist this new state if the pubsub implementation tells us to
    if(persistState)
        [self persistState];
}

-(void) postError:(NSString*) message withIsSevere:(BOOL) isSevere
{
    // Do not show "Connection refused" message and other errors occuring before we are in kStateHasStream, if we still have more SRV records to try
    if([_usableServersList count] == 0 || _accountState >= kStateHasStream)
        [HelperTools postError:message withNode:nil andAccount:self andIsSevere:isSevere];
}

-(void) invalidXMLError
{
    DDLogError(@"Server returned invalid xml!");
    DDLogDebug(@"Setting _pipeliningState to kPipelinedNothing and clearing self.cachedStreamFeaturesBeforeAuth and self.cachedStreamFeaturesAfterAuth...");
    [self resetAuthPipelining];
    [self postError:NSLocalizedString(@"Server returned invalid xml!", @"") withIsSevere:NO];
    [self reconnect];
    return;
}

-(void) dispatchOnReceiveQueue: (void (^)(void)) operation
{
    [self dispatchOnReceiveQueue:operation async:NO];
}

-(void) dispatchAsyncOnReceiveQueue: (void (^)(void)) operation
{
    [self dispatchOnReceiveQueue:operation async:YES];
}

-(void) dispatchOnReceiveQueue: (void (^)(void)) operation async:(BOOL) async
{
    if([NSOperationQueue currentQueue]!=_receiveQueue)
    {
        DDLogVerbose(@"DISPATCHING %@ OPERATION ON RECEIVE QUEUE %@: %lu", async ? @"ASYNC" : @"*sync*", [_receiveQueue name], [_receiveQueue operationCount]);
        [_receiveQueue addOperations:@[[NSBlockOperation blockOperationWithBlock:operation]] waitUntilFinished:!async];
    }
    else
        operation();
}

-(void) accountStatusChanged
{
    // Send notification that our account state has changed
    [[MLNotificationQueue currentQueue] postNotificationName:kMonalAccountStatusChanged object:self userInfo:@{
            kAccountID: self.accountID,
            kAccountState: [[NSNumber alloc] initWithInt:(int)self.accountState],
    }];
}

-(void) observeValueForKeyPath:(NSString*) keyPath ofObject:(id) object change:(NSDictionary *) change context:(void*) context
{
    //check for idle state every time the number of operations in _sendQueue, _parseQueue or _receiveQueue changes
    if((object == _sendQueue || object == _receiveQueue || object == _parseQueue) && [@"operationCount" isEqual: keyPath])
    {
        //check idle state if this queue is empty and if so, publish kMonalIdle notification
        //only do the (more heavy but complete) idle check if we reache zero operations in the observed queue
        //if the idle check returnes a state change from non-idle to idle, we dispatch the idle notification on the receive queue
        //to account for races between the second idle check done in the idle notification handler and calls to disconnect
        //issued in response to this idle notification
        //NOTE: yes, doing the check for operationCount of all queues (inside [self idle]) from an arbitrary thread is not race free.
        //with such disconnects, but: we only want to track the send queue on a best effort basis (because network sends are best effort, too)
        //to some extent we want to make sure every stanza was physically sent out to the network before our app gets frozen by ios,
        //but we don't need to make this completely race free (network "races" can occur far more often than send queue races).
        //in a race the smacks unacked stanzas array will contain the not yet sent stanzas --> we won't loose stanzas when racing the send queue
        //with [self disconnect] through an idle check
        //races on the idleness of the parse queue are even less severe and can be ignored entirely (they just have the effect as if a parsed
        //stanza would not have been received by monal in the first place, because disconnect disrupted the network connection just before the
        //stanza came in).
        //NOTE: we only want to do an idle check if we are not in the middle of a disconnect call because this can race when the _bgTask is expiring
        //and cancel the new _bgFetch because we are now idle (the dispatchAsyncOnReceiveQueue: will add a new task to the receive queue when
        //the send queue gets cleaned up and this task will run as soon as the disconnect is done and interfere with the configuration of the
        //_bgFetch and the syncError push notification both created on the main thread
        if(![object operationCount] && !_disconnectInProgres)
        {
            //make sure we do a real async dispatch not using the shortcut in dispatchAsyncOnReceiveQueue: because that could cause races
            //BACKGROUND EXPLANATION: apple calls observeValueForKeyPath: after completing the operation on the NSOperationQueue from the same thread,
            //the operation was executed in. But because the operation is already finished by the time this value observer is called,
            //the next operation could already be executing in another thread, while this observer does the async dispatch to the receive queue.
            //The async dispatch implemented in dispatchAsyncOnReceiveQueue: tests, if we are already inside the receive queue and, if so,
            //executes the operation directly, without queueing it to the receive queue.
            //This check is true, even if we are in the value observer (even though this code technically does not
            //run inside an operation on the receive queue, the check for the runnin queue in our async dispatch function still detects (erroneously)
            //that we still are "inside" the receive queue and calls the block directly rather than enqueueing a new operation on the receive queue.
            //That means we now have *2* threads executing code in the receive queue despite the queue being a serial queue
            //--> deadlocks or malicious concurrent access can happen
            //example taken from the wild (steve): the idle check in the *old* receive queue mach thread calls disconnect and tries to write
            //the final account state to the database while the next stanza is being processed in the *real* receive queue mach thread holding a
            //database transaction open. Both threads race against each other and a deadlock occurs that finally results in a MLSQLite exception
            //thrown because the sqlite3_busy_timeout triggers after 8 seconds.
            
            BOOL lastState = self->_lastIdleState;
            //only send out idle state notifications if the receive queue is not currently suspended (e.g. account frozen)
            if(!_receiveQueue.suspended)
            {
                BOOL idle = self.idle;
                //only send out idle notifications if we changed from non-idle to idle state
                if(idle && !lastState)
                {
                    DDLogVerbose(@"Adding idle state notification to receive queue...");
                    [_receiveQueue addOperations:@[[NSBlockOperation blockOperationWithBlock:^{
                        //don't queue this notification because it should be handled INLINE inside the receive queue
                        [self->_connectTiming mark:@"idle"];          //isaCloud: medição, a conta ficou ociosa
                        [self->_connectTiming finishWithOutcome:@"idle"];
                        [[NSNotificationCenter defaultCenter] postNotificationName:kMonalIdle object:self];
                    }]] waitUntilFinished:NO];
                }
                //only send out not-idle notifications if we changed from idle to non-idle state
                if(!idle && lastState)
                {
                    DDLogVerbose(@"Adding non-idle state notification to receive queue...");
                    [_receiveQueue addOperations:@[[NSBlockOperation blockOperationWithBlock:^{
                        //don't queue this notification because it should be handled INLINE  inside the receive queue
                        [[NSNotificationCenter defaultCenter] postNotificationName:kMonalNotIdle object:self];
                    }]] waitUntilFinished:NO];
                }
            }
        }
    }
}

//isaCloud: see xmpp.h (best effort read from the main thread, like the idle check reads these from any thread)
-(BOOL) isaCloudCatchingUp
{
    return self.accountState >= kStateBound && (!_catchupDone || [self.inCatchup count] > 0);
}

-(BOOL) idle
{
    BOOL retval = NO;
    //we are idle when we are not connected (and not trying to)
    //or: the catchup is done, no unacked stanzas are left in the smacks queue and receive and send queues are empty (no pending operations)
    id unackedCount = @"unchecked";
    if(
        (
            //test if this account was permanently logged out but still has stanzas pending (this can happen if we have no connectivity for example)
            //--> we are not idle in this case because we still have pending outgoing stanzas
            _accountState<kStateReconnecting &&
            !_reconnectInProgress
        ) || (
            //test if we are connected and idle (e.g. we're done with catchup and neither process any incoming stanzas nor trying to send anything)
            _catchupDone &&
            ![_parseQueue operationCount] &&        //if something blocks the parse queue it is either an incoming stanza currently processed or waiting to be processed
            //[_receiveQueue operationCount] <= ([NSOperationQueue currentQueue]==_receiveQueue ? 1 : 0) &&
            ![_sendQueue operationCount] &&
            ![self.inCatchup count]
        )
    )
        retval = YES;
    //only check unacked count if needed (this makes sure we don't hold the state lock unnecessarily and block the main thread)
    if(retval)
    {
        @synchronized(_stateLockObject) {
            NSUInteger unacked = [self.unAckedStanzas count];
            unackedCount = @(unacked);
            if(unacked)
                retval = NO;
        }
    }
    _lastIdleState = retval;
    DDLogVerbose(@("%@ --> Idle check:\n"
            "\t_accountState < kStateReconnecting = %@\n"
            "\t_reconnectInProgress = %@\n"
            "\t_catchupDone = %@\n"
            "\t[self.unAckedStanzas count] = %@\n"
            "\t[_parseQueue operationCount] = %lu\n"
            //"\t[_receiveQueue operationCount] = %lu\n"
            "\t[_sendQueue operationCount] = %lu\n"
            "\t[[self.inCatchup count] = %lu\n\t--> %@"
        ),
        self.accountID,
        bool2str(_accountState < kStateReconnecting),
        bool2str(_reconnectInProgress),
        bool2str(_catchupDone),
        unackedCount,
        (unsigned long)[_parseQueue operationCount],
        //(unsigned long)[_receiveQueue operationCount],
        (unsigned long)[_sendQueue operationCount],
        (unsigned long)[self.inCatchup count],
        retval ? @"idle" : @"NOT IDLE"
    );
    return retval;
}

-(void) cleanupSendQueue
{
    DDLogVerbose(@"Cleaning up sendQueue");
    [_sendQueue cancelAllOperations];
    [self unfreezeSendQueue];      //make sure the queue is operational again before dispatching to it
    [_sendQueue addOperations:@[[NSBlockOperation blockOperationWithBlock:^{
        DDLogVerbose(@"Cleaning up sendQueue [internal]");
        [self->_sendQueue cancelAllOperations];
        self->_outputQueue = [NSMutableArray new];
        self->_streamHasSpace = NO;
        DDLogVerbose(@"Cleanup of sendQueue finished [internal]");
    }]] waitUntilFinished:YES];
    DDLogVerbose(@"Cleanup of sendQueue finished");
}

-(void) createStreams
{
    DDLogInfo(@"stream creating to server: %@ port: %@ directTLS: %@", self.connectionProperties.server.connectServer, self.connectionProperties.server.connectPort, bool2str(self.connectionProperties.server.isDirectTLS));
    
    NSInputStream* localIStream;
    NSOutputStream* localOStream;
    
    if(self.connectionProperties.server.isDirectTLS == YES)
    {
        DDLogInfo(@"creating directTLS streams");
        [MLStream connectWithSNIDomain:self.connectionProperties.identity.domain connectHost:self.connectionProperties.server.connectServer connectPort:self.connectionProperties.server.connectPort tls:YES inputStream:&localIStream outputStream:&localOStream logtag:self->_logtag];
    }
    else
    {
        DDLogInfo(@"creating plaintext streams");
        [MLStream connectWithSNIDomain:self.connectionProperties.identity.domain connectHost:self.connectionProperties.server.connectServer connectPort:self.connectionProperties.server.connectPort tls:NO inputStream:&localIStream outputStream:&localOStream logtag:self->_logtag];
    }
    
    if((localIStream == nil) || (localOStream == nil))
    {
        DDLogError(@"failed to create streams");
        [self postError:NSLocalizedString(@"Unable to connect to server!", @"") withIsSevere:NO];
        [self reconnect];
        return;
    }
    else
        DDLogInfo(@"streams created ok");
    
    if(localOStream)
        self.oStream = localOStream;
    if(localIStream)
        self.iStream = localIStream;
    
    //open sockets and start connecting (including TLS handshake if isDirectTLS==YES)
    DDLogInfo(@"opening TCP streams");
    _pipeliningState = kPipelinedNothing;
    [self.iStream setDelegate:self];
    [self.oStream setDelegate:self];
    [self.iStream scheduleInRunLoop:[HelperTools getExtraRunloopWithIdentifier:MLRunLoopIdentifierNetwork] forMode:NSDefaultRunLoopMode];
    [self.oStream scheduleInRunLoop:[HelperTools getExtraRunloopWithIdentifier:MLRunLoopIdentifierNetwork] forMode:NSDefaultRunLoopMode];
    [self.iStream open];
    [self.oStream open];
    DDLogInfo(@"TCP streams opened");
    
    //prepare xmpp parser (this is the first time for this connection --> we don't need to clear the receive queue)
    [self prepareXMPPParser];
    
    //MLStream will automatically use tcp fast open for direct tls connections
    if(self.connectionProperties.server.isDirectTLS == YES)
    {
        [self startXMPPStreamWithXMLOpening:YES];
        
        //pipeline auth request onto our stream header if we have cached stream features available
        if(self.cachedStreamFeaturesBeforeAuth != nil)
        {
            DDLogDebug(@"Pipelining auth using cached stream features: %@", self.cachedStreamFeaturesBeforeAuth);
            _pipeliningState = kPipelinedAuth;
            [self handleFeaturesBeforeAuth:self.cachedStreamFeaturesBeforeAuth];
        }
    }
    else
    {
        //send stream start and starttls nonza as tcp fastopen idempotent data if not in direct tls mode
        //(this will concatenate everything to one single NSString queue entry)
        //(not doing this will cause the network framework to only send the first queue entry (the xml opening) but not the stream start itself)
        [self startXMPPStreamWithXMLOpening:YES withStartTLS:YES andDirectWrite:YES];
    }
}

-(BOOL) connectionTask
{
    // allow override for server and port if one is specified for the account
    if(![self.connectionProperties.server.host isEqual:@""])
    {
        DDLogInfo(@"Ignoring SRV records for this connection, server manually configured: %@:%@", self.connectionProperties.server.connectServer, self.connectionProperties.server.connectPort);
        [self createStreams];
        return NO;
    }
    
    //already tried to connect once (e.g. _SRVDiscoveryDone==YES) and either all SRV records were tried or we didn't discovered any
    if(_SRVDiscoveryDone && [_usableServersList count] == 0)
    {
        //in this condition, the registration failed
        if(_registration || _registrationSubmission)
        {
            DDLogWarn(@"Could not connect for registering, publishing error...");
            [self postError:[NSString stringWithFormat:NSLocalizedString(@"Server for domain '%@' not responding!", @""), self.connectionProperties.identity.domain] withIsSevere:NO];
            return YES;
        }
    }

    // do DNS discovery if it hasn't already been set
    if(!_SRVDiscoveryDone)
    {
        DDLogInfo(@"Querying for SRV records");
        _discoveredServersList = [[MLDNSLookup new] dnsDiscoverOnDomain:self.connectionProperties.identity.domain];
        _SRVDiscoveryDone = YES;
        [_connectTiming mark:@"dns"];       //isaCloud: tempo da consulta SRV
        // no SRV records found, update server to directly connect to specified domain
        if([_discoveredServersList count] == 0)
        {
            [self.connectionProperties.server updateConnectServer:self.connectionProperties.identity.domain];
            [self.connectionProperties.server updateConnectPort:@5222];
            [self.connectionProperties.server updateConnectTLS:NO];
            DDLogInfo(@"NO SRV records found, using standard xmpp config: %@:%@ (using starttls)", self.connectionProperties.server.connectServer, self.connectionProperties.server.connectPort);
        }
        else
        {
            //check for dot records (check if entry "." == srv target) and filter out dot records
            BOOL onlyDotsFound = YES;
            NSMutableArray* nonDotList = [NSMutableArray new];
            for(NSDictionary* row in _discoveredServersList)
                if([[row objectForKey:@"isEnabled"] boolValue])
                {
                    [nonDotList addObject:row];
                    onlyDotsFound = NO;
                }
            
            //show warning when xmpp-client and xmpps-client srv entries prohibit connections (none of them serves only not-dot records)
            if(onlyDotsFound)
            {
                DDLogInfo(@"SRV entry prohibits XMPP connection for server %@", self.connectionProperties.identity.domain);
                //this is not severe on registration, but severe otherwise
                [self postError:[NSString stringWithFormat:NSLocalizedString(@"SRV entry prohibits XMPP connection for domain %@", @""), self.connectionProperties.identity.domain] withIsSevere:!(_registration || _registrationSubmission)];
                return YES;
            }
            
            //only update the servers list if we found one or more non-dot records (we don't want to do a plain A/AAAA
            //fallback on next call to connectionTask
            _discoveredServersList = nonDotList;
        }
    }
    
    // if all servers have been tried start over with the first one again
    if([_discoveredServersList count] > 0 && [_usableServersList count] == 0)
    {
        DDLogWarn(@"All %lu SRV dns records tried, starting over again", (unsigned long)[_discoveredServersList count]);
        for(NSDictionary* row in _discoveredServersList)
            DDLogInfo(@"SRV entry in _discoveredServersList: server=%@, port=%@, isSecure=%s, priority=%@, ttl=%@",
                [row objectForKey:@"server"],
                [row objectForKey:@"port"],
                [[row objectForKey:@"isSecure"] boolValue] ? "YES" : "NO",
                [row objectForKey:@"priority"],
                [row objectForKey:@"ttl"]
            );
        _usableServersList = [_discoveredServersList mutableCopy];
    }

    if([_usableServersList count] > 0)
    {
        DDLogInfo(@"Using connection parameters discovered via SRV dns record: server=%@, port=%@, isSecure=%s, priority=%@, ttl=%@",
            [[_usableServersList objectAtIndex:0] objectForKey:@"server"],
            [[_usableServersList objectAtIndex:0] objectForKey:@"port"],
            [[[_usableServersList objectAtIndex:0] objectForKey:@"isSecure"] boolValue] ? "YES" : "NO",
            [[_usableServersList objectAtIndex:0] objectForKey:@"priority"],
            [[_usableServersList objectAtIndex:0] objectForKey:@"ttl"]
        );
        [self.connectionProperties.server updateConnectServer: [[_usableServersList objectAtIndex:0] objectForKey:@"server"]];
        [self.connectionProperties.server updateConnectPort: [[_usableServersList objectAtIndex:0] objectForKey:@"port"]];
        [self.connectionProperties.server updateConnectTLS: [[[_usableServersList objectAtIndex:0] objectForKey:@"isSecure"] boolValue]];
        // remove this server so that the next connection attempt will try the next server in the list
        [_usableServersList removeObjectAtIndex:0];
        DDLogInfo(@"%lu SRV entries left:", (unsigned long)[_usableServersList count]);
        for(NSDictionary* row in _usableServersList)
            DDLogInfo(@"SRV entry in _usableServersList: server=%@, port=%@, isSecure=%s, priority=%@, ttl=%@",
                [row objectForKey:@"server"],
                [row objectForKey:@"port"],
                [[row objectForKey:@"isSecure"] boolValue] ? "YES" : "NO",
                [row objectForKey:@"priority"],
                [row objectForKey:@"ttl"]
            );
    }
    else
        DDLogWarn(@"No SRV records discovered, using legacy starttls to A/AAAA record of domain!");
    
    [self createStreams];
    return NO;
}

-(BOOL) parseQueueFrozen
{
    return [_parseQueue isSuspended] == YES;
}

-(void) freezeParseQueue
{
    @synchronized(_parseQueue) {
        //pause all timers before freezing the parse queue to not trigger timers that can not be handeld properly while frozen
        [self.delayedRealSessionInitTimer pause];
        [self.loginTimer pause];
        [self.pingTimer pause];
        [self.reconnectTimer pause];
        
        //don't do this in a block on the parse queue because the parse queue could potentially have a significant amount of blocks waiting
        //to be synchronously dispatched to the receive queue and processed and we don't want to wait for all these stanzas to be processed
        //and rather freeze the parse queue as soon as possible
        _parseQueue.suspended = YES;
        
        //apparently setting _parseQueue.suspended = YES does return before the queue is actually suspended
        //--> busy wait for _parseQueue.suspended == YES
        [HelperTools busyWaitForOperationQueue:_parseQueue];
        MLAssert([self parseQueueFrozen] == YES, @"Parse queue not frozen after setting suspended to YES!");
        
        //this has to be synchronous because we want to be sure no further stanzas are leaking from the parse queue
        //into the receive queue once we leave this method
        //--> wait for all blocks put into the receive queue by the parse queue right before it was frozen
        [self dispatchOnReceiveQueue: ^{
            [HelperTools busyWaitForOperationQueue:self->_parseQueue];
            MLAssert([self parseQueueFrozen] == YES, @"Parse queue not frozen after setting suspended to YES (in receive queue)!");
            DDLogInfo(@"Parse queue is frozen now!");
        }];
    }
}

-(void) unfreezeParseQueue
{
    @synchronized(_parseQueue) {
        //this has to be synchronous because we want to be sure the parse queue is operating again once we leave this method
        [self dispatchOnReceiveQueue: ^{
            self->_parseQueue.suspended = NO;
            DDLogInfo(@"Parse queue is UNfrozen now!");
        }];
        
        //resume all timers paused when freezing the parse queue
        [self.delayedRealSessionInitTimer resume];
        [self.loginTimer resume];
        [self.pingTimer resume];
        [self.reconnectTimer resume];
    }
}

-(void) freezeSendQueue
{
    DDLogVerbose(@"Freezing sendQueue...");
    @synchronized(_sendQueue) {
        if(_sendQueue.suspended)
        {
            DDLogWarn(@"Send queue of account %@ already frozen, doing nothing...", self);
            return;
        }
        
        //wait for all queued operations to finish (this will NOT block if the tcp stream is not writable)
        [self->_sendQueue addOperations: @[[NSBlockOperation blockOperationWithBlock:^{
            self->_sendQueue.suspended = YES;
        }]] waitUntilFinished:YES];         //block until finished because we are closing the socket directly afterwards
        [HelperTools busyWaitForOperationQueue:_sendQueue];
    }
    DDLogVerbose(@"sendQueue is frozen now...");
}

-(void) unfreezeSendQueue
{
    @synchronized(_sendQueue) {
        //no need to dispatch anything here, just start processing jobs
        self->_sendQueue.suspended = NO;
    }
}

//isaCloud: used by MLXMPPManager disconnectAll to leave frozen accounts alone
-(BOOL) isFrozen
{
    return _receiveQueue.suspended;
}

-(void) freeze
{
    @synchronized(self) {
        //this can only be done if this method is the only one that freezes the receive queue,
        //because this shortcut assumes that parse and send queues are always frozen, too, if the receive queue is frozen
        if(_receiveQueue.suspended)
        {
            DDLogWarn(@"Account %@ already frozen, doing nothing...", self);
            return;
        }
        
        DDLogInfo(@"Freezing account: %@", self);
        
        //this does not have to be synchronized with the freezing of the parse queue and receive queue
        [self freezeSendQueue];
        
        //don't merge the sync dispatch to freeze the receive queue with the sync dispatch done by freezeParseQueue
        //merging those might leave some tasks in the receive queue that got added to it after the parse queue freeze
        //was signalled but before it actually completed the freeze
        //statement 1:
        //this is not okay because leaked stanzas while frozen could be processed twice if the complete app gets frozen afterwards,
        //then these stanzas get processed by the appex and afterwards the complete app and subsequently the receive queue gets unfrozen again
        //statement 2:
        //stanzas still in the parse queue when unfreezing the account will be dropped because self.accountState < kStateConnected
        //will instruct the block inside prepareXMPPParser to drop any stanzas still queued in the parse queue
        //and having even self.accountState < kStateReconnecting will make a call to [self connect] mandatory,
        //which will cancel all operations still queued on the parse queue
        //statement 3:
        //normally a complete app freeze will only occur after calling [MLXMPPManager disconnectAll] and subsequently [xmpp freeze],
        //so self.accountState < kStateReconnecting should always be true on unfreeze (which will make statement 2 above always hold true)
        //statement 4:
        //if an app freeze takes too long, for example because disconnecting does not finish in time, or if the app still holds the MLProcessLock,
        //the app will be killed by iOS, which will immediately invalidate every block in every queue
        [self freezeParseQueue];
        [self dispatchOnReceiveQueue:^{
            //this is the last block running in the receive queue (it will be frozen once this block finishes execution)
            self->_receiveQueue.suspended = YES;
        }];
        [HelperTools busyWaitForOperationQueue:_receiveQueue];
    }
}

-(void) unfreeze
{
    @synchronized(self) {
        NSCondition* condition = [NSCondition new];
        [condition lock];
        DDLogInfo(@"Unfreezing account: %@", self);
        
        //make sure we don't have any race conditions by dispatching this to our receive queue
        //this operation has highest priority to make sure it will be executed first once unfrozen
        NSBlockOperation* unfreezeOperation  = [NSBlockOperation blockOperationWithBlock:^{
            //this has to be the very first thing even before unfreezing the parse or send queues
            //make sure to lock this against our explicitLogout, even if not reloading state
            @synchronized(self->_stateLockObject) {
                if(self.accountState < kStateReconnecting)
                {
                    DDLogInfo(@"Reloading UNfrozen account %@", self.accountID);
                    //(re)read persisted state (could be changed by appex)
                    [self readState];
                }
                else
                    DDLogInfo(@"Not reloading UNfrozen account %@, already connected", self.accountID);
                
                //this must be inside the dispatch async, because it will dispatch *SYNC* to the receive queue and potentially block or even deadlock the system
                [self unfreezeParseQueue];
                
                [self unfreezeSendQueue];
                
                //unblock waiting outer thread
                [condition lock];
                [condition signal];
                [condition unlock];
            }
        }];
        unfreezeOperation.queuePriority = NSOperationQueuePriorityVeryHigh;     //make sure this will become the first operation executed once unfrozen
        [self->_receiveQueue addOperations: @[unfreezeOperation] waitUntilFinished:NO];
        
        //unfreeze receive queue and execute block added above
        self->_receiveQueue.suspended = NO;
        
        //wait for completion signal
        [condition wait];
        [condition unlock];
    }
}

-(void) reinitLoginTimer
{
    //check if we are still logging in and abort here, if not (we don't want a new timer when we decided to not disconnect)
    if(self->_accountState < kStateReconnecting)
        return;
    
    //cancel old timer if existing and...
    if(self.loginTimer != nil)
        [self.loginTimer cancel];
    //...replace it with new timer
    self.loginTimer = createDelayableTimer(CONNECT_TIMEOUT, (^{
        self.loginTimer = nil;
        [self dispatchAsyncOnReceiveQueue: ^{
            DDLogInfo(@"Login took too long, cancelling and trying to reconnect (potentially using another SRV record)");
            [self->_connectTiming finishWithOutcome:@"login_timeout"];     //isaCloud: medição
            [self reconnect];
        }];
    }));
}

-(void) addTimerToCancelOnDisconnect:(monal_void_block_t) timer
{
    @synchronized(self->_timersToCancelOnDisconnect) {
        [self->_timersToCancelOnDisconnect addObject:timer];
    }
}

-(void) removeTimerToCancelOnDisconnect:(monal_void_block_t) timer
{
    @synchronized(self->_timersToCancelOnDisconnect) {
        [self->_timersToCancelOnDisconnect removeObject:timer];
    }
}

-(void) connect
{
    if([self parseQueueFrozen])
    {
        DDLogWarn(@"Not trying to connect: parse queue frozen!");
        return;
    }
    
    [self dispatchAsyncOnReceiveQueue: ^{
        if([self parseQueueFrozen])
        {
            DDLogWarn(@"Not trying to connect: parse queue frozen!");
            return;
        }
        
        [self->_parseQueue cancelAllOperations];          //throw away all parsed but not processed stanzas from old connections
        [self unfreezeParseQueue];                        //make sure the parse queue is operational again
        //we don't want to loose outgoing messages by throwing away their receiveQueue operation adding them to the smacks queue etc.
        //[self->_receiveQueue cancelAllOperations];        //stop everything coming after this (we will start a clean connect here!)
        
        //sanity check
        if(self.accountState >= kStateReconnecting)
        {
            DDLogError(@"asymmetrical call to login without a teardown logout, calling reconnect...");
            [self reconnect];
            return;
        }
        
        //make sure we are still enabled ("-1" is used for the account registration process and never saved to db)
        if(self.accountID.intValue != -1 && ![[DataLayer sharedInstance] isAccountEnabled:self.accountID])
        {
            DDLogError(@"Account '%@' not enabled anymore, ignoring login", self.accountID);
            return;
        }
        
        //mark this account as currently connecting
        self->_accountState = kStateReconnecting;
        [self accountStatusChanged];
        
        //only proceed with connection if not concurrent with other processes
        DDLogVerbose(@"Checking remote process lock...");
        if(![HelperTools isAppExtension] && [MLProcessLock checkRemoteRunning:@"NotificationServiceExtension"])
        {
            DDLogInfo(@"NotificationServiceExtension is running, waiting for its termination before connecting");
            [MLProcessLock waitForRemoteTermination:@"NotificationServiceExtension"];
        }
        if([HelperTools isAppExtension] && [MLProcessLock checkRemoteRunning:@"MainApp"])
        {
            DDLogInfo(@"MainApp is running, not connecting (this should transition us into idle state again which will terminate this extension)");
            self->_accountState = kStateDisconnected;
            [self accountStatusChanged];
            return;
        }
        
        DDLogInfo(@"XMPP connnect start");
        self->_startTLSComplete = NO;
        self->_catchupDone = NO;
        //isaCloud: medição: começa a contar esta tentativa (a anterior, se ainda aberta, termina aqui)
        [self->_connectTiming finishWithOutcome:@"disconnected"];
        self->_connectTiming = [MLConnectTiming beginForAccount:self.accountID server:self.connectionProperties.identity.domain background:([HelperTools appState] == 2)];
        
        [self cleanupSendQueue];
        
        DDLogVerbose(@"Removing scramHandler...");
        self->_scramHandler = nil;
        self->_htHandler = nil;
        self->_fastTokenRequested = nil;
        self->_blockToCallOnTCPOpen = nil;
        self->_fast_used = NO;
        
        //(re)read persisted state and start connection
        [HelperTools isaCloudSetShuttingDown:NO];       //isaCloud: C32, a connection means the app runs again
        [self readState];
        if([self connectionTask])
        {
            DDLogError(@"Server disallows xmpp connections for account '%@', ignoring login", self.accountID);
            self->_accountState = kStateDisconnected;
            [self accountStatusChanged];
            return;
        }
        
        [self reinitLoginTimer];
    }];
}

-(void) disconnect
{
    [self disconnectWithStreamError:nil andExplicitLogout:NO];
}

-(void) disconnect:(BOOL) explicitLogout
{
    [self disconnectWithStreamError:nil andExplicitLogout:explicitLogout];
}

-(void) disconnectWithStreamError:(MLXMLNode* _Nullable) streamError
{
    [self disconnectWithStreamError:streamError andExplicitLogout:NO];
}

-(void) disconnectWithStreamError:(MLXMLNode* _Nullable) streamError andExplicitLogout:(BOOL) explicitLogout 
{
    DDLogInfo(@"disconnect called...");
    [self->_connectTiming finishWithOutcome:streamError ? @"error" : @"disconnected"];     //isaCloud: medição
    //isaCloud: C28, the state used to be saved right here, on the calling thread. With a stanza backlog the receive queue opens one
    //write transaction per stanza back to back and this save never got the lock (the BGTask expiration waited for it in
    //disconnectAll until iOS killed us, 0xdead10cc). The connected path saves on the receive queue instead (closeSocket below);
    //a frozen account is not saved (the next persistState after the resume does it, see C33).
    //commonly used by shortcut outside of receive queue and called from inside the receive queue, too
    monal_void_block_t doExplicitLogout = ^{
        @synchronized(self->_stateLockObject) {
            DDLogVerbose(@"explicitLogout == YES --> clearing state");
            
            //preserve unAckedStanzas even on explicitLogout and resend them on next connect
            //if we don't do this, messages could get lost when logging out directly after sending them
            //and: sending messages twice is less intrusive than silently loosing them
            NSMutableArray* stanzas = self.unAckedStanzas;

            //reset smacks state to sane values (this can be done even if smacks is not supported)
            [self initSM3];
            [self replaceUnackedStanzasWith:stanzas];
            
            //inform all old iq handlers of invalidation and clear _iqHandlers dictionary afterwards
            [self invalidateIQHandlersWithReason:@"disconnect"];
            
            //invalidate pubsub queue (*after* iq handlers that also might invalidate a result handler of the queued operation)
            [self.pubsub invalidateQueue];
            
            //clear pipeline cache
            [self resetAuthPipelining];
            
            //clear all reconnection handlers
            
            NSArray* handlers = nil;
            @synchronized(self->_reconnectionHandlers) {
                handlers = [self->_reconnectionHandlers copy];
                [self->_reconnectionHandlers removeAllObjects];
            }
            for(MLHandler* handler in handlers)
                $invalidate(handler, $ID(account, self));

            //persist these changes
            [self persistState];
        }
        
        [[DataLayer sharedInstance] resetContactsForAccount:self.accountID];
        
        //delete FAST token for this account --> use SCRAM on next login
        [SAMKeychain deletePasswordForService:kMonalHtTokenKeychainName account:self.accountID.stringValue];
            
        
        //trigger view updates to make sure enabled/disabled account state propagates to all ui elements
        [[MLNotificationQueue currentQueue] postNotificationName:kMonalRefresh object:nil userInfo:nil];
    };
    
    //short-circuit common case without dispatching to receive queue
    //this allows calling a noop disconnect while the receive queue is frozen
    //every change to our state is locked by our _stateLockObject and the receive queue unfreeze uses this lock, too
    //--> an unfreeze can not happen half way through this explicit logout and therefore can't corrupt any state
    //--> an unfreeze is needed to dispatch to the receive queue which is used by our connect method
    if(self->_accountState<kStateReconnecting)
    {
        //isaCloud: C28, not connected: nothing runs on the receive queue, so saving here can't wait behind a stanza backlog
        if(!_receiveQueue.suspended)
            [self isaCloudPersistStateNow];
        if(explicitLogout)
            doExplicitLogout();
        return;
    }
    
    //isaCloud: this used to be an MLAssert. A shutdown path (MLXMPPManager disconnectAll) racing with the app freeze can get here
    //with the receive queue suspended and the app died with SIGABRT on iOS 27 while the phone was updating apps (30/10/2026).
    //Being frozen already means "not connected for now": unfreezing happens on the next foreground and reconnects by itself.
    if(_receiveQueue.suspended)
    {
        DDLogWarn(@"disconnect requested while the receive queue is frozen (account %@), ignoring the disconnect", self);
        return;
    }
    
    //this has to be synchronous because we want to wait for the disconnect to complete before continuing and unlocking the process in the NSE
    [self dispatchOnReceiveQueue: ^{
        //isaCloud: the network part of the disconnect (last smacks ack, closing the stream) used to run inside the db write
        //transaction below and waited for the send queue with no limit; a blocked socket write (MLOutputStream waits for
        //nw_connection_send to complete) kept the database locked while iOS suspended the app (0xdead10cc of 28/10 and 01/11/2026).
        //Now: (1) a write transaction for the in-memory and handler cleanup, (2) the network part outside of any transaction,
        //each wait with a deadline, (3) a short write transaction to persist the state.
        __block BOOL needsNetworkDisconnect = NO;
        __block BOOL doExplicitStreamClose = NO;
        [[DataLayer sharedInstance] createTransaction:^{
            DDLogInfo(@"stopping running timers");
            if(self.delayedRealSessionInitTimer)
                [self.delayedRealSessionInitTimer cancel]; //cancel running session init timer
            self.delayedRealSessionInitTimer = nil;
            if(self.loginTimer)
                [self.loginTimer cancel];     //cancel running login timer
            self.loginTimer = nil;
            if(self.pingTimer)
                [self.pingTimer cancel];      //cancel running ping timer
            self.pingTimer = nil;
            if(self.reconnectTimer)
                [self.reconnectTimer cancel]; //cancel running reconnect timer
            self.reconnectTimer = nil;
            @synchronized(self->_timersToCancelOnDisconnect) {
                for(monal_void_block_t timer in self->_timersToCancelOnDisconnect)
                    timer();
                [self->_timersToCancelOnDisconnect removeAllObjects];
            }

            DDLogVerbose(@"Removing scramHandler...");
            self->_scramHandler = nil;
            self->_htHandler = nil;
            self->_fastTokenRequested = nil;
            self->_blockToCallOnTCPOpen = nil;
            self->_fast_used = NO;

            if(self->_accountState<kStateReconnecting)
            {
                DDLogVerbose(@"not doing logout because already logged out, but clearing state if explicitLogout was yes");
                if(explicitLogout)
                    doExplicitLogout();
                return;
            }
            DDLogInfo(@"disconnecting");
            self->_disconnectInProgres = YES;

            //invalidate all ephemeral iq handlers (those not surviving an app restart or switch to/from appex)
            @synchronized(self->_iqHandlers) {
                for(NSString* iqid in [self->_iqHandlers allKeys])
                {
                    if(self->_iqHandlers[iqid][@"handler"] == nil)
                    {
                        NSDictionary* data = (NSDictionary*)self->_iqHandlers[iqid];
                        if(data[@"errorHandler"])
                        {
                            DDLogWarn(@"Invalidating iq handler for iq id '%@'", iqid);
                            if(data[@"errorHandler"])
                                ((monal_iq_handler_t)data[@"errorHandler"])(nil);
                        }
                        [self->_iqHandlers removeObjectForKey:iqid];
                        [MLDelayedDealloc delayFor:data];
                    }
                }
            }

            needsNetworkDisconnect = YES;
            doExplicitStreamClose = explicitLogout && self->_accountState>=kStateHasStream;
        }];

        if(needsNetworkDisconnect)
        {
            //isaCloud: network part, outside of any db transaction
            if(doExplicitStreamClose)
            {
                DDLogInfo(@"doing explicit logout (xmpp stream close)");
                self->_reconnectBackoffTime = 0.0;
                [self unfreezeSendQueue];      //make sure the queue is operational again
                if(self.accountState >= kStateInitStarted)
                {
                    //disable push for this node
                    if([self.connectionProperties.accountDiscoFeatures containsObject:@"urn:xmpp:push:0"])
                        [self disablePush];
                    //block until finished (with a deadline) because we are closing the xmpp stream directly afterwards
                    [self isaCloudRunOnSendQueue:^{
                        [self sendLastAck];
                    } withTimeout:2.0];
                }
                //block until finished (with a deadline) because we are closing the socket directly afterwards
                [self isaCloudRunOnSendQueue:^{
                    //close stream (either with error or normally)
                    if(streamError != nil)
                        [self writeToStream:streamError.XMLString];    // dont even bother queueing
                    MLXMLNode* stream = [[MLXMLNode alloc] initWithElement:@"/stream:stream"];  //hack to close stream
                    [self writeToStream:stream.XMLString];    // dont even bother queueing
                } withTimeout:2.0];
            }
            else
            {
                [self unfreezeSendQueue];      //make sure the queue is operational again
                if(streamError != nil)
                {
                    //block until finished (with a deadline) because we are closing the socket directly afterwards
                    [self isaCloudRunOnSendQueue:^{
                        //close stream with error
                        [self writeToStream:streamError.XMLString];    // dont even bother queueing
                        MLXMLNode* stream = [[MLXMLNode alloc] initWithElement:@"/stream:stream"];  //hack to close stream
                        [self writeToStream:stream.XMLString];    // dont even bother queueing
                    } withTimeout:2.0];
                }
                else
                {
                    //send one last ack before closing the stream (xep version 1.5.2)
                    if(self.accountState >= kStateInitStarted)
                    {
                        //block until finished (with a deadline) because we are closing the socket directly afterwards
                        [self isaCloudRunOnSendQueue:^{
                            [self sendLastAck];
                        } withTimeout:2.0];
                    }
                }
            }

            //isaCloud: state part, in a short write transaction
            [[DataLayer sharedInstance] createTransaction:^{
                if(doExplicitStreamClose)
                {
                    @synchronized(self->_stateLockObject) {
                        //preserve unAckedStanzas even on explicitLogout and resend them on next connect
                        //if we don't do this, messages could get lost when logging out directly after sending them
                        //and: sending messages twice is less intrusive than silently loosing them
                        NSMutableArray* stanzas = self.unAckedStanzas;

                        //reset smacks state to sane values (this can be done even if smacks is not supported)
                        [self initSM3];
                        [self replaceUnackedStanzasWith:stanzas];

                        //inform all old iq handlers of invalidation and clear _iqHandlers dictionary afterwards
                        [self invalidateIQHandlersWithReason:@"disconnect"];

                        //invalidate pubsub queue (*after* iq handlers that also might invalidate a result handler of the queued operation)
                        [self.pubsub invalidateQueue];

                        //clear pipeline cache
                        [self resetAuthPipelining];

                        //clear all reconnection handlers
                        NSArray* handlers = nil;
                        @synchronized(self->_reconnectionHandlers) {
                            handlers = [self->_reconnectionHandlers copy];
                            [self->_reconnectionHandlers removeAllObjects];
                        }
                        for(MLHandler* handler in handlers)
                            $invalidate(handler, $ID(account, self));

                        //persist these changes
                        [self persistState];
                    }

                    //delete FAST token for this account --> use SCRAM on next login
                    [SAMKeychain deletePasswordForService:kMonalHtTokenKeychainName account:self.accountID.stringValue];

                    [[DataLayer sharedInstance] resetContactsForAccount:self.accountID];

                    //trigger view updates to make sure enabled/disabled account state propagates to all ui elements
                    [[MLNotificationQueue currentQueue] postNotificationName:kMonalRefresh object:nil userInfo:nil];
                }
                else
                {
                    //persist these changes
                    [self persistState];
                }
            }];
        }

        [self closeSocket];
        [self accountStatusChanged];
        self->_disconnectInProgres = NO;

        //make sure our idle state is rechecked
        [[NSNotificationCenter defaultCenter] postNotificationName:kMonalNotIdle object:self];
    }];
}

//isaCloud: like [_sendQueue addOperations:@[op] waitUntilFinished:YES], but never waits longer than timeout: a blocked socket write
//must not hold the disconnect (and the app freeze that waits for it) forever. If the deadline passes, closeSocket right afterwards
//cancels the connection, which completes the blocked write.
-(BOOL) isaCloudRunOnSendQueue:(monal_void_block_t) block withTimeout:(NSTimeInterval) timeout
{
    dispatch_semaphore_t finished = dispatch_semaphore_create(0);
    [self->_sendQueue addOperation:[NSBlockOperation blockOperationWithBlock:^{
        block();
        dispatch_semaphore_signal(finished);
    }]];
    if(dispatch_semaphore_wait(finished, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(timeout * NSEC_PER_SEC))) != 0)
    {
        DDLogWarn(@"isaCloud: send queue of account %@ did not finish within %.1f s while disconnecting, continuing anyway", self.accountID, timeout);
        return NO;
    }
    return YES;
}

-(void) closeSocket
{
    [self->_connectTiming finishWithOutcome:@"disconnected"];     //isaCloud: medição (no-op se a tentativa já terminou)
    [self dispatchOnReceiveQueue: ^{
        //isaCloud: C28, save on the receive queue (serialized with stanza processing), not on the calling thread where it could wait behind a stanza backlog
        [self isaCloudPersistStateNow];     //isaCloud: the socket goes down, save the state now (not deferred)
        DDLogInfo(@"removing streams from runLoop and aborting parser");

        //prevent any new read or write
        if(self.xmlParser != nil)
            self.xmlParser = nil;
        [self.iStream setDelegate:nil];
        [self.oStream setDelegate:nil];
        
        //remove from runloop
        [self.iStream removeFromRunLoop:[HelperTools getExtraRunloopWithIdentifier:MLRunLoopIdentifierNetwork] forMode:NSDefaultRunLoopMode];
        [self.oStream removeFromRunLoop:[HelperTools getExtraRunloopWithIdentifier:MLRunLoopIdentifierNetwork] forMode:NSDefaultRunLoopMode];
        
        //sadly closing the output stream does not unblock a hanging [self.oStream write:maxLength:] call
        //blocked by an ios/max runtime race condition with starttls
        DDLogInfo(@"closing output stream");
        @try
        {
            [self.oStream close];
        }
        @catch(id theException)
        {
            DDLogError(@"Exception in ostream close: %@", theException);
        }
        
        DDLogInfo(@"closing input stream");
        @try
        {
            [self.iStream close];
        }
        @catch(id theException)
        {
            DDLogError(@"Exception in istream close: %@", theException);
        }
        
        //clean up send queue now that the delegate was removed (_streamHasSpace can not switch to YES now) and the connection closed
        [self cleanupSendQueue];

        DDLogInfo(@"resetting internal stream state to disconnected");
        self.iStream=nil;
        self.oStream=nil;
        self->_startTLSComplete = NO;
        self->_catchupDone = NO;
        self->_accountState = kStateDisconnected;
        
        [self->_parseQueue cancelAllOperations];    //throw away all parsed but not processed stanzas (we should have closed sockets then!)
        //we don't throw away operations in the receive queue because they could be more than just stanzas
        //(for example outgoing messages that should be written to the smacks queue instead of just vanishing in a void)
        //all incoming stanzas in the receive queue will honor the _accountState being lower than kStateReconnecting and be dropped
        
        [self accountStatusChanged];
    }];
}

-(void) reconnect
{
    [self reconnectWithStreamError:nil];
}

-(void) reconnectWithStreamError:(MLXMLNode* _Nullable) streamError
{
    if(_reconnectInProgress)
    {
        DDLogInfo(@"Ignoring reconnect while one already in progress");
        return;
    }
    if(_reconnectBackoffTime == 0.0)
        _reconnectBackoffTime = 0.5;
    [self reconnectWithStreamError:streamError andWaitingTime:_reconnectBackoffTime];
    _reconnectBackoffTime = MIN(_reconnectBackoffTime + 0.5, 2.0);
}

-(void) reconnect:(double) wait
{
    [self reconnectWithStreamError:nil andWaitingTime:wait];
}

-(void) reconnectWithStreamError:(MLXMLNode* _Nullable) streamError andWaitingTime:(double) wait
{
    DDLogInfo(@"reconnect called...");
    
    if(_reconnectInProgress)
    {
        DDLogInfo(@"Ignoring reconnect while one already in progress");
        return;
    }
    
    [self dispatchAsyncOnReceiveQueue: ^{
        DDLogInfo(@"reconnect starts");
        if(self->_reconnectInProgress)
        {
            DDLogInfo(@"Ignoring reconnect while one already in progress");
            return;
        }
        
        self->_reconnectInProgress = YES;
        [self disconnectWithStreamError:streamError andExplicitLogout:NO];

        DDLogInfo(@"Trying to connect again in %G seconds...", wait);
        self.reconnectTimer = createDelayableTimer(wait, (^{
            self.reconnectTimer = nil;
            [self dispatchAsyncOnReceiveQueue: ^{
                //there may be another connect/login operation in progress triggered from reachability or another timer
                if(self.accountState<kStateReconnecting)
                    [self connect];
                self->_reconnectInProgress = NO;
            }];
        }), (^{
            DDLogInfo(@"Reconnect got aborted: %@", self);
            self.reconnectTimer = nil;
            [self dispatchAsyncOnReceiveQueue: ^{
                self->_reconnectInProgress = NO;
            }];
        }));
        DDLogInfo(@"reconnect exits");
    }];
}

-(void) resetAccountState
{
    NSMutableDictionary* newState = [xmpp invalidateState:nil];
    if([[DataLayer sharedInstance] isAccountEnabled:self.accountID])
    {
        [self dispatchAsyncOnReceiveQueue: ^{
            [self disconnect:YES];      //make sure we are in a safe state before resetting our state
            [[DataLayer sharedInstance] persistState:newState forAccount:self.accountID];
            [self connect];             //this will reread persisted state saved above
        }];
    }
    else
    {
        [[DataLayer sharedInstance] persistState:newState forAccount:self.accountID];
        [self readState];               //better safe than sorry
    }
}

-(void) invalidateIQHandlersWithReason:(NSString*) reason
{
    //inform all old iq handlers of invalidation and clear _iqHandlers dictionary afterwards
    @synchronized(_iqHandlers) {
        //make sure this works even if the invalidation handlers add a new iq to the list
        NSMutableDictionary* handlersCopy = [_iqHandlers mutableCopy];
        [_iqHandlers removeAllObjects];
        
        for(NSString* iqid in handlersCopy)
        {
            DDLogWarn(@"Invalidating iq handler for iq id '%@'", iqid);
            if(handlersCopy[iqid][@"handler"] != nil)
                $invalidate(handlersCopy[iqid][@"handler"], $ID(account, self), $ID(reason));
            else if(handlersCopy[iqid][@"errorHandler"])
                ((monal_iq_handler_t)handlersCopy[iqid][@"errorHandler"])(nil);
        }
        
        [MLDelayedDealloc delayFor:handlersCopy];
    }
}

#pragma mark XMPP

-(void) prepareXMPPParser
{
    BOOL appex = [HelperTools isAppExtension];
    if(self.xmlParser != nil)
    {
        DDLogInfo(@"%@: resetting old xml parser", self->_logtag);
        self.xmlParser = nil;
        [_parseQueue cancelAllOperations];      //throw away all parsed but not processed stanzas (we aborted the parser right now)
    }
    if(!_baseParserDelegate)
    {
        DDLogInfo(@"%@: creating parser delegate", self->_logtag);
        _baseParserDelegate = [[MLBasePaser alloc] initWithCompletion:^(MLXMLNode* _Nullable parsedStanza) {
            DDLogVerbose(@"%@: Parse finished for new <%@> stanza (id=%@)...", self->_logtag, parsedStanza.element, [parsedStanza findFirst:@"/@id"]);
            
            //don't parse any more if we reached > 50 stanzas already parsed and waiting in parse queue
            //this makes ure we don't need to much memory while parsing a flood of stanzas and, in theory,
            //should create a backpressure ino the tcp stream, too
            //the calculated sleep time gives every stanza in the queue ~10ms to be handled (based on statistics)
            BOOL wasSleeping = NO;
            CGFloat availableMemory = (CGFloat)os_proc_available_memory() / 1048576;
            while(self.accountState >= kStateConnected)
            {
                //use a much smaller limit while in appex because memory there is limited to ~32MiB
                unsigned long operationCount = [self->_parseQueue operationCount];
                double usedMemory = [HelperTools report_memory];
                if(!(operationCount > 256 || (appex && usedMemory > (0.5*availableMemory) && (double)operationCount > MAX(2, (0.75*availableMemory) - usedMemory))))
                    break;
                
                double waittime = (double)[self->_parseQueue operationCount] / 256.0;
                DDLogWarn(@"%@: Sleeping %f seconds because parse queue has %lu entries and used/available memory: %.3fMiB / %.3fMiB...", self->_logtag, waittime, (unsigned long)[self->_parseQueue operationCount], usedMemory, availableMemory);
                [NSThread sleepForTimeInterval:waittime];
                wasSleeping = YES;
            }
            if(wasSleeping)
                DDLogWarn(@"%@: Sleeping has ended, parse queue has %lu entries and used/available memory: %.3fMiB / %.3fMiB...", self->_logtag, (unsigned long)[self->_parseQueue operationCount], [HelperTools report_memory], availableMemory);
            
            if(self.accountState < kStateConnected)
            {
                DDLogWarn(@"%@: Throwing away incoming stanza *before* queueing in parse queue, accountState < kStateConnected", self->_logtag);
                return;
            }
            
#ifndef QueryStatistics
            //prime query cache by doing the most used queries in this thread ahead of the receiveQueue processing
            //only preprocess MLXMLNode queries to prime the cache if enough xml nodes are already queued
            //(we don't want to slow down processing by this)
//             if([self->_parseQueue operationCount] > 2)
//             {
//                 //this list contains the upper part of the 0.75 percentile of the statistically most used queries
//                 [parsedStanza find:@"/@id"];
//                 [parsedStanza find:@"/{urn:xmpp:sm:3}r"];
//                 [parsedStanza find:@"/{urn:xmpp:sm:3}a"];
//                 [parsedStanza find:@"/<type=get>"];
//                 [parsedStanza find:@"/<type=set>"];
//                 [parsedStanza find:@"/<type=result>"];
//                 [parsedStanza find:@"/<type=error>"];
//                 [parsedStanza find:@"{urn:xmpp:sid:0}origin-id"];
//                 [parsedStanza find:@"/{jabber:client}presence"];
//                 [parsedStanza find:@"/{jabber:client}message"];
//                 [parsedStanza find:@"/@h|int"];
//                 [parsedStanza find:@"{urn:xmpp:delay}delay"];
//                 [parsedStanza find:@"{http://jabber.org/protocol/muc#user}x/invite"];
//                 [parsedStanza find:@"/<type=headline>/{http://jabber.org/protocol/pubsub#event}event"];
//                 [parsedStanza find:@"{urn:xmpp:receipts}received@id"];
//                 [parsedStanza find:@"{http://jabber.org/protocol/chatstates}*"];
//                 [parsedStanza find:@"{eu.siacs.conversations.axolotl}encrypted/payload"];
//                 [parsedStanza find:@"{urn:xmpp:sid:0}stanza-id@by"];
//                 [parsedStanza find:@"{urn:xmpp:mam:2}result"];
//                 [parsedStanza find:@"{urn:xmpp:chat-markers:0}displayed@id"];
//                 [parsedStanza find:@"body"];
//                 [parsedStanza find:@"{urn:xmpp:mam:2}result@id"];
//                 [parsedStanza find:@"{urn:xmpp:carbons:2}*"];
//             }
#endif
            
            //queue up new stanzas onto the parseQueue which will dispatch them synchronously to the receiveQueue
            //this makes it possible to discard all not already processed but parsed stanzas on disconnect or stream restart etc.
            [self->_parseQueue addOperations:@[[NSBlockOperation blockOperationWithBlock:^{
                //always process stanzas in the receiveQueue
                //use a synchronous dispatch to make sure no (old) tcp buffers of disconnected connections leak into the receive queue on app unfreeze
                DDLogVerbose(@"Synchronously handling next stanza on receive queue (%lu stanzas queued in parse queue, %lu current operations in receive queue, %.3fMiB / %.3fMiB memory used / available)", [self->_parseQueue operationCount], [self->_receiveQueue operationCount], [HelperTools report_memory], (CGFloat)os_proc_available_memory() / 1048576);
                [self->_receiveQueue addOperations:@[[NSBlockOperation blockOperationWithBlock:^{
                    if(self.accountState < kStateConnected)
                    {
                        DDLogWarn(@"Throwing away incoming stanza queued in parse queue, accountState < kStateConnected");
                        return;
                    }
                    NSString* loggedStanza = [NSString stringWithFormat:@"<%@%@/>", parsedStanza.element, [parsedStanza check:@"/@id"] ? [NSString stringWithFormat:@" id='%@'", [parsedStanza findFirst:@"/@id"]] : @""];
                    CFAbsoluteTime isaCloudStanzaStart = CFAbsoluteTimeGetCurrent();
                    [MLNotificationQueue queueNotificationsInBlock:^{
                        //add whole processing of incoming stanzas to one big transaction
                        //this will make it impossible to leave inconsistent database entries on app crashes or iphone crashes/reboots
                        DDLogVerbose(@"Starting transaction for: %@", loggedStanza);
                        [[DataLayer sharedInstance] createTransaction:^{
                            DDLogVerbose(@"Started transaction for: %@", loggedStanza);
                            //don't write data to our tcp stream while inside this db transaction (all effects to the outside world should be transactional, too)
                            [self freezeSendQueue];
                            [self processInput:parsedStanza withDelayedReplay:NO];
                            DDLogVerbose(@"Ending transaction for: %@", loggedStanza);
                        }];
                        DDLogVerbose(@"Ended transaction for: %@", loggedStanza);
                        [self unfreezeSendQueue];      //this will flush all stanzas added inside the db transaction and now waiting in the send queue
                    } onQueue:@"receiveQueue"];
                    [self persistState];        //make sure to persist all state changes triggered by the events in the notification queue
                    [self isaCloudSpinRecordStanza:parsedStanza.element tookMs:(CFAbsoluteTimeGetCurrent() - isaCloudStanzaStart) * 1000.0];
                }]] waitUntilFinished:YES];
            //we have to wait for the stanza/nonza to be handled before parsing the next one to not introduce race conditions
            //between the response to our pipelined stream restart and the parser reset in the sasl success handler
            }]] waitUntilFinished:(self->_accountState < kStateInitStarted ? YES : NO)];
        }];
    }
    else
    {
        DDLogInfo(@"%@: resetting parser delegate", self->_logtag);
        [_baseParserDelegate reset];
    }
    
    //create streaming parser
    self.xmlParser = [[XmlParserBridge alloc] initWith:_baseParserDelegate];
}

-(void) startXMPPStreamWithXMLOpening:(BOOL) withXMLOpening
{
    return [self startXMPPStreamWithXMLOpening:withXMLOpening withStartTLS:NO andDirectWrite:NO];
}

-(void) startXMPPStreamWithXMLOpening:(BOOL) withXMLOpening withStartTLS:(BOOL) withStartTLS andDirectWrite:(BOOL) directWrite
{
    MLXMLNode* xmlOpening = [[MLXMLNode alloc] initWithElement:@"__xml"];
    MLXMLNode* stream = [[MLXMLNode alloc] initWithElement:@"stream:stream" andNamespace:@"jabber:client" withAttributes:@{
        @"xmlns:stream": @"http://etherx.jabber.org/streams",
        @"version": @"1.0",
        @"to": self.connectionProperties.identity.domain,
    } andChildren:@[] andData:nil];
    //only set from-attribute if TLS is already established
    if(self.connectionProperties.server.isDirectTLS || self->_startTLSComplete)
        stream.attributes[@"from"] = self.connectionProperties.identity.jid;
    //ignore starttls stream feature presence and opportunistically try starttls even before receiving the stream features
    //(this is in accordance to RFC 7590: https://tools.ietf.org/html/rfc7590#section-3.1 )
    MLXMLNode* startTLS = [[MLXMLNode alloc] initWithElement:@"starttls" andNamespace:@"urn:ietf:params:xml:ns:xmpp-tls"];
    
    if(directWrite)
    {
        //log stanzas being sent as idempotent data
        if(withXMLOpening)
            [self logOutgoingStanza:xmlOpening withPrefix:@"IDEMPOTENT_SEND" andLoglevel:DDLogFlagDebug];
        [self logOutgoingStanza:stream withPrefix:@"IDEMPOTENT_SEND" andLoglevel:DDLogFlagDebug];
        if(withStartTLS)
            [self logOutgoingStanza:startTLS withPrefix:@"IDEMPOTENT_SEND" andLoglevel:DDLogFlagDebug];
        
        //concatenate everything and directly write it as one single string, wait until this is finished to make sure
        //the direct write is complete when returning from here (not strictly needed, but done for good measure)
        [self->_sendQueue addOperations: @[[NSBlockOperation blockOperationWithBlock:^{
            [self->_outputQueue addObject:[NSString stringWithFormat:@"%@%@%@",
                (withXMLOpening ? xmlOpening.XMLString : @""),
                stream.XMLString,
                (withStartTLS ? startTLS.XMLString : @"")
            ]];
            [self writeFromQueue];      // try to send if there is space
        }]] waitUntilFinished:YES];
    }
    else
    {
        if(withXMLOpening)
            [self send:xmlOpening];
        [self send:stream];
        if(withStartTLS)
            [self send:startTLS];
    }
}

-(void) sendPing:(double) timeout
{
    DDLogVerbose(@"sendPing called");
    [self dispatchAsyncOnReceiveQueue: ^{
        DDLogVerbose(@"sendPing called - now inside receiveQueue");
        
        //make sure we are enabled before doing anything
        if(![[DataLayer sharedInstance] isAccountEnabled:self.accountID])
        {
            DDLogInfo(@"account is disabled, ignoring ping.");
            return;
        }
        
        //this sometimes races with a disconnect triggered by app freeze, but we can't remove this because in some (rare?)
        //cases triggering a reconnect if sendPing was called by the connectivity monitor is the only way to get connected again
        //--> use big reconnect time here to not race (freezing the app and triggering the ping after waking up again is okay)
        if(self.accountState<kStateReconnecting)
        {
            DDLogInfo(@"ping calling reconnect");
            [self reconnect:CONNECT_TIMEOUT];
            return;
        }
        
        if(self.accountState < kStateInitStarted)
        {
            DDLogInfo(@"ping attempted before logged in and bound, ignoring ping.");
            return;
        }
        else if(self.pingTimer)
        {
            DDLogInfo(@"ping already sent, ignoring second ping request.");
            return;
        }
        else if([self->_parseQueue operationCount] > 0)
        {
            if(self->_pingDelayTimer != nil)
                DDLogWarn(@"Ping already delayed, ignoring additional ping...");
            else
            {
                double delayBy = min(timeout, (double)[self->_parseQueue operationCount]);
                DDLogWarn(@"parseQueue overflow, delaying ping by 4 seconds.");
                self->_pingDelayTimer = createTimer(delayBy, (^{
                    [self removeTimerToCancelOnDisconnect:self->_pingDelayTimer];
                    self->_pingDelayTimer = nil;
                    DDLogDebug(@"ping delay expired, retrying ping.");
                    [self sendPing:timeout];
                }));
                [self addTimerToCancelOnDisconnect:self->_pingDelayTimer];
            }
        }
        else
        {
            //start ping timer
            self.pingTimer = createDelayableTimer(timeout, (^{
                self.pingTimer = nil;
                [self dispatchAsyncOnReceiveQueue: ^{
                    //check if someone already called reconnect or disconnect while we were waiting for the ping
                    //(which was called while we still were >= kStateInitStarted)
                    if(self.accountState < kStateInitStarted)
                        DDLogInfo(@"ping took too long, but reconnect or disconnect already in progress, ignoring");
                    else
                    {
                        DDLogInfo(@"ping took too long, reconnecting");
                        [self reconnect];
                    }
                }];
            }));
            monal_void_block_t handler = ^{
                DDLogInfo(@"ping response received, all seems to be well");
                if(self.pingTimer)
                {
                    [self.pingTimer cancel];      //cancel timer (ping was successful)
                    self.pingTimer = nil;
                }
            };
            
            //always use smacks pings if supported (they are shorter and better than iq pings)
            if(self.connectionProperties.supportsSM3)
            {
                DDLogVerbose(@"calling pinging requestSMAck...");
                [self requestSMAck:YES];
                [self addSmacksHandler:handler];
            }
            else
            {
                DDLogVerbose(@"sending out XEP-0199 ping...");
                //send xmpp ping even if server does not support it
                //(the ping iq will get an error response then, which is as good as a normal iq response here)
                XMPPIQ* ping = [[XMPPIQ alloc] initWithType:kiqGetType];
                [ping setiqTo:self.connectionProperties.identity.domain];
                [ping setPing];
                [self sendIq:ping withResponseHandler:^(XMPPIQ* result __unused) {
                    handler();
                } andErrorHandler:^(XMPPIQ* error) {
                    if(error != nil)
                        handler();
                }];
            }
        }
    }];
}

#pragma mark smacks

-(void) addSmacksHandler:(monal_void_block_t) handler
{
    @synchronized(_stateLockObject) {
        [self addSmacksHandler:handler forValue:self.lastOutboundStanza];
    }
}

-(void) addSmacksHandler:(monal_void_block_t) handler forValue:(NSNumber*) value
{
    @synchronized(_stateLockObject) {
        if([value integerValue] < [self.lastOutboundStanza integerValue])
        {
            @throw [NSException exceptionWithName:@"RuntimeException" reason:@"Trying to add smacks handler for value *SMALLER* than current self.lastOutboundStanza, this handler would *never* be triggered!" userInfo:@{
                @"lastOutboundStanza": self.lastOutboundStanza,
                @"value": value,
            }];
        }
        NSDictionary* dic = @{@"value":value, @"handler":handler};
        [_smacksAckHandler addObject:dic];
    }
}

-(void) resendUnackedStanzas
{
    @synchronized(_stateLockObject) {
        DDLogInfo(@"Resending unacked stanzas...");
        NSMutableArray* sendCopy = [[NSMutableArray alloc] initWithArray:self.unAckedStanzas];
        //remove all stanzas from queue and correct the lastOutboundStanza counter accordingly
        self.lastOutboundStanza = [NSNumber numberWithInteger:[self.lastOutboundStanza integerValue] - [self.unAckedStanzas count]];
        //Send appends to the unacked stanzas. Not removing it now will create an infinite loop.
        //It may also result in mutation on iteration
        [self replaceUnackedStanzasWith:[NSMutableArray new]];
        for(NSDictionary* dic in sendCopy)
            [self send:(XMPPStanza*)[dic objectForKey:kStanza]];
        DDLogInfo(@"Done resending unacked stanzas...");
        [self persistState];
    }
}

-(void) resendUnackedMessageStanzasOnly:(NSMutableArray*) stanzas
{
    if(stanzas)
    {
        @synchronized(_stateLockObject) {
            DDLogWarn(@"Resending unacked message stanzas only...");
            NSMutableArray* sendCopy = [[NSMutableArray alloc] initWithArray:stanzas];
            //clear queue because we don't want to repeat resending these stanzas later if the var stanzas points to self.unAckedStanzas here
            [stanzas removeAllObjects];
            for(NSDictionary* dic in sendCopy)
            {
                XMPPStanza* stanza = [dic objectForKey:kStanza];
                //only resend message stanzas because of the smacks error condition
                //but don't add them to our outgoing smacks queue again, if smacks isn't supported
                if([stanza.element isEqualToString:@"message"])
                    [self send:stanza withSmacks:self.connectionProperties.supportsSM3];
            }
            //persist these changes, the queue can now be empty (because smacks enable failed)
            //or contain all the resent stanzas (e.g. only resume failed)
            [self persistState];
        }
    }
}

-(BOOL) shouldTriggerSyncErrorForImportantUnackedOutgoingStanzas
{
    @synchronized(_stateLockObject) {
        DDLogInfo(@"Checking for important unacked stanzas...");
        for(NSDictionary* dic in self.unAckedStanzas)
        {
            MLXMLNode* xmlNode = [dic objectForKey:kStanza];
            //nonzas are not important here
            if(![xmlNode isKindOfClass:[XMPPStanza class]])
                continue;
            XMPPStanza* stanza = (XMPPStanza*)xmlNode;
            //important stanzas are message stanzas containing a body element
            if([stanza.element isEqualToString:@"message"] && [stanza check:@"body"])
                return YES;
        }
    }
    //no important stanzas found
    return NO;
}

-(BOOL) removeAckedStanzasFromQueue:(NSNumber*) hvalue
{
    NSMutableArray* ackHandlerToCall = [[NSMutableArray alloc] initWithCapacity:[_smacksAckHandler count]];
    @synchronized(_stateLockObject) {
        //sanity check
        MLAssert(([self.unAckedStanzas count]+[self.lastHandledOutboundStanza unsignedIntValue])==[self.lastOutboundStanza unsignedIntValue], @"Calculated outgoing stanza count and counted one differ!", (@{
            @"calculated:unAckedStanzas+lastHandledOutboundStanza": @([self.unAckedStanzas count] + [self.lastHandledOutboundStanza unsignedIntValue]),
            @"counted:lastOutboundStanza": self.lastOutboundStanza,
        }));
        //stanza counting bugs on the server are fatal
        if(([hvalue unsignedIntValue] - [self.lastHandledOutboundStanza unsignedIntValue]) > [self.unAckedStanzas count])
        {
            self.streamID = nil;        //we don't ever want to resume this
            NSString* message = [NSString stringWithFormat:
                @"Server acknowledged more stanzas (%@) than sent by client (%@, %@), %@ still waiting to be acked, %@ acked last time",
                hvalue,
                @([self.unAckedStanzas count] + [self.lastHandledOutboundStanza unsignedIntValue]),
                self.lastHandledOutboundStanza,
                @([self.unAckedStanzas count]),
                self.lastHandledOutboundStanza
            ];
            DDLogError(@"Stream error: %@", message);
            [self postError:message withIsSevere:NO];
            MLXMLNode* streamError = [[MLXMLNode alloc] initWithElement:@"stream:error" withAttributes:@{@"type": @"cancel"} andChildren:@[
                [[MLXMLNode alloc] initWithElement:@"undefined-condition" andNamespace:@"urn:ietf:params:xml:ns:xmpp-streams" withAttributes:@{} andChildren:@[] andData:nil],
                [[MLXMLNode alloc] initWithElement:@"handled-count-too-high" andNamespace:@"urn:xmpp:sm:3" withAttributes:@{
                    @"h": [hvalue stringValue],
                    @"send-count": [self.lastOutboundStanza stringValue],
                } andChildren:@[] andData:nil],
                [[MLXMLNode alloc] initWithElement:@"text" andNamespace:@"urn:ietf:params:xml:ns:xmpp-streams" withAttributes:@{} andChildren:@[] andData:message],
            ] andData:nil];
            [self reconnectWithStreamError:streamError];
            return YES;
        }
        //stanza counting bugs on the server are fatal
        if([hvalue unsignedIntValue] < [self.lastHandledOutboundStanza unsignedIntValue])
        {
            self.streamID = nil;        //we don't ever want to resume this
            NSString* message = [NSString stringWithFormat:@"Server acknowledged less stanzas (%@) than last time (%@)", hvalue, self.lastHandledOutboundStanza];
            DDLogError(@"Stream error: %@", message);
            [self postError:message withIsSevere:NO];
            MLXMLNode* streamError = [[MLXMLNode alloc] initWithElement:@"stream:error" withAttributes:@{@"type": @"cancel"} andChildren:@[
                [[MLXMLNode alloc] initWithElement:@"undefined-condition" andNamespace:@"urn:ietf:params:xml:ns:xmpp-streams" withAttributes:@{} andChildren:@[] andData:nil],
                [[MLXMLNode alloc] initWithElement:@"text" andNamespace:@"urn:ietf:params:xml:ns:xmpp-streams" withAttributes:@{} andChildren:@[] andData:message],
            ] andData:nil];
            [self reconnectWithStreamError:streamError];
            return YES;
        }
        
        self.lastHandledOutboundStanza = hvalue;
        if([self.unAckedStanzas count]>0)
        {
            NSMutableArray* iterationArray = [[NSMutableArray alloc] initWithArray:self.unAckedStanzas];
            DDLogDebug(@"removeAckedStanzasFromQueue: hvalue %@, lastOutboundStanza %@", hvalue, self.lastOutboundStanza);
            NSMutableArray* discard = [[NSMutableArray alloc] initWithCapacity:[self.unAckedStanzas count]];
            for(NSDictionary* dic in iterationArray)
            {
                NSNumber* stanzaNumber = [dic objectForKey:kQueueID];
                MLXMLNode* node = [dic objectForKey:kStanza];
                //having a h value of 1 means the first stanza was acked and the first stanza has a kQueueID of 0
                if([stanzaNumber integerValue]<[hvalue integerValue])
                {
                    [discard addObject:dic];
                    
                    //signal successful delivery to the server to all notification listeners
                    //(NOT the successful delivery to the receiving client, see the implementation of XEP-0184 for that)
                    if([node isKindOfClass:[XMPPMessage class]])
                    {
                        XMPPMessage* messageNode = (XMPPMessage*)node;
                        if(messageNode.id)
                        {
                            [self isaCloudSpinAnswerFor:messageNode.id kind:@"server ack"];
                            [[MLNotificationQueue currentQueue] postNotificationName:kMonalSentMessageNotice object:self userInfo:@{@"message":messageNode}];
                        }
                    }
                }
            }

            [iterationArray removeObjectsInArray:discard];
            [self replaceUnackedStanzasWith:iterationArray];

            //persist these changes (but only if we actually made some changes)
            if([discard count])
                [self persistState];
        }
        
        DDLogVerbose(@"_smacksAckHandler: %@", _smacksAckHandler);
        //remove registered smacksAckHandler that will be called now
        for(NSDictionary* dic in _smacksAckHandler)
            if([[dic objectForKey:@"value"] integerValue] <= [hvalue integerValue])
            {
                DDLogVerbose(@"Adding smacks ack handler to call list: %@", dic);
                [ackHandlerToCall addObject:dic];
            }
        [_smacksAckHandler removeObjectsInArray:ackHandlerToCall];
    }
    
    //call registered smacksAckHandler that got sorted out
    for(NSDictionary* dic in ackHandlerToCall)
    {
        DDLogVerbose(@"Now calling smacks ack handler: %@", dic);
        ((monal_void_block_t)dic[@"handler"])();
    }
    
    return NO;
}

-(void) requestSMAck:(BOOL) force
{
    //caution: this could be called from sendQueue, too!
    MLXMLNode* rNode;
    @synchronized(_stateLockObject) {
        unsigned long unackedCount = (unsigned long)[self.unAckedStanzas count];
        if(self.accountState >= kStateInitStarted && self.connectionProperties.supportsSM3 &&
            ((!self.smacksRequestInFlight && unackedCount>0) || force)
        ) {
            DDLogVerbose(@"requesting smacks ack...");
            rNode = [[MLXMLNode alloc] initWithElement:@"r" andNamespace:@"urn:xmpp:sm:3" withAttributes:@{} andChildren:@[] andData:nil];
            self.smacksRequestInFlight = YES;
        }
        else
            DDLogDebug(@"no smacks request, there is nothing pending or a request already in flight...");
    }
    if(rNode)
        [self send:rNode];
}

-(void) sendLastAck
{
    //send last smacks ack as required by smacks revision 1.5.2
    if(self.connectionProperties.supportsSM3)
    {
        DDLogInfo(@"sending last ack");
        [self sendSMAck:NO];
    }
}

-(void) sendSMAck:(BOOL) queuedSend
{
    //don't send anything before a resource is bound and smacks was enabled
    if(self.accountState < kStateInitStarted || !self.connectionProperties.supportsSM3)
        return;
    
    NSDictionary* dic;
    @synchronized(_stateLockObject) {
        dic = @{
            @"h":[NSString stringWithFormat:@"%@",self.lastHandledInboundStanza],
        };
    }
    MLXMLNode* aNode = [[MLXMLNode alloc] initWithElement:@"a" andNamespace:@"urn:xmpp:sm:3" withAttributes:dic andChildren:@[] andData:nil];
    if(queuedSend)
        [self send:aNode];
    else      //this should only be done from sendQueue (e.g. by sendLastAck())
        [self writeToStream:aNode.XMLString];		// dont even bother queueing
}

#pragma mark - stanza handling

-(void) processInput:(MLXMLNode*) parsedStanza withDelayedReplay:(BOOL) delayedReplay
{
    if(delayedReplay)
        [self logIncomingStanza:parsedStanza withPrefix:@"delayedReplay of Stanza" andLoglevel:DDLogFlagInfo];
    else
        [self logIncomingStanza:parsedStanza withPrefix:@"RECV Stanza" andLoglevel:DDLogFlagInfo];
    
    //update stanza counter statistics
    self->_catchupStanzaCounter++;
    
    //restart logintimer for every incoming stanza when not logged in (don't do anything without a running timer)
    if(!delayedReplay && self.loginTimer != nil && self->_accountState < kStateLoggedIn)
        [self reinitLoginTimer];
    
    //only process most stanzas/nonzas after having a secure context
    if(self.connectionProperties.server.isDirectTLS || self->_startTLSComplete)
    {
        if([parsedStanza check:@"/{urn:xmpp:sm:3}r"] && self.connectionProperties.supportsSM3 && self.accountState >= kStateInitStarted)
        {
            [self sendSMAck:YES];
        }
        else if([parsedStanza check:@"/{urn:xmpp:sm:3}a"] && self.connectionProperties.supportsSM3 && self.accountState >= kStateInitStarted)
        {
            NSNumber* h = [parsedStanza findFirst:@"/@h|int"];
            if(h==nil)
                return [self invalidXMLError];
            
            @synchronized(_stateLockObject) {
                //remove acked messages
                //don't try to continue, if removeAckedStanzasFromQueue returned an error (it will trigger a reconnect in these cases)
                BOOL error = [self removeAckedStanzasFromQueue:h];
                if(!error)
                {
                    self.smacksRequestInFlight = NO;        //ack returned
                    [self requestSMAck:NO];                 //request ack again (will only happen if queue is not empty)
                }
            }
        }
        else if([parsedStanza check:@"/{jabber:client}presence"] && self.accountState >= kStateInitStarted)
        {
            XMPPPresence* presenceNode = (XMPPPresence*)parsedStanza;
            
            //sanity: check if presence from and to attributes are valid and throw it away if not
            if([@"" isEqualToString:presenceNode.from] || [@"" isEqualToString:presenceNode.to] || [presenceNode.fromHost containsString:@"@"] || [presenceNode.toHost containsString:@"@"])
            {
                DDLogError(@"sanity check failed for presence node, ignoring presence: %@", presenceNode);
                //mark stanza as handled even if we don't process it further (we still received it, so we have to count it)
                [self incrementLastHandledStanzaWithDelayedReplay:delayedReplay];
                return;
            }
            
            //sanitize: no from or to always means own bare/full jid
            if(!presenceNode.from)
                presenceNode.from = self.connectionProperties.identity.jid;
            if(!presenceNode.to)
                presenceNode.to = self.connectionProperties.identity.fullJid;
            
            //sanity: check if toUser points to us and throw it away if not
            if(![self.connectionProperties.identity.jid isEqualToString:presenceNode.toUser])
            {
                DDLogError(@"sanity check failed presence node, ignoring presence: %@", presenceNode);
                //mark stanza as handled even if we don't process it further (we still received it, so we have to count it)
                [self incrementLastHandledStanzaWithDelayedReplay:delayedReplay];
                return;
            }
            
            MLContact* contact = [MLContact createContactFromJid:presenceNode.fromUser andAccountID:self.accountID];
            if([presenceNode.fromUser isEqualToString:self.connectionProperties.identity.jid])
            {
                DDLogInfo(@"got self presence");
                
                //ignore special presences for status updates (they don't have one)
                if(![presenceNode check:@"/@type"])
                {
                    NSMutableDictionary* accountDetails = [[DataLayer sharedInstance] detailsForAccount:self.accountID];
                    accountDetails[@"statusMessage"] = [presenceNode check:@"status#"] ? [presenceNode findFirst:@"status#"] : @"";
                    [[DataLayer sharedInstance] updateAccounWithDictionary:accountDetails];
                }
            }
            else
            {
                if([presenceNode check:@"/<type=subscribe>"])
                {
                    // check if we need a contact request
                    NSDictionary* contactSub = [[DataLayer sharedInstance] getSubscriptionForContact:contact.contactJid andAccount:contact.accountID];
                    DDLogVerbose(@"Got subscription request for contact %@ having subscription status: %@", presenceNode.fromUser, contactSub);
                    NSString* subscription = [contactSub objectForKey:@"subscription"];
                    NSString* ask = [contactSub objectForKey:@"ask"];
                    //isaCloud: bug fix. The old first condition also caught subscription==to (we already added them), so that case
                    //never reached the auto-accept branch and their "subscribe" came back as a new contact request (with notification).
                    //Now, if we already added them or asked them, we accept their request silently (only "subscribed", no new "subscribe", no notification).
                    if(contactSub && ([subscription isEqualToString:kSubFrom] || [subscription isEqualToString:kSubBoth]))
                    {
                        //they are already subscribed to us: nothing to decide
                        DDLogInfo(@"Ignoring subscribe request of %@, they are already subscribed to us", presenceNode.fromUser);
                    }
                    else if(contactSub && ([subscription isEqualToString:kSubTo] || [ask isEqualToString:kAskSubscribe]))
                    {
                        //we already added them (or asked them): accept their request without a new request, notification or "subscribe" back
                        DDLogInfo(@"Auto-accepting subscribe request of %@, we already added or asked them", presenceNode.fromUser);
                        [[DataLayer sharedInstance] deleteContactRequest:contact];
                        XMPPPresence* acceptPresence = [XMPPPresence new];
                        [acceptPresence subscribedContact:contact];
                        [self send:acceptPresence];
                    }
                    else
                        [[DataLayer sharedInstance] addContactRequest:contact];
                    
                    //wait 1 sec for nickname and profile image to be processed, then send out kMonalContactRefresh notification
                    createTimer(1.0, (^{
                        [[MLNotificationQueue currentQueue] postNotificationName:kMonalContactRefresh object:self userInfo:@{
                            @"contact": [MLContact createContactFromJid:presenceNode.fromUser andAccountID:self.accountID]
                        }];
                    }));
                }
                
                if([presenceNode check:@"/<type=unsubscribe>"])
                {
                    // check if we need a contact request
                    NSDictionary* contactSub = [[DataLayer sharedInstance] getSubscriptionForContact:contact.contactJid andAccount:contact.accountID];
                    DDLogVerbose(@"Got unsubscribe request of contact %@ having subscription status: %@", presenceNode.fromUser, contactSub);
                    [[DataLayer sharedInstance] deleteContactRequest:contact];
                    
                    //wait 1 sec for nickname and profile image to be processed, then send out kMonalContactRefresh notification
                    createTimer(1.0, (^{
                        [[MLNotificationQueue currentQueue] postNotificationName:kMonalContactRefresh object:self userInfo:@{
                            @"contact": [MLContact createContactFromJid:presenceNode.fromUser andAccountID:self.accountID]
                        }];
                    }));
                }
                
                if([presenceNode check:@"/<type=unsubscribed>"])
                {
                    // check if we need a contact request
                    NSDictionary* contactSub = [[DataLayer sharedInstance] getSubscriptionForContact:contact.contactJid andAccount:contact.accountID];
                    DDLogVerbose(@"Got unsubscribed/contact deny request of contact %@ having subscription status: %@", presenceNode.fromUser, contactSub);
                    
                    //wait 1 sec for nickname and profile image to be processed, then send out kMonalContactRefresh notification
                    createTimer(1.0, (^{
                        [[MLNotificationQueue currentQueue] postNotificationName:kMonalContactRefresh object:self userInfo:@{
                            @"contact": [MLContact createContactFromJid:presenceNode.fromUser andAccountID:self.accountID],
                            @"unsubscribed": @YES,
                        }];
                    }));
                }

                if(contact.isMuc || [presenceNode check:@"{http://jabber.org/protocol/muc#user}x"] || [presenceNode check:@"{http://jabber.org/protocol/muc}x"])
                {
                    //only handle presences for mucs we know
                    if([[DataLayer sharedInstance] isBuddyMuc:presenceNode.fromUser forAccount:self.accountID])
                        [self.mucProcessor processPresence:presenceNode];
                    else
                        DDLogError(@"Got presence of unknown muc %@, ignoring...", presenceNode.fromUser);
                    
                    //mark this stanza as handled
                    [self incrementLastHandledStanzaWithDelayedReplay:delayedReplay];
                    return;
                }
                
                if(![[HelperTools defaultsDB] boolForKey: @"allowNonRosterContacts"] && !contact.isSubscribedFrom)
                {
                    //mark this stanza as handled
                    [self incrementLastHandledStanzaWithDelayedReplay:delayedReplay];
                    return;
                }

                if(![presenceNode check:@"/@type"])
                {
                    DDLogVerbose(@"presence notice from %@", presenceNode.fromUser);
                    if(contact.isMuc)
                        [self.mucProcessor processPresence:presenceNode];
                    else
                    {
                        contact.state = [presenceNode findFirst:@"show#"];
                        contact.statusMessage = [presenceNode findFirst:@"status#"];

                        //add contact if possible (ignore already existing contacts)
                        [[DataLayer sharedInstance] addContact:presenceNode.fromUser forAccount:self.accountID nickname:nil];

                        //clear the state field in db and reset the ver hash for this resource
                        [[DataLayer sharedInstance] setOnlineBuddy:presenceNode forAccount:self.accountID];
                        
                        //update buddy state
                        [[DataLayer sharedInstance] setBuddyState:presenceNode forAccount:self.accountID];
                        [[DataLayer sharedInstance] setBuddyStatus:presenceNode forAccount:self.accountID];
                        
                        [[MLNotificationQueue currentQueue] postNotificationName:kMonalNewPresenceNotice object:self userInfo:@{
                            @"jid": presenceNode.fromUser,
                            @"accountID": self.accountID,
                            @"resource": nilWrapper(presenceNode.fromResource),
                            @"available": @YES,
                        }];
                    }
                }
                else if([presenceNode check:@"/<type=unavailable>"])
                {
                    DDLogVerbose(@"Updating lastInteraction from unavailable presence...");
                    [[DataLayer sharedInstance] setOfflineBuddy:presenceNode forAccount:self.accountID];
                    
                    [[MLNotificationQueue currentQueue] postNotificationName:kMonalNewPresenceNotice object:self userInfo:@{
                        @"jid": presenceNode.fromUser,
                        @"accountID": self.accountID,
                        @"resource": nilWrapper(presenceNode.fromResource),
                        @"available": @NO,
                    }];
                    
                    //inform other parts of our system that the lastInteraction timestamp has potentially changed
                    //(e.g. no supporting resource online anymore)
                    [[MLNotificationQueue currentQueue] postNotificationName:kMonalLastInteractionUpdatedNotice object:self userInfo:@{
                        @"jid": presenceNode.fromUser,
                        @"accountID": self.accountID,
                        @"lastInteraction": nilWrapper([[DataLayer sharedInstance] lastInteractionOfJid:presenceNode.fromUser forAccountID:self.accountID]),
                        @"isTyping": @NO,
                        @"resource": nilWrapper(presenceNode.fromResource),
                    }];
                }

                //handle entity capabilities (this has to be done *after* setOnlineBuddy which sets the ver hash for the resource to "")
                if(
                    [presenceNode check:@"{http://jabber.org/protocol/caps}c@hash"] &&
                    [presenceNode check:@"{http://jabber.org/protocol/caps}c@ver"] &&
                    presenceNode.fromUser &&
                    presenceNode.fromResource
                )
                {
                    NSString* newVer = [presenceNode findFirst:@"{http://jabber.org/protocol/caps}c@ver"];
                    BOOL shouldQueryCaps = NO;
                    if(![@"sha-1" isEqualToString:[presenceNode findFirst:@"{http://jabber.org/protocol/caps}c@hash"]])
                    {
                        DDLogWarn(@"Unknown caps hash algo '%@', requesting disco query without checking hash!", [presenceNode findFirst:@"{http://jabber.org/protocol/caps}c@hash"]);
                        shouldQueryCaps = YES;
                    }
                    else
                    {
                        NSString* ver = [[DataLayer sharedInstance] getVerForUser:presenceNode.fromUser andResource:presenceNode.fromResource onAccountID:self.accountID];
                        if(!ver || ![ver isEqualToString:newVer])     //caps hash of resource changed
                            [[DataLayer sharedInstance] setVer:newVer forUser:presenceNode.fromUser andResource:presenceNode.fromResource onAccountID:self.accountID];

                        if(![[DataLayer sharedInstance] getCapsforVer:newVer onAccountID:self.accountID])
                        {
                            DDLogInfo(@"Presence included unknown caps hash %@, requesting disco query", newVer);
                            shouldQueryCaps = YES;
                        }
                    }
                    
                    if(shouldQueryCaps)
                    {
                        if([_runningCapsQueries containsObject:newVer])
                            DDLogInfo(@"Presence included unknown caps hash %@, but disco query already running, not querying again", newVer);
                        else
                        {
                            DDLogInfo(@"Querying disco for caps hash: %@", newVer);
                            XMPPIQ* discoInfo = [[XMPPIQ alloc] initWithType:kiqGetType];
                            [discoInfo setiqTo:presenceNode.from];
                            [discoInfo setDiscoInfoNode];
                            [self sendIq:discoInfo withHandler:$newHandler(MLIQProcessor, handleEntityCapsDisco)];
                            [_runningCapsQueries addObject:newVer];
                        }
                    }
                }
                
                //handle last interaction time (this must be done *after* parsing the ver attribute to get the cached capabilities)
                //ignore special presences (unsubscribe/subscribe, unavailable etc.) not carrying an idle element
                if(![presenceNode check:@"/@type"] && presenceNode.fromResource)
                {
                    DDLogVerbose(@"Updating lastInteraction from normal presence...");
                    //findFirst: will return nil for lastInteraction = "online" --> DataLayer will handle that correctly
                    [[DataLayer sharedInstance] setLastInteraction:[presenceNode findFirst:@"{urn:xmpp:idle:1}idle@since|datetime"] forJid:presenceNode.fromUser andResource:presenceNode.fromResource onAccountID:self.accountID];
                    
                    //reset last interaction if at least one resource is online and we don't know of any resource supporting the idle element
                    //--> the user will have to connect with a supporting client to get the idle display back
                    BOOL lastInteractionSupportedByAnyResource = [[DataLayer sharedInstance] checkCap:@"urn:xmpp:idle:1" forUser:presenceNode.fromUser onAccountID:self.accountID];
                    if(!lastInteractionSupportedByAnyResource)
                        [[DataLayer sharedInstance] resetGlobalLastInteractionForJid:presenceNode.fromUser onAccountID:self.accountID];
                    
                    //inform other parts of our system that the lastInteraction timestamp has changed
                    [[MLNotificationQueue currentQueue] postNotificationName:kMonalLastInteractionUpdatedNotice object:self userInfo:@{
                        @"jid": presenceNode.fromUser,
                        @"accountID": self.accountID,
                        @"lastInteraction": nilWrapper([[DataLayer sharedInstance] lastInteractionOfJid:presenceNode.fromUser forAccountID:self.accountID]),
                        @"isTyping": @NO,
                        @"resource": nilWrapper(presenceNode.fromResource),
                    }];
                }
            }
            
            //only mark stanza as handled *after* processing it
            [self incrementLastHandledStanzaWithDelayedReplay:delayedReplay];
        }
        else if([parsedStanza check:@"/{jabber:client}message"] && self.accountState >= kStateInitStarted)
        {
            //outerMessageNode and messageNode are the same for messages not carrying a carbon copy or mam result
            XMPPMessage* originalParsedStanza = (XMPPMessage*)[parsedStanza copy];
            XMPPMessage* outerMessageNode = (XMPPMessage*)parsedStanza;
            XMPPMessage* messageNode = outerMessageNode;
            
            //sanity: check if outer message from and to attributes are valid and throw it away if not
            if([@"" isEqualToString:outerMessageNode.from] || [@"" isEqualToString:outerMessageNode.to] || [outerMessageNode.fromHost containsString:@"@"] || [outerMessageNode.toHost containsString:@"@"])
            {
                DDLogError(@"sanity check failed for outer message node, ignoring message: %@", outerMessageNode);
                //mark stanza as handled even if we don't process it further (we still received it, so we have to count it)
                [self incrementLastHandledStanzaWithDelayedReplay:delayedReplay];
                return;
            }
            
            //sanitize outer node: no from or to always means own bare/full jid
            if(!outerMessageNode.from)
                outerMessageNode.from = self.connectionProperties.identity.jid;
            if(!outerMessageNode.to)
                outerMessageNode.to = self.connectionProperties.identity.fullJid;
            
            //sanity: check if toUser points to us and throw it away if not
            if(![self.connectionProperties.identity.jid isEqualToString:outerMessageNode.toUser])
            {
                DDLogError(@"sanity check failed for outer message node, ignoring message: %@", outerMessageNode);
                //mark stanza as handled even if we don't process it further (we still received it, so we have to count it)
                [self incrementLastHandledStanzaWithDelayedReplay:delayedReplay];
                return;
            }
            
            //extract inner message if mam result or carbon copy
            //the original "outer" message will be kept in outerMessageNode while the forwarded stanza will be stored in messageNode
            if([outerMessageNode check:@"{urn:xmpp:mam:2}result"])          //mam result
            {
                //wrap everything in lock instead of writing the boolean result into a temp var because incrementLastHandledStanza
                //is wrapped in this lock, too (and we don't call anything else here)
                @synchronized(_stateLockObject) {
                    if(_runningMamQueries[[outerMessageNode findFirst:@"{urn:xmpp:mam:2}result@queryid"]] == nil)
                    {
                        DDLogError(@"mam results must be asked for, ignoring this spoofed mam result having queryid: %@!", [outerMessageNode findFirst:@"{urn:xmpp:mam:2}result@queryid"]);
                        DDLogError(@"allowed mam queryids are: %@", _runningMamQueries);
                        //even these stanzas have to be counted by smacks
                        [self incrementLastHandledStanzaWithDelayedReplay:delayedReplay];
                        return;
                    }
                }
                
                //create a new XMPPMessage node instead of only a MLXMLNode because messages have some convenience properties and methods
                messageNode = [[XMPPMessage alloc] initWithXMPPMessage:[outerMessageNode findFirst:@"{urn:xmpp:mam:2}result/{urn:xmpp:forward:0}forwarded/{jabber:client}message"]];
                
                //sanity check: if mam query is not our own archive, this is a muc archive and the fromUser
                //of the inner stanza should always match the bare jid of our muc we queried the archive of
                XMPPIQ* mamQueryNode = _runningMamQueries[[outerMessageNode findFirst:@"{urn:xmpp:mam:2}result@queryid"]];  //we already checked for existence above
                if(
                    //not queried our own archive
                    !(
                        mamQueryNode.toUser==nil ||
                        [@"" isEqualToString:mamQueryNode.toUser] ||
                        [self.connectionProperties.identity.jid isEqualToString:mamQueryNode.toUser]
                    //but fromUser is not the bare jid we queried the archive from
                    ) && 
                    ![messageNode.fromUser isEqualToString:mamQueryNode.toUser]
                ) {
                    DDLogError(@"muc mam results must not contain 1:1 message stanzas, ignoring this spoofed mam result having queryid: %@!", [outerMessageNode findFirst:@"{urn:xmpp:mam:2}result@queryid"]);
                    //even these stanzas have to be counted by smacks
                    [self incrementLastHandledStanzaWithDelayedReplay:delayedReplay];
                    return;
                }
                
                //move mam:2 delay timestamp into forwarded message stanza if the forwarded stanza does not have one already
                //that makes parsing a lot easier later on and should not do any harm, even when resending/forwarding this inner stanza
                if([outerMessageNode check:@"{urn:xmpp:mam:2}result/{urn:xmpp:forward:0}forwarded/{urn:xmpp:delay}delay"] && ![messageNode check:@"{urn:xmpp:delay}delay"])
                    [messageNode addChildNode:[outerMessageNode findFirst:@"{urn:xmpp:mam:2}result/{urn:xmpp:forward:0}forwarded/{urn:xmpp:delay}delay"]];
                
                DDLogDebug(@"mam extracted, messageNode is now: %@", messageNode);
            }
            else if([outerMessageNode check:@"{urn:xmpp:carbons:2}*"])     //carbon copy
            {
                if(!self.connectionProperties.usingCarbons2)
                {
                    DDLogError(@"carbon copies not enabled, ignoring this spoofed carbon copy!");
                    //even these stanzas have to be counted by smacks
                    [self incrementLastHandledStanzaWithDelayedReplay:delayedReplay];
                    return;
                }
                
                if(![self.connectionProperties.identity.jid isEqualToString:outerMessageNode.from])
                {
                    DDLogError(@"carbon copies must be from our bare jid, ignoring this spoofed carbon copy!");
                    //even these stanzas have to be counted by smacks
                    [self incrementLastHandledStanzaWithDelayedReplay:delayedReplay];
                    return;
                }
                
                //create a new XMPPMessage node instead of only a MLXMLNode because messages have some convenience properties and methods
                messageNode = [[XMPPMessage alloc] initWithXMPPMessage:[outerMessageNode findFirst:@"{urn:xmpp:carbons:2}*/{urn:xmpp:forward:0}forwarded/{jabber:client}message"]];
                
                //move carbon copy delay timestamp into forwarded message stanza if the forwarded stanza does not have one already
                //that makes parsing a lot easier later on and should not do any harm, even when resending/forwarding this inner stanza
                if([outerMessageNode check:@"{urn:xmpp:delay}delay"] && ![messageNode check:@"{urn:xmpp:delay}delay"])
                    [messageNode addChildNode:[outerMessageNode findFirst:@"{urn:xmpp:delay}delay"]];
                
                DDLogDebug(@"carbon extracted, messageNode is now: %@", messageNode);
            }
            
            //sanity: check if inner message from and to attributes are valid and throw it away if not
            if([@"" isEqualToString:messageNode.from] || [@"" isEqualToString:messageNode.to] || [messageNode.fromHost containsString:@"@"] || [messageNode.toHost containsString:@"@"])
            {
                DDLogError(@"sanity check failed for inner message node, ignoring message: %@", messageNode);
                //mark stanza as handled even if we don't process it further (we still received it, so we have to count it)
                [self incrementLastHandledStanzaWithDelayedReplay:delayedReplay];
                return;
            }
            
            //sanitize inner node: no from or to always means own bare jid
            if(!messageNode.from)
                messageNode.from = self.connectionProperties.identity.jid;
            if(!messageNode.to)
                messageNode.to = self.connectionProperties.identity.fullJid;
            
            //sanity: check if toUser or fromUser points to us and throw it away if not
            if([self.connectionProperties.identity.jid isEqualToString:messageNode.toUser] == NO && [self.connectionProperties.identity.jid isEqualToString:messageNode.fromUser] == NO)
            {
                DDLogError(@"sanity check failed for inner message node, ignoring message: %@", messageNode);
                //mark stanza as handled even if we don't process it further (we still received it, so we have to count it)
                [self incrementLastHandledStanzaWithDelayedReplay:delayedReplay];
                return;
            }
            
            //assert on wrong from and to values
            MLAssert(![messageNode.fromUser containsString:@"/"], @"messageNode.fromUser contains resource!", messageNode);
            MLAssert(![messageNode.toUser containsString:@"/"], @"messageNode.toUser contains resource!", messageNode);
            MLAssert(![outerMessageNode.fromUser containsString:@"/"], @"outerMessageNode.fromUser contains resource!", outerMessageNode);
            MLAssert(![outerMessageNode.toUser containsString:@"/"], @"outerMessageNode.toUser contains resource!", outerMessageNode);
            
            //capture normal (non-mam-result) messages for later processing while we are doing a mam catchup (even headline messages)
            //do so only while this archiveJid is listed in self.inCatchup
            //(of course we DON'T handle already delayed message stanzas here)
            if(!delayedReplay && (
                (
                    ![[messageNode findFirst:@"/@type"] isEqualToString:@"groupchat"] &&
                    self.inCatchup[self.connectionProperties.identity.jid] != nil &&
                    ![outerMessageNode check:@"{urn:xmpp:mam:2}result"]
                ) || (
                    [[messageNode findFirst:@"/@type"] isEqualToString:@"groupchat"] &&
                    self.inCatchup[messageNode.fromUser] != nil &&
                    ![outerMessageNode check:@"{urn:xmpp:mam:2}result"]
                )
            )) {
                DDLogInfo(@"Saving incoming message node to delayedMessageStanzas...");
                [self delayIncomingMessageStanzaUntilCatchupDone:originalParsedStanza];
            }
            //only process mam results when they are *not* for priming the database with the initial stanzaid (the id will be taken from the iq result)
            //we do this because we don't want to randomly add one single message to our history db after the user installs the app / adds a new account
            //if the user wants to see older messages he can retrieve them using the ui (endless upscrolling through mam)
            //we don't want to process messages going backwards in time, too (e.g. MLhistory:* mam queries)
            else if(![outerMessageNode check:@"{urn:xmpp:mam:2}result"] || [[outerMessageNode findFirst:@"{urn:xmpp:mam:2}result@queryid"] hasPrefix:@"MLcatchup:"])
            {
                DDLogInfo(@"Processing message stanza (delayedReplay=%@)...", bool2str(delayedReplay));
                
                //process message
                [MLMessageProcessor processMessage:messageNode andOuterMessage:outerMessageNode forAccount:self];
                
                NSString* stanzaid = [outerMessageNode findFirst:@"{urn:xmpp:mam:2}result@id"];
                //extract stanza-id from message itself and check stanza-id @by according to the rules outlined in XEP-0359
                if(!stanzaid)
                {
                    if(![messageNode check:@"/<type=groupchat>"] && [self.connectionProperties.identity.jid isEqualToString:[messageNode findFirst:@"{urn:xmpp:sid:0}stanza-id@by"]])
                        stanzaid = [messageNode findFirst:@"{urn:xmpp:sid:0}stanza-id@id"];
                    else if([messageNode check:@"/<type=groupchat>"] && [messageNode.fromUser isEqualToString:[messageNode findFirst:@"{urn:xmpp:sid:0}stanza-id@by"]])
                        stanzaid = [messageNode findFirst:@"{urn:xmpp:sid:0}stanza-id@id"];
                }
                
                //handle stanzaids of groupchats differently (because groupchat messages do not enter the user's mam archive, but only the archive of the muc server)
                if(stanzaid && [messageNode check:@"/<type=groupchat>"])
                {
                    DDLogVerbose(@"Updating lastStanzaId of muc archive %@ in database to: %@", messageNode.fromUser, stanzaid);
                    [[DataLayer sharedInstance] setLastStanzaId:stanzaid forMuc:messageNode.fromUser andAccount:self.accountID];
                }
                else if(stanzaid && ![messageNode check:@"/<type=groupchat>"])
                {
                    DDLogVerbose(@"Updating lastStanzaId of user archive in database to: %@", stanzaid);
                    [[DataLayer sharedInstance] setLastStanzaId:stanzaid forAccount:self.accountID];
                }
            }
            else if([[outerMessageNode findFirst:@"{urn:xmpp:mam:2}result@queryid"] hasPrefix:@"MLhistory:"])
                [self addMessageToMamPageArray:@{@"outerMessageNode": outerMessageNode, @"messageNode": messageNode}];       //add message to mam page array to be processed later
            
            //only mark stanza as handled *after* processing it
            [self incrementLastHandledStanzaWithDelayedReplay:delayedReplay];
        }
        //nearly all iqs accepted must be a response to something requested
        //--> no kStateInitStarted, kStateBound or kStateBinding gatekeeping needed
        //see processUnboundIq:forAccount: in MLIQProcessor.m for more information
        else if([parsedStanza check:@"/{jabber:client}iq"])
        {
            XMPPIQ* iqNode = (XMPPIQ*)parsedStanza;
            
            //openfire compatibility: remove iq-to of bind
            if([self.connectionProperties.serverIdentity isEqualToString:@"https://www.igniterealtime.org/projects/openfire/"] && [iqNode check:@"/{jabber:client}iq<type=result>/{urn:ietf:params:xml:ns:xmpp-bind}bind"])
                iqNode.to = nil;
            
            //sanity: check if iq from and to attributes are valid and throw it away if not
            if([@"" isEqualToString:iqNode.from] || [@"" isEqualToString:iqNode.to] || [iqNode.fromHost containsString:@"@"] || [iqNode.toHost containsString:@"@"])
            {
                DDLogError(@"sanity check failed for iq node, ignoring iq: %@", [self isaCloudFediverseLogText:iqNode] ?: iqNode);      //isaCloud fediverse: no address in the log
                //mark stanza as handled even if we don't process it further (we still received it, so we have to count it)
                [self incrementLastHandledStanzaWithDelayedReplay:delayedReplay];
                return;
            }
            
            //sanitize: no from or to always means own bare jid
            if(!iqNode.from)
                iqNode.from = self.connectionProperties.identity.jid;
            if(!iqNode.to)
                iqNode.to = self.connectionProperties.identity.fullJid;
            
            //sanity: check if iq id and type attributes are present and toUser points to us and throw it away if not
            //use parsedStanza instead of iqNode to be sure we get the raw values even if ids etc. get added automatically to iq stanzas if accessed as XMPPIQ* object
            if(![parsedStanza check:@"/@id"] || ![parsedStanza check:@"/@type"] || ![self.connectionProperties.identity.jid isEqualToString:iqNode.toUser])
            {
                DDLogError(@"sanity check failed for iq node, ignoring iq: %@", [self isaCloudFediverseLogText:iqNode] ?: iqNode);      //isaCloud fediverse: no address in the log
                //mark stanza as handled even if we don't process it further (we still received it, so we have to count it)
                [self incrementLastHandledStanzaWithDelayedReplay:delayedReplay];
                return;
            }
            
            //remove handled mam queries from _runningMamQueries
            if([iqNode check:@"/<type=result>/{urn:xmpp:mam:2}fin"] && _runningMamQueries[[iqNode findFirst:@"/@id"]] != nil)
                [_runningMamQueries removeObjectForKey:[iqNode findFirst:@"/@id"]];
            else if([iqNode check:@"/<type=error>"] && _runningMamQueries[[iqNode findFirst:@"/@id"]] != nil)
                [_runningMamQueries removeObjectForKey:[iqNode findFirst:@"/@id"]];
            
            [self isaCloudSpinAnswerFor:[iqNode findFirst:@"/@id"] kind:[iqNode findFirst:@"/@type"]];
            
            //process registered iq handlers
            NSMutableDictionary* iqHandler = nil;
            @synchronized(_iqHandlers) {
                iqHandler = _iqHandlers[[iqNode findFirst:@"/@id"]];
            }
            if(iqHandler)
            {
                if(iqHandler[@"handler"] != nil)
                    $call(iqHandler[@"handler"], $ID(account, self), $ID(iqNode));
                else if([iqNode check:@"/<type=result>"] && iqHandler[@"resultHandler"])
                    ((monal_iq_handler_t) iqHandler[@"resultHandler"])(iqNode);
                else if([iqNode check:@"/<type=error>"] && iqHandler[@"errorHandler"])
                    ((monal_iq_handler_t) iqHandler[@"errorHandler"])(iqNode);
                
                //remove handler after calling it
                @synchronized(_iqHandlers) {
                    [_iqHandlers removeObjectForKey:[iqNode findFirst:@"/@id"]];
                }
            }
            else            //only process iqs that have not already been handled by a registered iq handler
                [MLIQProcessor processUnboundIq:iqNode forAccount:self];
            
            //only mark stanza as handled *after* processing it
            [self incrementLastHandledStanzaWithDelayedReplay:delayedReplay];
        }
        else if([parsedStanza check:@"/{urn:xmpp:sm:3}enabled"] && self.accountState == kStateBound)
        {
            NSMutableArray* stanzas;
            @synchronized(_stateLockObject) {
                //save old unAckedStanzas queue before it is cleared
                stanzas = self.unAckedStanzas;

                //init smacks state (this clears the unAckedStanzas queue)
                [self initSM3];

                //save streamID if resume is supported
                if([[parsedStanza findFirst:@"/@resume|bool"] boolValue])
                    self.streamID = [parsedStanza findFirst:@"/@id"];
                else
                    self.streamID = nil;
                
                //record statistics
                self.connectionProperties.smacksSessionEstablished = [NSDate date];

                //persist these changes (streamID and initSM3)
                [self persistState];
            }

            //init session and query disco, roster etc.
            [self initSession];

            //resend unacked stanzas saved above (this happens only if the server provides smacks support without resumption support)
            //or if the resumption failed for other reasons the server is responsible for
            //clean up those stanzas to only include message stanzas because iqs don't survive a session change
            //message duplicates are possible in this scenario, but that's better than dropping messages
            [self resendUnackedMessageStanzasOnly:stanzas];
        }
        else if([parsedStanza check:@"/{urn:xmpp:sm:3}resumed"] && self.connectionProperties.supportsSM3 && self.accountState < kStateBound)
        {
            [self->_connectTiming mark:@"resumed"];     //isaCloud: medição
            NSNumber* h = [parsedStanza findFirst:@"/@h|int"];
            if(h==nil)
                return [self invalidXMLError];
            self.resuming = NO;
            self.isDoingFullReconnect = NO;

            //now we are initialized again (the following part is taken from earlyInitSession and initSession)
            DDLogInfo(@"Session resumed, initializing state...");
            [HelperTools isaCloudSpin:@"%@ smacks session resumed, parseQueue=%lu", self->_logtag, (unsigned long)[self->_parseQueue operationCount]];
            _connectedTime = [NSDate date];
            _reconnectBackoffTime = 0;
            _accountState = kStateInitStarted;
            [[MLNotificationQueue currentQueue] postNotificationName:kMLSessionInitNotice object:self];
            [self accountStatusChanged];
            
            @synchronized(_stateLockObject) {
                //remove already delivered stanzas and resend the (still) unacked ones
                //but don't try to continue, if removeAckedStanzasFromQueue returned an error (it will trigger a reconnect in these cases)
                if([self removeAckedStanzasFromQueue:h])
                    return;
                [self resendUnackedStanzas];
            }
            
            //publish new csi and last active state (but only do so when not in an extension
            //because the last active state does not change when inside an extension)
            [self sendCurrentCSIState];
            
            //isaCloud muc-light: the app usually becomes active while it is still reconnecting (setClientActive skips the fill then):
            //the resume is the moment to fill the gap of the light channels and to ask the server what it deferred
            [self isaCloudFillMucLightGapsIfNeeded];
            [self isaCloudQueryDeferredMucLight];
            if(![HelperTools isAppExtension])
            {
                DDLogVerbose(@"Not in extension --> sending out presence after resume");
                [self sendPresence];
            }
            
            //enable push in case our token has changed
            [self enablePush];
            
            //ping all mucs to check if we are still connected (XEP-0410)
            [self.mucProcessor pingAllMucs];
            
            @synchronized(_stateLockObject) {
                //signal finished catchup if our current outgoing stanza counter is acked, this introduces an additional roundtrip to make sure
                //all stanzas the *server* wanted to replay have been received, too
                //request an ack to accomplish this if stanza replay did not already trigger one (smacksRequestInFlight is false if replay did not trigger one)
                if(!self.smacksRequestInFlight)
                    [self requestSMAck:YES];    //force sending of the request even if the smacks queue is empty (needed to always trigger the smacks handler below after 1 RTT)
                DDLogVerbose(@"Adding resume smacks handler to check for completed catchup on account %@: %@", self.accountID, self.lastOutboundStanza);
                weakify(self);
                [self addSmacksHandler:^{
                    strongify(self);
                    DDLogInfo(@"Inside resume smacks handler: catchup *possibly* done (%@)", self.lastOutboundStanza);
                    //having no entry at all means catchup and replay are done
                    //if replay is not done yet, the kMonalFinishedCatchup notification will be triggered by the replay handler once the replay is finished
                    if(self.inCatchup[self.connectionProperties.identity.jid] == nil && !self->_catchupDone)
                    {
                        DDLogInfo(@"Replay really done, now posting kMonalFinishedCatchup notification");
                        [self handleFinishedCatchup];
                    }
                    
                    //handle all delayed replays not yet done and resume them (e.g. all self.inCatchup entries being NO)
                    NSDictionary* catchupCopy = [self.inCatchup copy];
                    for(NSString* archiveJid in catchupCopy)
                    {
                        if([catchupCopy[archiveJid] boolValue] == NO)  //NO means no mam catchup running, but delayed replay not yet done --> resume delayed replay
                        {
                            DDLogInfo(@"Resuming replay of delayed stanzas for %@...", archiveJid);
                            //this will put a truly async block onto the receive queue which will resume the delayed stanza replay
                            //this replay will race with new live stanzas coming in, but that does not matter:
                            //every incominglive stanza will be put into our replay queue and replayed once its time comes
                            //the kMonalFinishedCatchup notification will be triggered by the replay handler once the replay is finished (e.g. the replay queue in our db is empty)
                            [self mamFinishedFor:archiveJid];
                        }
                    }
                }];
            }
            
            //initialize stanza counter for statistics
            [self initCatchupStats];
        }
        else if([parsedStanza check:@"/{urn:xmpp:sm:3}failed"] && self.connectionProperties.supportsSM3 && self.accountState < kStateBound && self.resuming)
        {
            //we landed here because smacks resume failed
            
            __block BOOL error = NO;
            self.resuming = NO;
            @synchronized(_stateLockObject) {
                //invalidate stream id
                self.streamID = nil;
                //get h value, if server supports smacks revision 1.5
                NSNumber* h = [parsedStanza findFirst:@"/@h|int"];
                DDLogInfo(@"++++++++++++++++++++++++ failed resume: h=%@", h);
                if(h!=nil)
                    error = [self removeAckedStanzasFromQueue:h];
                //persist these changes
                [self persistState];
            }

            
            //don't try to bind, if removeAckedStanzasFromQueue returned an error (it will trigger a reconnect in these cases)
            //don't try to bind if we are already handling a BIND2 response
            if(!error && !self.bind2Inlined)
            {
                //bind  a new resource like normal on failed resume (supportsSM3 is still YES here but switches to NO on failed enable later on, if necessary)
                //legacy bind
                [self bindResource:self.connectionProperties.identity.resource];
            }
        }
        else if([parsedStanza check:@"/{urn:xmpp:sm:3}failed"] && self.connectionProperties.supportsSM3 && self.accountState == kStateBound && !self.resuming)
        {
            //we landed here because smacks enable failed
            
            self.connectionProperties.supportsSM3 = NO;
            //init session and query disco, roster etc.
            [self initSession];
        }
#pragma mark - SASL1
        else if([parsedStanza check:@"/{urn:ietf:params:xml:ns:xmpp-sasl}failure"])
        {
            if(self.accountState >= kStateLoggedIn)
                return [self invalidXMLError];
            
            //record TLS version
            self.connectionProperties.tlsVersion = [((MLStream*)self.oStream) streamStatus] == NSStreamStatusOpen ? ([((MLStream*)self.oStream) isTLS13] ? @"1.3" : @"1.2") : @"unknown";
            
            NSString* errorReason = [parsedStanza findFirst:@"{urn:ietf:params:xml:ns:xmpp-sasl}*$"];
            NSString* message = [parsedStanza findFirst:@"text#"];
            DDLogWarn(@"Got SASL1 Failure %@: %@", errorReason, message);
            if([parsedStanza check:@"not-authorized"])
            {
                if(!message)
                    message = NSLocalizedString(@"Not Authorized. Please check your credentials.", @"");
            }
            else
            {
                if(!message)
                    message = NSLocalizedString(@"There was a SASL error on the server.", @"");
            }
            message = [NSString stringWithFormat:NSLocalizedString(@"Login error, account disabled: %@", @""), message];
            DDLogInfo(@"TLS early data accepted: %@", bool2str([((MLStream*)self.oStream) acceptedTlsEarlyData]));
            
            //clear pipeline cache to make sure we have a fresh restart next time
            xmppPipeliningState oldPipeliningState = _pipeliningState;
            [self resetAuthPipelining];
            
            //don't report error but reconnect if we pipelined stuff that is not correct anymore...
            if(oldPipeliningState != kPipelinedNothing)
            {
                DDLogWarn(@"Reconnecting to flush pipeline...");
                [self reconnect];
            }
            //...but don't try again if it's really the password, that's wrong
            //make sure this error is reported, even if there are other SRV records left (we disconnect here and won't try again)
            else
                [HelperTools postError:message withNode:nil andAccount:self andIsSevere:YES andDisableAccount:YES];
        }
        else if([parsedStanza check:@"/{urn:ietf:params:xml:ns:xmpp-sasl}challenge"])
        {
            //we don't support any challenge-response SASL mechanism for SASL1
            return [self invalidXMLError];
        }
        else if([parsedStanza check:@"/{urn:ietf:params:xml:ns:xmpp-sasl}success"])
        {
            if(self.accountState >= kStateLoggedIn)
                return [self invalidXMLError];
            
            //record TLS version
            self.connectionProperties.tlsVersion = [((MLStream*)self.oStream) streamStatus] == NSStreamStatusOpen ? ([((MLStream*)self.oStream) isTLS13] ? @"1.3" : @"1.2") : @"unknown";
            
            //perform logic to handle sasl success
            DDLogInfo(@"Got SASL1 Success");
            DDLogInfo(@"TLS early data accepted: %@", bool2str([((MLStream*)self.oStream) acceptedTlsEarlyData]));
            
            //increment state
            self->_accountState = kStateLoggedIn;
            [self->_connectTiming mark:@"login"];     //isaCloud: medição
            [[MLNotificationQueue currentQueue] postNotificationName:kMLIsLoggedInNotice object:self];
            [self accountStatusChanged];
            
            //record statistics
            self.connectionProperties.lastLogin = [NSDate date];
            
            //cleanup
            _usableServersList = [NSMutableArray new];       //reset list to start again with the highest SRV priority on next connect
            if(self.loginTimer)
            {
                [self.loginTimer cancel];     //we are now logged in --> cancel running login timer
                self.loginTimer = nil;
            }
            self->_loggedInOnce = YES;
            
            //after sasl success a new stream will be started --> reset parser to accommodate this
            [self prepareXMPPParser];
            
            //this could possibly be with or without XML opening (old behaviour was with opening, so keep that)
            DDLogDebug(@"Sending NOT-pipelined stream restart...");
            [self startXMPPStreamWithXMLOpening:YES];
            
            //only pipeline stream resume/bind if not already done
            if(_pipeliningState < kPipelinedResumeOrBind)
            {
                //pipeline stream resume/bind after auth onto our stream header if we have cached stream features available
                if(self.cachedStreamFeaturesAfterAuth != nil)
                {
                    DDLogDebug(@"Pipelining resume or bind using cached stream features: %@", self.cachedStreamFeaturesAfterAuth);
                    _pipeliningState = kPipelinedResumeOrBind;
                    [self handleFeaturesAfterAuth:self.cachedStreamFeaturesAfterAuth];
                }
            }
        }
#pragma mark - SASL2
        else if([parsedStanza check:@"/{urn:xmpp:sasl:2}challenge"])
        {
            if(self.accountState >= kStateLoggedIn)
                return [self invalidXMLError];
            
            //only allow challenge handling, if we are in scram mode (e.g. we selected a SCRAM-XXX auth method)
            if(!self->_scramHandler)
                return [self invalidXMLError];
            
            //isaCloud: a queued SASL2 challenge can be handled after the connection already failed: the channel-binding below reads the
            //TLS state (tlsVersion), which asserts on a stream that is not open (same race as C16). The reconnect takes over
            NSStreamStatus challengeStreamStatus = [((MLStream*)self.oStream) streamStatus];
            if(challengeStreamStatus == NSStreamStatusNotOpen || challengeStreamStatus >= NSStreamStatusClosed)
            {
                DDLogWarn(@"Ignoring SASL2 challenge: the stream is not open anymore (status %ld), waiting for the reconnect...", (long)challengeStreamStatus);
                return;
            }

            NSString* message = nil;
            BOOL deactivate_account = NO;
            NSString* innerSASLData = [[NSString alloc] initWithData:[parsedStanza findFirst:@"/{urn:xmpp:sasl:2}challenge#|base64"] encoding:NSUTF8StringEncoding];
            switch([self->_scramHandler parseServerFirstMessage:innerSASLData]) {
                case MLScramStatusSSDPTriggered: deactivate_account = YES; message = NSLocalizedString(@"Detected ongoing MITM attack via SSDP, aborting authentication and disabling account to limit damage. You should try to reenable your account once you are in a clean networking environment again.", @""); break;
                case MLScramStatusTDPTriggered: deactivate_account = YES; message = NSLocalizedString(@"Detected ongoing MITM attack via TDP, aborting authentication and disabling account to limit damage. You should try to reenable your account once you are in a clean networking environment again.", @""); break;
                case MLScramStatusNonceError: deactivate_account = NO; message = NSLocalizedString(@"Error handling SASL challenge of server (nonce error), disconnecting!", @"parenthesis should remain in english"); break;
                case MLScramStatusUnsupportedMAttribute: deactivate_account = NO; message = NSLocalizedString(@"Error handling SASL challenge of server (m-attr error), disconnecting!", @"parenthesis should remain in english"); break;
                case MLScramStatusIterationCountInsecure: deactivate_account = NO; message = NSLocalizedString(@"Error handling SASL challenge of server (iteration count too low), disconnecting!", @"parenthesis should remain in english"); break;
                case MLScramStatusServerFirstOK: deactivate_account = NO; message = nil; break;        //everything is okay
                default: unreachable(@"wrong status for scram message!"); break;
            }
            
            if(message != nil)
            {
                DDLogError(@"SCRAM says this server-first message was wrong: %@", message);
                
                //clear pipeline cache to make sure we have a fresh restart next time
                xmppPipeliningState oldPipeliningState = _pipeliningState;
                [self resetAuthPipelining];
                
                //don't report error but reconnect if we pipelined stuff that is not correct anymore...
                if(oldPipeliningState != kPipelinedNothing)
                {
                    DDLogWarn(@"Reconnecting to flush pipeline...");
                    [self reconnect];
                    return;
                }
                
                //...but don't try again if it's really the server-first message, that's wrong
                //make sure this error is reported, even if there are other SRV records left (we disconnect here and won't try again)
                //deactivate the account if requested, too
                [HelperTools postError:message withNode:nil andAccount:self andIsSevere:YES andDisableAccount:deactivate_account];
                [self disconnect];
                
                return;
            }
            
            // we allow one of these three cases:
            // 1. we allow non-support of channel-binding altogether (no -PLUS methods and no XEP-0440 list advertised by server)
            //    in this case, we send a "y,," gss-header indicating we would have used channel-binding if the server
            //    would have advertised support
            //    --> the server will abort authentication, if it did advertise support, but a MITM stripped it off
            // 2. we allow an SSDP signed XEP-0440 list not containing tls-server-end-point
            //    --> since this is signed by SSDP, it cannot have been manipulated by a MITM attacker
            // 3. we allow a XEP-0440 list containing tls-server-end-point. support for this cb-type is mandatory via XEP-0440.
            //    --> non-support for tls-server-end-point is likely caused by a MITM attacker (SSDP isn't supported to authenticate this!)
            // ==> abort authentication if cb-types were anounced, but the list doesn't contain tls-server-end-point and this wasn't
            //     signed by SSDP (the check for SSDP is done in [self channelBindingToUse].
            if(_supportedChannelBindings != nil && [kServerDoesNotFollowXep0440Error isEqualToString:[self channelBindingToUse]])
            {
                MLXMLNode* streamError = [[MLXMLNode alloc] initWithElement:@"stream:error" withAttributes:@{@"type": @"cancel"} andChildren:@[
                    [[MLXMLNode alloc] initWithElement:@"undefined-condition" andNamespace:@"urn:ietf:params:xml:ns:xmpp-streams" withAttributes:@{} andChildren:@[] andData:nil],
                    [[MLXMLNode alloc] initWithElement:@"text" andNamespace:@"urn:ietf:params:xml:ns:xmpp-streams" withAttributes:@{} andChildren:@[] andData:kServerDoesNotFollowXep0440Error],
                ] andData:nil];
                [self disconnectWithStreamError:streamError andExplicitLogout:YES];
                
                //make sure this error is reported, even if there are other SRV records left (we disconnect here and won't try again)
                [HelperTools postError:NSLocalizedString(@"Either this is a man-in-the-middle attack OR your server neither implements XEP-0474 nor does it fully implement XEP-0440 which mandates support for tls-server-end-point channel-binding. In either case you should inform your server admin! Account disabled now.", @"") withNode:nil andAccount:self andIsSevere:YES andDisableAccount:YES];
            }
            
            NSData* channelBindingData = nil;
            //this can only be the case if it was closed shortly before handling this stanza (race condition)
            //in this case we'll abort the auth after handling the challenge, so not adding cb-data is fine here
            if([((MLStream*)self.oStream) streamStatus] == NSStreamStatusOpen)
                channelBindingData = [((MLStream*)self.oStream) channelBindingDataForType:[self channelBindingToUse]];
            MLXMLNode* responseXML = [[MLXMLNode alloc] initWithElement:@"response" andNamespace:@"urn:xmpp:sasl:2" withAttributes:@{} andChildren:@[] andData:[HelperTools encodeBase64WithString:[self->_scramHandler clientFinalMessageWithChannelBindingData:channelBindingData]]];
            [self send:responseXML];
            
            //pipeline stream restart
            /*
            * WARNING: this can not be done, because pipelining a stream restart will break the local parser:
            *          1. the <?xml ...?> "tag" confuses the parser if its coming in an already established stream (e.g. if it sees it twice)
            *          2. the parser can not be reset after receiving the sasl <success/> because the old parser could have already swallowed everything
            *             coming after the <success/> (e.g. the new stream opening and stream features and possibly even the smacks resumption data)
            *          3. making the used parser (NSXMLParser) ignore subsequent <?xml ...?> headers does not seem possible
            *          4. switching to a new parser (maybe written in rust) can solve this and would save us 1 RTT more in every sasl scheme (even challenge-response ones)
            * TODO SOLUTION: SASL2 supports the <inline/> element instead, to "pipeline" smacks-resume and/or bind2 onto the SASL2 authentication
            
            DDLogDebug(@"Pipelining stream restart after response to auth challenge...");
            _pipeliningState = kPipelinedStreamRestart;
            [self startXMPPStreamWithXMLOpening:NO];
            
            //pipeline stream resume/bind after auth onto our stream header if we have cached stream features available
            if(self.cachedStreamFeaturesAfterAuth != nil)
            {
                DDLogDebug(@"Pipelining resume or bind using cached stream features: %@", self.cachedStreamFeaturesAfterAuth);
                _pipeliningState = kPipelinedResumeOrBind;
                [self handleFeaturesAfterAuth:self.cachedStreamFeaturesAfterAuth];
            }
            */
        }
        else if([parsedStanza check:@"/{urn:xmpp:sasl:2}failure"])
        {
            if(self.accountState >= kStateLoggedIn)
                return [self invalidXMLError];
            
            NSString* errorReason = [parsedStanza findFirst:@"{urn:ietf:params:xml:ns:xmpp-sasl}*$"];
            NSString* message = [parsedStanza findFirst:@"text#"];
            DDLogWarn(@"Got SASL2 Failure %@: %@", errorReason, message);
            if([errorReason isEqualToString:@"not-authorized"])
            {
                if(!message)
                    message = NSLocalizedString(@"Not Authorized. Please check your credentials.", @"");
            }
            else
            {
                if(!message)
                    message = [NSString stringWithFormat:NSLocalizedString(@"Server returned SASL2 error '%@'.", @""), errorReason];
            }
            message = [NSString stringWithFormat:NSLocalizedString(@"Login error, account disabled: %@", @""), message];
            DDLogInfo(@"TLS early data accepted: %@", bool2str([((MLStream*)self.oStream) acceptedTlsEarlyData]));
            
            if(_htHandler != nil)
            {
                DDLogWarn(@"We tried to use (maybe pipelined) FAST to authenticate, retry without FAST according to XEP-0484 business rules...");
                //clear FAST token --> use SCRAM on next login
                [SAMKeychain deletePasswordForService:kMonalHtTokenKeychainName account:self.accountID.stringValue];
            }
            
            //clear pipeline cache to make sure we have a fresh restart next time
            xmppPipeliningState oldPipeliningState = _pipeliningState;
            [self resetAuthPipelining];
            
            //don't report error but reconnect if we pipelined stuff that is not correct anymore or FAST failed...
            if(oldPipeliningState != kPipelinedNothing || _htHandler != nil)
            {
                //clean up
                self->_scramHandler = nil;
                self->_htHandler = nil;
                self->_fastTokenRequested = nil;
                self->_blockToCallOnTCPOpen = nil;
                self->_fast_used = NO;
                
                DDLogWarn(@"Reconnecting to flush pipeline...");
                [self reconnect];
            }
            //...but don't try again if it's really the password, that's wrong
            else
            {
                //display sasl mechanism list and list of channel-binding types even if SASL2 failed
                
                //build mechanism list displayed in ui (mark _scramHandler.method as used)
                NSMutableDictionary* mechanismList = [NSMutableDictionary new];
                for(NSString* mechanism in _supportedSaslMechanisms)
                    mechanismList[mechanism] = @([mechanism isEqualToString:self->_scramHandler.method]);
                DDLogInfo(@"Saving saslMethods list: %@", mechanismList);
                self.connectionProperties.saslMethods = mechanismList;
                
                //build FAST mechanism list displayed in ui (mark _htHandler.method as used)
                NSMutableDictionary* fastMechanismList = [NSMutableDictionary new];
                for(NSString* mechanism in _supportedFastMechanisms)
                    fastMechanismList[mechanism] = @(self->_htHandler.method != nil && [mechanism isEqualToString:self->_htHandler.method]);
                DDLogInfo(@"Saving fastMethods list: %@", fastMechanismList);
                self.connectionProperties.fastMethods = fastMechanismList;
                
                //build channel-binding list displayed in ui (mark [self channelBindingToUse] as used)
                NSMutableDictionary* channelBindings = [NSMutableDictionary new];
                if(_supportedChannelBindings != nil)
                    for(NSString* cbType in _supportedChannelBindings)
                        channelBindings[cbType] = @([cbType isEqualToString:[self channelBindingToUse]]);
                DDLogInfo(@"Saving channel-binding types list: %@", channelBindings);
                self.connectionProperties.channelBindingTypes = channelBindings;
                
                //record SDDP and TDP support
                self.connectionProperties.supportsSSDP = self->_scramHandler.ssdpSupported;
                self.connectionProperties.supportsTDP = self->_scramHandler.tdpSupported;
                
                //record TLS version
                self.connectionProperties.tlsVersion = [((MLStream*)self.oStream) streamStatus] == NSStreamStatusOpen ? ([((MLStream*)self.oStream) isTLS13] ? @"1.3" : @"1.2") : @"unknown";
                
                //make sure this error is reported, even if there are other SRV records left (we disconnect here and won't try again)
                [HelperTools postError:message withNode:nil andAccount:self andIsSevere:YES andDisableAccount:YES];
                
                //clean up
                self->_scramHandler = nil;
                self->_htHandler = nil;
                self->_fastTokenRequested = nil;
                self->_blockToCallOnTCPOpen = nil;
                self->_fast_used = NO;
            }
        }
        else if([parsedStanza check:@"/{urn:xmpp:sasl:2}success"])
        {
            if(self.accountState >= kStateLoggedIn)
                return [self invalidXMLError];
            
            DDLogInfo(@"Got SASL2 Success");
            DDLogInfo(@"TLS early data accepted: %@", bool2str([((MLStream*)self.oStream) acceptedTlsEarlyData]));
            
            //check FAST responder-message or SCRAM server-final message for correctness if needed
            if(!self->_htHandler.finishedSuccessfully && !self->_scramHandler.finishedSuccessfully)
                if(![self handleSasl2SuccessOrContinue:parsedStanza])
                    return;
            
            //needed for password reset (which is only allowed when logging in with scram/plain, not when using fast)
            _fast_used = self->_htHandler != nil && self->_htHandler.finishedSuccessfully;
            
            //build mechanism list displayed in ui (mark _scramHandler.method as used)
            NSMutableDictionary* mechanismList = [NSMutableDictionary new];
            if(self->_scramHandler != nil)
                for(NSString* mechanism in _supportedSaslMechanisms)
                    mechanismList[mechanism] = @([mechanism isEqualToString:self->_scramHandler.method]);
            DDLogInfo(@"Saving saslMethods list: %@", mechanismList);
            self.connectionProperties.saslMethods = mechanismList;
            
            //build FAST mechanism list displayed in ui (mark _htHandler.method as used)
            NSMutableDictionary* fastMechanismList = [NSMutableDictionary new];
            if(self->_htHandler != nil)
                for(NSString* mechanism in _supportedFastMechanisms)
                    fastMechanismList[mechanism] = @([mechanism isEqualToString:self->_htHandler.method]);
            DDLogInfo(@"Saving fastMethods list: %@", fastMechanismList);
            self.connectionProperties.fastMethods = fastMechanismList;
            
            //build channel-binding list displayed in ui (mark [self channelBindingToUse] as used)
            NSMutableDictionary* channelBindings = [NSMutableDictionary new];
            if(_supportedChannelBindings != nil)
                for(NSString* cbType in _supportedChannelBindings)
                    channelBindings[cbType] = @([cbType isEqualToString:[self channelBindingToUse]]);
            DDLogInfo(@"Saving channel-binding types list: %@", channelBindings);
            self.connectionProperties.channelBindingTypes = channelBindings;
            
            //record SDDP and TDP support, but only if it could have been used at all (HT doesn't have TDP/SSDP)
            //we persist this property in our account state, so it will remain the way it was when we last did an ordinary SCRAM login
            if(self->_scramHandler.finishedSuccessfully)
            {
                self.connectionProperties.supportsSSDP = self->_scramHandler.ssdpSupported;
                self.connectionProperties.supportsTDP = self->_scramHandler.tdpSupported;
            }
            
            //record TLS version
            self.connectionProperties.tlsVersion = [((MLStream*)self.oStream) streamStatus] == NSStreamStatusOpen ? ([((MLStream*)self.oStream) isTLS13] ? @"1.3" : @"1.2") : @"unknown";
            
            //store FAST token, if requested and provided
            if(_fastTokenRequested != nil && [parsedStanza check:@"{urn:xmpp:fast:0}token"])
            {
                NSString* token = [parsedStanza findFirst:@"{urn:xmpp:fast:0}token@token"];
                NSString* expiry = [parsedStanza findFirst:@"{urn:xmpp:fast:0}token@expiry|datetime"];
                DDLogInfo(@"Got new FAST token with expiry: %@", expiry);
                
                @synchronized(kSAMKeychainErrorDomain) {
                    [SAMKeychain setAccessibilityType:kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly];
                    [SAMKeychain setPasswordData:[HelperTools serializeObject:@{
                        @"token": token,
                        @"mechanism": _fastTokenRequested,
                    }] forService:kMonalHtTokenKeychainName account:self.accountID.stringValue];
                }
            }
            
            //increment state
            self->_accountState = kStateLoggedIn;
            [self->_connectTiming mark:@"login"];     //isaCloud: medição
            [[MLNotificationQueue currentQueue] postNotificationName:kMLIsLoggedInNotice object:self];
            [self accountStatusChanged];
            
            //record statistics
            self.connectionProperties.lastLogin = [NSDate date];
            
            //clean up
            self->_scramHandler = nil;
            self->_htHandler = nil;
            self->_fastTokenRequested = nil;
            self->_blockToCallOnTCPOpen = nil;              //just to be sure but not strictly necessary
            _usableServersList = [NSMutableArray new];      //reset list to start again with the highest SRV priority on next connect
            if(self.loginTimer)
            {
                [self.loginTimer cancel];                 //we are now logged in --> cancel running login timer
                self.loginTimer = nil;
            }
            self->_loggedInOnce = YES;
            
            //pin sasl2 support for this account (this is done only after successful auth to prevent DOS MITM attacks simulating SASL2 support)
            //downgrading to SASL1 would mean PLAIN instead of SCRAM and no protocol agility for channel-bindings,
            //if XEP-0440 is not supported by server
            [[DataLayer sharedInstance] deactivatePlainForAccount:self.accountID];
            
            //NOTE: we don't have any stream restart when using SASL2
            //NOTE: we don't need to pipeline anything here, because SASL2 sends out the new stream features immediately without a stream restart
            self.cachedStreamFeaturesAfterAuth = nil;       //make sure we don't accidentally try to do pipelining
            
            //update user identity using authorization-identifier, including support for fullJids (as specified by BIND2)
            [self.connectionProperties.identity bindJid:[parsedStanza findFirst:@"authorization-identifier#"] onAccount:self];
            
            //only increment account state if we are still trying to login (calling bindJid could have triggered a disconnect)
            if(self->_accountState >= kStateHasStream)
            {
                //SASL2 inlined resume
                if(self.resuming && [parsedStanza check:@"{urn:xmpp:sm:3}resumed"])
                {
                    DDLogInfo(@"Handling SASL2 inlined smacks result...");
                    [self processInput:[parsedStanza findFirst:@"{urn:xmpp:sm:3}resumed"] withDelayedReplay:NO];
                }
                else
                {
                    if(self.smacksResumeInlined)
                    {
                        if(self.resuming && [parsedStanza check:@"{urn:xmpp:sm:3}failed"])
                        {
                            DDLogInfo(@"Handling SASL2 inlined smacks result...");
                            [self processInput:[parsedStanza findFirst:@"{urn:xmpp:sm:3}failed"] withDelayedReplay:NO];
                        }
                        else        //just to be sure (e.g. if the server didn't respond to our resumption request at all)
                        {
                            self.resuming = NO;
                            self.smacksResumeInlined = NO;
                        }
                    }
                    
                    //SASL2 inlined BIND2
                    if([parsedStanza check:@"{urn:xmpp:bind:0}bound"] && self.bind2Inlined)
                    {
                        //identity.bindJid was already called above and since our bind succeeded it included a fullJid
                        DDLogInfo(@"Now bound to fullJid: %@", [parsedStanza findFirst:@"authorization-identifier#"]);
                        DDLogDebug(@"bareJid=%@, resource=%@, fullJid=%@", self.connectionProperties.identity.jid, self.connectionProperties.identity.resource, self.connectionProperties.identity.fullJid);
                        
                        //technically our connectionProperties.identity is already bound, but we need to initialize everything else, too
                        [self cleanupBeforeBind];
                        
                        //update resource in db (could have been changed by server)
                        NSMutableDictionary* accountDict = [[NSMutableDictionary alloc] initWithDictionary:[[DataLayer sharedInstance] detailsForAccount:self.accountID]];
                        accountDict[kResource] = self.connectionProperties.identity.resource;
                        [[DataLayer sharedInstance] updateAccounWithDictionary:accountDict];
                        
                        //we can at least do this
                        [self earlyInitSession];     //the call to initSession is pending the smacks enable handling below
                        
                        if([parsedStanza check:@"{urn:xmpp:bind:0}bound/{urn:xmpp:carbons:2}enabled"])
                        {
                            DDLogInfo(@"Carbons now enabled via BIND2...");
                            self.connectionProperties.usingCarbons2 = YES;
                        }
                        
                        if([parsedStanza check:@"{urn:xmpp:bind:0}bound/{urn:xmpp:sm:3}*"])
                        {
                            DDLogInfo(@"Handling BIND2 inlined smacks result...");
                            [self processInput:[parsedStanza findFirst:@"{urn:xmpp:bind:0}bound/{urn:xmpp:sm:3}*"] withDelayedReplay:NO];
                        }
                        else if(self.connectionProperties.supportsSM3)
                        {
                            DDLogInfo(@"Sending smacks enable, pipelining it onto BIND2 did not work!");
                            [self send:[[MLXMLNode alloc]
                                initWithElement:@"enable"
                                andNamespace:@"urn:xmpp:sm:3"
                                withAttributes:@{@"resume": @"true"}
                                andChildren:@[]
                                andData:nil
                            ]];
                        }
                        else
                        {
                            //init session and query disco, roster etc.
                            [self initSession];
                        }
                    }
                }
            }
            else
                DDLogWarn(@"Ignoring SASL2 inlined elements, because we are no longer connected!");
        }
        else if([parsedStanza check:@"/{urn:xmpp:sasl:2}continue"])
        {
            if(self.accountState >= kStateLoggedIn)
                return [self invalidXMLError];
            
            //check FAST responder-message or SCRAM server-final message for correctness if needed
            if(!self->_htHandler.finishedSuccessfully && !self->_scramHandler.finishedSuccessfully)
                if(![self handleSasl2SuccessOrContinue:parsedStanza])
                    return;
            
            //needed for password reset (which is only allowed when logging in with scram/plain, not when using fast)
            _fast_used = self->_htHandler != nil && self->_htHandler.finishedSuccessfully;
            
            NSArray* tasks = [parsedStanza find:@"tasks/task#"];
            if(tasks.count == 0)
            {
                [HelperTools postError:NSLocalizedString(@"Server implementation error: SASL2 tasks empty, account disabled!", @"") withNode:nil andAccount:self andIsSevere:YES andDisableAccount:YES];
                return;
            }
            
            //we only support XEP-480 upgrade tasks which MUST be serialized (e.g. only one task at a time)
            if(tasks.count != 1)
            {
                [HelperTools postError:[NSString stringWithFormat:NSLocalizedString(@"We don't support any task requested by the server, account disabled: %@", @""), tasks] withNode:nil andAccount:self andIsSevere:YES andDisableAccount:YES];
                return;
            }
            
            if(![tasks[0] isEqualToString:_upgradeTask])
            {
                [HelperTools postError:[NSString stringWithFormat:NSLocalizedString(@"We don't support the single task requested by the server, account disabled: %@", @""), tasks] withNode:nil andAccount:self andIsSevere:YES andDisableAccount:YES];
                return;
            }
            
            [self send:[[MLXMLNode alloc] initWithElement:@"next" andNamespace:@"urn:xmpp:sasl:2" withAttributes:@{
                @"task": _upgradeTask
            } andChildren:@[] andData:nil]];
        }
        else if([parsedStanza check:@"/{urn:xmpp:sasl:2}task-data/{urn:xmpp:scram-upgrade:0}salt"])
        {
            NSData* salt = [parsedStanza findFirst:@"{urn:xmpp:scram-upgrade:0}salt#|base64"];
            uint32_t iterations = (uint32_t)[[parsedStanza findFirst:@"{urn:xmpp:scram-upgrade:0}salt@iterations|uint"] unsignedLongValue];
            
            NSString* scramMechanism = [_upgradeTask substringWithRange:NSMakeRange(5, _upgradeTask.length-5)];
            DDLogInfo(@"Upgrading password using SCRAM mechanism: %@", scramMechanism);
            SCRAM* scramUpgradeHandler = [[SCRAM alloc] initWithUsername:self.connectionProperties.identity.user password:self.connectionProperties.identity.password andMethod:scramMechanism];
            NSData* saltedPassword = [scramUpgradeHandler hashPasswordWithSalt:salt andIterationCount:iterations];
            
            [self send:[[MLXMLNode alloc] initWithElement:@"task-data" andNamespace:@"urn:xmpp:sasl:2" withAttributes:@{} andChildren:@[
                [[MLXMLNode alloc] initWithElement:@"hash" andNamespace:@"urn:xmpp:scram-upgrade:0" andData:[HelperTools encodeBase64WithData:saltedPassword]]
            ] andData:nil]];
        }
        else if([parsedStanza check:@"/{http://etherx.jabber.org/streams}features"])
        {
            //prevent reconnect attempt
            if(_accountState < kStateHasStream)
            {
                _accountState = kStateHasStream;
                [self accountStatusChanged];
            }
            
            //perform logic to handle stream
            if(self.accountState < kStateLoggedIn)
            {
                //handle features normally if we didn't have a cached copy for pipelining (but always refresh our cached copy)
                if(self.cachedStreamFeaturesBeforeAuth == nil)
                {
                    DDLogDebug(@"Handling NOT-pipelined stream features (before auth)...");
                    [self handleFeaturesBeforeAuth:parsedStanza];
                }
                else
                    DDLogDebug(@"Stream features (before auth) already read from cache, ignoring incoming stream features (but refreshing cache)...");
                self.cachedStreamFeaturesBeforeAuth = parsedStanza;
            }
            else
            {
                //handle features normally if we didn't have a cached copy for pipelining (but always refresh our cached copy)
                if(self.cachedStreamFeaturesAfterAuth == nil)
                {
                    DDLogDebug(@"Handling NOT-pipelined stream features (after auth)...");
                    [self handleFeaturesAfterAuth:parsedStanza];
                }
                else
                    DDLogDebug(@"Stream features (after auth) already read from cache, ignoring incoming stream features (but refreshing cache).\nCached: %@\nIncoming: %@", self.cachedStreamFeaturesAfterAuth, parsedStanza);
                self.cachedStreamFeaturesAfterAuth = parsedStanza;
            }
        }
        else if([parsedStanza check:@"/{http://etherx.jabber.org/streams}error"])
        {
            NSString* errorReason = [parsedStanza findFirst:@"{urn:ietf:params:xml:ns:xmpp-streams}!text$"];
            NSString* errorText = [parsedStanza findFirst:@"{urn:ietf:params:xml:ns:xmpp-streams}text#"];
            DDLogWarn(@"Got secure XMPP stream error %@: %@", errorReason, errorText);
            DDLogDebug(@"Setting _pipeliningState to kPipelinedNothing and clearing self.cachedStreamFeaturesBeforeAuth and self.cachedStreamFeaturesAfterAuth...");
            [self resetAuthPipelining];
            NSString* message = [NSString stringWithFormat:NSLocalizedString(@"XMPP stream error: %@", @""), errorReason];
            if(errorText && ![errorText isEqualToString:@""])
                message = [NSString stringWithFormat:NSLocalizedString(@"XMPP stream error %@: %@", @""), errorReason, errorText];
            [self postError:message withIsSevere:NO];
            [self reconnect];
        }
        else
        {
            //this includes spurious message/presence errors generated on bind by prosody's *broken smacks module* on and reflected by MUCs
            DDLogWarn(@"Ignoring unhandled top-level xml element <%@>: %@", parsedStanza.element, parsedStanza);
        }
    }
    //handle only a subset of stanzas/nonzas when in insecure (non-tls) context
    else
    {
        if([parsedStanza check:@"/{http://etherx.jabber.org/streams}error"])
        {
            NSString* errorReason = [parsedStanza findFirst:@"{urn:ietf:params:xml:ns:xmpp-streams}!text$"];
            NSString* errorText = [parsedStanza findFirst:@"{urn:ietf:params:xml:ns:xmpp-streams}text#"];
            DDLogWarn(@"Got *INSECURE* XMPP stream error %@: %@", errorReason, errorText);
            
            NSString* message = [NSString stringWithFormat:NSLocalizedString(@"XMPP stream error: %@", @""), errorReason];
            if(errorText && ![errorText isEqualToString:@""])
                message = [NSString stringWithFormat:NSLocalizedString(@"XMPP stream error %@: %@", @""), errorReason, errorText];
            
            //don't ignore this error when trying to register, even though it could be a mitm etc.
            if(_registration || _registrationSubmission)
                [self postError:message withIsSevere:NO];
            else
            {
//this error could be a mitm or some other network problem caused by an active attacker, just ignore it since we are not in a tls context here
#ifdef IS_ALPHA
                [self postError:message withIsSevere:NO];
#endif
            }
            [self reconnect];
        }
        else if([parsedStanza check:@"/{http://etherx.jabber.org/streams}features"])
        {
            //normally we would ignore starttls stream feature presence and opportunistically try starttls
            //(this is in accordance to RFC 7590: https://tools.ietf.org/html/rfc7590#section-3.1 )
            //BUT: we already pipelined the starttls command when starting the stream --> do nothing here
            DDLogInfo(@"Ignoring non-encrypted stream features (we already pipelined the starttls command when opening the stream)");
            return;
        }
        else if([parsedStanza check:@"/{urn:ietf:params:xml:ns:xmpp-tls}proceed"])
        {
            //stop the old xml parser and clear the parse queue
            //if we do not do this we could be prone to mitm attacks injecting xml elements into the stream before it gets encrypted
            //such xml elements would then get processed as received *after* the TLS initialization
            if(self.xmlParser!=nil)
            {
                DDLogInfo(@"stopping old xml parser");
                self.xmlParser = nil;
                //throw away all parsed but not processed stanzas (we aborted the parser right now)
                //the xml parser will fill the parse queue synchronously while < kStateInitStarted
                //--> no stanzas/nonzas will leak into the parse queue after resetting the parser and clearing the parse queue
                [_parseQueue cancelAllOperations];
            }
            //prepare input/output streams
            [self drainInputStream];      //remove all pending data before starting tls handshake
            self->_streamHasSpace = NO;     //make sure we do not try to send any data while the tls handshake is still performed
            
            //dispatch async to not block the db transaction of the proceed stanza inside the receive queue
            //while waiting for the tls handshake to complete
            dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
                DDLogInfo(@"configuring/starting tls handshake");
                MLStream* oStream = (MLStream*)self.oStream;
                [oStream startTLS];
                if(!oStream.hasTLS)
                {
                    //only show this error if the connection was not closed but timed out (this is the case we want to debug here)
                    //other cases (cert errors etc.) should not trigger this notification
                    if([oStream streamStatus] != NSStreamStatusClosed)
                        showErrorOnAlpha(self, @"Failed to complete TLS handshake while using STARTTLS, retrying!");
                    DDLogError(@"Failed to complete TLS handshake, reconnecting!");
                    [self reconnect];
                    return;
                }
                self->_startTLSComplete = YES;
                [self->_connectTiming mark:@"tls"];     //isaCloud: medição
                
                //we successfully completed the tls handshake, now proceed inside the receive queue again
                [self->_receiveQueue addOperations:@[[NSBlockOperation blockOperationWithBlock:^{
                    if(self.accountState<kStateReconnecting)
                    {
                        DDLogWarn(@"Aborting second half of starttls handling, accountState < kStateReconnecting");
                        return;
                    }
                    //create proper context for pipelining auth stuff (notification queue, db transaction etc.)
                    [MLNotificationQueue queueNotificationsInBlock:^{
                        [[DataLayer sharedInstance] createTransaction:^{
                            //don't write data to our tcp stream while inside this db transaction (all effects to the outside world should be transactional, too)
                            [self freezeSendQueue];
                            
                            //restart xml stream and parser
                            [self prepareXMPPParser];
                            [self startXMPPStreamWithXMLOpening:YES];
                            
                            //pipeline auth request onto our stream header if we have cached stream features available
                            if(self.cachedStreamFeaturesBeforeAuth != nil)
                            {
                                DDLogDebug(@"Pipelining auth using cached stream features: %@", self.cachedStreamFeaturesBeforeAuth);
                                self->_pipeliningState = kPipelinedAuth;
                                [self handleFeaturesBeforeAuth:self.cachedStreamFeaturesBeforeAuth];
                            }
                        }];
                        [self unfreezeSendQueue];      //this will flush all stanzas added inside the db transaction and now waiting in the send queue
                    } onQueue:@"receiveQueue"];
                    [self persistState];        //make sure to persist all state changes triggered by the events in the notification queue
                }]] waitUntilFinished:NO];
            });
        }
        else
        {
            DDLogError(@"Ignoring unhandled *INSECURE* top-level xml element <%@>, reconnecting: %@", parsedStanza.element, parsedStanza);
            [self reconnect];
        }
    }
}

-(void) handleFeaturesBeforeAuth:(MLXMLNode*) parsedStanza
{
    return [self handleFeaturesBeforeAuth:parsedStanza withForceSasl2:NO];
}

-(void) handleFeaturesBeforeAuth:(MLXMLNode*) parsedStanza withForceSasl2:(BOOL) forceSasl2
{
    //isaCloud: stream features still waiting in the parse queue can be handled after the connection already failed (e.g. iOS
    //dropping it when the app froze, then the queue unfroze): the auth steps below read the TLS state of the stream (channel-binding
    //-> tlsVersion), which asserts on a stream that is not open (crash of 03/11/2026, build 88). Nothing to authenticate on a dead
    //stream: the reconnect for the reported error takes over
    //"opening" (NSStreamStatusOpening) is allowed on purpose: the pipelined auth of a direct TLS connection (cached stream features) comes
    //here while the TLS handshake is still running, and the TLS-dependent part waits in _blockToCallOnTCPOpen until the TLS is connected.
    //Only a stream that was never opened or is closed/in error is ignored (the C16 crash of 04/11/2026 was an error stream, status 7).
    //Ignoring "opening" too made every cold start with cached features wait for the 12 s login timeout (04/11/2026)
    NSStreamStatus streamStatus = [((MLStream*)self.oStream) streamStatus];
    if(streamStatus == NSStreamStatusNotOpen || streamStatus >= NSStreamStatusClosed)
    {
        DDLogWarn(@"Ignoring stream features before auth: the stream is not open (status %ld), waiting for the reconnect...", (long)streamStatus);
        return;
    }

    monal_id_returning_void_block_t checkProperSasl2Support = ^{
        //check if we SASL2 is supported with something better than PLAIN and, if so, switch off plain_activated
        NSSet* supportedSasl2Mechanisms = [NSSet setWithArray:[parsedStanza find:@"{urn:xmpp:sasl:2}authentication/mechanism#"]];
        for(NSString* mechanism in [SCRAM supportedMechanismsIncludingChannelBinding:YES])
            if([supportedSasl2Mechanisms containsObject:mechanism])
            {
                return @YES;
            }
        return @NO;
    };
    monal_id_block_t clearPipelineCacheOrReportSevereError = ^(NSString* msg) {
        DDLogWarn(@"Clearing auth pipeline due to error...");
        
        //clear pipeline cache to make sure we have a fresh restart next time
        xmppPipeliningState oldPipeliningState = self->_pipeliningState;
        [self resetAuthPipelining];
        
        if(oldPipeliningState != kPipelinedNothing)
        {
            DDLogWarn(@"Retrying auth without pipelining...");
            [self reconnect];
        }
        else
        {
            //make sure this error is reported, even if there are other SRV records left (we disconnect here and won't try again)
            [HelperTools postError:msg withNode:nil andAccount:self andIsSevere:YES andDisableAccount:YES];
        }
    };
    //called below, if neither SASL1 nor SASL2 could be used to negotiate a valid SASL mechanism
    monal_void_block_t noAuthSupported = ^{
        DDLogWarn(@"No supported auth mechanism: %@ (%@)", self->_supportedSaslMechanisms, self->_supportedFastMechanisms);
        
        //sasl2 will be pinned if we saw sasl2 support and PLAIN was NOT allowed by creating this account using the  advanced account creation menu
        //display scary warning message if sasl2 is pinned and login was successful at least once
        //or display a message pointing to the advanced account creation menu if sasl2 is pinned and login was NOT successful at least once
        //(e.g. we are trying to create this account just now)
        if(![[DataLayer sharedInstance] isPlainActivatedForAccount:self.accountID])
        {
            DDLogDebug(@"Plain is not activated for this account...");
            if(self->_loggedInOnce)
            {
                clearPipelineCacheOrReportSevereError(NSLocalizedString(@"Server suddenly lacks support for SASL2-SCRAM, ongoing MITM attack highly likely, aborting authentication and disabling account to limit damage. You should try to reenable your account once you are in a clean networking environment again.", @""));
                return;
            }
            //_supportedSaslMechanisms==nil indicates SASL1 support only
            else if([self->_supportedSaslMechanisms containsObject:@"PLAIN"] || self->_supportedSaslMechanisms == nil)
            {
                //leave that in for translators, we might use it at a later time
                while(!NSLocalizedString(@"This server isn't additionally hardened against man-in-the-middle attacks on the TLS encryption layer by using authentication methods that are secure against such attacks! This indicates an ongoing attack if the server is supposed to support SASL2 and SCRAM and is harmless otherwise. Use the advanced account creation menu and turn on the PLAIN switch there if you still want to log in to this server.", @""));
                
                clearPipelineCacheOrReportSevereError(NSLocalizedString(@"This server lacks support for SASL2 and SCRAM, additionally hardening authentication against man-in-the-middle attacks on the TLS encryption layer. Since this server is listed as supporting both at https://github.com/monal-im/SCRAM_PreloadList (or you intentionally left the PLAIN switch off when using the advanced account creation menu), an ongoing MITM attack is very likely! Try again once you are in a clean network environment.", @""));
                return;
            }
        }
        clearPipelineCacheOrReportSevereError(NSLocalizedString(@"No supported auth mechanism found, disabling account!", @""));
    };
    
    if(![parsedStanza check:@"{urn:xmpp:ibr-token:0}register"])
        DDLogWarn(@"Server NOT supporting Pre-Authenticated IBR");
    if(_registration)
    {
        if(_registrationToken && [parsedStanza check:@"{urn:xmpp:ibr-token:0}register"])
        {
            DDLogInfo(@"Registration: Calling submitRegToken");
            [self submitRegToken:_registrationToken];
        }
        else
        {
            DDLogInfo(@"Registration: Directly calling requestRegForm");
            [self requestRegForm];
        }
    }
    else if(_registrationSubmission)
    {
        DDLogInfo(@"Registration: Calling submitRegForm");
        [self submitRegForm];
    }
    //prefer SASL2 over SASL1
    else if([parsedStanza check:@"{urn:xmpp:sasl:2}authentication/mechanism"] && (![[DataLayer sharedInstance] isPlainActivatedForAccount:self.accountID] || forceSasl2))
    {
        DDLogDebug(@"Trying SASL2...");
        __block BOOL supportsScram = NO;
        __block BOOL supportsPlus = NO;
        __block BOOL supportsFast = NO;
        __block BOOL supportsInlinedSmacks = NO;
        __block BOOL supportsInlinedBind2 = NO;
        
        NSDictionary* fast2CbMapping = @{
            @"EXPR": @"tls-exporter",
            @"ENDP": @"tls-server-end-point",
            //leaving this out means nil: @"NONE": nil,
        };
                    
        weakify(self);
        _blockToCallOnTCPOpen = ^{
            strongify(self);
            
            //isaCloud: this block waits on the receive queue (NSStreamEventOpenCompleted or the direct call below) and the connection can
            //fail meanwhile (iOS dropping it when freezing the app): the TLS reads below (channel-binding -> tlsVersion) assert on a stream
            //that is not open (C16, build 92, 05/11/2026). Nothing to authenticate on a dead stream: the reconnect for the reported error
            //takes over. Never fall back to an empty channel-binding list here, that could trigger the MITM account disabling below.
            //"opening" (NSStreamStatusOpening) is allowed on purpose, for the same reason as the guard in handleFeaturesBeforeAuth:
            //the direct call below can run while the TLS handshake of a direct TLS connection is still running
            NSStreamStatus tlsStreamStatus = [((MLStream*)self.oStream) streamStatus];
            if(tlsStreamStatus == NSStreamStatusNotOpen || tlsStreamStatus >= NSStreamStatusClosed)
            {
                DDLogWarn(@"Ignoring pipelined auth continuation: the stream is not open anymore (status %ld), waiting for the reconnect...", (long)tlsStreamStatus);
                return;
            }

            if([self->_supportedSaslMechanisms containsObject:@"PLAIN"])
                DDLogWarn(@"Server supports SASL2 PLAIN, ignoring because this is insecure!");
            
            //no channel-bindings were announced using XEP-0440, but the server offered -PLUS methods
            //--> this is an implementation bug because XEP-0388 demands XEP-440 support
            if(self->_supportedChannelBindings == nil && supportsPlus)
            {
                clearPipelineCacheOrReportSevereError(NSLocalizedString(@"Your server offered SCRAM-PLUS methods, but did not announce any channel-binding types using XEP-0440 which is mandatory by XEP-0388. This is either an ongoing man-in-the-middle attack or a server misconfiguration, disabling account!", @""));
                return;
            }
            
            //the server announced channel-bindings but did not offer any SCRAM-PLUS methods
            //--> this is likely a MITM, because announcing cb-methods but not offering any -PLUS methods is moot
            if(self->_supportedChannelBindings != nil && !supportsPlus)
            {
                clearPipelineCacheOrReportSevereError(NSLocalizedString(@"Your server announced channel-binding types but did not offer any SCRAM-PLUS methods. This is likely an ongoing man-in-the-middle attack (but could also be a server misconfiguration), disabling account!", @""));
                return;
            }
            
            BOOL noMatchingChannelBindingFound = self->_supportedChannelBindings!=nil && ([self channelBindingToUse]==nil || [kServerDoesNotFollowXep0440Error isEqualToString:[self channelBindingToUse]]);
            MLXMLNode* authenticate = nil;
            NSMutableArray* sasl2InlinedElements = [NSMutableArray new];
            
            //don't reveal our user agent in high security environments (e.g. the preventLeaksBeforeAuth setting is YES)
            MLXMLNode* sasl2UserAgent = nil;
            if(![[HelperTools defaultsDB] boolForKey:@"preventLeaksBeforeAuth"])
                sasl2UserAgent = [[MLXMLNode alloc] initWithElement:@"user-agent" withAttributes:@{
                    @"id":[[HelperTools deviceUUID] UUIDString],
                } andChildren:@[
                    [[MLXMLNode alloc] initWithElement:@"software" andData:@"Monal IM"],
                    [[MLXMLNode alloc] initWithElement:@"device" andData:[[UIDevice currentDevice] name]],
                ] andData:nil];
            
            //inline smacks resume if possible, but not in high security environment (e.g. the preventLeaksBeforeAuth setting is YES)
            if(![[HelperTools defaultsDB] boolForKey:@"preventLeaksBeforeAuth"])
            {
                @synchronized(self->_stateLockObject) {
                    [self isaCloudDropResumeIfDiscoIncomplete];
                    if(supportsInlinedSmacks)
                        self.connectionProperties.supportsSM3 = YES;
                    if(supportsInlinedSmacks && self.streamID)
                    {
                        [sasl2InlinedElements addObject:[[MLXMLNode alloc] initWithElement:@"resume" andNamespace:@"urn:xmpp:sm:3" withAttributes:@{
                            @"h": [NSString stringWithFormat:@"%@",self.lastHandledInboundStanza],
                            @"previd": self.streamID,
                        } andChildren:@[] andData:nil]];
                        self.smacksResumeInlined = YES;
                        self.resuming = YES;      //this is needed to distinguish a failed smacks resume and a failed smacks enable later on
                    }
                    else
                    {
                        self.smacksResumeInlined = NO;
                        self.resuming = NO;
                    }
                }
            }
            
            //inline bind2 if possible, but not in high security environments (e.g. the preventLeaksBeforeAuth setting is YES)
            if(supportsInlinedBind2 && ![[HelperTools defaultsDB] boolForKey:@"preventLeaksBeforeAuth"])
            {
                self.bind2Inlined = YES;
                
                [sasl2InlinedElements addObject:[[MLXMLNode alloc] initWithElement:@"bind" andNamespace:@"urn:xmpp:bind:0" withAttributes:@{} andChildren:@[
#if TARGET_OS_MACCATALYST
                    [[MLXMLNode alloc] initWithElement:@"tag" andData: @"isaCloud-macOS"],
#else
                    [[MLXMLNode alloc] initWithElement:@"tag" andData: @"isaCloud-iOS"],
#endif
                    //inline carbons enable into bind2 if possible
                    nilWrapper(
                        [self->_supportedBin2InlinedFeatures containsObject:@"urn:xmpp:carbons:2"]
                        ? [[MLXMLNode alloc] initWithElement:@"enable" andNamespace:@"urn:xmpp:carbons:2"]
                        : nil
                    ),
                    
                    //inline smacks enable into bind2 if possible
                    nilWrapper(
                        [self->_supportedBin2InlinedFeatures containsObject:@"urn:xmpp:sm:3"]
                        ? [[MLXMLNode alloc]
                            initWithElement:@"enable"
                            andNamespace:@"urn:xmpp:sm:3"
                            withAttributes:@{@"resume": @"true"}
                            andChildren:@[]
                            andData:nil
                        ]
                        : nil
                    ),
                ] andData:nil]];
            }
            else
                self.bind2Inlined = NO;
            
            //create list of upgradable scram mechanisms and pick the first one (highest security) the server and we support
            //but only do so, if we are using channel-binding for additional security
            //(a MITM could passively intercept the new SCRAM hash which is roughly equivalent to intercepting the plaintext password)
            //don't do this in high security environments (e.g. the preventLeaksBeforeAuth setting is YES)
            self->_upgradeTask = nil;
            if([self channelBindingToUse] != nil && ![kServerDoesNotFollowXep0440Error isEqualToString:[self channelBindingToUse]] && ![[HelperTools defaultsDB] boolForKey:@"preventLeaksBeforeAuth"])
            {
                NSSet* upgradesOffered = [NSSet setWithArray:[parsedStanza find:@"{urn:xmpp:sasl:2}authentication/{urn:xmpp:sasl:upgrade:0}upgrade#"]];
                for(NSString* method in [SCRAM supportedMechanismsIncludingChannelBinding:NO])
                    if([upgradesOffered containsObject:[NSString stringWithFormat:@"UPGR-%@", method]])
                    {
                        self->_upgradeTask = [NSString stringWithFormat:@"UPGR-%@", method];
                        break;
                    }
            }
            
            //XEP-0509 (config versioning, useful for letting the server know we used auth pipelining
            //so that the server won't count it as failed auth attempt and punish us)
            MLXMLNode* configVersion = nil;
            NSString* configVersionString = [parsedStanza findFirst:@"{urn:xmpp:iap:0}config-version<scheme=opaque>@value"];
            if(configVersionString != nil && self->_pipeliningState != kPipelinedNothing)
                configVersion = [[MLXMLNode alloc] initWithElement:@"config-version" andNamespace:@"urn:xmpp:iap:0" withAttributes:@{
                    @"scheme": @"opaque",
                    @"value": configVersionString,
                } andChildren:@[] andData:nil];
            
            //try to authenticate using FAST
            //but only use FAST if we don't want to do a SCRAM upgrade via XEP-0480
            //and don't use FAST in high security environment (e.g. the preventLeaksBeforeAuth setting is YES)
            if(self->_upgradeTask == nil && ![[HelperTools defaultsDB] boolForKey:@"preventLeaksBeforeAuth"])
            {
                NSError* error = nil;
                NSDictionary* tokenData = [HelperTools unserializeData:[SAMKeychain passwordDataForService:kMonalHtTokenKeychainName account:self.accountID.stringValue error:&error]];
                if(error != nil)
                    DDLogDebug(@"Failed to load HT token: %@", error);
                if(tokenData != nil && [self->_supportedFastMechanisms containsObject:tokenData[@"mechanism"]])
                {
                    
                    NSData* channelBindingData = nil;
                    NSString* cbMethodOfToken = fast2CbMapping[[tokenData[@"mechanism"] substringWithRange:NSMakeRange([tokenData[@"mechanism"] length]-4, 4)]];
                    //this can only be the case if it was closed shortly before handling this stanza (race condition)
                    //in this case we'll abort the auth after sending the authenticate element, so not adding cb-data is fine here
                    if([((MLStream*)self.oStream) streamStatus] == NSStreamStatusOpen)
                        channelBindingData = [((MLStream*)self.oStream) channelBindingDataForType:cbMethodOfToken];
                    
                    DDLogInfo(@"Authenticating using FAST token with cb-type %@ and cb-data: %@", cbMethodOfToken, channelBindingData);
                    self->_htHandler = [[HT alloc]
                        initWithUsername:self.connectionProperties.identity.user
                        token:tokenData[@"token"]
                        method:tokenData[@"mechanism"]
                        andChannelBindingData:channelBindingData
                    ];
                    
                    authenticate = [[MLXMLNode alloc]
                        initWithElement:@"authenticate"
                        andNamespace:@"urn:xmpp:sasl:2"
                        withAttributes:@{@"mechanism": tokenData[@"mechanism"]}
                        andChildren:@[
                            [[MLXMLNode alloc] initWithElement:@"initial-response" andData:[HelperTools encodeBase64WithData:[self->_htHandler initiatorMessage]]],
                            //no count attribute because we don't do any 0rtt TLS here
                            [[MLXMLNode alloc] initWithElement:@"fast" andNamespace:@"urn:xmpp:fast:0"],
                            nilWrapper(sasl2UserAgent),
                            nilWrapper(configVersion),
                        ]
                        andData:nil
                    ];
                    
                    //authenticating using FAST always means we accept a new token for token rotation, too
                    self->_fastTokenRequested = tokenData[@"mechanism"];
                }
            }
            
            if(self->_htHandler == nil)
            {
                //check for supported scram mechanisms (highest security first!)
                for(NSString* mechanism in [SCRAM supportedMechanismsIncludingChannelBinding:[self channelBindingToUse] != nil])
                    if([self->_supportedSaslMechanisms containsObject:mechanism])
                    {
                        self->_scramHandler = [[SCRAM alloc] initWithUsername:self.connectionProperties.identity.user password:self.connectionProperties.identity.password andMethod:mechanism];
                        //set ssdp data for downgrade protection
                        //_supportedChannelBindings will be nil, if XEP-0440 is not supported by our server (which should never happen because XEP-0440 is mandatory for SASL2)
                        [self->_scramHandler setSSDPMechanisms:[self->_supportedSaslMechanisms allObjects] andChannelBindingTypes:[self->_supportedChannelBindings allObjects]];
                        //set tls version for downgrade protection
                        [self->_scramHandler setTLSVersion:((MLStream*)self.oStream).tlsVersion];
                        authenticate = [[MLXMLNode alloc]
                            initWithElement:@"authenticate"
                            andNamespace:@"urn:xmpp:sasl:2"
                            withAttributes:@{@"mechanism": mechanism}
                            andChildren:@[
                                [[MLXMLNode alloc] initWithElement:@"initial-response" andData:[HelperTools encodeBase64WithString:[self->_scramHandler clientFirstMessageWithNoMatchingChannelBindingFound:noMatchingChannelBindingFound andChannelBinding:[self channelBindingToUse]]]],
                                nilWrapper(sasl2UserAgent),
                                nilWrapper(configVersion),
                            ]
                            andData:nil
                        ];
                        
                        //add upgrade element if we mutually support upgrades
                        if(self->_upgradeTask != nil)
                            [authenticate addChildNode:[[MLXMLNode alloc] initWithElement:@"upgrade" andNamespace:@"urn:xmpp:sasl:upgrade:0" andData:self->_upgradeTask]];
                        
                        //check for supported FAST mechanisms (highest security first) and request FAST token, if supported by server
                        //but only accept a token with the same channel-binding as our SCRAM auth to prevent downgrades!
                        //also don't request a FAST token in high security environments (e.g. the preventLeaksBeforeAuth setting is YES)
                        if([parsedStanza check:@"{urn:xmpp:sasl:2}authentication/inline/{urn:xmpp:fast:0}fast"] && ![[HelperTools defaultsDB] boolForKey:@"preventLeaksBeforeAuth"])
                            for(NSString* mechanism in [HT supportedMechanismsIncludingChannelBinding:[self channelBindingToUse] != nil])
                                if(
                                    [[self channelBindingToUse] isEqualToString:fast2CbMapping[[mechanism substringWithRange:NSMakeRange(mechanism.length-4, 4)]]] &&
                                    [self->_supportedFastMechanisms containsObject:mechanism]
                                ) {
                                    self->_fastTokenRequested = mechanism;
                                    [authenticate addChildNode:[[MLXMLNode alloc] initWithElement:@"request-token" andNamespace:@"urn:xmpp:fast:0" withAttributes:@{
                                        @"mechanism": mechanism,
                                    } andChildren:@[] andData:nil]];
                                }
                        
                        //use this SCRAM mechanism rather than iterating through the remaining ones
                        break;
                    }
            }
            
            if(authenticate != nil)
            {
                for(MLXMLNode* inlined in sasl2InlinedElements)
                    [authenticate addChildNode:inlined];
                [self send:authenticate];
                return;
            }
            
            //could not find any matching SASL2 mechanism (we do NOT support PLAIN)
            noAuthSupported();
        };
        
        //extract menchanisms presented
        _supportedSaslMechanisms = [NSSet setWithArray:[parsedStanza find:@"{urn:xmpp:sasl:2}authentication/mechanism#"]];
        _supportedFastMechanisms = [NSSet setWithArray:[parsedStanza find:@"{urn:xmpp:sasl:2}authentication/inline/{urn:xmpp:fast:0}fast/mechanism#"]];
        
        //extract supported channel-binding types
        _supportedChannelBindings = [NSSet setWithArray:[parsedStanza find:@"{urn:xmpp:sasl-cb:0}sasl-channel-binding/channel-binding@type"]];
        if([_supportedChannelBindings count] == 0)
            _supportedChannelBindings = nil;
        
        //check if the server supports *any* scram method and wait for TLS connection establishment if so
        for(NSString* mechanism in [SCRAM supportedMechanismsIncludingChannelBinding:YES])
            if([_supportedSaslMechanisms containsObject:mechanism])
            {
                supportsScram = YES;
                if(mechanism.length > 5 && [@"-PLUS" isEqualToString:[mechanism substringFromIndex:mechanism.length-5]])
                    supportsPlus = YES;
            }
        for(NSString* mechanism in [HT supportedMechanismsIncludingChannelBinding:YES])
            if([_supportedFastMechanisms containsObject:mechanism])
                supportsFast = YES;
        
        //check for smacks inline support
        supportsInlinedSmacks = ![[HelperTools defaultsDB] boolForKey:@"preventLeaksBeforeAuth"] && [parsedStanza check:@"{urn:xmpp:sasl:2}authentication/inline/{urn:xmpp:sm:3}sm"];
        if(supportsInlinedSmacks)
            DDLogInfo(@"Server supports inlined SM3");
        
        //check for bind2 inline support
        supportsInlinedBind2 = ![[HelperTools defaultsDB] boolForKey:@"preventLeaksBeforeAuth"] && [parsedStanza check:@"{urn:xmpp:sasl:2}authentication/inline/{urn:xmpp:bind:0}bind"];
        if(supportsInlinedBind2)
            DDLogInfo(@"Server supports inlined BIND2");
        
        //check for supported bind2-inlined features
        _supportedBin2InlinedFeatures = [NSSet new];
        if(supportsInlinedBind2)
        {
            _supportedBin2InlinedFeatures = [NSSet setWithArray:[parsedStanza find:@"{urn:xmpp:sasl:2}authentication/inline/{urn:xmpp:bind:0}bind/inline/feature@var"]];
            DDLogInfo(@"BIND2 inlining supported for: %@", _supportedBin2InlinedFeatures);
        }
        
        //directly call our continuation block if SCRAM is not supported, because _blockToCallOnTCPOpen() will throw an error then
        //(we currently only support SCRAM for SASL2)
        //pipelining can also be done immediately if we are sure the tls handshake is complete (e.g. we're NOT in direct tls mode)
        //and if we are not pipelining the auth, we can call the block immediately, too
        //(because the TLS connection was obviously already established and that made us receive the non-cached stream features used here)
        //if we don't call it here, the continuation block will be called automatically once the TLS connection got established
        if((!supportsScram && !supportsFast) || !self.connectionProperties.server.isDirectTLS || _pipeliningState < kPipelinedAuth)
        {
            _blockToCallOnTCPOpen();
            _blockToCallOnTCPOpen = nil;     //don't call this twice
        }
        else
            DDLogWarn(@"Waiting until TLS stream is connected before pipelining the auth element due to channel binding...");
    }
    //check if the server activated SASL2 after previously only upporting SASL1
    else if([[DataLayer sharedInstance] isPlainActivatedForAccount:self.accountID] && ((NSNumber*)checkProperSasl2Support()).boolValue)
    {
        DDLogInfo(@"We detected SASL2 SCRAM support, retrying using SASL2...");
        //try again, this time using sasl2
        return [self handleFeaturesBeforeAuth:parsedStanza withForceSasl2:YES];
    }
    //SASL1 is fallback only if SASL2 isn't supported with something better than PLAIN
    else if([parsedStanza check:@"{urn:ietf:params:xml:ns:xmpp-sasl}mechanisms/mechanism"] && [[DataLayer sharedInstance] isPlainActivatedForAccount:self.accountID])
    {
        DDLogDebug(@"Trying SASL1...");
        
        //extract menchanisms presented
        NSSet* supportedSaslMechanisms = [NSSet setWithArray:[parsedStanza find:@"{urn:ietf:params:xml:ns:xmpp-sasl}mechanisms/mechanism#"]];
        
        if([supportedSaslMechanisms containsObject:@"PLAIN"])
        {
            [self send:[[MLXMLNode alloc]
                initWithElement:@"auth"
                andNamespace:@"urn:ietf:params:xml:ns:xmpp-sasl"
                withAttributes:@{@"mechanism": @"PLAIN"}
                andChildren:@[]
                andData:[HelperTools encodeBase64WithString: [NSString stringWithFormat:@"\0%@\0%@", self.connectionProperties.identity.user, self.connectionProperties.identity.password]]
            ]];
            
            //even double pipelining (e.g. pipelining onto the already pipelined sasl plain auth) is possible when using auth=PLAIN
            /*
             * WARNING: this can not be done, because pipelining a stream restart will break the local parser:
             *          1. the <?xml ...?> "tag" confuses the parser if its coming in an already established stream (e.g. if it sees it twice)
             *          2. the parser can not be reset after receiving the sasl <success/> because the old parser could have already swallowed everything
             *             coming after the <success/> (e.g. the new stream opening and stream features and possibly even the smacks resumption data)
             *          3. making the used parser (NSXMLParser) ignore subsequent <?xml ...?> headers does not seem possible
             *          4. switching to a new parser (maybe written in rust) can solve this and would save us 1 RTT more in every sasl scheme (even challenge-response ones)
             * TODO SOLUTION: SASL2 supports the <inline/> element instead, to "pipeline" smacks-resume and/or bind2 onto the SASL2 authentication
            DDLogDebug(@"Pipelining stream restart after auth...");
            _pipeliningState = kPipelinedStreamRestart;
            [self startXMPPStreamWithXMLOpening:NO];
            
            //pipeline stream resume/bind after auth onto our stream header if we have cached stream features available
            if(self.cachedStreamFeaturesAfterAuth != nil)
            {
                DDLogDebug(@"Pipelining resume or bind using cached stream features: %@", self.cachedStreamFeaturesAfterAuth);
                _pipeliningState = kPipelinedResumeOrBind;
                [self handleFeaturesAfterAuth:self.cachedStreamFeaturesAfterAuth];
            }
            */
        }
        else
            noAuthSupported();
    }
    else
    {
        DDLogDebug(@"Neither SASL2 nor SASL1 worked...");
        
        //this is not a downgrade but something weird going on, log it as such
        if(![parsedStanza check:@"{urn:xmpp:sasl:2}authentication/mechanism"] && ![parsedStanza check:@"{urn:ietf:params:xml:ns:xmpp-sasl}mechanisms/mechanism"])
            DDLogError(@"Something weird happened: neither SASL1 nor SASL2 auth supported by this server!");
        noAuthSupported();
    }
}

-(void) handleFeaturesAfterAuth:(MLXMLNode*) parsedStanza
{
    self.connectionProperties.serverFeatures = parsedStanza;
    
    //this is later on set to NO if we fail to enable it
    //don't check the stream feature if its support was already detected via SASL2 inlining
    if(!self.connectionProperties.supportsSM3 && [parsedStanza check:@"{urn:xmpp:sm:3}sm"])
    {
        DDLogInfo(@"Server supports SM3");
        self.connectionProperties.supportsSM3 = YES;
    }
    
    if([parsedStanza check:@"{http://jabber.org/protocol/caps}c@node"])
    {
        DDLogInfo(@"Server identity: %@", [parsedStanza findFirst:@"{http://jabber.org/protocol/caps}c@node"]);
        self.connectionProperties.serverIdentity = [parsedStanza findFirst:@"{http://jabber.org/protocol/caps}c@node"];
    }
    
    if(self.accountState >= kStateBinding)
    {
        DDLogInfo(@"Not reacting with smacks resume or bind to stream features after login: we are already binding/bound!");
        return;
    }
    
    //don't try to resume if already inlined via SASL2
    MLXMLNode* resumeNode = nil;
    if(!self.smacksResumeInlined)
    {
        @synchronized(_stateLockObject) {
            [self isaCloudDropResumeIfDiscoIncomplete];
            //test if smacks is supported and allows resume
            if(self.connectionProperties.supportsSM3 && self.streamID)
            {
                NSDictionary* dic = @{
                    @"h":[NSString stringWithFormat:@"%@",self.lastHandledInboundStanza],
                    @"previd":self.streamID,
                };
                resumeNode = [[MLXMLNode alloc] initWithElement:@"resume" andNamespace:@"urn:xmpp:sm:3" withAttributes:dic andChildren:@[] andData:nil];
                self.resuming = YES;      //this is needed to distinguish a failed smacks resume and a failed smacks enable later on
            }
        }
    }
    if(resumeNode)
        [self send:resumeNode];     //legacy resume
    else
    {
        //legacy bind
        [self bindResource:self.connectionProperties.identity.resource];
    }
}

//isaCloud: a resumed smacks session keeps the disco results of the session it resumes and never queries disco again.
//If that session was bound but its disco did not finish (for example the app was frozen right after a server restart),
//every later resume inherits supportsHTTPUpload=NO, uploadServer=nil and supportsPubSub=NO: photo uploads are sent
//without a 'to' and fail with service-unavailable until the account is disabled and enabled again.
//In the main app, drop such a session and bind a new one (unacked messages are resent after <enabled>, see resendUnackedMessageStanzasOnly).
//Only once per process and account, so a server whose account disco always fails does not lose resumption for good.
//isaCloud circles: the same when the server announces circles but the saved state has no rooms-host. That happens to a session saved by a
//build without circles (it never kept the form) or whose disco was cut short: without rooms-host every circle invite is taken for a plain
//group invite (seen on 30/11/2026 in the .dev, which kept resuming a session saved before the circles).
//Must be called with _stateLockObject held.
-(void) isaCloudDropResumeIfDiscoIncomplete
{
    BOOL circlesInfoMissing = [self supportsCircles] && [self isaCloudCirclesRoomsHost] == nil;
    //isaCloud: a state saved before this build read something new from the server's disco#info (05/12/2026: the supervision feature,
    //announced by the server after the .dev had saved its session, so the option of a supervised invite never showed)
    BOOL discoOutdated = self.connectionProperties.isaCloudDiscoGeneration.integerValue < ISACLOUD_DISCO_GENERATION;
    circlesInfoMissing = circlesInfoMissing || discoOutdated;
    if([HelperTools isAppExtension] || self.streamID == nil || (self.connectionProperties.accountDiscoDone && !circlesInfoMissing) || _isaCloudDroppedResumeForDisco)
        return;
    _isaCloudDroppedResumeForDisco = YES;
    DDLogWarn(@"isaCloud: account %@ has a resumable session (%@) whose disco never finished (supportsHTTPUpload=%@, supportsPubSub=%@, circles info missing=%@), binding a new session instead of resuming", self.accountID, self.streamID, bool2str(self.connectionProperties.supportsHTTPUpload), bool2str(self.connectionProperties.supportsPubSub), bool2str(circlesInfoMissing));
    self.streamID = nil;
}

-(BOOL) handleSasl2SuccessOrContinue:(MLXMLNode*) parsedStanza
{
    //perform logic to handle sasl success
    DDLogInfo(@"Got SASL2 Success/Continue");
    MLAssert(self->_scramHandler != nil || self->_htHandler != nil, @"At least self->_scramHandler or self->_htHandler must not be nil when using SASL2!");
    
    NSString* message = nil;
    BOOL deactivate_account = NO;
    if(_htHandler != nil)
    {
        switch([_htHandler parseResponderMessage:[parsedStanza findFirst:@"additional-data#|base64"]])
        {
            case MLHtStatusResponderSignatureError: deactivate_account = YES; message = NSLocalizedString(@"FAST responder message wrong, ongoing MITM attack highly likely, aborting authentication and disabling account to limit damage. You should try to reenable your account once you are in a clean networking environment again.", @""); break;
            case MLHtStatusResponderMessageError:
                DDLogWarn(@"Fast token invalid, reconnecting to flush pipeline and use normal SCRAM...");
                //clear pipeline cache to make sure we have a fresh restart next time
                [self resetAuthPipelining];
                //clear FAST token (it was reported to be invalid by the server) --> use SCRAM on next login
                [SAMKeychain deletePasswordForService:kMonalHtTokenKeychainName account:self.accountID.stringValue];
                [self reconnect];
                return NO;
            case MLHtStatusResponderMessageOK: deactivate_account = NO; message = nil; break;        //everything is okay
            default: unreachable(@"wrong status for ht response!"); break;
        }
    }
    else if(_scramHandler != nil)
    {
        NSString* innerSASLData = [[NSString alloc] initWithData:[parsedStanza findFirst:@"additional-data#|base64"] encoding:NSUTF8StringEncoding];
        switch([_scramHandler parseServerFinalMessage:innerSASLData])
        {
            case MLScramStatusWrongServerProof: deactivate_account = YES; message = NSLocalizedString(@"SCRAM server proof wrong, ongoing MITM attack highly likely, aborting authentication and disabling account to limit damage. You should try to reenable your account once you are in a clean networking environment again.", @""); break;
            case MLScramStatusServerError: deactivate_account = NO; message = NSLocalizedString(@"Unexpected error authenticating server using SASL2 (does your server have a bug?), disconnecting!", @""); break;
            case MLScramStatusServerFinalOK: deactivate_account = NO; message = nil; break;        //everything is okay
            default: unreachable(@"wrong status for scram message!"); break;
        }
    }
        
    if(message != nil)
    {
        DDLogError(@"SCRAM/HT says this server-final-message/responder-message was wrong: %@", message);
        
        //clear pipeline cache to make sure we have a fresh restart next time
        [self resetAuthPipelining];
        
        //make sure this error is reported, even if there are other SRV records left (we disconnect here and won't try again)
        //deactivate the account if requested, too
        [HelperTools postError:message withNode:nil andAccount:self andIsSevere:YES andDisableAccount:deactivate_account];
        [self disconnect];
        
        return NO;
    }
    
    DDLogDebug(@"SCRAM/HT says this server-final-message/responder-message was correct");
    return YES;
}

//bridge needed fo MLServerDetails.m
-(NSArray*) supportedChannelBindingTypes
{
    return [((MLStream*)self.oStream) supportedChannelBindingTypes];
}

-(NSString* _Nullable) channelBindingToUse
{
    NSArray* typesList = [((MLStream*)self.oStream) supportedChannelBindingTypes];
    if(typesList == nil || typesList.count == 0)
        return nil;     //we don't support any channel-binding for this TLS connection
    for(NSString* type in typesList)
        if(_supportedChannelBindings != nil && [_supportedChannelBindings containsObject:type])
            return type;
    
    //if our scram handshake is not finished yet and no mutually supported channel-binding can be found --> ignore that for now (see below)
    //if our scram handshake finished without negotiating a mutually supported channel-binding and this was not backed by SSDP --> report error
    if(self->_scramHandler.serverFirstMessageParsed && !self->_scramHandler.ssdpSupported)
    {
        if(_supportedChannelBindings != nil)
            DDLogWarn(@"Could not find any supported channel-binding type and non-matching cb-list wasn't signed by XEP-0474 (SSDP) --> this MUST be a MITM attack, because tls-server-end-point is mandatory via XEP-0440!");
        else
            DDLogWarn(@"No channel-binding types were announced and this wasnt signed by XEP-0474 (SSDP) --> this MAY be a MITM attack that will be mitigated by the 'y,,' gss header!");
        return kServerDoesNotFollowXep0440Error;
    }
    else if(!self->_scramHandler.serverFirstMessageParsed)
        DDLogWarn(@"Could not find any supported channel-binding type, this COULD be a mitm attack (check via XEP-0474 (SSDP) pending)!");
    else if(self->_scramHandler.ssdpSupported)
        DDLogInfo(@"XEP-0474 (SSDP) signed non-matching cb-list found, this is allowed and NOT a MITM attack");
    return nil;
}

#pragma mark stanza handling

-(AnyPromise*) sendIq:(XMPPIQ*) iq
{
    return [self sendIq:iq withErrorDescription:nil];
}

-(AnyPromise*) sendIq:(XMPPIQ*) iq withErrorDescription:(NSString*) description
{
    return [AnyPromise promiseWithResolverBlock:^(PMKResolver resolve) {
        [self sendIq:iq withResponseHandler:^(XMPPIQ* response) {
            resolve(response);
        } andErrorHandler:^(XMPPIQ* error) {
            resolve([HelperTools getNSErrorFrom:error withDescription:description]);
        }];
    }];
}

-(void) sendIq:(XMPPIQ*) iq withResponseHandler:(monal_iq_handler_t) resultHandler andErrorHandler:(monal_iq_handler_t) errorHandler
{
    if(resultHandler || errorHandler)
        @synchronized(_iqHandlers) {
            _iqHandlers[iq.id] = [@{@"iq":iq, @"timeout":@(IQ_TIMEOUT), @"resultHandler":resultHandler, @"errorHandler":errorHandler} mutableCopy];
        }
    [self send:iq];
}

-(void) sendIq:(XMPPIQ*) iq withHandler:(MLHandler*) handler
{
    //serialize this state update with other receive queue updates
    //not doing this will make it race with a readState call in the receive queue before the write of this update can happen,
    //which will remove this entry from state and the iq answer received later on be discarded
    [self dispatchAsyncOnReceiveQueue:^{
        if(handler)
        {
            DDLogVerbose(@"Adding %@ to iqHandlers...", handler);
            @synchronized(self->_iqHandlers) {
                self->_iqHandlers[iq.id] = [@{@"iq":iq, @"timeout":@(IQ_TIMEOUT), @"handler":handler} mutableCopy];
            }
        }
        [self send:iq];     //this will also call persistState --> we don't need to do this here explicitly (to make sure our iq delegate is stored to db)
    }];
}

-(void) send:(MLXMLNode*) stanza
{
    //proxy to real send
    [self send:stanza withSmacks:YES];
}

-(void) send:(MLXMLNode*) stanza withSmacks:(BOOL) withSmacks
{
    MLAssert(stanza != nil, @"stanza to send should not be nil!", @{@"withSmacks": @(withSmacks)});
    
    [self dispatchAsyncOnReceiveQueue:^{
        BOOL persistStateNeeded = NO;
        
        //add outgoing mam queryids to our state (but don't persist state because this will be done by smacks code below)
        NSString* mamQueryId = [stanza findFirst:@"/{jabber:client}iq/{urn:xmpp:mam:2}query@queryid"];
        if(mamQueryId)
            @synchronized(self->_stateLockObject) {
                DDLogDebug(@"Adding mam queryid to list: %@", mamQueryId);
                self->_runningMamQueries[mamQueryId] = stanza;
                persistStateNeeded = YES;
            }
        
        [self isaCloudSpinRecordSend:stanza];
        
        //always add stanzas (not nonzas!) to smacks queue to be resent later (if withSmacks=YES)
        if(withSmacks && [stanza isKindOfClass:[XMPPStanza class]])
        {
            XMPPStanza* queued_stanza = [stanza copy];
            if(![queued_stanza.element isEqualToString:@"iq"])      //add delay tag to message or presence stanzas but not to iq stanzas
            {
                //only add a delay tag if not already present
                if(![queued_stanza check:@"{urn:xmpp:delay}delay"])
                    [queued_stanza addDelayTagFrom:self.connectionProperties.identity.jid];
            }
            @synchronized(self->_stateLockObject) {
                [self logOutgoingStanza:queued_stanza withPrefix:[NSString stringWithFormat:@"ADD UNACKED STANZA (%@)", self.lastOutboundStanza] andLoglevel:DDLogFlagDebug];
                NSDictionary* dic = @{kQueueID:self.lastOutboundStanza, kStanza:queued_stanza};
                [self.unAckedStanzas addObject:dic];
                //increment for next call
                self.lastOutboundStanza = [NSNumber numberWithInteger:[self.lastOutboundStanza integerValue] + 1];
                persistStateNeeded = YES;
            }
            
        }
        
        //persist these changes (this has to be synchronous because we want so persist stanzas to db before actually sending them)
        if(persistStateNeeded)
            [self persistState];
        
        //only send nonzas if we are >kStateDisconnected and stanzas if we are >=kStateInitStarted
        //only exceptions: an outgoing bind request or jabber:iq:register stanza (this is allowed before binding a resource)
        BOOL isBindRequest = [stanza isKindOfClass:[XMPPIQ class]] && [stanza check:@"{urn:ietf:params:xml:ns:xmpp-bind}bind/resource"];
        BOOL isRegisterRequest = [stanza isKindOfClass:[XMPPIQ class]] && [stanza check:@"{jabber:iq:register}query"];
        BOOL isPreauthRegisterRequest = [stanza isKindOfClass:[XMPPIQ class]] && [stanza check:@"/<type=set>/{urn:xmpp:pars:0}preauth"];
        if(
            self.accountState>=kStateInitStarted ||
            (self.accountState>kStateDisconnected && (![stanza isKindOfClass:[XMPPStanza class]] || isBindRequest || isRegisterRequest || isPreauthRegisterRequest))
        )
        {
            [self->_sendQueue addOperation:[NSBlockOperation blockOperationWithBlock:^{
                [self logOutgoingStanza:stanza withPrefix:@"SEND" andLoglevel:DDLogFlagDebug];
                [self->_outputQueue addObject:stanza];
                [self writeFromQueue];      // try to send if there is space
            }]];
        }
        else
            [self logOutgoingStanza:stanza withPrefix:@"NOT ADDING STANZA TO SEND QUEUE" andLoglevel:DDLogFlagDebug];
    }];
}

//isaCloud fediverse: the stanzas of the feature carry addresses, the code of the authorization and who asked about whom, and the log can be exported:
//only the name of the element goes to the log (contract, test 20). nil for every other stanza. The errors are logged by isaCloudFediverseRequest:
-(NSString* _Nullable) isaCloudFediverseLogText:(MLXMLNode*) stanza
{
    for(MLXMLNode* child in stanza.children)
        if([child.attributes[@"xmlns"] isEqualToString:@"urn:xmpp:isacloud:fediverse:0"])
            return [NSString stringWithFormat:@"redacted fediverse %@ (type=%@, id=%@, element=%@)", stanza.element, stanza.attributes[@"type"], stanza.attributes[@"id"], child.element];
    return nil;
}

//isaCloud fediverse: the raw bytes come in pieces, so an answer of the feature is left out from its first piece until the end of its stanza.
//Only called on the _xmlParserFeedingQueue
-(NSString*) isaCloudFediverseRedactedRawText:(NSString*) text
{
    BOOL starts = [text containsString:@"xmlns='urn:xmpp:isacloud:fediverse:0'"] || [text containsString:@"xmlns=\"urn:xmpp:isacloud:fediverse:0\""];
    if(!starts && !_isaCloudFediverseRawOpen)
        return text;
    NSRange feature = starts ? [text rangeOfString:@"urn:xmpp:isacloud:fediverse:0" options:NSBackwardsSearch] : NSMakeRange(0, 0);
    NSString* rest = [text substringFromIndex:NSMaxRange(feature)];
    _isaCloudFediverseRawOpen = ![rest containsString:@"</iq>"] && ![rest containsString:@"</message>"];
    return @"<redacted-fediverse/>";
}

-(void) logIncomingStanza:(MLXMLNode*) stanza withPrefix:(NSString*) prefix andLoglevel:(unsigned long) loglevel
{
    NSString* fediverseText = [self isaCloudFediverseLogText:stanza];
    if(fediverseText != nil)
    {
        DDLogWithLevel(loglevel, @"%@: %@", prefix, fediverseText);
        return;
    }
#if !TARGET_OS_SIMULATOR
    if([stanza check:@"/{urn:xmpp:sasl:2}success/{urn:xmpp:fast:0}token"])
    {
        MLXMLNode* redactedStanza = [stanza copy];
        MLXMLNode* fastTokenNode = [redactedStanza findFirst:@"/{urn:xmpp:sasl:2}success/{urn:xmpp:fast:0}token"];
        fastTokenNode.attributes[@"token"] = @"redacted_token";
        DDLogWithLevel(loglevel, @"%@: %@", prefix, redactedStanza);
    }
    else
        DDLogWithLevel(loglevel, @"%@: %@", prefix, stanza);
#else
    DDLogWithLevel(loglevel, @"%@: %@", prefix, stanza);
#endif
}

-(void) logOutgoingStanza:(MLXMLNode*) stanza withPrefix:(NSString*) prefix andLoglevel:(unsigned long) loglevel
{
    NSString* fediverseText = [self isaCloudFediverseLogText:stanza];
    if(fediverseText != nil)
    {
        DDLogWithLevel(loglevel, @"%@: %@", prefix, fediverseText);
        return;
    }
#if !TARGET_OS_SIMULATOR
    if([stanza check:@"/{urn:ietf:params:xml:ns:xmpp-sasl}*"])
        DDLogWithLevel(loglevel, @"%@: redacted sasl element: %@", prefix, [stanza findFirst:@"/{urn:ietf:params:xml:ns:xmpp-sasl}*$"]);
    else if([stanza check:@"/{jabber:client}iq<type=set>/{jabber:iq:register}query"])
        DDLogWithLevel(loglevel, @"%@: redacted register/change password iq", prefix);
    else
        DDLogWithLevel(loglevel, @"%@: %@", prefix, stanza);
#else
    DDLogWithLevel(loglevel, @"%@: %@", prefix, stanza);
#endif
}


#pragma mark messaging

-(void) retractMessage:(MLMessage*) msg
{
    MLAssert([msg.accountID isEqual:self.accountID], @"Can not retract message from one account on another account!", (@{@"self.accountID": self.accountID, @"msg": msg}));
    XMPPMessage* messageNode = [[XMPPMessage alloc] initWithType:msg.isMuc ? kMessageGroupChatType : kMessageChatType to:msg.buddyName];
    
    DDLogVerbose(@"Retracting message: %@", msg);
    //retraction
    [messageNode addChildNode:[[MLXMLNode alloc] initWithElement:@"retract" andNamespace:@"urn:xmpp:message-retract:1" withAttributes:@{
        @"id": msg.isMuc ? msg.stanzaId : msg.messageId,
    } andChildren:@[] andData:nil]];
    
    //add fallback indication and fallback body
    [messageNode addChildNode:[[MLXMLNode alloc] initWithElement:@"fallback" andNamespace:@"urn:xmpp:fallback:0" withAttributes:@{
        @"for": @"urn:xmpp:message-retract:1",
    } andChildren:@[] andData:nil]];
    [messageNode setBody:@"This person attempted to retract a previous message, but it's unsupported by your client."];
    
    //for MAM
    [messageNode setStoreHint];
    
    [self dispatchAsyncOnReceiveQueue: ^{
        [self send:messageNode];
        [[DataLayer sharedInstance] retractMessageHistory:msg.messageDBId];
        [[MLNotificationQueue currentQueue] postNotificationName:kMonalDeletedMessageNotice object:self userInfo:@{
            @"historyId": msg.messageDBId,
            @"contact": msg.chatContact
        }];
    }];
}

-(void) moderateMessage:(MLMessage*) msg withReason:(NSString*) reason
{
    MLAssert(msg.isMuc, @"Moderated message must be in a muc!");
    
    XMPPIQ* iqNode = [[XMPPIQ alloc] initWithType:kiqSetType to:msg.buddyName];
    [iqNode addChildNode:[[MLXMLNode alloc] initWithElement:@"moderate" andNamespace:@"urn:xmpp:message-moderate:1" withAttributes:@{
        @"id": msg.stanzaId,
    } andChildren:@[
        [[MLXMLNode alloc] initWithElement:@"retract" andNamespace:@"urn:xmpp:message-retract:1"],
        [[MLXMLNode alloc] initWithElement:@"reason" andData:reason],
    ] andData:nil]];
    [self sendIq:iqNode withHandler:$newHandler(MLIQProcessor, handleModerationResponse, $ID(msg))];
}

-(void) addEME:(NSString*) encryptionNamesapce withName:(NSString* _Nullable) name toMessageNode:(XMPPMessage*) messageNode
{
    if(name)
        [messageNode addChildNode:[[MLXMLNode alloc] initWithElement:@"encryption" andNamespace:@"urn:xmpp:eme:0" withAttributes:@{
            @"namespace": encryptionNamesapce,
            @"name": name
        } andChildren:@[] andData:nil]];
    else
        [messageNode addChildNode:[[MLXMLNode alloc] initWithElement:@"encryption" andNamespace:@"urn:xmpp:eme:0" withAttributes:@{
            @"namespace": encryptionNamesapce
        } andChildren:@[] andData:nil]];
}

-(void) sendMessage:(NSString*) message toContact:(MLContact*) contact isEncrypted:(BOOL) encrypt isUpload:(BOOL) isUpload andMessageId:(NSString*) messageId
{
    [self sendMessage:message toContact:contact isEncrypted:encrypt isUpload:isUpload andMessageId:messageId withLMCId:nil];
}

-(void) sendMessage:(NSString*) message toContact:(MLContact*) contact isEncrypted:(BOOL) encrypt isUpload:(BOOL) isUpload andMessageId:(NSString*) messageId withLMCId:(NSString* _Nullable) LMCId
{
    DDLogVerbose(@"sending new outgoing message %@ to %@", messageId, contact.contactJid);
    
    XMPPMessage* messageNode = [[XMPPMessage alloc] initToContact:contact];
    if(messageId)       //use the uuid autogenerated when our message node was created above if no id was supplied
        messageNode.id = messageId;

#ifdef IS_ALPHA
    // WARNING NOT FOR PRODUCTION
    // encrypt messages that should not be encrypted (but still use plaintext body for devices not speaking omemo)
    if(!encrypt && !isUpload && (!contact.isMuc || (contact.isMuc && [contact.mucType isEqualToString:kMucTypeGroup])))
    {
        [self.omemo encryptMessage:messageNode withMessage:message toContact:contact.contactJid];
        //[self addEME:@"eu.siacs.conversations.axolotl" withName:@"OMEMO" toMessageNode:messageNode];
    }
    // WARNING NOT FOR PRODUCTION END
#endif

#ifndef DISABLE_OMEMO
    if(encrypt && (!contact.isMuc || (contact.isMuc && [contact.mucType isEqualToString:kMucTypeGroup])))
    {
        //isaCloud: the database first, then the signal lock (taken inside encryptMessage:), in the same order as the receive queue,
        //which processes OMEMO stanzas inside its write transaction. Encrypting outside a transaction took the signal lock first and
        //then waited for the database to store the session, while the receive queue held the database and waited for the signal
        //lock: a deadlock that froze the main thread when sending a shared photo (03/11/2026)
        __block BOOL omemoOk = YES;
        [[DataLayer sharedInstance] createTransaction:^{
            omemoOk = [self.omemo encryptMessage:messageNode withMessage:message toContact:contact.contactJid];
        }];
        //isaCloud: no device of the destination got a key (right after our own OMEMO identity changed): the message is not sent,
        //it is marked as failed so that the person can tap Resend (see MLOMEMO encryptMessage:withMessage:toContact:)
        if(!omemoOk)
        {
            NSString* errorType = @"OMEMO";
            NSString* errorReason = NSLocalizedString(@"This message was not sent: no device of the contact could be encrypted for yet. Tap Resend in a moment.", @"isaCloud: OMEMO message refused because no device of the destination got a key");
            [[DataLayer sharedInstance] setMessageId:messageNode.id andJid:contact.contactJid errorType:errorType errorReason:errorReason];
            [[MLNotificationQueue currentQueue] postNotificationName:kMonalMessageErrorNotice object:nil userInfo:@{kMessageId: messageNode.id, @"jid": contact.contactJid, @"errorType": errorType, @"errorReason": errorReason}];
            return;
        }
        [self addEME:@"eu.siacs.conversations.axolotl" withName:@"OMEMO" toMessageNode:messageNode];
    }
    else
#endif
    {
        if(isUpload)
            [messageNode setOobUrl:message];
        else
            [messageNode setBody:message];
    }

    //isaCloud: sticker marker (XEP-0449). Set for every send of a sticker, including resends, because the flag is stored with the message
    if(isUpload && messageId && [[DataLayer sharedInstance] isStickerMessageId:messageId forAccount:self.accountID])
    {
        [messageNode addChildNode:[[MLXMLNode alloc] initWithElement:@"sticker" andNamespace:@"urn:xmpp:stickers:0"]];
        //isaCloud: a sticker also carries its file sharing (XEP-0447/0449) with the metadata of the file, so apps following the XEP get it as a file.
        //Not in OMEMO chats: the link and the hash would travel in clear, the file is encrypted there instead (docs/analise-xep0449-conformidade.md, point 4).
        //The body and the OOB url stay as they are, for the clients not knowing the XEP.
        BOOL omemoEncrypted = encrypt && (!contact.isMuc || [contact.mucType isEqualToString:kMucTypeGroup]);
        if(!omemoEncrypted)
        {
            NSString* stickerMimeType = [[DataLayer sharedInstance] mimeTypeOfOutboundFiletransferMessageId:messageId forAccount:self.accountID];
            MLXMLNode* fileSharingNode = [MLFiletransfer isaCloudFileSharingNodeForUrl:message mimeType:stickerMimeType];
            if(fileSharingNode != nil)
                [messageNode addChildNode:fileSharingNode];
            else
                DDLogWarn(@"Sticker %@ sent without file sharing: its file was not found in the cache", messageId);
        }
    }

    //isaCloud: a reply carries the id of the quoted message (XEP-0461, urn:xmpp:reply:0) with its fallback (XEP-0428) when the body starts with
    //the quote; see ISACloudReply (ReplyFormatting.swift) and docs/contrato-reply-xep0461.md. Only ids and positions go in the stanza, never
    //content. Stored with the message, so resends carry it too. The body keeps the quote as text for the other clients.
    NSString* quotedMessageId = messageId ? [[DataLayer sharedInstance] quotedMessageIdForOutboundMessageId:messageId forAccount:self.accountID] : nil;
    NSNumber* replyFallbackEnd = quotedMessageId != nil ? [ISACloudReply fallbackEndForBody:message] : nil;
    if(quotedMessageId != nil && replyFallbackEnd != nil)
    {
        NSMutableDictionary* replyAttributes = [NSMutableDictionary dictionaryWithObject:quotedMessageId forKey:@"id"];
        NSString* replyTo = [ISACloudReply replyToForQuotedId:quotedMessageId inChat:contact.contactJid forAccount:self.accountID];
        if(replyTo != nil)
            [replyAttributes setObject:replyTo forKey:@"to"];
        [messageNode addChildNode:[[MLXMLNode alloc] initWithElement:@"reply" andNamespace:@"urn:xmpp:reply:0" withAttributes:replyAttributes andChildren:@[] andData:nil]];
        [messageNode addChildNode:[[MLXMLNode alloc] initWithElement:@"fallback" andNamespace:@"urn:xmpp:fallback:0" withAttributes:@{
            @"for": @"urn:xmpp:reply:0",
        } andChildren:@[[[MLXMLNode alloc] initWithElement:@"body" withAttributes:@{
            @"start": @"0",
            @"end": [replyFallbackEnd stringValue],
        } andChildren:@[] andData:nil]] andData:nil]];
    }
    //isaCloud: a reply to a photo, a GIF or a sticker also carries the element urn:isacloud:quote:0 with the same id, for the apps that do not
    //read urn:xmpp:reply:0 yet (until they do: docs/contrato-reply-xep0461.md, section 6)
    if(quotedMessageId != nil && [ISACloudReply quotesThumbnailForQuotedId:quotedMessageId inChat:contact.contactJid forAccount:self.accountID])
    {
        MLXMLNode* quoteNode = [[MLXMLNode alloc] initWithElement:@"isacloud-quote" andNamespace:@"urn:isacloud:quote:0"];
        [quoteNode.attributes setObject:quotedMessageId forKey:@"id"];
        [messageNode addChildNode:quoteNode];
    }

    //isaCloud: a poll (urn:fluux:poll:0) and the closing of a poll (<poll-closed>) carry their data in their own elements, outside any OMEMO payload
    //(see Polls.swift and docs/implementacao-enquetes-ios.md, 2.1 and 2.3). Stored with the message before it is sent, so resends carry them too.
    //The body of the message is the fallback text of the poll
    NSString* pollJSON = messageId ? [[DataLayer sharedInstance] pollJSONForOutboundMessageId:messageId forAccount:self.accountID] : nil;
    if(pollJSON != nil)
        [messageNode addPollFromJSON:pollJSON];
    NSString* pollClosedJSON = messageId ? [[DataLayer sharedInstance] pollClosedJSONForOutboundMessageId:messageId forAccount:self.accountID] : nil;
    if(pollClosedJSON != nil)
        [messageNode addPollClosedFromJSON:pollClosedJSON];

    //set message type
    if(contact.isMuc)
        [messageNode.attributes setObject:kMessageGroupChatType forKey:@"type"];
    else
        [messageNode.attributes setObject:kMessageChatType forKey:@"type"];
    
    //request receipts and chat-markers in 1:1 or groups (no channels!)
    if(!contact.isMuc || [kMucTypeGroup isEqualToString:contact.mucType])
    {
        [messageNode addChildNode:[[MLXMLNode alloc] initWithElement:@"request" andNamespace:@"urn:xmpp:receipts"]];
        [messageNode addChildNode:[[MLXMLNode alloc] initWithElement:@"markable" andNamespace:@"urn:xmpp:chat-markers:0"]];
    }

    //for MAM
    [messageNode setStoreHint];
    
    //handle LMC
    if(LMCId)
        [messageNode setLMCFor:LMCId];

    [self send:messageNode];
}

#pragma mark isaCloud: circles (urn:xmpp:isacloud:circle:0, docs/contrato-circulos.md)

//isaCloud circles: the server announces the feature in the disco#info of the account's domain (see xmpp.h)
-(BOOL) supportsCircles
{
    return [self.connectionProperties.serverDiscoFeatures containsObject:@"urn:xmpp:isacloud:circle:0"];
}

//isaCloud supervision: the server announces the feature in the disco#info of the account's domain (contract, section 13.1)
-(BOOL) supportsSupervision
{
    return [self.connectionProperties.serverDiscoFeatures containsObject:@"urn:xmpp:isacloud:circle:0#supervision"];
}

//isaCloud circles: the server announces the invite-link command in the disco#info of the account's domain
-(BOOL) supportsInviteLink
{
    return [self.connectionProperties.serverDiscoFeatures containsObject:@"urn:xmpp:isacloud:circle:0#invite-link"];
}

//isaCloud circles: the server announces the description of an invite (the label field of #invite) in the disco#info of the account's domain
-(BOOL) supportsInviteLabel
{
    return [self.connectionProperties.serverDiscoFeatures containsObject:@"urn:xmpp:isacloud:circle:0#invite-label"];
}

//isaCloud circles: the domain of the rooms of the circles (contract, section 2), nil when the server does not say it
-(NSString* _Nullable) isaCloudCirclesRoomsHost
{
    return self.connectionProperties.isaCloudCircleInfo[@"rooms-host"];
}

//isaCloud circles: the icon keys of the contract (section 3); an unknown key is shown as "users"
#define kIsaCloudCircleIcons @[@"home", @"heart", @"users", @"star", @"briefcase", @"school", @"ball", @"paw", @"plane", @"music"]

//isaCloud circles: a read of our circles (contract, section 4) that finished. A change that came during the read makes one more read.
-(void) isaCloudCirclesReadFinished
{
    _isaCloudCirclesRefreshing = NO;
    if(_isaCloudCirclesRefreshAgain)
    {
        _isaCloudCirclesRefreshAgain = NO;
        [self isaCloudRefreshCircles];
    }
}

//isaCloud circles: reads all our circles at once and replaces the cache with them (the read is the truth: a circle that is gone disappears).
//A read on the way makes the next one wait for it, so only one read runs at a time. A failed read keeps the cache.
-(void) isaCloudRefreshCircles
{
    [self dispatchAsyncOnReceiveQueue:^{
        if(![self supportsCircles])
            return;
        if(self->_isaCloudCirclesRefreshing)
        {
            self->_isaCloudCirclesRefreshAgain = YES;
            return;
        }
        self->_isaCloudCirclesRefreshing = YES;
        XMPPIQ* iq = [[XMPPIQ alloc] initWithType:kiqGetType];
        [iq addChildNode:[[MLXMLNode alloc] initWithElement:@"circles" andNamespace:@"urn:xmpp:isacloud:circle:0"]];
        [self sendIq:iq withResponseHandler:^(XMPPIQ* result) {
            [self dispatchAsyncOnReceiveQueue:^{
                NSMutableArray<NSDictionary*>* circles = [NSMutableArray new];
                for(MLXMLNode* circle in [result find:@"{urn:xmpp:isacloud:circle:0}circles/{urn:xmpp:isacloud:circle:0}circle"])
                {
                    NSString* circleId = circle.attributes[@"id"];
                    NSString* name = [circle.attributes[@"name"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                    NSString* room = [circle.attributes[@"room"] lowercaseString];
                    NSString* role = circle.attributes[@"role"];
                    if(circleId.length == 0 || name.length == 0 || room.length == 0 || role.length == 0)
                        continue;
                    NSString* icon = circle.attributes[@"icon"];
                    if(![kIsaCloudCircleIcons containsObject:icon])
                        icon = @"users";
                    NSMutableArray<NSDictionary*>* members = [NSMutableArray new];
                    for(MLXMLNode* member in [circle find:@"{urn:xmpp:isacloud:circle:0}member"])
                    {
                        NSString* memberJid = member.attributes[@"jid"];
                        if(memberJid == nil)
                            continue;
                        NSMutableDictionary* entry = [NSMutableDictionary dictionaryWithDictionary:@{@"jid": [memberJid lowercaseString], @"role": member.attributes[@"role"] ?: @"member"}];
                        //isaCloud supervision: supervised on every member, guardian only on our own member (contract, section 13.3)
                        if([member.attributes[@"supervised"] isEqualToString:@"true"])
                            entry[@"supervised"] = @YES;
                        NSString* guardian = member.attributes[@"guardian"];
                        if(guardian.length > 0)
                            entry[@"guardian"] = [guardian lowercaseString];
                        [members addObject:entry];
                    }
                    NSMutableArray<NSDictionary*>* pending = [NSMutableArray new];
                    for(MLXMLNode* invite in [circle find:@"{urn:xmpp:isacloud:circle:0}pending"])
                    {
                        NSString* inviteId = invite.attributes[@"id"];
                        NSDate* expires = [HelperTools parseDateTimeString:invite.attributes[@"expires"]];
                        if(inviteId == nil || expires == nil)
                            continue;
                        NSMutableDictionary* entry = [NSMutableDictionary dictionaryWithDictionary:@{
                            @"id": inviteId,
                            @"kind": invite.attributes[@"kind"] ?: @"new",
                            @"invited_by": invite.attributes[@"invited-by"] ?: @"",
                            @"expires": [NSNumber numberWithLongLong:(long long)expires.timeIntervalSince1970],
                        }];
                        NSString* inviteJid = invite.attributes[@"jid"];
                        if(inviteJid != nil)
                            entry[@"jid"] = [inviteJid lowercaseString];
                        //isaCloud invite label: when it was created (same date handling as expires), only when the server says it
                        NSDate* created = [HelperTools parseDateTimeString:invite.attributes[@"created"]];
                        if(created != nil)
                            entry[@"created"] = [NSNumber numberWithLongLong:(long long)created.timeIntervalSince1970];
                        //isaCloud invite label: supervised only for an invite of a supervised account (only the link invites have it)
                        if([invite.attributes[@"supervised"] isEqualToString:@"true"])
                            entry[@"supervised"] = @YES;
                        //isaCloud invite label: the description of the invite, only when it is not empty
                        NSString* label = [invite.attributes[@"label"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                        if(label.length > 0)
                            entry[@"label"] = label;
                        [pending addObject:entry];
                    }
                    [circles addObject:@{
                        @"circle_id": circleId,
                        @"name": name,
                        @"icon": icon,
                        @"role": role,
                        @"room": room,
                        @"members": members,
                        @"pending": pending,
                    }];
                }
                NSNumber* invitesLeft = nil;
                NSString* invitesLeftText = [result findFirst:@"{urn:xmpp:isacloud:circle:0}circles@invites-left"];
                if(invitesLeftText != nil)
                    invitesLeft = [NSNumber numberWithInteger:[invitesLeftText integerValue]];
                [[DataLayer sharedInstance] isaCloudReplaceCircles:circles invitesLeft:invitesLeft forAccount:self.accountID];
                DDLogInfo(@"isaCloud circles: %lu circles cached", (unsigned long)circles.count);
                //isaCloud supervision: after a good read the marker follows the server (on when the cache says supervised, off when it does not; a link without the parameter is covered too)
                [IsaCloudSupervision syncSupervisionMarkerWithAccountID:self.accountID serverSupportsSupervision:[self supportsSupervision]];
                [[MLNotificationQueue currentQueue] postNotificationName:kMonalIsaCloudCirclesUpdated object:self userInfo:nil];
                [self isaCloudCirclesReadFinished];
            }];
        } andErrorHandler:^(XMPPIQ* error) {
            [self dispatchAsyncOnReceiveQueue:^{
                DDLogWarn(@"isaCloud circles: the server did not give the circles, the cache is kept");
                [self isaCloudCirclesReadFinished];
            }];
        }];
    }];
}

#pragma mark isaCloud: circle commands (XEP-0050, docs/contrato-circulos.md, sections 6 and 9)

//isaCloud circles: the text for the user of a failed command (contract, section 9). Only texts of the app or the server's text, never a condition name, a jid or HelperTools' text
-(NSString*) isaCloudCircleErrorText:(XMPPIQ*) errorIq
{
    MLXMLNode* errorNode = [errorIq findFirst:@"error"];
    NSString* specific = nil;
    NSString* condition = nil;
    NSString* serverText = nil;
    //the queries of MLXMLNode only take format arguments in attribute values, so the children are read directly (see isaCloudJoinErrorTextForRoom:node:)
    for(MLXMLNode* child in errorNode.children)
    {
        if([child.attributes[@"xmlns"] isEqualToString:@"urn:xmpp:isacloud:circle:0"])
            specific = child.element;
        else if([child.attributes[@"xmlns"] isEqualToString:@"urn:ietf:params:xml:ns:xmpp-stanzas"])
        {
            if([child.element isEqualToString:@"text"])
                serverText = child.data;
            else
                condition = child.element;
        }
    }
    NSNumber* maxMembers = self.connectionProperties.isaCloudCircleInfo[@"max-members"];
    NSNumber* maxOwned = self.connectionProperties.isaCloudCircleInfo[@"max-owned"];
    NSNumber* maxPendingInvites = self.connectionProperties.isaCloudCircleInfo[@"max-pending-invites"];

    if([specific isEqualToString:@"unknown-circle"])
        return NSLocalizedString(@"This circle does not exist anymore.", @"isaCloud circles");
    if([specific isEqualToString:@"unknown-account"])
        return NSLocalizedString(@"We could not find this account.", @"isaCloud circles");
    if([specific isEqualToString:@"other-host"])
        return [NSString stringWithFormat:NSLocalizedString(@"Only accounts of %@ can join this circle.", @"isaCloud circles"), self.connectionProperties.identity.domain];
    if([specific isEqualToString:@"invalid-name"])
        return NSLocalizedString(@"Choose a name of up to 40 letters.", @"isaCloud circles");
    if([specific isEqualToString:@"already-member"])
        return NSLocalizedString(@"This person is already in the circle.", @"isaCloud circles");
    if([specific isEqualToString:@"already-invited"])
        return NSLocalizedString(@"There is already an invite waiting for this person's answer.", @"isaCloud circles");
    if([specific isEqualToString:@"owner-must-transfer"])
        return NSLocalizedString(@"Before leaving, hand the circle over to someone else.", @"isaCloud circles");
    if([specific isEqualToString:@"members-limit"])
    {
        if(maxMembers != nil)
            return [NSString stringWithFormat:NSLocalizedString(@"The circle already has %ld people, counting the invites.", @"isaCloud circles"), (long)maxMembers.longValue];
        return NSLocalizedString(@"The circle is already full, counting the invites.", @"isaCloud circles");
    }
    if([specific isEqualToString:@"owned-limit"])
    {
        if(maxOwned != nil)
            return [NSString stringWithFormat:NSLocalizedString(@"You have already created %ld circles.", @"isaCloud circles"), (long)maxOwned.longValue];
        return NSLocalizedString(@"You have already created all the circles you can.", @"isaCloud circles");
    }
    //isaCloud circles: the limit is on the invites waiting for an answer (max-pending-invites of disco#info), not per day
    if([specific isEqualToString:@"invites-limit"])
    {
        if(maxPendingInvites != nil)
            return [NSString stringWithFormat:NSLocalizedString(@"You already have %ld invites waiting for an answer. Cancel one or wait for the person to accept.", @"isaCloud circles"), (long)maxPendingInvites.longValue];
        return NSLocalizedString(@"You already have all the invites you can waiting for an answer. Cancel one or wait for the person to accept.", @"isaCloud circles");
    }
    //isaCloud supervision: the server's text explains these (contract, section 13.6); without a text, the same texts of the app
    if([specific isEqualToString:@"supervised"])
        return serverText.length > 0 ? serverText : NSLocalizedString(@"This account is supervised and cannot do this.", @"isaCloud circles");
    if([specific isEqualToString:@"not-guardian"])
        return serverText.length > 0 ? serverText : NSLocalizedString(@"Only the current guardian can do this.", @"isaCloud circles");
    if([specific isEqualToString:@"not-supervised"])
        return serverText.length > 0 ? serverText : NSLocalizedString(@"This account is not supervised.", @"isaCloud circles");
    if([specific isEqualToString:@"guardian-not-in-circle"])
        return serverText.length > 0 ? serverText : NSLocalizedString(@"The new guardian has to be in the origin circle.", @"isaCloud circles");
    if([specific isEqualToString:@"guardian-supervised"])
        return serverText.length > 0 ? serverText : NSLocalizedString(@"This account is supervised and cannot be a guardian.", @"isaCloud circles");
    if([specific isEqualToString:@"same-guardian"])
        return serverText.length > 0 ? serverText : NSLocalizedString(@"This person is already the guardian.", @"isaCloud circles");
    if([condition isEqualToString:@"forbidden"])
        return NSLocalizedString(@"Only who manages the circle can do this.", @"isaCloud circles");
    if(serverText.length > 0)
        return serverText;
    return NSLocalizedString(@"Something went wrong. Try again in a moment.", @"isaCloud circles");
}

//isaCloud circles: sends one command (node urn:xmpp:isacloud:circle:0#<command>) with its form filled in, in one round trip, and reads the answer.
//The completion always runs on the main queue. On success the cache of the circles is read again (the fields the command returns come in result).
-(void) isaCloudCircleCommand:(NSString*) command fields:(NSDictionary<NSString*, NSString*>*) fields completion:(void (^)(NSDictionary<NSString*, NSString*>* _Nullable result, NSString* _Nullable errorText)) completion
{
    [self isaCloudCircleCommand:command fields:fields unknownNodeText:nil completion:completion];
}

//isaCloud supervision: unknownNodeText (may be nil) replaces the error text when the server does not know the command at all (item-not-found or feature-not-implemented without an element of the circles namespace)
-(void) isaCloudCircleCommand:(NSString*) command fields:(NSDictionary<NSString*, NSString*>*) fields unknownNodeText:(NSString* _Nullable) unknownNodeText completion:(void (^)(NSDictionary<NSString*, NSString*>* _Nullable result, NSString* _Nullable errorText)) completion
{
    void (^finish)(NSDictionary<NSString*, NSString*>* _Nullable, NSString* _Nullable) = ^(NSDictionary<NSString*, NSString*>* _Nullable result, NSString* _Nullable errorText) {
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(result, errorText);
        });
    };
    NSString* genericError = NSLocalizedString(@"Something went wrong. Try again in a moment.", @"isaCloud circles");
    if(![self supportsCircles])
    {
        DDLogInfo(@"isaCloud circles: command %@ not sent, the server has no circles", command);
        finish(nil, NSLocalizedString(@"Circles are not available for this account.", @"isaCloud circles"));
        return;
    }
    if(self.accountState < kStateBound)
    {
        DDLogInfo(@"isaCloud circles: command %@ not sent, no connection", command);
        finish(nil, NSLocalizedString(@"No connection. Try again in a moment.", @"isaCloud circles"));
        return;
    }

    //the form is built with MLXMLNode, never by joining text: the values come from the user
    NSMutableArray<MLXMLNode*>* fieldNodes = [NSMutableArray new];
    [fieldNodes addObject:[[MLXMLNode alloc] initWithElement:@"field" withAttributes:@{@"var": @"FORM_TYPE", @"type": @"hidden"} andChildren:@[
        [[MLXMLNode alloc] initWithElement:@"value" andData:@"urn:xmpp:isacloud:circle:0"]
    ] andData:nil]];
    for(NSString* fieldName in [[fields allKeys] sortedArrayUsingSelector:@selector(compare:)])
        [fieldNodes addObject:[[MLXMLNode alloc] initWithElement:@"field" withAttributes:@{@"var": fieldName} andChildren:@[
            [[MLXMLNode alloc] initWithElement:@"value" andData:fields[fieldName]]
        ] andData:nil]];
    MLXMLNode* form = [[MLXMLNode alloc] initWithElement:@"x" andNamespace:@"jabber:x:data" withAttributes:@{@"type": @"submit"} andChildren:fieldNodes andData:nil];
    MLXMLNode* commandNode = [[MLXMLNode alloc] initWithElement:@"command" andNamespace:@"http://jabber.org/protocol/commands" withAttributes:@{
        @"node": [NSString stringWithFormat:@"urn:xmpp:isacloud:circle:0#%@", command],
        @"action": @"execute",
    } andChildren:@[form] andData:nil];
    XMPPIQ* iq = [[XMPPIQ alloc] initWithType:kiqSetType to:self.connectionProperties.identity.domain];
    [iq addChildNode:commandNode];

    [self sendIq:iq withResponseHandler:^(XMPPIQ* response) {
        [self dispatchAsyncOnReceiveQueue:^{
            MLXMLNode* resultCommand = [response findFirst:@"{http://jabber.org/protocol/commands}command"];
            if(![@"completed" isEqualToString:resultCommand.attributes[@"status"]])
            {
                DDLogWarn(@"isaCloud circles: command %@ was not completed", command);
                finish(nil, genericError);
                return;
            }
            NSMutableDictionary<NSString*, NSString*>* result = [NSMutableDictionary new];
            for(MLXMLNode* resultForm in [resultCommand find:@"{jabber:x:data}x"])
                for(MLXMLNode* field in [resultForm find:@"field"])
                {
                    NSString* fieldName = field.attributes[@"var"];
                    NSString* value = [field findFirst:@"value#"];
                    if(fieldName.length > 0 && value != nil && ![fieldName isEqualToString:@"FORM_TYPE"])
                        result[fieldName] = value;
                }
            DDLogInfo(@"isaCloud circles: command %@ completed", command);
            [self isaCloudRefreshCircles];
            finish(result, nil);
        }];
    } andErrorHandler:^(XMPPIQ* error) {
        [self dispatchAsyncOnReceiveQueue:^{
            //a nil error means the handler was invalidated (the connection dropped before the answer came)
            if(error == nil)
            {
                DDLogWarn(@"isaCloud circles: command %@ lost its answer, the connection dropped", command);
                finish(nil, NSLocalizedString(@"No connection. Try again in a moment.", @"isaCloud circles"));
                return;
            }
            NSMutableArray<NSString*>* names = [NSMutableArray new];
            MLXMLNode* errorNode = [error findFirst:@"error"];
            BOOL hasCircleElement = NO;
            BOOL unknownNode = NO;
            for(MLXMLNode* child in errorNode.children)
            {
                [names addObject:child.element];
                if([child.attributes[@"xmlns"] isEqualToString:@"urn:xmpp:isacloud:circle:0"])
                    hasCircleElement = YES;
                if([child.element isEqualToString:@"item-not-found"] || [child.element isEqualToString:@"feature-not-implemented"])
                    unknownNode = YES;
            }
            DDLogWarn(@"isaCloud circles: command %@ failed: %@", command, [names componentsJoinedByString:@" "]);
            //isaCloud supervision: a server without this command answers the node as unknown, and the action says so
            if(unknownNodeText != nil && unknownNode && !hasCircleElement)
                finish(nil, unknownNodeText);
            else
                finish(nil, [self isaCloudCircleErrorText:error]);
        }];
    }];
}

-(void) isaCloudCreateCircleNamed:(NSString*) name icon:(NSString*) icon completion:(isaCloud_circle_completion_t) completion
{
    [self isaCloudCircleCommand:@"create" fields:@{@"name": name, @"icon": icon} completion:completion];
}

-(void) isaCloudInviteNewPersonToCircle:(NSString*) circle completion:(isaCloud_circle_completion_t) completion
{
    [self isaCloudInviteNewPersonToCircle:circle supervised:NO completion:completion];
}

//isaCloud supervision: the field goes only when it is asked, so the invite of the others is the same as before
-(void) isaCloudInviteNewPersonToCircle:(NSString*) circle supervised:(BOOL) supervised completion:(isaCloud_circle_completion_t) completion
{
    [self isaCloudInviteNewPersonToCircle:circle supervised:supervised label:nil completion:completion];
}

//isaCloud invite label: the label field goes only when it has text after trimming, so an invite without one is the same as before
-(void) isaCloudInviteNewPersonToCircle:(NSString*) circle supervised:(BOOL) supervised label:(NSString* _Nullable) label completion:(isaCloud_circle_completion_t) completion
{
    NSMutableDictionary<NSString*, NSString*>* fields = [NSMutableDictionary dictionaryWithDictionary:@{@"circle": circle}];
    if(supervised)
        fields[@"supervised"] = @"true";
    NSString* trimmedLabel = [label stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if(trimmedLabel.length > 0)
        fields[@"label"] = trimmedLabel;
    [self isaCloudCircleCommand:@"invite" fields:fields completion:completion];
}

-(void) isaCloudUnsupervise:(NSString*) jid completion:(isaCloud_circle_completion_t) completion
{
    [self isaCloudCircleCommand:@"unsupervise" fields:@{@"jid": jid.lowercaseString} completion:completion];
}

//isaCloud supervision: the guardian deletes the supervised account for good (contract section 13.9); the circles are read again on success
-(void) isaCloudDeleteSupervised:(NSString*) jid completion:(isaCloud_circle_completion_t) completion
{
    [self isaCloudCircleCommand:@"delete-supervised" fields:@{@"jid": jid.lowercaseString} unknownNodeText:NSLocalizedString(@"Deleting by the guardian is not available on this server.", @"isaCloud circles") completion:completion];
}

//isaCloud supervision: the link to choose a new password of a supervised member (only the guardian); the result has reset-url and expire
-(void) isaCloudResetPasswordFor:(NSString*) jid completion:(isaCloud_circle_completion_t) completion
{
    [self isaCloudCircleCommand:@"reset-password" fields:@{@"jid": jid.lowercaseString} completion:completion];
}

-(void) isaCloudTransferSupervisionOf:(NSString*) jid to:(NSString*) guardian completion:(isaCloud_circle_completion_t) completion
{
    [self isaCloudCircleCommand:@"transfer-supervision" fields:@{@"jid": jid.lowercaseString, @"guardian": guardian.lowercaseString} completion:completion];
}

-(void) isaCloudInviteContact:(NSString*) jid toCircle:(NSString*) circle completion:(isaCloud_circle_completion_t) completion
{
    [self isaCloudCircleCommand:@"invite-existing" fields:@{@"circle": circle, @"jid": jid.lowercaseString} completion:completion];
}

-(void) isaCloudCancelInvite:(NSString*) invite ofCircle:(NSString*) circle completion:(isaCloud_circle_completion_t) completion
{
    [self isaCloudCircleCommand:@"cancel-invite" fields:@{@"circle": circle, @"invite": invite} completion:completion];
}

//isaCloud circles: the landing link of a pending invite is read again (same permission as cancel)
-(void) isaCloudInviteLink:(NSString*) invite ofCircle:(NSString*) circle completion:(isaCloud_circle_completion_t) completion
{
    [self isaCloudCircleCommand:@"invite-link" fields:@{@"circle": circle, @"invite": invite} completion:completion];
}

-(void) isaCloudRenameCircle:(NSString*) circle name:(NSString* _Nullable) name icon:(NSString* _Nullable) icon completion:(isaCloud_circle_completion_t) completion
{
    NSMutableDictionary<NSString*, NSString*>* fields = [NSMutableDictionary dictionaryWithDictionary:@{@"circle": circle}];
    if(name != nil)
        fields[@"name"] = name;
    if(icon != nil)
        fields[@"icon"] = icon;
    [self isaCloudCircleCommand:@"rename" fields:fields completion:completion];
}

-(void) isaCloudSetRole:(NSString*) role ofMember:(NSString*) jid inCircle:(NSString*) circle completion:(isaCloud_circle_completion_t) completion
{
    [self isaCloudCircleCommand:@"set-role" fields:@{@"circle": circle, @"jid": jid.lowercaseString, @"role": role} completion:completion];
}

-(void) isaCloudTransferCircle:(NSString*) circle to:(NSString*) jid completion:(isaCloud_circle_completion_t) completion
{
    [self isaCloudCircleCommand:@"transfer" fields:@{@"circle": circle, @"jid": jid.lowercaseString} completion:completion];
}

-(void) isaCloudRemoveMember:(NSString*) jid fromCircle:(NSString*) circle alsoContacts:(BOOL) alsoContacts completion:(isaCloud_circle_completion_t) completion
{
    [self isaCloudCircleCommand:@"remove" fields:@{@"circle": circle, @"jid": jid.lowercaseString, @"scope": alsoContacts ? @"all-contacts" : @"circle-only"} completion:completion];
}

-(void) isaCloudLeaveCircle:(NSString*) circle alsoContacts:(BOOL) alsoContacts completion:(isaCloud_circle_completion_t) completion
{
    [self isaCloudCircleCommand:@"leave" fields:@{@"circle": circle, @"scope": alsoContacts ? @"all-contacts" : @"circle-only"} completion:completion];
}

-(void) isaCloudDeleteCircle:(NSString*) circle alsoContacts:(BOOL) alsoContacts completion:(isaCloud_circle_completion_t) completion
{
    [self isaCloudCircleCommand:@"delete" fields:@{@"circle": circle, @"scope": alsoContacts ? @"all-contacts" : @"circle-only"} completion:completion];
}

#pragma mark isaCloud: fediverse friends (urn:xmpp:isacloud:fediverse:0, docs/contrato-fediverso.md)

//isaCloud fediverse: the server announces the feature in the disco#info of the account's domain (contract, section 2)
-(BOOL) supportsFediverse
{
    return [self.connectionProperties.serverDiscoFeatures containsObject:@"urn:xmpp:isacloud:fediverse:0"];
}

//isaCloud fediverse: the element names of the contract (section 8) that the app turns into a text. Any other name is "generic"
#define kIsaCloudFediverseKnownErrors [NSSet setWithObjects:@"invalid-address", @"unknown-address", @"instance-unreachable", @"unsupported-instance", @"identity-mismatch", @"session-expired", @"not-linked", @"rate-limit", @"supervised", nil]

//isaCloud fediverse: the element of the feature inside <error/>, as its name (contract, section 8); "generic" when there is none
-(NSString*) isaCloudFediverseErrorCode:(XMPPIQ*) errorIq
{
    MLXMLNode* errorNode = [errorIq findFirst:@"error"];
    for(MLXMLNode* child in errorNode.children)
    {
        if([child.attributes[@"xmlns"] isEqualToString:@"urn:xmpp:isacloud:fediverse:0"] && [kIsaCloudFediverseKnownErrors containsObject:child.element])
            return child.element;
    }
    return @"generic";
}

//isaCloud fediverse: one request of the feature, an iq for our own account (no 'to'). The completion always runs on the main queue:
//result is the answer (nil on failure) and errorCode is nil on success, otherwise "no-connection" (not connected, or the connection dropped before the answer) or "generic" or an element of the contract
-(void) isaCloudFediverseRequest:(NSString*) type node:(MLXMLNode*) node completion:(void (^)(XMPPIQ* _Nullable result, NSString* _Nullable errorCode)) completion
{
    void (^finish)(XMPPIQ* _Nullable, NSString* _Nullable) = ^(XMPPIQ* _Nullable result, NSString* _Nullable errorCode) {
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(result, errorCode);
        });
    };
    if(![self supportsFediverse])
    {
        DDLogInfo(@"isaCloud fediverse: request not sent, the server has no feature");
        finish(nil, @"generic");
        return;
    }
    if(self.accountState < kStateBound)
    {
        DDLogInfo(@"isaCloud fediverse: request not sent, no connection");
        finish(nil, @"no-connection");
        return;
    }
    XMPPIQ* iq = [[XMPPIQ alloc] initWithType:type];
    [iq addChildNode:node];
    [self sendIq:iq withResponseHandler:^(XMPPIQ* response) {
        [self dispatchAsyncOnReceiveQueue:^{
            finish(response, nil);
        }];
    } andErrorHandler:^(XMPPIQ* error) {
        [self dispatchAsyncOnReceiveQueue:^{
            //a nil error means the handler was invalidated (the connection dropped before the answer came)
            if(error == nil)
            {
                DDLogWarn(@"isaCloud fediverse: request lost its answer, the connection dropped");
                finish(nil, @"no-connection");
                return;
            }
            NSString* code = [self isaCloudFediverseErrorCode:error];
            DDLogWarn(@"isaCloud fediverse: request failed with %@", code);
            finish(nil, code);
        }];
    }];
}

//isaCloud fediverse: the link of a <fediverse/> element. An element without address is "not linked": an empty dictionary
static NSDictionary* isaCloudFediverseLinkFromNode(MLXMLNode* node)
{
    NSString* address = node.attributes[@"address"];
    if(address.length == 0)
        return @{};
    NSString* api = node.attributes[@"api"];
    if(api.length == 0)
    {
        //the host of the address, when the server does not say the api
        NSRange at = [address rangeOfString:@"@"];
        api = at.location != NSNotFound ? [address substringFromIndex:at.location + 1] : @"";
    }
    NSMutableDictionary* link = [NSMutableDictionary dictionaryWithDictionary:@{
        @"address": address,
        @"api": api,
        @"discoverable": [@[@"true", @"1"] containsObject:node.attributes[@"discoverable"]] ? @YES : @NO,
    }];
    NSDate* linked = [HelperTools parseDateTimeString:node.attributes[@"linked"]];
    if(linked != nil)
        link[@"linked"] = linked;
    //the partner servers and the choice of the person; without partners the server sends no <peers/>, and the screen shows no option
    for(MLXMLNode* peers in node.children)
    {
        if(![peers.element isEqualToString:@"peers"])
            continue;
        NSMutableArray<NSString*>* domains = [NSMutableArray new];
        for(MLXMLNode* peer in peers.children)
        {
            NSString* domain = peer.attributes[@"domain"];
            if([peer.element isEqualToString:@"peer"] && domain.length > 0)
                [domains addObject:domain];
        }
        link[@"peers"] = @{
            @"accepted": [@[@"true", @"1"] containsObject:peers.attributes[@"accepted"]] ? @YES : @NO,
            @"domains": domains,
        };
        break;
    }
    return link;
}

//isaCloud fediverse: the link of the account (contract, section 3); an empty dictionary when it is not linked
-(void) isaCloudFediverseLinkWithCompletion:(void (^)(NSDictionary* _Nullable link, NSString* _Nullable errorCode)) completion
{
    [self isaCloudFediverseRequest:kiqGetType node:[[MLXMLNode alloc] initWithElement:@"fediverse" andNamespace:@"urn:xmpp:isacloud:fediverse:0"] completion:^(XMPPIQ* _Nullable result, NSString* _Nullable errorCode) {
        if(errorCode != nil)
        {
            completion(nil, errorCode);
            return;
        }
        MLXMLNode* fediverse = [result findFirst:@"{urn:xmpp:isacloud:fediverse:0}fediverse"];
        if(fediverse == nil)
        {
            completion(nil, @"generic");
            return;
        }
        completion(isaCloudFediverseLinkFromNode(fediverse), nil);
    }];
}

//isaCloud fediverse: starts the authorization (contract, section 4.1). Nothing is saved on the server's side until the finish
-(void) isaCloudFediverseStart:(NSString*) address discoverable:(BOOL) discoverable completion:(void (^)(NSDictionary* _Nullable session, NSString* _Nullable errorCode)) completion
{
    MLXMLNode* start = [[MLXMLNode alloc] initWithElement:@"start" andNamespace:@"urn:xmpp:isacloud:fediverse:0" withAttributes:@{
        @"address": address,
        @"discoverable": discoverable ? @"true" : @"false",
    } andChildren:@[] andData:nil];
    [self isaCloudFediverseRequest:kiqSetType node:start completion:^(XMPPIQ* _Nullable result, NSString* _Nullable errorCode) {
        if(errorCode != nil)
        {
            completion(nil, errorCode);
            return;
        }
        MLXMLNode* authorize = [result findFirst:@"{urn:xmpp:isacloud:fediverse:0}authorize"];
        NSString* session = authorize.attributes[@"session"];
        NSString* url = authorize.attributes[@"url"];
        if(session.length == 0 || url.length == 0)
        {
            completion(nil, @"generic");
            return;
        }
        NSMutableDictionary* answer = [NSMutableDictionary dictionaryWithDictionary:@{@"session": session, @"url": url}];
        NSDate* expires = [HelperTools parseDateTimeString:authorize.attributes[@"expires"]];
        if(expires != nil)
            answer[@"expires"] = expires;
        completion(answer, nil);
    }];
}

//isaCloud fediverse: confirms the authorization with the code of the callback (contract, section 4.3). The link of the answer is the one to keep
-(void) isaCloudFediverseFinish:(NSString*) session code:(NSString*) code completion:(void (^)(NSDictionary* _Nullable link, NSString* _Nullable errorCode)) completion
{
    MLXMLNode* finish = [[MLXMLNode alloc] initWithElement:@"finish" andNamespace:@"urn:xmpp:isacloud:fediverse:0" withAttributes:@{
        @"session": session,
        @"code": code,
    } andChildren:@[] andData:nil];
    [self isaCloudFediverseRequest:kiqSetType node:finish completion:^(XMPPIQ* _Nullable result, NSString* _Nullable errorCode) {
        if(errorCode != nil)
        {
            completion(nil, errorCode);
            return;
        }
        NSDictionary* link = isaCloudFediverseLinkFromNode([result findFirst:@"{urn:xmpp:isacloud:fediverse:0}fediverse"]);
        if(link.count == 0)
        {
            completion(nil, @"generic");
            return;
        }
        completion(link, nil);
    }];
}

//isaCloud fediverse: the salt and the codes of the people who can be found (contract, section 5.2). The bytes are checked here: count * 32
-(void) isaCloudFediverseDirectoryWithCompletion:(void (^)(NSString* _Nullable salt, NSData* _Nullable hashes, NSString* _Nullable errorCode)) completion
{
    MLXMLNode* directory = [[MLXMLNode alloc] initWithElement:@"directory" andNamespace:@"urn:xmpp:isacloud:fediverse:0"];
    [self isaCloudFediverseRequest:kiqGetType node:directory completion:^(XMPPIQ* _Nullable result, NSString* _Nullable errorCode) {
        if(errorCode != nil)
        {
            completion(nil, nil, errorCode);
            return;
        }
        MLXMLNode* node = [result findFirst:@"{urn:xmpp:isacloud:fediverse:0}directory"];
        NSString* salt = node.attributes[@"salt"];
        NSString* countText = node.attributes[@"count"];
        NSScanner* scanner = [NSScanner scannerWithString:countText ?: @""];
        NSInteger count = 0;
        BOOL countOk = [scanner scanInteger:&count] && [scanner isAtEnd] && count >= 0 && count <= 1000000;
        NSString* text = [[node.data ?: @"" stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] copy];
        NSData* hashes = [[NSData alloc] initWithBase64EncodedString:text options:0];
        if(salt.length == 0 || !countOk || hashes == nil || hashes.length != (NSUInteger)count * 32)
        {
            DDLogWarn(@"isaCloud fediverse: the directory does not have the expected size");
            completion(nil, nil, @"generic");
            return;
        }
        completion(salt, hashes, nil);
    }];
}

//isaCloud fediverse: asks about the addresses that were found (contract, section 5.3). The answer is always the same, so none is read
-(void) isaCloudFediverseAsk:(NSArray<NSString*>*) addresses completion:(void (^)(NSString* _Nullable errorCode)) completion
{
    NSMutableArray<MLXMLNode*>* children = [NSMutableArray new];
    for(NSString* address in addresses)
        [children addObject:[[MLXMLNode alloc] initWithElement:@"to" withAttributes:@{@"address": address} andChildren:@[] andData:nil]];
    MLXMLNode* ask = [[MLXMLNode alloc] initWithElement:@"ask" andNamespace:@"urn:xmpp:isacloud:fediverse:0" withAttributes:@{} andChildren:children andData:nil];
    [self isaCloudFediverseRequest:kiqSetType node:ask completion:^(XMPPIQ* _Nullable result, NSString* _Nullable errorCode) {
        completion(errorCode);
    }];
}

//isaCloud fediverse: the questions for us and our confirmed friends (contract, section 5.4). The order of the elements does not matter
-(void) isaCloudFediverseInboxWithCompletion:(void (^)(NSArray<NSString*>* _Nullable questions, NSArray<NSDictionary*>* _Nullable matches, NSString* _Nullable errorCode)) completion
{
    MLXMLNode* inbox = [[MLXMLNode alloc] initWithElement:@"inbox" andNamespace:@"urn:xmpp:isacloud:fediverse:0"];
    [self isaCloudFediverseRequest:kiqGetType node:inbox completion:^(XMPPIQ* _Nullable result, NSString* _Nullable errorCode) {
        if(errorCode != nil)
        {
            completion(nil, nil, errorCode);
            return;
        }
        MLXMLNode* node = [result findFirst:@"{urn:xmpp:isacloud:fediverse:0}inbox"];
        if(node == nil)
        {
            completion(nil, nil, @"generic");
            return;
        }
        NSMutableArray<NSString*>* questions = [NSMutableArray new];
        NSMutableArray<NSDictionary*>* matches = [NSMutableArray new];
        for(MLXMLNode* child in node.children)
        {
            if(![child.attributes[@"xmlns"] isEqualToString:@"urn:xmpp:isacloud:fediverse:0"] && child.attributes[@"xmlns"] != nil)
                continue;
            if([child.element isEqualToString:@"question"] && child.attributes[@"address"] != nil)
                [questions addObject:child.attributes[@"address"]];
            else if([child.element isEqualToString:@"match"] && child.attributes[@"jid"] != nil && child.attributes[@"address"] != nil)
            {
                NSMutableDictionary* match = [NSMutableDictionary dictionaryWithDictionary:@{@"jid": [child.attributes[@"jid"] lowercaseString], @"address": child.attributes[@"address"]}];
                //the partner server that confirmed this friend
                NSString* peer = child.attributes[@"peer"];
                if(peer.length > 0)
                    match[@"peer"] = peer;
                [matches addObject:match];
            }
        }
        completion(questions, matches, nil);
    }];
}

//isaCloud fediverse: confirms that we follow the people who asked (contract, section 5.5)
-(void) isaCloudFediverseConfirm:(NSArray<NSString*>*) addresses completion:(void (^)(NSString* _Nullable errorCode)) completion
{
    NSMutableArray<MLXMLNode*>* children = [NSMutableArray new];
    for(NSString* address in addresses)
        [children addObject:[[MLXMLNode alloc] initWithElement:@"to" withAttributes:@{@"address": address} andChildren:@[] andData:nil]];
    MLXMLNode* confirm = [[MLXMLNode alloc] initWithElement:@"confirm" andNamespace:@"urn:xmpp:isacloud:fediverse:0" withAttributes:@{} andChildren:children andData:nil];
    [self isaCloudFediverseRequest:kiqSetType node:confirm completion:^(XMPPIQ* _Nullable result, NSString* _Nullable errorCode) {
        completion(errorCode);
    }];
}

//isaCloud fediverse: turns "me encontrem" and the partner servers on or off (contract, section 6). The link is the one of the answer
-(void) isaCloudFediverseSetDiscoverable:(BOOL) discoverable peersAccepted:(NSNumber* _Nullable) peersAccepted completion:(void (^)(NSDictionary* _Nullable link, NSString* _Nullable errorCode)) completion
{
    NSMutableArray<MLXMLNode*>* children = [NSMutableArray new];
    if(peersAccepted != nil)
        [children addObject:[[MLXMLNode alloc] initWithElement:@"peers" withAttributes:@{@"accepted": peersAccepted.boolValue ? @"true" : @"false"} andChildren:@[] andData:nil]];
    MLXMLNode* settings = [[MLXMLNode alloc] initWithElement:@"settings" andNamespace:@"urn:xmpp:isacloud:fediverse:0" withAttributes:@{
        @"discoverable": discoverable ? @"true" : @"false",
    } andChildren:children andData:nil];
    [self isaCloudFediverseRequest:kiqSetType node:settings completion:^(XMPPIQ* _Nullable result, NSString* _Nullable errorCode) {
        if(errorCode != nil)
        {
            completion(nil, errorCode);
            return;
        }
        NSDictionary* link = isaCloudFediverseLinkFromNode([result findFirst:@"{urn:xmpp:isacloud:fediverse:0}fediverse"]);
        if(link.count == 0)
        {
            completion(nil, @"generic");
            return;
        }
        completion(link, nil);
    }];
}

//isaCloud fediverse: unlinks the account (contract, section 6): it leaves the directory and the questions and confirmations of it go away
-(void) isaCloudFediverseUnlinkWithCompletion:(void (^)(NSString* _Nullable errorCode)) completion
{
    MLXMLNode* unlink = [[MLXMLNode alloc] initWithElement:@"unlink" andNamespace:@"urn:xmpp:isacloud:fediverse:0"];
    [self isaCloudFediverseRequest:kiqSetType node:unlink completion:^(XMPPIQ* _Nullable result, NSString* _Nullable errorCode) {
        completion(errorCode);
    }];
}

#pragma mark isaCloud: scheduled messages (urn:isacloud:schedule:0, docs/analise-mensagem-agendada.md)

-(BOOL) supportsScheduledMessages
{
    return [self.connectionProperties.serverDiscoFeatures containsObject:@"urn:isacloud:schedule:0"];
}

//the message node of a scheduled text: the fields of a text sent now (OMEMO when encrypted, receipts, chat markers, store hint). It is built here,
//so the normal send path (sendMessage: above, with replies, polls and stickers) is not changed
//isaCloud: returns nil when OMEMO refuses the text (no device of the destination got a key), see sendMessage: above
-(XMPPMessage* _Nullable) scheduledMessageNodeForText:(NSString*) text toContact:(MLContact*) contact isEncrypted:(BOOL) encrypt messageId:(NSString*) messageId
{
    XMPPMessage* messageNode = [[XMPPMessage alloc] initToContact:contact];
    messageNode.id = messageId;
    [messageNode.attributes setObject:kMessageChatType forKey:@"type"];
#ifndef DISABLE_OMEMO
    if(encrypt)
    {
        //same order as sendMessage: the database first, then the signal lock (see the note there)
        __block BOOL omemoOk = YES;
        [[DataLayer sharedInstance] createTransaction:^{
            omemoOk = [self.omemo encryptMessage:messageNode withMessage:text toContact:contact.contactJid];
        }];
        if(!omemoOk)
            return nil;
        [self addEME:@"eu.siacs.conversations.axolotl" withName:@"OMEMO" toMessageNode:messageNode];
    }
    else
#endif
        [messageNode setBody:text];
    [messageNode addChildNode:[[MLXMLNode alloc] initWithElement:@"request" andNamespace:@"urn:xmpp:receipts"]];
    [messageNode addChildNode:[[MLXMLNode alloc] initWithElement:@"markable" andNamespace:@"urn:xmpp:chat-markers:0"]];
    [messageNode setStoreHint];
    return messageNode;
}

//the text shown for an error of a scheduling, cancel or list request (the server codes of docs/analise-mensagem-agendada.md, section 2.2)
-(NSString*) scheduledErrorTextFor:(XMPPIQ* _Nullable) error
{
    if(error == nil)
        return NSLocalizedString(@"The server did not answer. Try again.", @"error of a scheduled message: no answer from the server");
    if([error check:@"error/{urn:ietf:params:xml:ns:xmpp-stanzas}resource-constraint"])
        return NSLocalizedString(@"You already have the maximum number of scheduled messages.", @"error of a scheduled message: the account has too many pending messages");
    if([error check:@"error/{urn:ietf:params:xml:ns:xmpp-stanzas}not-acceptable"])
        return NSLocalizedString(@"This message can't be scheduled for that time. Choose a time within the next 72 hours.", @"error of a scheduled message: the time is too far away or in the past");
    if([error check:@"error/{urn:ietf:params:xml:ns:xmpp-stanzas}item-not-found"])
        return NSLocalizedString(@"This message was already sent or cancelled.", @"error of cancelling a scheduled message: the server does not have it anymore");
    return NSLocalizedString(@"The server could not schedule the message. Try again later.", @"error of a scheduled message: any other error");
}

-(void) scheduleMessage:(NSString*) text toContact:(MLContact*) contact isEncrypted:(BOOL) encrypt at:(NSDate*) date messageId:(NSString*) messageId withCompletion:(void (^)(NSString* _Nullable serverId, NSString* _Nullable errorText)) completion
{
    //only one to one chats with text (channels and groups are not part of this phase)
    if(contact == nil || contact.isMuc || text.length == 0 || messageId == nil || date == nil)
    {
        completion(nil, NSLocalizedString(@"The message could not be scheduled.", @"error of a scheduled message: the request is not valid"));
        return;
    }
    DDLogInfo(@"Scheduling message %@ to %@ for %@", messageId, contact.contactJid, [HelperTools generateDateTimeString:date]);
    XMPPMessage* textNode = [self scheduledMessageNodeForText:text toContact:contact isEncrypted:encrypt messageId:messageId];
    if(textNode == nil)
    {
        //isaCloud: no device of the destination got a key yet: nothing is sent to the server, the person tries again later
        completion(nil, NSLocalizedString(@"The message could not be encrypted yet. Try again in a moment.", @"isaCloud: scheduled OMEMO message refused because no device of the destination got a key"));
        return;
    }
    MLXMLNode* forwarded = [[MLXMLNode alloc] initWithElement:@"forwarded" andNamespace:@"urn:xmpp:forward:0" withAttributes:@{} andChildren:@[textNode] andData:nil];
    MLXMLNode* schedule = [[MLXMLNode alloc] initWithElement:@"schedule" andNamespace:@"urn:isacloud:schedule:0" withAttributes:@{
        @"at": [HelperTools generateDateTimeString:date],
    } andChildren:@[forwarded] andData:nil];
    XMPPIQ* iq = [[XMPPIQ alloc] initWithType:kiqSetType];
    [iq addChildNode:schedule];
    [self sendIq:iq withResponseHandler:^(XMPPIQ* result) {
        NSString* serverId = [result findFirst:@"{urn:isacloud:schedule:0}scheduled@id"];
        if(serverId == nil)
        {
            completion(nil, NSLocalizedString(@"The server could not schedule the message. Try again later.", @"error of a scheduled message: any other error"));
            return;
        }
        //the copy kept here is what the echo of the server is put into the history with (see MLMessageProcessor)
        [[DataLayer sharedInstance] addScheduledMessageForAccount:self.accountID buddy:contact.contactJid messageId:messageId serverId:serverId body:text encrypted:encrypt scheduledAt:date];
        completion(serverId, nil);
    } andErrorHandler:^(XMPPIQ* error) {
        completion(nil, [self scheduledErrorTextFor:error]);
    }];
}

-(void) listScheduledFor:(MLContact* _Nullable) contact withCompletion:(void (^)(NSArray<NSDictionary*>* _Nullable items, NSString* _Nullable errorText)) completion
{
    MLXMLNode* list = [[MLXMLNode alloc] initWithElement:@"list" andNamespace:@"urn:isacloud:schedule:0"];
    if(contact != nil)
        [list.attributes setObject:contact.contactJid forKey:@"with"];
    XMPPIQ* iq = [[XMPPIQ alloc] initWithType:kiqGetType];
    [iq addChildNode:list];
    [self sendIq:iq withResponseHandler:^(XMPPIQ* result) {
        NSMutableArray<NSDictionary*>* items = [NSMutableArray new];
        NSMutableArray<NSString*>* serverIds = [NSMutableArray new];
        for(MLXMLNode* item in [result find:@"{urn:isacloud:schedule:0}list/{urn:isacloud:schedule:0}item"])
        {
            NSString* serverId = item.attributes[@"id"];
            NSDate* at = [HelperTools parseDateTimeString:item.attributes[@"at"]];
            if(serverId == nil || at == nil)
                continue;
            NSMutableDictionary* entry = [NSMutableDictionary dictionaryWithDictionary:@{@"serverId": serverId, @"at": at}];
            if(item.attributes[@"to"] != nil)
                entry[@"to"] = item.attributes[@"to"];
            if(item.attributes[@"message-id"] != nil)
                entry[@"messageId"] = item.attributes[@"message-id"];
            [items addObject:entry];
            [serverIds addObject:serverId];
        }
        //the local copies the server does not have anymore stay until their echo is in the history; only the ones long past are given up (DataLayer)
        [[DataLayer sharedInstance] deleteScheduledMessagesForAccount:self.accountID buddy:contact.contactJid notOnServer:serverIds];
        completion(items, nil);
    } andErrorHandler:^(XMPPIQ* error) {
        completion(nil, [self scheduledErrorTextFor:error]);
    }];
}

-(void) cancelScheduledWithServerId:(NSString*) serverId withCompletion:(void (^)(NSString* _Nullable errorText)) completion
{
    if(serverId == nil)
    {
        completion(NSLocalizedString(@"This message was already sent or cancelled.", @"error of cancelling a scheduled message: the server does not have it anymore"));
        return;
    }
    XMPPIQ* iq = [[XMPPIQ alloc] initWithType:kiqSetType];
    [iq addChildNode:[[MLXMLNode alloc] initWithElement:@"cancel" andNamespace:@"urn:isacloud:schedule:0" withAttributes:@{
        @"id": serverId,
    } andChildren:@[] andData:nil]];
    [self sendIq:iq withResponseHandler:^(XMPPIQ* result __unused) {
        [[DataLayer sharedInstance] deleteScheduledMessageWithServerId:serverId forAccount:self.accountID];
        completion(nil);
    } andErrorHandler:^(XMPPIQ* error) {
        completion([self scheduledErrorTextFor:error]);
    }];
}

-(void) sendChatState:(BOOL) isTyping toContact:(nonnull MLContact*) contact
{
    if(self.accountState < kStateInitStarted)
        return;

    XMPPMessage* messageNode = [[XMPPMessage alloc] initToContact:contact];
    [messageNode setNoStoreHint];
    if(isTyping)
        [messageNode addChildNode:[[MLXMLNode alloc] initWithElement:@"composing" andNamespace:@"http://jabber.org/protocol/chatstates"]];
    else
        [messageNode addChildNode:[[MLXMLNode alloc] initWithElement:@"active" andNamespace:@"http://jabber.org/protocol/chatstates"]];
    [self send:messageNode];
}

-(void) sendReactions:(NSOrderedSet*) reactions forMessage:(MLMessage*) message
{
    DDLogInfo(@"Sending reactions for message %@: %@", message, reactions);
    XMPPMessage* messageNode = [[XMPPMessage alloc] initToContact:message.chatContact];
    
    NSMutableArray* reactionNodes = [NSMutableArray new];
    for(NSString* reaction in reactions)
        [reactionNodes addObject:[[MLXMLNode alloc] initWithElement:@"reaction" andData:reaction]];
    
    [messageNode addChildNode:[[MLXMLNode alloc] initWithElement:@"reactions" andNamespace:@"urn:xmpp:reactions:0" withAttributes:@{
        @"id": message.isMuc ? message.stanzaId : message.messageId,
    } andChildren:reactionNodes andData:nil]];
    
    //set message type
    if(message.isMuc)
        [messageNode.attributes setObject:kMessageGroupChatType forKey:@"type"];
    else
        [messageNode.attributes setObject:kMessageChatType forKey:@"type"];
    
    //for MAM
    [messageNode setStoreHint];
    
    [self dispatchAsyncOnReceiveQueue: ^{
        [self send:messageNode];
        
        //now add the sent reaction to our database, too
        NSDate* reactionDate = [NSDate date];
        NSString* jid = nil;
        NSString* occupantId = nil;
        NSString* actualFrom = nil;
        if(message.isMuc && [kMucTypeChannel isEqualToString:message.mucType])
        {
            occupantId = [[DataLayer sharedInstance] getOwnOccupantIdForMuc:message.chatContact.contactJid onAccountID:message.chatContact.accountID];
            actualFrom = [[DataLayer sharedInstance] ownNickNameforMuc:message.chatContact.contactJid forAccount:message.chatContact.accountID];
        }
        else
            jid = self.connectionProperties.identity.jid;
        //isaCloud C37: in a channel our reactions are keyed by our occupant-id; without it (not known yet) setReactions asserts and the app
        //crashed. The reaction was sent already: the room reflects it to us with our occupant-id and the reflection stores it, so only the
        //local copy is skipped here
        if(jid == nil && occupantId == nil)
        {
            DDLogWarn(@"isaCloud C37: own occupant-id of %@ unknown, not storing our reaction locally (the reflection of the room will)", message.chatContact.contactJid);
            return;
        }
        [[DataLayer sharedInstance] setReactions:reactions fromJid:jid orOccupantId:occupantId forHistoryId:message.messageDBId withDate:reactionDate andActualFrom:actualFrom];

        DDLogInfo(@"Sending out kMonalUpdatedMessageNotice notification for historyId %@", message.messageDBId);
        [[MLNotificationQueue currentQueue] postNotificationName:kMonalUpdatedMessageNotice object:self userInfo:@{
            @"message": message,
            @"showAlert": @NO,
            @"contact": message.chatContact,
            @"LMCReplaced": @NO,
            @"reactionsUpdate": @YES,
            @"reactions": [[DataLayer sharedInstance] getReactionsForHistoryId:message.messageDBId],
        }];
    }];
}

#pragma mark set connection attributes

-(void) persistState
{
    //this will coalesce all state zerializations+writes inside one transaction into only one single
    //serialization+write directly before committing the transaction
    //we simply wrap this into a write transaction (it will be a no-op if we are already inside a write transaction)
    //and add the trigger inside it. this will call the trigger at the end of that transaction, essentially wrapping
    //that transaction around the write transaction created by realPersistState (making that one definitely a no-op)
    [[DataLayer sharedInstance] createTransaction:^{
        NSMutableDictionary* threadData = [[NSThread currentThread] threadDictionary];
        threadData[kDebugPersistStateTriggers] = @([threadData[kDebugPersistStateTriggers] intValue] + 1);
        DDLogDebug(@"Would now call realPersistState for the %@. time this transaction...", threadData[kDebugPersistStateTriggers]);
        if(![threadData[kPersistStateTriggersAdded] boolValue])
        {
            callLocationMethod([DataLayer sharedInstance] addEndTransactionTrigger:^{
                DDLogInfo(@"Inside transaction end trigger: now calling realPersistState, saved %d calls in this transaction...", [threadData[kDebugPersistStateTriggers] intValue] - 1);
                [self isaCloudPersistStateThrottled];
                threadData[kPersistStateTriggersAdded] = @0;
                threadData[kDebugPersistStateTriggers] = @0;
            });
            threadData[kPersistStateTriggersAdded] = @1;
        }
    }];
}

//isaCloud: during the MAM catchup persistState runs after every stanza, and serializing the whole state
//(100-200 KB) each time dominated the catchup time. While catching up, save at most once per second and
//schedule one deferred save for the rest. Outside catchup, while frozen, and on the forced saves below
//(disconnect, close socket, catchup finished) the state is saved right away.
-(void) isaCloudPersistStateThrottled
{
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    BOOL saveNow = NO;
    NSTimeInterval delay = 0;
    //isaCloud: a resumed smacks session replays everything the server held while we were suspended, but inCatchup stays
    //empty (it only tracks mam catchups), so the old condition never throttled that replay: every queued presence did
    //two full state saves (~60 ms each, 111 KB). Throttle until the catchup is done and while a backlog is queued, too.
    NSUInteger queued = [self->_parseQueue operationCount];
    BOOL catchingUp = !self->_catchupDone || queued > 4;
    if(catchingUp != self->_isaCloudThrottleActive)
    {
        self->_isaCloudThrottleActive = catchingUp;
        [HelperTools isaCloudSpin:@"%@ save throttle %@ (catchupDone=%@, inCatchup=%lu, parseQueue=%lu)", self->_logtag, catchingUp ? @"ON" : @"OFF", bool2str(self->_catchupDone), (unsigned long)self.inCatchup.count, (unsigned long)queued];
    }
    if(!catchingUp || [HelperTools isaCloudSuspendedFast])
    {
        @synchronized(self->_isaCloudPersistLock) {
            self->_isaCloudPersistPending = NO;
            self->_isaCloudLastPersist = now;
        }
        saveNow = YES;
    }
    else
    {
        @synchronized(self->_isaCloudPersistLock) {
            if(now - self->_isaCloudLastPersist >= 1.0)
            {
                self->_isaCloudPersistPending = NO;
                self->_isaCloudLastPersist = now;
                saveNow = YES;
            }
            else
            {
                self->_isaCloudPersistPending = YES;
                if(!self->_isaCloudPersistTimerScheduled)
                {
                    self->_isaCloudPersistTimerScheduled = YES;
                    delay = 1.0 - (now - self->_isaCloudLastPersist);
                }
            }
        }
        if(delay > 0)
        {
            //the deferred save must not be lost: the timer saves if a save was requested meanwhile
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                [self isaCloudFlushPendingPersist];
            });
        }
    }
    @synchronized(self->_isaCloudPersistLock) {
        if(saveNow)
            self->_isaCloudSpinSaves++;
        else
            self->_isaCloudSpinSkipped++;
    }
    if(saveNow)
        [self realPersistState];
}

//isaCloud SPIN: remember when we sent our own iqs and messages with body, to log how long the answer took
-(void) isaCloudSpinRecordSend:(MLXMLNode*) stanza
{
    NSString* stanzaId = [stanza findFirst:@"/@id"];
    if(stanzaId == nil)
        return;
    NSString* label = nil;
    if([stanza isKindOfClass:[XMPPIQ class]] && ([stanza check:@"/<type=get>"] || [stanza check:@"/<type=set>"]))
    {
        MLXMLNode* child = [stanza.children firstObject];
        label = [NSString stringWithFormat:@"iq %@", child ? [NSString stringWithFormat:@"{%@}%@", child.attributes[@"xmlns"], child.element] : @"(empty)"];
    }
    else if([stanza isKindOfClass:[XMPPMessage class]] && [stanza check:@"body"])
        label = @"message";
    if(label == nil)
        return;
    @synchronized(self->_isaCloudPersistLock) {
        if(self->_isaCloudSentAt.count > 300)
            [self->_isaCloudSentAt removeAllObjects];
        self->_isaCloudSentAt[stanzaId] = @[@(CFAbsoluteTimeGetCurrent()), label, @([self->_parseQueue operationCount])];
    }
}

-(void) isaCloudSpinAnswerFor:(NSString* _Nullable) stanzaId kind:(NSString* _Nullable) kind
{
    if(stanzaId == nil)
        return;
    NSArray* sent = nil;
    @synchronized(self->_isaCloudPersistLock) {
        sent = self->_isaCloudSentAt[stanzaId];
        if(sent)
            [self->_isaCloudSentAt removeObjectForKey:stanzaId];
    }
    if(sent == nil)
        return;
    double ms = (CFAbsoluteTimeGetCurrent() - [sent[0] doubleValue]) * 1000.0;
    NSString* label = sent[1];
    BOOL interesting = ms >= 300.0 || [label hasPrefix:@"message"] || [label containsString:@"urn:xmpp:http:upload"];
    if(interesting)
        [HelperTools isaCloudSpin:@"%@ %@ answered (%@) after %.0f ms, parseQueue at send %@ / now %lu", self->_logtag, label, kind, ms, sent[2], (unsigned long)[self->_parseQueue operationCount]];
}

//isaCloud SPIN: one summary line every 2 s while stanzas arrive, plus start/end of each backlog
-(void) isaCloudSpinRecordStanza:(NSString*) element tookMs:(double) ms
{
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    NSUInteger queued = [self->_parseQueue operationCount];
    NSString* summary = nil;
    NSString* backlogEvent = nil;
    @synchronized(self->_isaCloudPersistLock) {
        if(self->_isaCloudSpinWindowStart == 0)
            self->_isaCloudSpinWindowStart = now;
        self->_isaCloudSpinStanzas++;
        if([element isEqualToString:@"presence"])
            self->_isaCloudSpinPresences++;
        self->_isaCloudSpinTotalMs += ms;
        if(ms > self->_isaCloudSpinMaxMs)
            self->_isaCloudSpinMaxMs = ms;
        
        if(queued > 4 && self->_isaCloudBacklogStart == 0)
        {
            self->_isaCloudBacklogStart = now;
            self->_isaCloudBacklogStanzas = 0;
            self->_isaCloudBacklogMax = queued;
            backlogEvent = [NSString stringWithFormat:@"backlog started, parseQueue=%lu", (unsigned long)queued];
        }
        if(self->_isaCloudBacklogStart != 0)
        {
            self->_isaCloudBacklogStanzas++;
            if(queued > self->_isaCloudBacklogMax)
                self->_isaCloudBacklogMax = queued;
            //the parse operation running this stanza still counts, so an empty queue reads as 1
            if(queued <= 1)
            {
                backlogEvent = [NSString stringWithFormat:@"backlog drained after %.1f s, %lu stanzas, max parseQueue=%lu", now - self->_isaCloudBacklogStart, (unsigned long)self->_isaCloudBacklogStanzas, (unsigned long)self->_isaCloudBacklogMax];
                self->_isaCloudBacklogStart = 0;
            }
        }
        
        if(now - self->_isaCloudSpinWindowStart >= 2.0 || (queued <= 1 && self->_isaCloudSpinStanzas >= 20))
        {
            summary = [NSString stringWithFormat:@"%.1f s: %lu stanzas (%lu presence), avg %.0f ms, max %.0f ms, saves %lu, skipped %lu, parseQueue=%lu, catchupDone=%@",
                now - self->_isaCloudSpinWindowStart,
                (unsigned long)self->_isaCloudSpinStanzas, (unsigned long)self->_isaCloudSpinPresences,
                self->_isaCloudSpinTotalMs / (double)self->_isaCloudSpinStanzas, self->_isaCloudSpinMaxMs,
                (unsigned long)self->_isaCloudSpinSaves, (unsigned long)self->_isaCloudSpinSkipped,
                (unsigned long)queued, bool2str(self->_catchupDone)];
            self->_isaCloudSpinWindowStart = now;
            self->_isaCloudSpinStanzas = 0;
            self->_isaCloudSpinPresences = 0;
            self->_isaCloudSpinTotalMs = 0;
            self->_isaCloudSpinMaxMs = 0;
            self->_isaCloudSpinSaves = 0;
            self->_isaCloudSpinSkipped = 0;
        }
    }
    if(backlogEvent)
        [HelperTools isaCloudSpin:@"%@ %@", self->_logtag, backlogEvent];
    if(summary)
        [HelperTools isaCloudSpin:@"%@ %@", self->_logtag, summary];
}

-(void) isaCloudFlushPendingPersist
{
    BOOL save = NO;
    //isaCloud: C33, this timer opens a write transaction of its own, up to 1 s after it was scheduled: if the app started
    //to shut down or freeze meanwhile, that transaction can still be open when iOS suspends the app (0xdead10cc).
    //Leave the save pending instead: the disconnect saves the whole state right away (isaCloudPersistStateNow),
    //and after the resume the next persistState saves it (or schedules this timer again).
    BOOL shuttingDown = [HelperTools isaCloudShuttingDown];
    BOOL frozen = [HelperTools isaCloudSuspendedFast] || [self parseQueueFrozen];
    if(shuttingDown || frozen)
    {
        @synchronized(self->_isaCloudPersistLock) {
            self->_isaCloudPersistTimerScheduled = NO;
        }
        DDLogInfo(@"isaCloud C33: deferred state save of account %@ skipped (shuttingDown=%@, frozen=%@), left pending", self.accountID, bool2str(shuttingDown), bool2str(frozen));
        return;
    }
    @synchronized(self->_isaCloudPersistLock) {
        self->_isaCloudPersistTimerScheduled = NO;
        if(self->_isaCloudPersistPending)
        {
            self->_isaCloudPersistPending = NO;
            self->_isaCloudLastPersist = CFAbsoluteTimeGetCurrent();
            save = YES;
        }
    }
    if(!save)
        return;
    //isaCloud: C35, the check above runs before the write transaction, and getting the write lock can take a while: during a
    //disconnect every account saves its state several times in a row (~50-110 ms each). The timer passed the check before the
    //shutdown began, got the lock only after those saves and was still writing when iOS suspended the app (0xdead10cc).
    //Check again inside the transaction, once we hold the lock. The nested transaction in realPersistState is a no-op.
    //Only here: isaCloudShuttingDown is set before disconnectAll, so the forced saves of the disconnect itself must not check it.
    [[DataLayer sharedInstance] createTransaction:^{
        BOOL shuttingDownNow = [HelperTools isaCloudShuttingDown];
        BOOL frozenNow = [HelperTools isaCloudSuspendedFast] || [self parseQueueFrozen];
        if(shuttingDownNow || frozenNow)
        {
            @synchronized(self->_isaCloudPersistLock) {
                self->_isaCloudPersistPending = YES;
            }
            DDLogInfo(@"isaCloud C35: deferred state save of account %@ skipped after getting the write lock (shuttingDown=%@, frozen=%@), left pending", self.accountID, bool2str(shuttingDownNow), bool2str(frozenNow));
            return;
        }
        [self realPersistState];
    }];
}

//saves right away, also cancels a deferred save (used when the connection goes down)
-(void) isaCloudPersistStateNow
{
    @synchronized(self->_isaCloudPersistLock) {
        self->_isaCloudPersistPending = NO;
        self->_isaCloudLastPersist = CFAbsoluteTimeGetCurrent();
    }
    [self realPersistState];
}

-(void) realPersistState
{
    //make sure to create a transaction before locking the state object to prevent the following deadlock:
    //thread 1 (for example: receiveQueue): holding write transaction and waiting for state lock object
    //thread 2 (for example: urllib session): holding state lock object and waiting for write transaction
    [[DataLayer sharedInstance] createTransaction:^{
        @synchronized(self->_stateLockObject) {
            CFAbsoluteTime isaCloudPersistStart = CFAbsoluteTimeGetCurrent();      //isaCloud: see the slow persist log below
            DDLogVerbose(@"%@ --> realPersistState before: used/available memory: %.3fMiB / %.3fMiB)...", self.accountID, [HelperTools report_memory], (CGFloat)os_proc_available_memory() / 1048576);
            //state dictionary
            NSMutableDictionary* values = [NSMutableDictionary new];

            //collect smacks state
            [values setValue:self.lastHandledInboundStanza forKey:@"lastHandledInboundStanza"];
            [values setValue:self.lastHandledOutboundStanza forKey:@"lastHandledOutboundStanza"];
            [values setValue:self.lastOutboundStanza forKey:@"lastOutboundStanza"];
            [values setValue:[self.unAckedStanzas copy] forKey:@"unAckedStanzas"];
            [values setValue:self.streamID forKey:@"streamID"];
            [values setObject:[NSNumber numberWithBool:self.isDoingFullReconnect] forKey:@"isDoingFullReconnect"];

            NSMutableDictionary* persistentIqHandlers = [NSMutableDictionary new];
            NSMutableDictionary* persistentIqHandlerDescriptions = [NSMutableDictionary new];
            @synchronized(self->_iqHandlers) {
                for(NSString* iqid in self->_iqHandlers)
                    if(self->_iqHandlers[iqid][@"handler"] != nil)
                    {
                        persistentIqHandlers[iqid] = self->_iqHandlers[iqid];
                        persistentIqHandlerDescriptions[iqid] = [NSString stringWithFormat:@"%@: %@", self->_iqHandlers[iqid][@"timeout"], self->_iqHandlers[iqid][@"handler"]];
                    }
            }
            [values setObject:persistentIqHandlers forKey:@"iqHandlers"];
            
            @synchronized(self->_reconnectionHandlers) {
                [values setObject:[self->_reconnectionHandlers copy] forKey:@"reconnectionHandlers"];
            }

            //store statistics
            [values setValue:self.connectionProperties.smacksSessionEstablished forKey:@"smacksSessionEstablished"];
            [values setValue:self.connectionProperties.lastLogin forKey:@"lastLogin"];
            
            [values setValue:[self.connectionProperties.serverFeatures copy] forKey:@"serverFeatures"];
            [values setValue:[self.connectionProperties.serverDiscoFeatures copy] forKey:@"serverDiscoFeatures"];
            [values setValue:self.connectionProperties.isaCloudDiscoGeneration forKey:@"isaCloudDiscoGeneration"];       //isaCloud: see isaCloudDropResumeIfDiscoIncomplete
            [values setValue:[self.connectionProperties.isaCloudCircleInfo copy] forKey:@"isaCloudCircleInfo"];       //isaCloud: circles (see the circles section)
            [values setValue:[self.connectionProperties.accountDiscoFeatures copy] forKey:@"accountDiscoFeatures"];
            
            if(self.connectionProperties.serverContactAddresses)
                [values setValue:[self.connectionProperties.serverContactAddresses copy] forKey:@"serverContactAddresses"];

            if(self.connectionProperties.uploadServer)
                [values setObject:self.connectionProperties.uploadServer forKey:@"uploadServer"];
            
            if(self.connectionProperties.conferenceServers)
                [values setObject:self.connectionProperties.conferenceServers forKey:@"conferenceServers"];
            
            [values setObject:[self.pubsub getInternalData] forKey:@"pubsubData"];
            [values setObject:[self.mucProcessor getInternalState] forKey:@"mucState"];
            [values setObject:[self->_runningCapsQueries copy] forKey:@"runningCapsQueries"];
            [values setObject:[self->_runningMamQueries copy] forKey:@"runningMamQueries"];
            [values setObject:[NSNumber numberWithBool:self->_loggedInOnce] forKey:@"loggedInOnce"];
            [values setObject:[NSNumber numberWithBool:self.connectionProperties.usingCarbons2] forKey:@"usingCarbons2"];
            [values setObject:[NSNumber numberWithBool:self.connectionProperties.pushEnabled] forKey:@"pushEnabled"];
            [values setObject:[NSNumber numberWithBool:self.connectionProperties.supportsPubSub] forKey:@"supportsPubSub"];
            [values setObject:[NSNumber numberWithBool:self.connectionProperties.supportsPubSubMax] forKey:@"supportsPubSubMax"];
            [values setObject:[NSNumber numberWithBool:self.connectionProperties.supportsModernPubSub] forKey:@"supportsModernPubSub"];
            [values setObject:[NSNumber numberWithBool:self.connectionProperties.supportsHTTPUpload] forKey:@"supportsHTTPUpload"];
            //isaCloud: the server's upload limit is kept with the state too: a resumed session does not repeat disco#info, so it would stay 0 (no limit check, see C18 notes in docs/analises-crashes.md)
            [values setObject:[NSNumber numberWithLongLong:self.connectionProperties.uploadSize] forKey:@"uploadSize"];
            [values setObject:[NSNumber numberWithBool:self.connectionProperties.accountDiscoDone] forKey:@"accountDiscoDone"];
            [values setObject:[NSNumber numberWithBool:self.connectionProperties.supportsSSDP] forKey:@"supportsSSDP"];
            [values setObject:[NSNumber numberWithBool:self.connectionProperties.supportsTDP] forKey:@"supportsTDP"];
            [values setObject:[self.inCatchup copy] forKey:@"inCatchup"];
            [values setObject:[self->_mdsData copy] forKey:@"mdsData"];
            
            if(self.cachedStreamFeaturesBeforeAuth != nil)
                [values setObject:self.cachedStreamFeaturesBeforeAuth forKey:@"cachedStreamFeaturesBeforeAuth"];
            if(self.cachedStreamFeaturesAfterAuth != nil)
                [values setObject:self.cachedStreamFeaturesAfterAuth forKey:@"cachedStreamFeaturesAfterAuth"];
            
            if(self.connectionProperties.discoveredServices)
                [values setObject:[self.connectionProperties.discoveredServices copy] forKey:@"discoveredServices"];
            
            if(self.connectionProperties.discoveredStunTurnServers)
                [values setObject:[self.connectionProperties.discoveredStunTurnServers copy] forKey:@"discoveredStunTurnServers"];
            
            if(self.connectionProperties.discoveredAdhocCommands)
                [values setObject:[self.connectionProperties.discoveredAdhocCommands copy] forKey:@"discoveredAdhocCommands"];
            
            if(self.connectionProperties.serverVersion)
                [values setObject:self.connectionProperties.serverVersion forKey:@"serverVersion"];

            [values setObject:self.lastInteractionDate forKey:@"lastInteractionDate"];
            [values setValue:[NSDate date] forKey:@"stateSavedAt"];
            [values setValue:@(STATE_VERSION) forKey:@"VERSION"];

            if(self.omemo != nil && self.omemo.state != nil)
                [values setObject:self.omemo.state forKey:@"omemoState"];
            
            [values setObject:[NSNumber numberWithBool:self.hasSeenOmemoDeviceListAfterOwnDeviceid] forKey:@"hasSeenOmemoDeviceListAfterOwnDeviceid"];
            
            //save state dictionary
            DDLogVerbose(@"%@ --> realPersistState is now serializing the state...", self.accountID);
            [[DataLayer sharedInstance] persistState:values forAccount:self.accountID];
            //isaCloud: what makes the slow saves slow (counts only, cheap); the serialization time and size are logged by DataLayer
            double isaCloudPersistMs = (CFAbsoluteTimeGetCurrent() - isaCloudPersistStart) * 1000.0;
            if(isaCloudPersistMs > 50.0)
                DDLogWarn(@"isaCloud: slow realPersistState for account %@: %.0f ms, unAckedStanzas=%lu, iqHandlers=%lu, reconnectionHandlers=%lu, mucState=%lu, pubsubData=%lu, runningMamQueries=%lu, runningCapsQueries=%lu, mdsData=%lu, inCatchup=%lu", self.accountID, isaCloudPersistMs, (unsigned long)[values[@"unAckedStanzas"] count], (unsigned long)[values[@"iqHandlers"] count], (unsigned long)[values[@"reconnectionHandlers"] count], (unsigned long)[values[@"mucState"] count], (unsigned long)[values[@"pubsubData"] count], (unsigned long)[values[@"runningMamQueries"] count], (unsigned long)[values[@"runningCapsQueries"] count], (unsigned long)[values[@"mdsData"] count], (unsigned long)[values[@"inCatchup"] count]);

            //debug output
            DDLogVerbose(@"%@ --> persistState(saved at %@):\n\tisDoingFullReconnect=%@,\n\tlastHandledInboundStanza=%@,\n\tlastHandledOutboundStanza=%@,\n\tlastOutboundStanza=%@,\n\t#unAckedStanzas=%lu%s,\n\tstreamID=%@\n\tlastInteractionDate=%@\n\tpersistentIqHandlers=%@\n\tsupportsHttpUpload=%d\n\tpushEnabled=%d\n\tsupportsPubSub=%d\n\tsupportsModernPubSub=%d\n\tsupportsPubSubMax=%d\n\taccountDiscoDone=%d\n\tself.inCatchup=%@\n\tomemo.state=%@\n\thasSeenOmemoDeviceListAfterOwnDeviceid=%@\n\tself.cachedStreamFeaturesBeforeAuth=%@\n\tself.cachedStreamFeaturesAfterAuth=%@\n",
                self.accountID,
                values[@"stateSavedAt"],
                bool2str(self.isDoingFullReconnect),
                self.lastHandledInboundStanza,
                self.lastHandledOutboundStanza,
                self.lastOutboundStanza,
                self.unAckedStanzas ? [self.unAckedStanzas count] : 0, self.unAckedStanzas ? "" : " (NIL)",
                self.streamID,
                self.lastInteractionDate,
                persistentIqHandlerDescriptions,
                self.connectionProperties.supportsHTTPUpload,
                self.connectionProperties.pushEnabled,
                self.connectionProperties.supportsPubSub,
                self.connectionProperties.supportsModernPubSub,
                self.connectionProperties.supportsPubSubMax,
                self.connectionProperties.accountDiscoDone,
                self.inCatchup,
                self.omemo.state,
                bool2str(self.hasSeenOmemoDeviceListAfterOwnDeviceid),
                bool2str(self.cachedStreamFeaturesBeforeAuth!=nil),
                bool2str(self.cachedStreamFeaturesAfterAuth!=nil)
            );
            DDLogVerbose(@"%@ --> realPersistState after: used/available memory: %.3fMiB / %.3fMiB)...", self.accountID, [HelperTools report_memory], (CGFloat)os_proc_available_memory() / 1048576);
        }
    }];
}

-(void) readState
{
    DDLogVerbose(@"%@ --> readState before: used/available memory: %.3fMiB / %.3fMiB)...", self.accountID, [HelperTools report_memory], (CGFloat)os_proc_available_memory() / 1048576);
    [self realReadState];
    DDLogVerbose(@"%@ --> readState after: used/available memory: %.3fMiB / %.3fMiB)...", self.accountID, [HelperTools report_memory], (CGFloat)os_proc_available_memory() / 1048576);
}

-(void) realReadState
{
    @synchronized(_stateLockObject) {
        DDLogVerbose(@"%@ --> realReadState before: used/available memory: %.3fMiB / %.3fMiB)...", self.accountID, [HelperTools report_memory], (CGFloat)os_proc_available_memory() / 1048576);
        NSMutableDictionary* dic = [[DataLayer sharedInstance] readStateForAccount:self.accountID];
        if(dic)
        {
            //check state version
            int oldVersion = [dic[@"VERSION"] intValue];
            if(oldVersion != STATE_VERSION)
            {
                DDLogWarn(@"Account state upgraded from %@ to %d, invalidating state...", dic[@"VERSION"], STATE_VERSION);
                dic = [[self class] invalidateState:dic];
                
                //don't show deviceid alerts on state update (if we need to regenerate our own deviceid, MLOMEMO will reset this to NO anyways)
                if(oldVersion <= 16)
                    self.hasSeenOmemoDeviceListAfterOwnDeviceid = YES;
            }
            
            //collect smacks state
            self.lastHandledInboundStanza = [dic objectForKey:@"lastHandledInboundStanza"];
            self.lastHandledOutboundStanza = [dic objectForKey:@"lastHandledOutboundStanza"];
            self.lastOutboundStanza = [dic objectForKey:@"lastOutboundStanza"];
            NSArray* stanzas = [dic objectForKey:@"unAckedStanzas"];
            [self replaceUnackedStanzasWith:[stanzas mutableCopy]];
            self.streamID = [dic objectForKey:@"streamID"];
            if([dic objectForKey:@"isDoingFullReconnect"])
            {
                NSNumber* isDoingFullReconnect = [dic objectForKey:@"isDoingFullReconnect"];
                self.isDoingFullReconnect = isDoingFullReconnect.boolValue;
            }
            
            @synchronized(_stateLockObject) {
                //invalidate corrupt smacks states (this could potentially loose messages, but hey, the state is corrupt anyways)
                if(self.lastHandledInboundStanza == nil || self.lastHandledOutboundStanza == nil || self.lastOutboundStanza == nil || !self.unAckedStanzas)
                {
#ifndef IS_ALPHA
                    [self initSM3];
#else
                    @throw [NSException exceptionWithName:@"RuntimeError" reason:@"corrupt smacks state" userInfo:dic];
#endif
                }
            }
            
            NSDictionary* persistentIqHandlers = [dic objectForKey:@"iqHandlers"];
            NSMutableDictionary* persistentIqHandlerDescriptions = [NSMutableDictionary new];
            @synchronized(_iqHandlers) {
                //remove all current persistent handlers...
                NSMutableDictionary* handlersCopy = [_iqHandlers copy];
                for(NSString* iqid in handlersCopy)
                    if(handlersCopy[iqid][@"handler"] != nil)
                        [_iqHandlers removeObjectForKey:iqid];
                //...and replace them with persistent handlers loaded from state
                for(NSString* iqid in persistentIqHandlers)
                {
                    _iqHandlers[iqid] = [persistentIqHandlers[iqid] mutableCopy];
                    persistentIqHandlerDescriptions[iqid] = [NSString stringWithFormat:@"%@: %@", persistentIqHandlers[iqid][@"timeout"], persistentIqHandlers[iqid][@"handler"]];
                }
                
                //this might take a long time since it throws away all handlers and their associated data, which might be deeply nested MLXMLNodes
                //--> move deallocation into a background thread
                [MLDelayedDealloc delayFor:handlersCopy];
            }
            
            @synchronized(self->_reconnectionHandlers) {
                [_reconnectionHandlers removeAllObjects];
                [_reconnectionHandlers addObjectsFromArray:[dic objectForKey:@"reconnectionHandlers"]];
            }
            
            //read statistics
            self.connectionProperties.smacksSessionEstablished = [dic objectForKey:@"smacksSessionEstablished"];
            self.connectionProperties.lastLogin = [dic objectForKey:@"lastLogin"];
            
            self.connectionProperties.serverFeatures = [dic objectForKey:@"serverFeatures"];
            self.connectionProperties.serverDiscoFeatures = [dic objectForKey:@"serverDiscoFeatures"];
            self.connectionProperties.isaCloudDiscoGeneration = [dic objectForKey:@"isaCloudDiscoGeneration"];       //isaCloud: nil for a state saved by an older build
            self.connectionProperties.isaCloudCircleInfo = [dic objectForKey:@"isaCloudCircleInfo"] ?: [NSDictionary new];       //isaCloud: circles (see the circles section)
            self.connectionProperties.accountDiscoFeatures = [dic objectForKey:@"accountDiscoFeatures"];
            
            self.connectionProperties.serverContactAddresses = [dic objectForKey:@"serverContactAddresses"];

            self.connectionProperties.discoveredServices = [[dic objectForKey:@"discoveredServices"] mutableCopy];
            self.connectionProperties.discoveredStunTurnServers = [[dic objectForKey:@"discoveredStunTurnServers"] mutableCopy];
            self.connectionProperties.discoveredAdhocCommands = [[dic objectForKey:@"discoveredAdhocCommands"] mutableCopy];
            self.connectionProperties.serverVersion = [dic objectForKey:@"serverVersion"];
            
            self.connectionProperties.uploadServer = [dic objectForKey:@"uploadServer"];
            self.connectionProperties.conferenceServers = [[dic objectForKey:@"conferenceServers"] mutableCopy];
            
            if([dic objectForKey:@"supportsSSDP"])
            {
                NSNumber* supportsSSDP = [dic objectForKey:@"supportsSSDP"];
                self.connectionProperties.supportsSSDP = supportsSSDP.boolValue;
            }
            
            if([dic objectForKey:@"supportsTDP"])
            {
                NSNumber* supportsTDP = [dic objectForKey:@"supportsTDP"];
                self.connectionProperties.supportsTDP = supportsTDP.boolValue;
            }
            
            if([dic objectForKey:@"loggedInOnce"])
            {
                NSNumber* loggedInOnce = [dic objectForKey:@"loggedInOnce"];
                _loggedInOnce = loggedInOnce.boolValue;
            }
            
            if([dic objectForKey:@"usingCarbons2"])
            {
                NSNumber* carbonsNumber = [dic objectForKey:@"usingCarbons2"];
                self.connectionProperties.usingCarbons2 = carbonsNumber.boolValue;
            }
            
            if([dic objectForKey:@"pushEnabled"])
            {
                NSNumber* pushEnabled = [dic objectForKey:@"pushEnabled"];
                self.connectionProperties.pushEnabled = pushEnabled.boolValue;
            }
            
            if([dic objectForKey:@"supportsPubSub"])
            {
                NSNumber* supportsPubSub = [dic objectForKey:@"supportsPubSub"];
                self.connectionProperties.supportsPubSub = supportsPubSub.boolValue;
            }
            
            if([dic objectForKey:@"supportsPubSubMax"])
            {
                NSNumber* supportsPubSubMax = [dic objectForKey:@"supportsPubSubMax"];
                self.connectionProperties.supportsPubSubMax = supportsPubSubMax.boolValue;
            }
            
            if([dic objectForKey:@"supportsModernPubSub"])
            {
                NSNumber* supportsModernPubSub = [dic objectForKey:@"supportsModernPubSub"];
                self.connectionProperties.supportsModernPubSub = supportsModernPubSub.boolValue;
            }
            
            if([dic objectForKey:@"supportsHTTPUpload"])
            {
                NSNumber* supportsHTTPUpload = [dic objectForKey:@"supportsHTTPUpload"];
                self.connectionProperties.supportsHTTPUpload = supportsHTTPUpload.boolValue;
            }

            //isaCloud: restored with the state (see the save above)
            if([dic objectForKey:@"uploadSize"])
            {
                NSNumber* uploadSize = [dic objectForKey:@"uploadSize"];
                self.connectionProperties.uploadSize = uploadSize.longLongValue;
            }
            
            if([dic objectForKey:@"lastInteractionDate"])
                self.lastInteractionDate = [dic objectForKey:@"lastInteractionDate"];
            
            if([dic objectForKey:@"accountDiscoDone"])
            {
                NSNumber* accountDiscoDone = [dic objectForKey:@"accountDiscoDone"];
                self.connectionProperties.accountDiscoDone = accountDiscoDone.boolValue;
            }
            
            if([dic objectForKey:@"pubsubData"])
                [self.pubsub setInternalData:[dic objectForKey:@"pubsubData"]];
            
            if([dic objectForKey:@"mucState"])
                [self.mucProcessor setInternalState:[dic objectForKey:@"mucState"]];
            
            if([dic objectForKey:@"runningCapsQueries"])
                _runningCapsQueries = [[dic objectForKey:@"runningCapsQueries"] mutableCopy];
            
            if([dic objectForKey:@"runningMamQueries"])
                _runningMamQueries = [[dic objectForKey:@"runningMamQueries"] mutableCopy];
            
            if([dic objectForKey:@"inCatchup"])
                self.inCatchup = [[dic objectForKey:@"inCatchup"] mutableCopy];
            
            if([dic objectForKey:@"mdsData"])
                _mdsData = [[dic objectForKey:@"mdsData"] mutableCopy];
            
            if([dic objectForKey:@"cachedStreamFeaturesBeforeAuth"])
                self.cachedStreamFeaturesBeforeAuth = [dic objectForKey:@"cachedStreamFeaturesBeforeAuth"];
            if([dic objectForKey:@"cachedStreamFeaturesAfterAuth"])
                self.cachedStreamFeaturesAfterAuth = [dic objectForKey:@"cachedStreamFeaturesAfterAuth"];
            
            if([dic objectForKey:@"omemoState"] && self.omemo)
                self.omemo.state = [dic objectForKey:@"omemoState"];
            
            if([dic objectForKey:@"hasSeenOmemoDeviceListAfterOwnDeviceid"])
            {
                NSNumber* hasSeenOmemoDeviceListAfterOwnDeviceid = [dic objectForKey:@"hasSeenOmemoDeviceListAfterOwnDeviceid"];
                self.hasSeenOmemoDeviceListAfterOwnDeviceid = hasSeenOmemoDeviceListAfterOwnDeviceid.boolValue;
            }
            
            //debug output
            DDLogVerbose(@"%@ --> readState(saved at %@):\n\tisDoingFullReconnect=%@,\n\tlastHandledInboundStanza=%@,\n\tlastHandledOutboundStanza=%@,\n\tlastOutboundStanza=%@,\n\t#unAckedStanzas=%lu%s,\n\tstreamID=%@,\n\tlastInteractionDate=%@\n\tpersistentIqHandlers=%@\n\tsupportsHttpUpload=%d\n\tpushEnabled=%d\n\tsupportsPubSub=%d\n\tsupportsModernPubSub=%d\n\tsupportsPubSubMax=%d\n\taccountDiscoDone=%d\n\tself.inCatchup=%@\n\tomemo.state=%@\n\thasSeenOmemoDeviceListAfterOwnDeviceid=%@\n\tself.cachedStreamFeaturesBeforeAuth=%@\n\tself.cachedStreamFeaturesAfterAuth=%@\n",
                self.accountID,
                dic[@"stateSavedAt"],
                bool2str(self.isDoingFullReconnect),
                self.lastHandledInboundStanza,
                self.lastHandledOutboundStanza,
                self.lastOutboundStanza,
                self.unAckedStanzas ? [self.unAckedStanzas count] : 0, self.unAckedStanzas ? "" : " (NIL)",
                self.streamID,
                self.lastInteractionDate,
                persistentIqHandlerDescriptions,
                self.connectionProperties.supportsHTTPUpload,
                self.connectionProperties.pushEnabled,
                self.connectionProperties.supportsPubSub,
                self.connectionProperties.supportsModernPubSub,
                self.connectionProperties.supportsPubSubMax,
                self.connectionProperties.accountDiscoDone,
                self.inCatchup,
                self.omemo.state,
                bool2str(self.hasSeenOmemoDeviceListAfterOwnDeviceid),
                bool2str(self.cachedStreamFeaturesBeforeAuth!=nil),
                bool2str(self.cachedStreamFeaturesAfterAuth!=nil)
            );
            if(self.unAckedStanzas)
                for(NSDictionary* dic in self.unAckedStanzas)
                    DDLogDebug(@"readState unAckedStanza %@: %@", [dic objectForKey:kQueueID], [dic objectForKey:kStanza]);
        }
        
        //always reset handler and smacksRequestInFlight when loading smacks state
        _smacksAckHandler = [NSMutableArray new];
        self.smacksRequestInFlight = NO;
        
        DDLogVerbose(@"%@ --> realReadState after: used/available memory: %.3fMiB / %.3fMiB)...", self.accountID, [HelperTools report_memory], (CGFloat)os_proc_available_memory() / 1048576);
    }
}

+(NSMutableDictionary*) invalidateState:(NSDictionary*) dic
{
    NSArray* toKeep = @[@"lastHandledInboundStanza", @"lastHandledOutboundStanza", @"lastOutboundStanza", @"unAckedStanzas", @"loggedInOnce", @"lastInteractionDate", @"inCatchup", @"hasSeenOmemoDeviceListAfterOwnDeviceid"];
    
    NSMutableDictionary* newState = [NSMutableDictionary new];
    if(dic)
    {
        for(NSString* entry in toKeep)
            if(dic[entry] != nil)
                newState[entry] = dic[entry];
    }
    
    //set smacks state to sane defaults if not present in our old state at all (this are the values used by initSM3, too)
    if(newState[@"lastHandledInboundStanza"] == nil)
        newState[@"lastHandledInboundStanza"] = [NSNumber numberWithInteger:0];
    if(newState[@"lastHandledOutboundStanza"] == nil)
        newState[@"lastHandledOutboundStanza"] = [NSNumber numberWithInteger:0];
    if(newState[@"lastOutboundStanza"] == nil)
        newState[@"lastOutboundStanza"] = [NSNumber numberWithInteger:0];
    if(newState[@"unAckedStanzas"] == nil)
        newState[@"unAckedStanzas"] = [NSMutableArray new];
    
    newState[@"stateSavedAt"] = [NSDate date];
    newState[@"VERSION"] = @(STATE_VERSION);
    
    return newState;
}

-(void) incrementLastHandledStanzaWithDelayedReplay:(BOOL) delayedReplay
{
    //don't ack messages twice
    if(delayedReplay)
        return;
    @synchronized(_stateLockObject) {
        if(self.connectionProperties.supportsSM3)
        {
            //this will count any stanza between our bind result and smacks enable result but gets reset to sane values
            //once the smacks enable result surfaces (e.g. the wrong counting will be ignored later)
            if(self.accountState >= kStateInitStarted)
                self.lastHandledInboundStanza = [NSNumber numberWithInteger:[self.lastHandledInboundStanza integerValue] + 1];
        }
        [self persistState];        //make sure we persist our state, even if smacks is not supported
    }
}

-(void) initSM3
{
    //initialize smacks state
    @synchronized(_stateLockObject) {
        self.lastHandledInboundStanza = [NSNumber numberWithInteger:0];
        self.lastHandledOutboundStanza = [NSNumber numberWithInteger:0];
        self.lastOutboundStanza = [NSNumber numberWithInteger:0];
        [self replaceUnackedStanzasWith:[NSMutableArray new]];
        self.streamID = nil;
        _smacksAckHandler = [NSMutableArray new];
        DDLogDebug(@"initSM3 done");
    }
}

-(NSMutableArray*) replaceUnackedStanzasWith:(NSMutableArray*) newUnackedStanzas
{
    @synchronized(_stateLockObject) {
        //this might take a long time since it throws away all self.unAckedStanzas and thus calls dealloc on each of them in each nesting level
        //--> move deallocation into a background thread
        [MLDelayedDealloc delayFor:self.unAckedStanzas];
        self.unAckedStanzas = newUnackedStanzas;
    }
    return newUnackedStanzas;
}

-(void) bindResource:(NSString*) resource
{
    if(resource == nil)
        return [self bindResource:[HelperTools encodeRandomResource]];
    //check if our resource is a modern one and change it to a modern one if not
    //this should fix rare bugs when monal was first installed a long time ago when the resource didn't yet had a random part
    NSArray* parts = [resource componentsSeparatedByString:@"."];
    if([parts count] < 2 || [[HelperTools dataWithHexString:parts[1]] length] < 1)
        return [self bindResource:[HelperTools encodeRandomResource]];
    
    [self cleanupBeforeBind];
    
    //send bind iq
    XMPPIQ* iqNode = [[XMPPIQ alloc] initWithType:kiqSetType];
    [iqNode setBindWithResource:resource];
    [self sendIq:iqNode withHandler:$newHandler(MLIQProcessor, handleBind)];
}

-(void) cleanupBeforeBind
{
    self.isDoingFullReconnect = YES;
    _accountState = kStateBinding;
    [self accountStatusChanged];
    
    //delete old resources because we get new presences once we're done initializing the session
    [[DataLayer sharedInstance] resetContactsForAccount:self.accountID];
    
    [self invalidateIQHandlersWithReason:@"bind"];
    
    //invalidate pubsub queue (a pubsub operation will be either invalidated by an iq handler above OR by the invalidation here, but never twice!)
    [self.pubsub invalidateQueue];
    
    //clean up all idle timers
    [[DataLayer sharedInstance] cleanupIdleTimerOnAccountID:self.accountID];
    
    //force new disco queries because we landed here because of a failed smacks resume
    //(or the account got forcibly disconnected/reconnected or this is the very first login of this account)
    //--> all of this reasons imply that we had to start a new xmpp stream and our old cached disco data
    //    and other state values are stale now
    //(smacks state will be reset/cleared later on if appropriate, no need to handle smacks here)
    self.connectionProperties.serverDiscoFeatures = [NSSet new];
    self.connectionProperties.isaCloudCircleInfo = [NSDictionary new];
    self.connectionProperties.isaCloudDiscoGeneration = nil;
    self.connectionProperties.accountDiscoFeatures = [NSSet new];
    self.connectionProperties.serverContactAddresses = [NSDictionary new];
    self.connectionProperties.discoveredServices = [NSMutableArray new];
    self.connectionProperties.discoveredStunTurnServers = [NSMutableArray new];
    self.connectionProperties.discoveredAdhocCommands = [NSMutableDictionary new];
    self.connectionProperties.serverVersion = nil;
    self.connectionProperties.conferenceServers = [NSMutableDictionary new];
    self.connectionProperties.supportsHTTPUpload = NO;
    self.connectionProperties.uploadServer = nil;
    //self.connectionProperties.supportsSM3 = NO;                   //already set by stream feature parsing
    self.connectionProperties.pushEnabled = NO;
    self.connectionProperties.usingCarbons2 = NO;
    //self.connectionProperties.serverIdentity = @"";               //already set by stream feature parsing
    self.connectionProperties.supportsPubSub = NO;
    self.connectionProperties.supportsPubSubMax = NO;
    self.connectionProperties.supportsModernPubSub = NO;
    self.connectionProperties.accountDiscoDone = NO;
    
    //clear list of running mam queries
    _runningMamQueries = [NSMutableDictionary new];
    
    //clear list of running caps queries
    _runningCapsQueries = [NSMutableSet new];
    
    //clear old catchup state (technically all stanzas still in delayedMessageStanzas could have also been
    //in the parseQueue in the last run and deleted there)
    //--> no harm in deleting them when starting a new session (but DON'T DELETE them when resuming the old smacks session)
    self.inCatchup = [NSMutableDictionary new];
    [[DataLayer sharedInstance] deleteDelayedMessageStanzasForAccount:self.accountID];
}

-(void) queryDisco
{
    XMPPIQ* discoInfo = [[XMPPIQ alloc] initWithType:kiqGetType to:self.connectionProperties.identity.domain];
    [discoInfo setDiscoInfoNode];
    [self sendIq:discoInfo withHandler:$newHandler(MLIQProcessor, handleServerDiscoInfo)];
    
    XMPPIQ* discoItems = [[XMPPIQ alloc] initWithType:kiqGetType to:self.connectionProperties.identity.domain];
    [discoItems setDiscoItemNode];
    [self sendIq:discoItems withHandler:$newHandler(MLIQProcessor, handleServerDiscoItems)];
    
    XMPPIQ* accountInfo = [[XMPPIQ alloc] initWithType:kiqGetType to:self.connectionProperties.identity.jid];
    [accountInfo setDiscoInfoNode];
    [self sendIq:accountInfo withHandler:$newHandler(MLIQProcessor, handleAccountDiscoInfo)];
    
    XMPPIQ* adhocCommands = [[XMPPIQ alloc] initWithType:kiqGetType to:self.connectionProperties.identity.domain];
    [adhocCommands setAdhocDiscoNode];
    [self sendIq:adhocCommands withHandler:$newHandler(MLIQProcessor, handleAdhocDisco)];
}

-(void) queryServerVersion
{
    XMPPIQ* serverVersion = [[XMPPIQ alloc] initWithType:kiqGetType to:self.connectionProperties.identity.domain];
    [serverVersion getEntitySoftwareVersionInfo];
    [self sendIq:serverVersion withHandler:$newHandler(MLIQProcessor, handleVersionResponse)];
}

-(void) queryExternalServicesOn:(NSString*) jid
{
    XMPPIQ* externalDisco = [[XMPPIQ alloc] initWithType:kiqGetType];
    [externalDisco setiqTo:jid];
    [externalDisco addChildNode:[[MLXMLNode alloc] initWithElement:@"services" andNamespace:@"urn:xmpp:extdisco:2"]];
    [self sendIq:externalDisco withHandler:$newHandler(MLIQProcessor, handleExternalDisco)];
}

-(void) queryExternalServiceCredentialsFor:(NSDictionary*) service completion:(monal_id_block_t) completion
{
    XMPPIQ* credentialsQuery = [[XMPPIQ alloc] initWithType:kiqGetType];
    [credentialsQuery setiqTo:service[@"directoryJid"]];
    [credentialsQuery addChildNode:[[MLXMLNode alloc] initWithElement:@"credentials" andNamespace:@"urn:xmpp:extdisco:2" withAttributes:@{} andChildren:@[
        [[MLXMLNode alloc] initWithElement:@"service"  withAttributes:@{
            @"type": service[@"type"],
            @"host": service[@"host"],
            @"port": service[@"port"],
        } andChildren:@[] andData:nil]
    ] andData:nil]];
    [self sendIq:credentialsQuery withResponseHandler:^(XMPPIQ* response) {
        //ejabberd <= 24.10 incorrectly uses {urn:xmpp:extdisco:2}services/service, support this as fallback
        completion(nilDefault([response findFirst:@"{urn:xmpp:extdisco:2}credentials/service@@"], [response findFirst:@"{urn:xmpp:extdisco:2}services/service@@"]));
    } andErrorHandler:^(XMPPIQ* error) {
        DDLogWarn(@"Got error while quering for credentials of external service %@: %@", service, error);
        completion(@{});
    }];
}

-(void) purgeOfflineStorage
{
    XMPPIQ* purgeIq = [[XMPPIQ alloc] initWithType:kiqSetType];
    [purgeIq setPurgeOfflineStorage];
    [self sendIq:purgeIq withResponseHandler:^(XMPPIQ* response __unused) {
        DDLogInfo(@"Successfully purged offline storage...");
    } andErrorHandler:^(XMPPIQ* error) {
        DDLogWarn(@"Could not purge offline storage (using XEP-0013): %@", error);
    }];
}

-(void) sendPresence
{
    //don't send presences if we are not bound and smacks enabled
    if(_accountState < kStateInitStarted)
        return;
    
    XMPPPresence* presence = [[XMPPPresence alloc] initWithHash:_capsHash];
    if(![self.statusMessage isEqualToString:@""])
        [presence setStatus:self.statusMessage];
    
    //send last interaction date if not currently active
    //and the user prefers to send out lastInteraction date
    if(!_isCSIActive && [[HelperTools defaultsDB] boolForKey:@"SendLastUserInteraction"])
        [presence setLastInteraction:self.lastInteractionDate];
    
    [self send:presence];
}

-(void) fetchRoster
{
    XMPPIQ* roster = [[XMPPIQ alloc] initWithType:kiqGetType];
    NSString* rosterVer;
    if([self.connectionProperties.serverFeatures check:@"{urn:xmpp:features:rosterver}ver"])
        rosterVer = [[DataLayer sharedInstance] getRosterVersionForAccount:self.accountID];
    [roster setRosterRequest:rosterVer];
    [self sendIq:roster withHandler:$newHandler(MLIQProcessor, handleRoster)];
}

-(void) earlyInitSession
{
    DDLogInfo(@"Now bound, resetting state...");
    self.isDoingFullReconnect = YES;
    
    //we are now bound
    _connectedTime = [NSDate date];
    _reconnectBackoffTime = 0;
    
    //indicate we are bound now, *after* initializing/resetting all the other data structures to avoid race conditions
    _accountState = kStateBound;
    [_connectTiming mark:@"bound"];     //isaCloud: medição
    
    //inform other parts of monal about our new state
    [[MLNotificationQueue currentQueue] postNotificationName:kMLResourceBoundNotice object:self];
    [self accountStatusChanged];
}

-(void) initSession
{
    monal_void_block_t realSessionInit = ^{
        DDLogInfo(@"Now bound and past smacks enable, initializing new xmpp session...");
        
        //indicate we are bound and smacks enabled now
        self->_accountState = kStateInitStarted;
        
        //inform other parts of monal about our new state
        [[MLNotificationQueue currentQueue] postNotificationName:kMLSessionInitNotice object:self];
        [self accountStatusChanged];
        
        //now fetch roster, request disco and send initial presence
        [self fetchRoster];
        
        //query disco *before* sending out our first presence because this presence will trigger pubsub "headline" updates and we want to know
        //if and what pubsub/pep features the server supports, before handling that
        //we can pipeline the disco requests and outgoing presence broadcast, though
        [self queryDisco];
        [self queryServerVersion];
        [self purgeOfflineStorage];
        [self setMAMPrefs:@"always"];   //make sure we are able to do proper catchups
        [self sendPresence];            //this will trigger a replay of offline stanzas on prosody (no XEP-0013 support anymore 😡)
        //the offline messages will come in *after* we initialized the mam query, because the disco result comes in first
        //(and this is what triggers mam catchup)
        //--> no holes in our history can be caused by these offline messages in conjunction with mam catchup,
        //    however all offline messages will be received twice (as offline message AND via mam catchup)
        
        //send own csi state (this must be done *after* presences to not delay/filter incoming presence flood needed to prime our database
        [self sendCurrentCSIState];
        
        //only do this if smacks is not supported because handling of the old queue will be already done on smacks enable/failed enable
        if(!self.connectionProperties.supportsSM3)
        {
            //resend stanzas still in the outgoing queue and clear it afterwards
            //this happens if the server has internal problems and advertises smacks support
            //but fails to resume the stream as well as to enable smacks on the new stream
            //clean up those stanzas to only include message stanzas because iqs don't survive a session change
            //message duplicates are possible in this scenario, but that's better than dropping messages
            //initSession() above does not add message stanzas to the self.unAckedStanzas queue --> this is safe to do
            [self resendUnackedMessageStanzasOnly:self.unAckedStanzas];
        }
        
        //fetch current mds state
        [self.pubsub fetchNode:@"urn:xmpp:mds:displayed:0" from:self.connectionProperties.identity.jid withItemsList:nil andHandler:$newHandler(MLPubSubProcessor, handleMdsFetchResult)];
        
        //NOTE: mam query will be done in MLIQProcessor once the disco result for our own jid/account returns
        
        //initialize stanza counter for statistics
        [self initCatchupStats];
    };
    
    //prosody>=v13 has this stupid issue with its smacks module to not invalidate the session when its buffer is full,
    //but to mark it as "broken" and only invalidate the old smacks session once we bind a new connection to the same resource
    //--> this triggers outgoing unavailable presences to all contacts, including joined mucs
    //    some contacts (especially mucs) will react to these and the responses then get routed to our newly bound resource
    //    even though we not even sent a presence yet.
    //==> delay init for 2 seconds until all these have trickled in before sending out our presence and initializing anything
    //    this makes sure the incoming presences etc. don't interfere with our session establishment and muc rejoins
    //    (but unfortunately: when slow networks or slow/overloaded servers are involved, that 2 seconds might not be enough)
    if([self.connectionProperties.serverIdentity isEqualToString:@"http://prosody.im"])
    {
        DDLogWarn(@"Connected to prosody, waiting for unsolicited stanza storm triggered by failed smacks resume to cease, before initializing further...");
        self.delayedRealSessionInitTimer = createDelayableTimer(2.0, (^{
            self.delayedRealSessionInitTimer = nil;
            [self dispatchAsyncOnReceiveQueue: ^{
                if(self->_accountState == kStateBound)
                    realSessionInit();
                else
                    DDLogWarn(@"Not calling realSessionInit, not in kStateBound anymore!");
            }];
        }));
    }
    else
        realSessionInit();
}

-(void) addReconnectionHandler:(MLHandler*) handler
{
    //don't check if we are bound and execute the handler directly if so
    //--> reconnect handlers are frequently used while being bound to schedule a task on *next* (re)connect
    //--> in cases where the reconnect handler is only needed if we are not bound, the caller can do this check itself
    //    (this might introduce small race conditions, though, but these should be negligible in most cases)
    @synchronized(_reconnectionHandlers) {
        [_reconnectionHandlers addObject:handler];
    }
    [self persistState];
}

-(void) setBlocked:(BOOL) blocked forJid:(NSString* _Nonnull) blockedJid
{
    if(![self.connectionProperties.serverDiscoFeatures containsObject:@"urn:xmpp:blocking"])
    {
        DDLogWarn(@"Server does not support blocking...");
        return;
    }
    
    XMPPIQ* iqBlocked = [[XMPPIQ alloc] initWithType:kiqSetType];
    
    [iqBlocked setBlocked:blocked forJid:blockedJid];
    [self sendIq:iqBlocked withHandler:$newHandler(MLIQProcessor, handleBlocked, $ID(blockedJid))];
}

-(void) fetchBlocklist
{
    if(![self.connectionProperties.serverDiscoFeatures containsObject:@"urn:xmpp:blocking"])
    {
        DDLogWarn(@"Server does not support blocking...");
        return;
    }
    
    XMPPIQ* iqBlockList = [[XMPPIQ alloc] initWithType:kiqGetType];
    
    [iqBlockList requestBlockList];
    [self sendIq:iqBlockList withHandler:$newHandler(MLIQProcessor, handleBlocklist)];;
}

-(void) updateLocalBlocklistCache:(NSSet<NSString*>*) blockedJids
{
    [[DataLayer sharedInstance] updateLocalBlocklistCache:blockedJids forAccountID:self.accountID];
}

#pragma mark vcard

-(void) getEntitySoftWareVersion:(NSString*) jid
{
    NSDictionary* split = [HelperTools splitJid:jid];
    MLAssert(split[@"resource"] != nil, @"getEntitySoftWareVersion needs a full jid!");
    if([[DataLayer sharedInstance] checkCap:@"jabber:iq:version" forUser:split[@"user"] andResource:split[@"resource"] onAccountID:self.accountID])
    {
        XMPPIQ* iqEntitySoftWareVersion = [[XMPPIQ alloc] initWithType:kiqGetType to:jid];
        [iqEntitySoftWareVersion getEntitySoftwareVersionInfo];
        [self sendIq:iqEntitySoftWareVersion withHandler:$newHandler(MLIQProcessor, handleVersionResponse)];
    }
}

//isaCloud: XEP-0202 entity time
-(void) getEntityTime:(NSString*) fullJid withCompletion:(void (^)(NSTimeZone* _Nullable timezone)) completion
{
    NSDictionary* split = [HelperTools splitJid:fullJid];
    if(split[@"resource"] == nil || ![[DataLayer sharedInstance] checkCap:@"urn:xmpp:time" forUser:split[@"user"] andResource:split[@"resource"] onAccountID:self.accountID])
    {
        completion(nil);
        return;
    }
    XMPPIQ* timeRequest = [[XMPPIQ alloc] initWithType:kiqGetType to:fullJid];
    [timeRequest addChildNode:[[MLXMLNode alloc] initWithElement:@"time" andNamespace:@"urn:xmpp:time"]];
    [self sendIq:timeRequest withResponseHandler:^(XMPPIQ* response) {
        //tzo is "+hh:mm", "-hh:mm" or "Z" (XEP-0082)
        NSString* tzo = [response findFirst:@"{urn:xmpp:time}time/tzo#"];
        NSTimeZone* timezone = nil;
        if([tzo isEqualToString:@"Z"])
            timezone = [NSTimeZone timeZoneForSecondsFromGMT:0];
        else if(tzo.length == 6 && ([tzo hasPrefix:@"+"] || [tzo hasPrefix:@"-"]) && [tzo characterAtIndex:3] == ':')
        {
            NSInteger seconds = [[tzo substringWithRange:NSMakeRange(1, 2)] integerValue] * 3600 + [[tzo substringWithRange:NSMakeRange(4, 2)] integerValue] * 60;
            timezone = [NSTimeZone timeZoneForSecondsFromGMT:[tzo hasPrefix:@"-"] ? -seconds : seconds];
        }
        else
            DDLogWarn(@"Invalid XEP-0202 tzo from %@: %@", fullJid, tzo);
        completion(timezone);
    } andErrorHandler:^(XMPPIQ* error) {
        DDLogDebug(@"XEP-0202 time request to %@ failed: %@", fullJid, error);
        completion(nil);
    }];
}

#pragma mark HTTP upload

-(void) requestHTTPSlotWithParams:(NSDictionary*) params andCompletion:(void(^)(NSString* url, NSError* error)) completion
{
    XMPPIQ* httpSlotRequest = [[XMPPIQ alloc] initWithType:kiqGetType];
    [httpSlotRequest setiqTo:self.connectionProperties.uploadServer];
    [httpSlotRequest
        httpUploadforFile:params[@"fileName"]
        ofSize:[NSNumber numberWithInteger:((NSData*)params[@"data"]).length]
        andContentType:params[@"contentType"]
    ];
    [self sendIq:httpSlotRequest withResponseHandler:^(XMPPIQ* response) {
        DDLogInfo(@"Got slot for upload: %@", [response findFirst:@"{urn:xmpp:http:upload:0}slot/put@url"]);
        //upload to server using HTTP PUT
        NSMutableDictionary* headers = [NSMutableDictionary new];
        headers[@"Content-Type"] = params[@"contentType"];
        for(MLXMLNode* header in [response find:@"{urn:xmpp:http:upload:0}slot/put/header"])
            headers[[header findFirst:@"/@name"]] = [header findFirst:@"/#"];
        dispatch_async(dispatch_get_main_queue(), ^{
            [MLHTTPRequest
                sendWithVerb:kPut path:[response findFirst:@"{urn:xmpp:http:upload:0}slot/put@url"]
                headers:headers
                withArguments:nil
                data:params[@"data"]
                andCompletionHandler:^(NSError* error, id result __unused) {
                    if(!error)
                    {
                        DDLogInfo(@"Upload succeded, get url: %@", [response findFirst:@"{urn:xmpp:http:upload:0}slot/get@url"]);
                        //send get url to contact
                        if(completion)
                            completion([response findFirst:@"{urn:xmpp:http:upload:0}slot/get@url"], nil);
                    }
                    else
                    {
                        DDLogInfo(@"Upload failed, error: %@", error);
                        if(completion)
                            completion(nil, error);
                    }
                }
            ];
        });
    } andErrorHandler:^(XMPPIQ* error) {
        if(completion)
        {
            //isaCloud: the server refused the file for its size (XEP-0363 not-acceptable, Prosody says "File too large", ejabberd "File larger than N bytes").
            //code 1 tells the chat to say that, instead of "try again" (retrying does not help)
            BOOL tooLarge = error != nil && (
                [error findFirst:@"error/{urn:ietf:params:xml:ns:xmpp-stanzas}not-acceptable"] != nil ||
                [[HelperTools extractXMPPError:error withDescription:@""] rangeOfString:@"too large" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                [[HelperTools extractXMPPError:error withDescription:@""] rangeOfString:@"larger than" options:NSCaseInsensitiveSearch].location != NSNotFound);
            if(tooLarge)
                completion(nil, [NSError errorWithDomain:@"MonalError" code:1 userInfo:@{NSLocalizedDescriptionKey: [HelperTools extractXMPPError:error withDescription:NSLocalizedString(@"Upload Error", @"")]}]);
            else
            {
                //isaCloud: the chat tries the upload again by itself when the cause is temporary (the connection, or a server that is busy or
                //not there now). The mark goes in userInfo; the text and the code stay as they are (see PendingUpload.isTransient in ChatView.swift)
                BOOL transient = error == nil || [[error findFirst:@"error@type"] isEqualToString:@"wait"];
                for(NSString* condition in @[@"service-unavailable", @"remote-server-timeout", @"remote-server-not-found", @"internal-server-error", @"resource-constraint", @"recipient-unavailable"])
                {
                    if([error findFirst:@"error/{urn:ietf:params:xml:ns:xmpp-stanzas}%@", condition] != nil)
                        transient = YES;
                }
                NSMutableDictionary* userInfo = [NSMutableDictionary new];
                userInfo[NSLocalizedDescriptionKey] = error == nil ? NSLocalizedString(@"Upload Error: your account got disconnected while requesting upload slot", @"") : [HelperTools extractXMPPError:error withDescription:NSLocalizedString(@"Upload Error", @"")];
                if(transient)
                    userInfo[@"isaCloudTransient"] = @YES;
                completion(nil, [NSError errorWithDomain:@"MonalError" code:0 userInfo:userInfo]);
            }
        }
    }];
}

#pragma mark client state
-(void) setClientActive
{
    [self dispatchAsyncOnReceiveQueue: ^{
        //ignore active --> active transition
        if(self->_isCSIActive)
        {
            DDLogVerbose(@"Ignoring CSI transition from active to active");
            return;
        }
        
        //record new csi state and send csi nonza
        self->_isCSIActive = YES;
        [self sendCurrentCSIState];
        
        //isaCloud muc-light: fill the gap of the light channels (main app only) and ask the server what it deferred
        [self isaCloudFillMucLightGapsIfNeeded];
        [self isaCloudQueryDeferredMucLight];
        
        //to make sure this date is newer than the old saved one (even if we now falsely "tag" the beginning of our interaction, not the end)
        //if everything works out as it should and the app does not get killed, we will "tag" the end of our interaction as soon as the app is backgrounded
        self.lastInteractionDate = [NSDate date];
        [self persistState];
        
        //this will broadcast our presence without idle element, because of _isCSIActive=YES
        //(presence without idle indicates the client is now active, see XEP-0319)
        if([[HelperTools defaultsDB] boolForKey:@"SendLastUserInteraction"])
            [self sendPresence];
    }];
}

-(void) setClientInactive
{
    [self dispatchAsyncOnReceiveQueue: ^{
        //ignore inactive --> inactive transition
        if(!self->_isCSIActive)
        {
            DDLogVerbose(@"Ignoring CSI transition from INactive to INactive");
            return;
        }
        
        //save date as last interaction date (XEP-0319) (e.g. "tag" the end of our interaction)
        self.lastInteractionDate = [NSDate date];
        [self persistState];
        
        //record new state
        self->_isCSIActive = NO;
        
        //this will broadcast our presence with idle element set, because of _isCSIActive=NO (see XEP-0319)
        if([[HelperTools defaultsDB] boolForKey:@"SendLastUserInteraction"])
            [self sendPresence];
        
        //send csi inactive nonza *after* broadcasting our presence
        [self sendCurrentCSIState];
        
        //proactively send smacks ACK to make sure the server knows what stanzas have been received and processed by us
        //even if the time after going into the background shortly after receiving a stanza may be too short for the server
        //to request an ack and for us to process and answer this request before apple freezes us
        [self sendSMAck:YES];
    }];
}

-(void) sendCurrentCSIState
{
    [self dispatchOnReceiveQueue: ^{
        //don't send anything before a resource is bound
        if(self.accountState < kStateInitStarted || ![self.connectionProperties.serverFeatures check:@"{urn:xmpp:csi:0}csi"])
        {
            DDLogVerbose(@"NOT sending csi state, because we are not bound and smacks enabled yet (or csi is not supported)");
            return;
        }
        
        //really send csi nonza
        MLXMLNode* csiNode;
        if(self->_isCSIActive)
            csiNode = [[MLXMLNode alloc] initWithElement:@"active" andNamespace:@"urn:xmpp:csi:0"];
        else
        {
            csiNode = [[MLXMLNode alloc] initWithElement:@"inactive" andNamespace:@"urn:xmpp:csi:0"];
            //isaCloud muc-light: the server defers the light channels from now on, so a gap to fill starts now (see isaCloudNoteClientInactive)
            if([self.connectionProperties.accountDiscoFeatures containsObject:@"urn:xmpp:isacloud:muc-light:0"])
                [self.mucProcessor isaCloudNoteClientInactive];
        }
        [self send:csiNode];
    }];
}

#pragma mark isaCloud muc-light (light channels, see docs/analise-canal-leve.md)

//isaCloud muc-light: the namespace of the server extension (the server advertises it in the disco#info of the account)
#define kIsaCloudMucLightNS @"urn:xmpp:isacloud:muc-light:0"

//isaCloud muc-light: see xmpp.h
-(void) isaCloudSendMucLightEnable
{
    [self dispatchAsyncOnReceiveQueue:^{
        //coalesce: many triggers in a row send the list once, one second after the first of them
        if(self->_isaCloudMucLightEnablePending)
            return;
        self->_isaCloudMucLightEnablePending = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            [self dispatchAsyncOnReceiveQueue:^{
                self->_isaCloudMucLightEnablePending = NO;
                //only a bound account with the feature gets the list
                if(self.accountState < kStateBound || ![self.connectionProperties.accountDiscoFeatures containsObject:kIsaCloudMucLightNS])
                    return;
                NSMutableArray<MLXMLNode*>* roomNodes = [NSMutableArray new];
                NSArray<NSString*>* rooms = [self.mucProcessor isaCloudMucLightRoomsWithMam];
                for(NSString* room in rooms)
                    [roomNodes addObject:[[MLXMLNode alloc] initWithElement:@"room" withAttributes:@{@"jid": room} andChildren:@[] andData:nil]];
                //the whole list every time: an empty list switches the light mode off for this session
                XMPPIQ* iq = [[XMPPIQ alloc] initWithType:kiqSetType];
                [iq addChildNode:[[MLXMLNode alloc] initWithElement:@"enable" andNamespace:kIsaCloudMucLightNS withAttributes:@{} andChildren:roomNodes andData:nil]];
                DDLogInfo(@"isaCloud muc-light: enable sent with %lu room(s)", (unsigned long)[rooms count]);
                [self sendIq:iq withResponseHandler:^(XMPPIQ* result __unused) {
                } andErrorHandler:^(XMPPIQ* error) {
                    DDLogError(@"isaCloud muc-light: enable got an error: %@", [error findFirst:@"error"]);
                }];
            }];
        });
    }];
}

//isaCloud muc-light: see xmpp.h
-(void) isaCloudFillMucLightGapsIfNeeded
{
    [self dispatchAsyncOnReceiveQueue:^{
        //the extension never fetches: it is inactive and short lived
        if([HelperTools isAppExtension] || !self->_isCSIActive || self.accountState < kStateBound)
        {
            DDLogVerbose(@"isaCloud muc-light: not filling now (extension %@, active %@, state %ld)", bool2str([HelperTools isAppExtension]), bool2str(self->_isCSIActive), (long)self.accountState);
            return;
        }
        if(![self.connectionProperties.accountDiscoFeatures containsObject:kIsaCloudMucLightNS])
            return;
        //the gap of each room is decided by the mucProcessor (it logs when there is nothing to fill)
        [self.mucProcessor isaCloudFillMucLightGaps];
    }];
}

//isaCloud muc-light: see xmpp.h
-(void) isaCloudQueryDeferredMucLight
{
    [self dispatchAsyncOnReceiveQueue:^{
        if(self.accountState < kStateBound || ![self.connectionProperties.accountDiscoFeatures containsObject:kIsaCloudMucLightNS])
            return;
        XMPPIQ* iq = [[XMPPIQ alloc] initWithType:kiqGetType];
        [iq addChildNode:[[MLXMLNode alloc] initWithElement:@"deferred" andNamespace:kIsaCloudMucLightNS]];
        [self sendIq:iq withResponseHandler:^(XMPPIQ* result) {
            BOOL marked = NO;
            for(MLXMLNode* room in [result find:@"{urn:xmpp:isacloud:muc-light:0}deferred/room"])
            {
                DDLogInfo(@"isaCloud muc-light: server deferred %@ message(s) of %@ since %@", room.attributes[@"count"], room.attributes[@"jid"], room.attributes[@"since"]);
                //a room the app does not know a gap of (e.g. the start was lost): the server tells since when it has messages for us
                if(room.attributes[@"jid"] == nil || room.attributes[@"since"] == nil || [room.attributes[@"count"] integerValue] <= 0)
                    continue;
                NSDate* since = [HelperTools parseDateTimeString:room.attributes[@"since"]];
                if(since != nil && [self.mucProcessor isaCloudServerDeferredRoom:room.attributes[@"jid"] since:since])
                    marked = YES;
            }
            if(marked)
                [self isaCloudFillMucLightGapsIfNeeded];
        } andErrorHandler:^(XMPPIQ* error) {
            DDLogError(@"isaCloud muc-light: deferred query got an error: %@", [error findFirst:@"error"]);
        }];
    }];
}

#pragma mark - Message archive


-(void) setMAMPrefs:(NSString*) preference
{
    if(![self.connectionProperties.accountDiscoFeatures containsObject:@"urn:xmpp:mam:2"])
        return;
    XMPPIQ* query = [[XMPPIQ alloc] initWithType:kiqSetType];
    [query updateMamArchivePrefDefault:preference];
    [self sendIq:query withHandler:$newHandler(MLIQProcessor, handleSetMamPrefs)];
}

-(void) getMAMPrefs
{
    XMPPIQ* query = [[XMPPIQ alloc] initWithType:kiqGetType];
    [query mamArchivePref];
    [self sendIq:query withHandler:$newHandler(MLIQProcessor, handleMamPrefs)];
}

-(XMPPIQ*) prepareIQForMAMQueryMostRecentForContact:(MLContact*) contact before:(NSString*) before
{
    XMPPIQ* query = [[XMPPIQ alloc] initWithType:kiqSetType];
    if(contact.isMuc)
    {
        //isaCloud: without a local message to start from, the history is asked from the end of the archive (an empty <before/>), not from
        //the last stanza id of the group: on the first join that id was primed with the newest message of the archive (MLignore query, see
        //handleMamResponseWithLatestId), so "before" it left that message out forever. Messages we already have are deduplicated by stanza id.
        [query setiqTo:contact.contactJid];
        [query setMAMQueryLatestMessagesForJid:nil before:before];
    }
    else
    {
        if(!before)
            before = [[DataLayer sharedInstance] lastStanzaIdForAccount:self.accountID];
        [query setMAMQueryLatestMessagesForJid:contact.contactJid before:before];
    }
    return query;
}

-(AnyPromise*) setMAMQueryMostRecentForContact:(MLContact*) contact before:(NSString*) before
{
    MLPromise* promise = [MLPromise new];
    XMPPIQ* query = [self prepareIQForMAMQueryMostRecentForContact:contact before:before];
    DDLogDebug(@"Loading mam:2 page before stanzaId %@", before);
    [self sendIq:query withHandler:$newHandlerWithInvalidation(MLIQProcessor, handleMAMBackscrollingResult, handleMAMBackscrollingResultInvalidation, $ID(contact), $PROMISE(promise))];
    return [promise toAnyPromise];
}

#pragma mark - MUC

-(void) joinMuc:(NSString* _Nonnull) room
{
    [self.mucProcessor join:room];
}

-(void) leaveMuc:(NSString* _Nonnull) room
{
    //isaCloud: a room kept in the list (not in favorites, not joined) has a bookmark with autojoin=false, which updateBookmarks never retracts:
    //nothing to leave, only remove it from the list and retract its bookmark explicitly
    if(![self.mucProcessor checkIfStillBookmarked:room])
    {
        [self.mucProcessor removeKeptMuc:room];
        return;
    }
    [self.mucProcessor leave:room withBookmarksUpdate:YES keepBuddylistEntry:NO];
}

//isaCloud: leave the room but keep it in the buddylist and the bookmarks (autojoin=false)
-(void) leaveMucKeepingBookmark:(NSString* _Nonnull) room
{
    [self.mucProcessor leaveKeepingBookmark:room];
}

-(AnyPromise*) checkJidType:(NSString*) jid
{
    return [AnyPromise promiseWithResolverBlock:^(PMKResolver rawResolve) {
        //isaCloud: a disco#info to the bare jid of an online contact is delivered to that person's client by the server. If that client never answers
        //(many ignore requests of strangers) the app waited forever on "Adding...". A muc always answers fast, so no answer means "account".
        __block BOOL resolved = NO;
        NSObject* resolveLock = [NSObject new];
        PMKResolver resolve = ^(id result) {
            @synchronized(resolveLock) {
                if(resolved)
                    return;
                resolved = YES;
            }
            rawResolve(result);
        };
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC), dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            @synchronized(resolveLock) {
                if(resolved)
                    return;
            }
            DDLogWarn(@"checkJidType of %@ got no answer within 10 seconds, assuming it is an account", jid);
            resolve(@"account");
        });
        XMPPIQ* discoInfo = [[XMPPIQ alloc] initWithType:kiqGetType];
        [discoInfo setiqTo:jid];
        [discoInfo setDiscoInfoNode];
        [self sendIq:discoInfo withResponseHandler:^(XMPPIQ* response) {
            NSSet* identities = [NSSet setWithArray:[response find:@"{http://jabber.org/protocol/disco#info}query/identity@category"]];
            NSSet* features = [NSSet setWithArray:[response find:@"{http://jabber.org/protocol/disco#info}query/feature@var"]];
            //check if this is an account or a muc
            //this test has to come first because a gateway component may have an "account" identity while also supporintg MUC.
            //usually this means that there's a bot at the component's address that facilitates registration without adhoc commands.
            //the "account" jidType makes it possible to add the component as a contact.
            if([identities containsObject:@"account"])
                return resolve(@"account");
            else if([identities containsObject:@"conference"]
                   && [features containsObject:@"http://jabber.org/protocol/muc"])
                return resolve(@"muc");
            else
                return resolve(@"account");
        } andErrorHandler:^(XMPPIQ* error) {
            //this means the jid is an account which can not be queried if not subscribed
            if([error check:@"/<type=error>/error<type=cancel>/{urn:ietf:params:xml:ns:xmpp-stanzas}service-unavailable"])
                return resolve(@"account");
            else if([error check:@"/<type=error>/error<type=cancel>/{urn:ietf:params:xml:ns:xmpp-stanzas}feature-not-implemented"])
                return resolve(@"account");
            else if([error check:@"/<type=error>/error<type=auth>/{urn:ietf:params:xml:ns:xmpp-stanzas}subscription-required"])
                return resolve(@"account");
            //any other error probably means the remote server is not reachable or (even more likely) the jid is incorrect
            NSString* errorDescription = [HelperTools extractXMPPError:error withDescription:NSLocalizedString(@"Unexpected error while checking type of jid:", @"")];
            DDLogError(@"checkJidType got an error, informing user: %@", errorDescription);
            resolve([NSError errorWithDomain:@"Monal" code:0 userInfo:@{NSLocalizedDescriptionKey: error == nil ? NSLocalizedString(@"Unexpected error while checking type of jid, please try again", @"") : errorDescription}]);
        }];
    }];
}

#pragma mark- XMPP add and remove contact

-(void) removeFromRoster:(MLContact*) contact
{
    DDLogVerbose(@"Removing jid from roster: %@", contact);

    //delete contact request if it exists
    [[DataLayer sharedInstance] deleteContactRequest:contact];

    XMPPIQ* iq = [[XMPPIQ alloc] initWithType:kiqSetType];
    [iq setRemoveFromRoster:contact];
    [self send:iq];
}

//isaCloud: refuses only the contact's request of us, the contact stays in our roster
-(void) rejectSubscriptionOf:(MLContact*) contact
{
    DDLogVerbose(@"Rejecting subscription request of contact: %@", contact);

    //delete contact request if it exists
    [[DataLayer sharedInstance] deleteContactRequest:contact];

    XMPPPresence* rejectPresence = [XMPPPresence new];
    [rejectPresence unsubscribedContact:contact];
    [self send:rejectPresence];
}

-(void) addToRoster:(MLContact*) contact withPreauthToken:(NSString* _Nullable) preauthToken
{
    DDLogVerbose(@"(re)adding jid to roster: %@", contact);
    
    //delete contact request if it exists
    [[DataLayer sharedInstance] deleteContactRequest:contact];
    
    XMPPPresence* acceptPresence = [XMPPPresence new];
    [acceptPresence subscribedContact:contact];
    [self send:acceptPresence];
    
    XMPPPresence* subscribePresence = [XMPPPresence new];
    [subscribePresence subscribeContact:contact withPreauthToken:preauthToken];
    [self send:subscribePresence];
}

-(void) updateRosterItem:(MLContact*) contact withName:(NSString*) name
{
    DDLogVerbose(@"Updating roster item of jid: %@", contact.contactJid);
    XMPPIQ* roster = [[XMPPIQ alloc] initWithType:kiqSetType];
    [roster setUpdateRosterItem:contact withName:name];
    //this delegate will handle errors (result responses don't include any data that could be processed and will be ignored)
    [self sendIq:roster withHandler:$newHandler(MLIQProcessor, handleRoster)];
}

#pragma mark - account management

//isaCloud: without a landing URL from the server, an account of the isaCloud network gets the invitation page of its own domain
//(same token); any other server gets the xmpp: invitation link itself, which the receiver can open in an XMPP app
-(NSString*) invitationLandingForUri:(NSString*) uri
{
    NSString* domain = self.connectionProperties.identity.domain;
    NSString* token = nil;
    NSRange range = [uri rangeOfString:@"preauth="];
    if(range.location != NSNotFound)
        token = [[[uri substringFromIndex:NSMaxRange(range)] componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@";&"]] firstObject];
    if(domain != nil && token != nil && [[HelperTools isaCloudServerDomains] containsObject:domain])
        return [NSString stringWithFormat:@"https://%@/register?t=%@", domain, token];
    return uri;
}

-(void) createInvitationWithCompletion:(monal_id_block_t) completion
{
    XMPPIQ* iq = [[XMPPIQ alloc] initWithType:kiqSetType to:self.connectionProperties.identity.domain];
    [iq addChildNode:[[MLXMLNode alloc] initWithElement:@"command" andNamespace:@"http://jabber.org/protocol/commands" withAttributes:@{
        @"node": @"urn:xmpp:invite#invite",
        @"action": @"execute",
    } andChildren:@[] andData:nil]];
    [self sendIq:iq withResponseHandler:^(XMPPIQ* response) {
        NSString* status = [response findFirst:@"{http://jabber.org/protocol/commands}command<node=urn:xmpp:invite#invite>@status"];
        NSString* uri = [response findFirst:@"{http://jabber.org/protocol/commands}command<node=urn:xmpp:invite#invite>/\\[0]@uri\\"];
        NSString* landing = [response findFirst:@"{http://jabber.org/protocol/commands}command<node=urn:xmpp:invite#invite>/\\[0]@landing-url\\"];
        NSDate* expires = [response findFirst:@"{http://jabber.org/protocol/commands}command<node=urn:xmpp:invite#invite>/\\[0]@expire\\|datetime"];
        //at least yax.im does not implement the dataform depicted in XEP-0401 example 4 (dataform with <item/> wrapper)
        if(uri == nil)
        {
            uri = [response findFirst:@"{http://jabber.org/protocol/commands}command<node=urn:xmpp:invite#invite>/\\@uri\\"];
            landing = [response findFirst:@"{http://jabber.org/protocol/commands}command<node=urn:xmpp:invite#invite>/\\@landing-url\\"];
            expires = [response findFirst:@"{http://jabber.org/protocol/commands}command<node=urn:xmpp:invite#invite>/\\@expire\\|datetime"];
        }
        if([@"completed" isEqualToString:status] && uri != nil)
        {
            if(landing == nil)
                landing = [self invitationLandingForUri:uri];
            completion(@{
                @"success": @YES,
                @"uri": uri,
                @"landing": landing,
                @"expires": nilWrapper(expires),
            });
        }
        else
            completion(@{
                @"success": @NO,
                @"error": [NSString stringWithFormat:NSLocalizedString(@"Failed to create invitation, unknown error: %@", @""), status],
            });
    } andErrorHandler:^(XMPPIQ* error) {
        completion(@{
            @"success": @NO,
            @"error": [HelperTools extractXMPPError:error withDescription:@"Failed to create invitation"],
        });
    }];
}

-(AnyPromise*) changePassword:(NSString*) newPass
{
    MLPromise* promise = [MLPromise new];
    
    //temporarily store the new password in the keychain.
    //this way, we don't store the password in the db when serializing the handler
    NSString* uuid = [[NSUUID UUID] UUIDString];
    @synchronized(kSAMKeychainErrorDomain) {
        [SAMKeychain setAccessibilityType:kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly];
        [SAMKeychain setPassword:newPass forService:kMonalTmpKeychainName account:uuid];
    }
    
    //we have to login using scram/plain when currently authenticated using fast, because at least ejabberd doesn't allow password
    //changes when we are not logged in using the old password and therefore proofed posession of it in this tcp connection
    if(_fast_used)
    {
        DDLogWarn(@"FAST was used for login, reconnecting using SCRAM/PLAIN to make sure the server will accept our password change...");
        [SAMKeychain deletePasswordForService:kMonalHtTokenKeychainName account:self.accountID.stringValue];
        [self addReconnectionHandler:$newHandlerWithInvalidation(MLXMPPManager, retryPasswordChange, retryPasswordChangeInvalidation, $ID(uuid), $PROMISE(promise))];
        [self reconnect];
    }
    else
        $call($newHandler(MLIQProcessor, handlePasswordChange), $ID(account, self), $ID(uuid), $PROMISE(promise));
    
    return [promise toAnyPromise];
}

-(void) requestRegFormWithToken:(NSString* _Nullable) token andCompletion:(xmppDataCompletion) completion andErrorCompletion:(xmppCompletion) errorCompletion
{
    //this is a registration request
    _registration = YES;
    _registrationSubmission = NO;
    _registrationToken = token;
    _regFormCompletion = completion;
    _regFormErrorCompletion = errorCompletion;
    [self connect];
}

-(void) registerUser:(NSString*) username withPassword:(NSString*) password captcha:(NSString* _Nullable) captcha andHiddenFields:(NSDictionary* _Nullable) hiddenFields withCompletion:(xmppCompletion) completion
{
    //this is a registration submission
    _registration = NO;
    _registrationSubmission = YES;
    self.regUser = [username lowercaseString];
    self.regPass = password;
    self.regCode = captcha;
    self.regHidden = hiddenFields;
    _regFormSubmitCompletion = completion;
    if(_accountState < kStateHasStream)
        [self connect];
    else
    {
        DDLogInfo(@"Registration: Calling submitRegForm");
        [self submitRegForm];
    }
}

-(void) submitRegToken:(NSString*) token
{
    XMPPIQ* iq = [[XMPPIQ alloc] initWithType:kiqSetType];
    [iq setiqTo:self.connectionProperties.identity.domain];
    [iq submitRegToken:token];
    
    [self sendIq:iq withResponseHandler:^(XMPPIQ* result __unused) {
        DDLogInfo(@"Registration: Calling requestRegForm from submitRegToken handler");
        [self requestRegForm];
    } andErrorHandler:^(XMPPIQ* error) {
        //dispatch completion handler outside of the receiveQueue (isaCloud: on the main queue: the Swift registration screens check main actor isolation when the closure starts, C27)
        if(self->_regFormErrorCompletion)
            dispatch_async(dispatch_get_main_queue(), ^{
                self->_regFormErrorCompletion(NO, [HelperTools extractXMPPError:error withDescription:@"Could not submit registration token"]);
            });
    }];
}

-(void) requestRegForm
{
    XMPPIQ* iq = [[XMPPIQ alloc] initWithType:kiqGetType];
    [iq setiqTo:self.connectionProperties.identity.domain];
    [iq getRegistrationFields];

    [self sendIq:iq withResponseHandler:^(XMPPIQ* result) {
        if(!(
            ([result check:@"{jabber:iq:register}query/username"] && [result check:@"{jabber:iq:register}query/password"]) ||
            [result check:@"{jabber:iq:register}query/\\{jabber:iq:register}form\\"] ||
            [result check:@"{jabber:iq:register}query/\\{urn:xmpp:captcha}form\\"]
        ))
        {
            //dispatch completion handler outside of the receiveQueue (isaCloud: on the main queue: the Swift registration screens check main actor isolation when the closure starts, C27)
            if(self->_regFormErrorCompletion)
                dispatch_async(dispatch_get_main_queue(), ^{
                    if([result check:@"{jabber:iq:register}query/instructions"])
                        self->_regFormErrorCompletion(NO, [NSString stringWithFormat:@"Could not request registration form: %@", [result findFirst:@"{jabber:iq:register}query/instructions#"]]);
                    else
                        self->_regFormErrorCompletion(NO, @"Could not request registration form: unknown error");
                });
            return;
        }
        //dispatch completion handler outside of the receiveQueue (isaCloud: on the main queue: the Swift registration screens check main actor isolation when the closure starts, C27)
        if(self->_regFormCompletion)
            dispatch_async(dispatch_get_main_queue(), ^{
                NSMutableDictionary* hiddenFormFields = nil;
                if([result check:@"{jabber:iq:register}query/{jabber:x:data}x<type=form>/field"])
                {
                    hiddenFormFields = [NSMutableDictionary new];
                    for(MLXMLNode* field in [result find:@"{jabber:iq:register}query/{jabber:x:data}x<type=form>/field<type=hidden>"])
                        hiddenFormFields[[field findFirst:@"/@var"]] = [field findFirst:@"value#"];
                }
                self->_regFormCompletion([result findFirst:@"{jabber:iq:register}query/{urn:xmpp:bob}data#|base64"], hiddenFormFields);
            });
    } andErrorHandler:^(XMPPIQ* error) {
        //dispatch completion handler outside of the receiveQueue (isaCloud: on the main queue: the Swift registration screens check main actor isolation when the closure starts, C27)
        if(self->_regFormErrorCompletion)
            dispatch_async(dispatch_get_main_queue(), ^{
                self->_regFormErrorCompletion(NO, [HelperTools extractXMPPError:error withDescription:@"Could not request registration form"]);
            });
    }];
}

-(void) submitRegForm
{
    XMPPIQ* iq = [[XMPPIQ alloc] initWithType:kiqSetType];
    [iq registerUser:self.regUser withPassword:self.regPass captcha:self.regCode andHiddenFields:self.regHidden];

    [self sendIq:iq withResponseHandler:^(XMPPIQ* result __unused) {
        //dispatch completion handler outside of the receiveQueue (isaCloud: on the main queue: the Swift registration screens check main actor isolation when the closure starts, C27)
        if(self->_regFormSubmitCompletion)
            dispatch_async(dispatch_get_main_queue(), ^{
                self->_regFormSubmitCompletion(YES, nil);
            });
    } andErrorHandler:^(XMPPIQ* error) {
        //dispatch completion handler outside of the receiveQueue (isaCloud: on the main queue: the Swift registration screens check main actor isolation when the closure starts, C27)
        if(self->_regFormSubmitCompletion)
            dispatch_async(dispatch_get_main_queue(), ^{
                self->_regFormSubmitCompletion(NO, [HelperTools extractXMPPError:error withDescription:@"Could not submit registration form"]);
            });
    }];
}

#pragma mark network I/O

-(void)stream:(NSStream*) stream handleEvent:(NSStreamEvent) eventCode
{
    DDLogDebug(@"Stream %@ has event %lu", stream, (unsigned long)eventCode);
    switch(eventCode)
    {
        case NSStreamEventOpenCompleted:
        {
            DDLogVerbose(@"Stream %@ open completed", stream);
            //reset _streamHasSpace to its default value until the fist NSStreamEventHasSpaceAvailable event occurs
            if(stream == self.oStream)
            {
                self->_streamHasSpace = NO;
                [self->_connectTiming mark:@"tcp"];     //isaCloud: medição, o socket abriu
                
                //restart logintimer when our output stream becomes readable (don't do anything without a running timer)
                if(self.loginTimer != nil && self->_accountState < kStateLoggedIn)
                    [self reinitLoginTimer];
                
                //we want this to be sync instead of async to make sure we are in kStateConnected before sending anything
                [self dispatchOnReceiveQueue:^{
                    //isaCloud (C16, 4th occurrence, 09/11/2026): this event waits for the receive queue and a reconnect can run before it
                    //(airplane mode off: every account reconnects at once). Then it belongs to the stream that was just closed, while
                    //self.oStream and _blockToCallOnTCPOpen already are the new ones, still opening, and the block asserted in
                    //-[MLStream tlsVersion] (streamStatus = 1). MLStream sets "open" before generating this event, so the real event of
                    //the current stream always sees NSStreamStatusOpen. Anything else is stale: keep the block for the real event
                    //(a closed or failed stream is cleaned up by the reconnect, which also drops the block)
                    NSStreamStatus openedStreamStatus = [((MLStream*)stream) streamStatus];
                    if(stream != self.oStream || openedStreamStatus != NSStreamStatusOpen)
                    {
                        DDLogWarn(@"Ignoring stale open completed event of stream %@ (current: %@, status %ld), waiting for the event of the current stream...", stream, self.oStream, (long)openedStreamStatus);
                        return;
                    }
                    self->_accountState = kStateConnected;
                    if(self->_blockToCallOnTCPOpen != nil)
                    {
                        self->_blockToCallOnTCPOpen();
                        self->_blockToCallOnTCPOpen = nil;     //don't call this twice
                    }
                    [self accountStatusChanged];
                }];
            }
            break;
        }
        
        //for writing
        case NSStreamEventHasSpaceAvailable:
        {
            if(stream != self.oStream)
            {
                DDLogWarn(@"Ignoring NSStreamEventHasSpaceAvailable event on wrong stream %@", stream);
                break;
            }
            [_sendQueue addOperationWithBlock: ^{
                DDLogVerbose(@"Stream %@ has space to write", stream);
                self->_streamHasSpace=YES;
                [self writeFromQueue];
            }];
            break;
        }
        
        //for reading
        case NSStreamEventHasBytesAvailable:
        {
            if(stream != self.iStream)
            {
                DDLogWarn(@"Ignoring NSStreamEventHasBytesAvailable event on wrong stream %@", stream);
                break;
            }
            dispatch_async(_xmlParserFeedingQueue, ^{
                DDLogVerbose(@"Stream %@ has bytes to read", stream);
                uint8_t buffer[kInputChunkSize+1];      //+1 for '\0' needed for logging the received raw bytes
                NSInteger readLen = [self.iStream read:buffer maxLength:kInputChunkSize];
                if(readLen <= 0)
                {
                    DDLogWarn(@"Did not receive anything in NSStreamEventHasBytesAvailable event!");
                    return;
                }
                buffer[readLen] = '\0';      //null termination for log output of raw string
                DDLogVerbose(@"RECV(%ld): %@", (long)readLen, [self isaCloudFediverseRedactedRawText:[fastTokenRemovalRegex stringByReplacingMatchesInString:[NSString stringWithFormat:@"%s", buffer] options:0 range:NSMakeRange(0, readLen) withTemplate:@"<redacted-fast-element/>"]]);
                //this is zero-copy (but only valid for the lifetime of this function call)
                //only a single copy is made, when the VecDequeue buffer gets extended on the rust side
                [self.xmlParser feedData:buffer withLength:readLen];
                DDLogVerbose(@"XML parser returned...");
            });
            break;
        }
        
        case NSStreamEventErrorOccurred:
        {
            NSError* st_error = [stream streamError];
            DDLogError(@"Stream %@ error code=%ld domain=%@ local desc:%@", stream, (long)st_error.code,st_error.domain, st_error.localizedDescription);
            
            //check accountState to make sure we don't swallow any errors thrown while [self connect] was already called,
            //but the _reconnectInProgress flag not reset yet
            if(_reconnectInProgress && self.accountState<kStateReconnecting)
            {
                DDLogInfo(@"Ignoring error in %@: already waiting for reconnect...", stream);
                break;
            }
            
            //don't display errors while disconnecting
            if(_disconnectInProgres)
            {
                DDLogInfo(@"Ignoring stream error in %@: already disconnecting...", stream);
                break;
            }
            
            NSString* message = st_error.localizedDescription;
            switch(st_error.code)
            {
                case errSSLXCertChainInvalid: {
                    message = NSLocalizedString(@"TLS Error: Certificate chain is invalid", @"");
                    break;
                }

                case errSSLUnknownRootCert: {
                    message = NSLocalizedString(@"TLS Error: Unknown root certificate", @"");
                    break;
                }

                case errSSLCertExpired: {
                    message = NSLocalizedString(@"TLS Error: Certificate expired", @"");
                    break;
                }

                case errSSLHostNameMismatch: {
                    message = NSLocalizedString(@"TLS Error: Host name mismatch", @"");
                    break;
                }

                case errSSLBadCert: {
                    message = NSLocalizedString(@"TLS Error: Bad certificate", @"");
                    break;
                }

            }
            
            [self postError:message withIsSevere:NO];
            DDLogInfo(@"stream error, calling reconnect: %@", message);
            [self reconnect];
            
            break;
        }
        
        case NSStreamEventNone:
        {
            DDLogVerbose(@"Stream %@ event none", stream);
            break;
        }
        
        case NSStreamEventEndEncountered:
        {
            if(_disconnectInProgres)
            {
                DDLogInfo(@"Ignoring stream eof in %@: already disconnecting...", stream);
                break;
            }
            DDLogInfo(@"%@ Stream %@ encountered eof, trying to reconnect via parse queue in 1 second", [stream class], stream);
            //use a timer to make sure the incoming data was pushed *through* the rust xml parser and reached the parseQueue
            //already when pushing our reconnect block onto the parseQueue
            //this timer will only be created once on every connect cycle (and removed from our timers list on reconnect/disconnect)
            [self addTimerToCancelOnDisconnect:createTimer(1.0, (^{
                //add this to parseQueue to make sure we completely handle everything that came in before the connection was closed, before handling the close event itself
                [self->_parseQueue addOperations:@[[NSBlockOperation blockOperationWithBlock:^{
                    DDLogInfo(@"Inside parseQueue: %@ Stream %@ encountered eof, trying to reconnect", [stream class], stream);
                    [self reconnect];
                }]] waitUntilFinished:NO];
            }))];
            break;
        }
    }
}

-(void) drainInputStream
{
    uint8_t buffer[kInputChunkSize+1];      //+1 for '\0' needed for logging the received raw bytes
    NSInteger drainedBytes = 0;
    NSInteger len = 0;
    do
    {
        if(![self.iStream hasBytesAvailable])
            break;
        len = [self.iStream read:buffer maxLength:kInputChunkSize];
        DDLogDebug(@"iStream drained %ld bytes", (long)len);
        if(len > 0)
        {
            drainedBytes += len;
            buffer[len] = '\0';      //null termination for log output of raw string
            DDLogDebug(@"iStream got raw drained string '%s'", buffer);
        }
    } while(len > 0 && [self.iStream hasBytesAvailable]);
    DDLogDebug(@"iStream done draining %ld bytes", (long)drainedBytes);
}

-(void) writeFromQueue
{
    if(!_streamHasSpace)
    {
        DDLogVerbose(@"no space to write. early return from writeFromQueue().");
        return;
    }
    if(![_outputQueue count])
    {
        DDLogVerbose(@"no entries in _outputQueue. trying to send half-sent data.");
        [self writeToStream:nil];
        DDLogVerbose(@"no entries in _outputQueue. early return from writeFromQueue().");
        return;
    }
    BOOL requestAck=NO;
    NSMutableArray* queueCopy = [[NSMutableArray alloc] initWithArray:_outputQueue];
    DDLogVerbose(@"iterating _outputQueue");
    for(id entry in queueCopy)
    {
        BOOL success = NO;
        NSString* entryType = @"unknown";
        if([entry isKindOfClass:[MLXMLNode class]])
        {
            entryType = @"MLXMLNode";
            MLXMLNode* node = (MLXMLNode*)entry;
            success = [self writeToStream:node.XMLString];
            if(success)
            {
                //only react to stanzas, not nonzas
                if([node.element isEqualToString:@"iq"]
                    || [node.element isEqualToString:@"message"]
                    || [node.element isEqualToString:@"presence"]) {
                    requestAck=YES;
                }
            }
        }
        else
        {
            entryType = @"NSString";
            success = [self writeToStream:entry];
        }

        if(success)
        {
            DDLogVerbose(@"removing sent %@ entry from _outputQueue", entryType);
            [_outputQueue removeObject:entry];
        }
        else        //stop sending the remainder of the queue if the send failed (tcp output buffer full etc.)
        {
            DDLogInfo(@"could not send whole _outputQueue: tcp buffer full or connection has an error");
            break;
        }
    }
    
    //restart logintimer for new write to our stream while not logged in (don't do anything without a running timer)
    if(self.loginTimer != nil && self->_accountState < kStateLoggedIn)
        [self reinitLoginTimer];

    if(requestAck)
    {
        //adding the smacks request to the parseQueue will make sure that we send the request
        //*after* processing an incoming burst of stanzas (which is potentially causing an outgoing burst of stanzas)
        //this reduces the requests to an absolute minimum while still maintaining the rule to request an ack
        //for every stanza (e.g. until the smacks queue is empty) and not sending an ack if one is already in flight
        if(_accountState >= kStateInitStarted)
            [_parseQueue addOperations:@[[NSBlockOperation blockOperationWithBlock:^{
                [self requestSMAck:NO];
            }]] waitUntilFinished:NO];
        else
            DDLogWarn(@"no xmpp resource bound, not calling requestSMAck");
    }
    else
        DDLogVerbose(@"NOT calling requestSMAck...");
}

-(BOOL) writeToStream:(NSString*) messageOut
{
    if(!_streamHasSpace)
    {
        DDLogVerbose(@"no space to write. returning.");
        return NO;      //no space to write --> stanza has to remain in _outputQueue
    }
    if(!self.oStream)
    {
        DDLogVerbose(@"no stream to write. returning.");
        return NO;		//no stream to write --> stanza has to remain in _outputQueue and possibly get dropped later on
    }
    if(!messageOut || messageOut.length == 0)
    {
        DDLogInfo(@"tried to send empty message. returning without doing anything.");
        return YES;     //pretend we sent the empty "data"
    }
    
    //we have to use strlen to count bytes instead of utf8 codepoints
    [self.oStream write:(void*)messageOut.UTF8String maxLength:strlen((void*)messageOut.UTF8String)];
    return YES;         //write complete --> stanza has to be removed from _outputQueue
}

#pragma mark misc

-(void) enablePush
{
#if TARGET_OS_SIMULATOR
    DDLogError(@"Not registering push on the simulator!");
    [self disablePush];
#else
    NSString* pushToken = [MLXMPPManager sharedInstance].pushToken;
    NSString* selectedPushServer = [[HelperTools defaultsDB] objectForKey:@"selectedPushServer"];
    if(pushToken == nil || [pushToken length] == 0 || selectedPushServer == nil || self.accountState < kStateInitStarted)
    {
        DDLogInfo(@"NOT registering and enabling push: %@ token: %@ (accountState: %ld, supportsPush: %@)", selectedPushServer, pushToken, (long)self.accountState, bool2str([self.connectionProperties.accountDiscoFeatures containsObject:@"urn:xmpp:push:0"]));
        return;
    }
    if([MLXMPPManager sharedInstance].hasAPNSToken)
    {
        BOOL needsDeregister = false;
        // check if the currently used push server is an old server that should no longer be used
        if([[HelperTools getInvalidPushServers] objectForKey:selectedPushServer] != nil)
        {
            needsDeregister = YES;
            DDLogInfo(@"Selecting new push server because the previous is a legacy server");
            // select new pushserver
            NSString* newPushServer = [HelperTools getSelectedPushServerBasedOnLocale];
            [[HelperTools defaultsDB] setObject:newPushServer forKey:@"selectedPushServer"];
            selectedPushServer = newPushServer;
        }
        // check if the last used push server (db) matches the currently selected server
        NSString* lastUsedPushServer = [[DataLayer sharedInstance] lastUsedPushServerForAccount:self.accountID];
        if([lastUsedPushServer isEqualToString:selectedPushServer] == NO)
            [self disablePushOnOldAndAdditionalServers:lastUsedPushServer];
        else if(needsDeregister)
            [self disablePushOnOldAndAdditionalServers:nil];
        // push is now disabled on the existing server
        // enable push
        XMPPIQ* enablePushIq = [[XMPPIQ alloc] initWithType:kiqSetType];
        [enablePushIq setPushEnableWithNode:pushToken onAppserver:selectedPushServer];
        [self sendIq:enablePushIq withHandler:$newHandler(MLIQProcessor, handlePushEnabled, $ID(selectedPushServer))];
    }
    else // [MLXMPPManager sharedInstance].hasAPNSToken == NO
    {
        if([self.connectionProperties.accountDiscoFeatures containsObject:@"urn:xmpp:push:0"])
        {
            //disable push for this node
            [self disablePush];
        }
    }
#endif
}

-(void) disablePush
{
    DDLogVerbose(@"Trying to disable push on account: %@", self.accountID);
    NSString* pushToken = [[HelperTools defaultsDB] objectForKey:@"pushToken"];
    NSString* pushServer = [[DataLayer sharedInstance] lastUsedPushServerForAccount:self.accountID];
    if(pushToken == nil || pushServer == nil)
        return;
    DDLogInfo(@"DISABLING push token %@ on server %@ (accountState: %ld, supportsPush: %@)", pushToken, pushServer, (long)self.accountState, bool2str([self.connectionProperties.accountDiscoFeatures containsObject:@"urn:xmpp:push:0"]));
    XMPPIQ* disable = [[XMPPIQ alloc] initWithType:kiqSetType];
    [disable setPushDisable:pushToken onPushServer:pushServer];
    [self send:disable];
}

-(void) disablePushOnOldAndAdditionalServers:(NSString*) additionalServer
{
    // Disable push on old / legacy servers
    NSDictionary<NSString*, NSString*>* oldServers = [HelperTools getInvalidPushServers];
    for(NSString* server in oldServers)
    {
        DDLogInfo(@"Disabling push on old pushserver: %@", server);
        XMPPIQ* disable = [[XMPPIQ alloc] initWithType:kiqSetType];
        NSString* pushNode = nilExtractor([oldServers objectForKey:server]);
        //use push token if the push node is nil (e.g. for fpush based servers)
        if(pushNode == nil)
            pushNode = [MLXMPPManager sharedInstance].pushToken;
        [disable setPushDisable:pushNode onPushServer:server];
        [self send:disable];
    }
    // disable push on the last used server
    if(additionalServer != nil && [MLXMPPManager sharedInstance].pushToken != nil)
    {
        DDLogInfo(@"Disabling push on last used pushserver: %@", additionalServer);
        XMPPIQ* disable = [[XMPPIQ alloc] initWithType:kiqSetType];
        [disable setPushDisable:[MLXMPPManager sharedInstance].pushToken onPushServer:additionalServer];
        [self send:disable];
    }
    // disable push on all non selected available push servers
    NSString* selectedNewPushServer = [[HelperTools defaultsDB] objectForKey:@"selectedPushServer"];
    for(NSString* availServer in [HelperTools getAvailablePushServers])
    {
        if([availServer isEqualToString:selectedNewPushServer] == YES)
            continue;
        XMPPIQ* disable = [[XMPPIQ alloc] initWithType:kiqSetType];
        [disable setPushDisable:[MLXMPPManager sharedInstance].pushToken onPushServer:availServer];
        [self send:disable];
    }
}

-(void) updateIqHandlerTimeouts
{
    //only handle iq timeouts while the parseQueue is almost empty
    //(a long backlog in the parse queue could trigger spurious iq timeouts for iqs we already received an answer to, but didn't process it yet)
    if([_parseQueue operationCount] > 4 || _accountState < kStateInitStarted || !_catchupDone)
        return;
    
    //isaCloud: this runs every second for every account, even while the app is about to be suspended, and a write transaction
    //that is open when iOS suspends the app gets it killed (0xdead10cc): don't open one when there is nothing to do
    //(a frozen parse queue means the app or appex is freezing; the timeouts will continue once it is unfrozen)
    if([self parseQueueFrozen])
        return;
    //isaCloud: C32, no new timeout transaction once the shutdown started (before the accounts are disconnected, not only after the freeze)
    if([HelperTools isaCloudShuttingDown])
        return;
    BOOL hasIqHandlers = NO;
    @synchronized(self->_iqHandlers) {
        hasIqHandlers = self->_iqHandlers.count > 0;
    }
    if(!hasIqHandlers && ![[DataLayer sharedInstance] hasIdleTimersForAccount:self.accountID])
        return;

    //isaCloud: C32, the lock lets the shutdown wait for this transaction (see isaCloudBeginShutdownAndWaitForTimeouts)
    NSLock* lock = isaCloudTimeoutsLock();
    [lock lock];
    @try {
    //isaCloud: C32, the shutdown may have started while this call was waiting for the lock
    if([HelperTools isaCloudShuttingDown])
        return;
    [[DataLayer sharedInstance] createTransaction:^{
        //update iq handlers
        BOOL stateUpdated = NO;
        @synchronized(self->_iqHandlers) {
            //we are NOT mutating on iteration here, because we use dispatchAsyncOnReceiveQueue to handle timeouts
            NSMutableArray* idsToRemove = [NSMutableArray new];
            for(NSString* iqid in self->_iqHandlers)
            {
                //decrement handler timeout every second and check if it landed below zero --> trigger a fake iq error to handle timeout
                //this makes sure a freeze/killed app doesn't immediately trigger timeouts once the app is restarted, as it would be with timestamp based timeouts
                //doing it this way makes sure the incoming iq result has a chance to be processed even in a freeze/kill scenario
                self->_iqHandlers[iqid][@"timeout"] = @([self->_iqHandlers[iqid][@"timeout"] doubleValue] - 1.0);
                if([self->_iqHandlers[iqid][@"timeout"] doubleValue] < 0.0)
                {
                    DDLogWarn(@"%@: Timeout of handler triggered: %@", self->_logtag, self->_iqHandlers[iqid]);
                    //only force save state after calling a handler
                    //(timeout changes that don't make it to disk only extend the timeout by a few seconds but don't have any negative sideeffect)
                    stateUpdated = YES;
                    
                    //fake xmpp stanza error to make timeout handling transparent without the need for invalidation handler
                    //we need to fake the from, too (no from means own bare jid)
                    XMPPIQ* errorIq = [[XMPPIQ alloc] initAsErrorTo:self->_iqHandlers[iqid][@"iq"]];
                    errorIq.to = self.connectionProperties.identity.fullJid;
                    if([self->_iqHandlers[iqid][@"iq"] to] != nil)
                        errorIq.from = [self->_iqHandlers[iqid][@"iq"] to];
                    else
                        errorIq.from = self.connectionProperties.identity.jid;
                    [errorIq addChildNode:[[MLXMLNode alloc] initWithElement:@"error" withAttributes:@{@"type": @"wait"} andChildren:@[
                        [[MLXMLNode alloc] initWithElement:@"remote-server-timeout" andNamespace:@"urn:ietf:params:xml:ns:xmpp-stanzas"],
                        [[MLXMLNode alloc] initWithElement:@"text" andNamespace:@"urn:ietf:params:xml:ns:xmpp-stanzas" withAttributes:@{} andChildren:@[] andData:[NSString stringWithFormat:@"No response in %d seconds", (int)IQ_TIMEOUT]],
                    ] andData:nil]];
                    
                    //make sure our fake error iq is handled inside the receiveQueue
                    //extract this from _iqHandlers to make sure we only handle iqs that didn't get handled in the meantime
                    NSMutableDictionary* iqHandler = self->_iqHandlers[iqid];
                    [idsToRemove addObject:iqid];
                    if(iqHandler)
                    {
                        //do a real async dispatch, not an automatic sync one because we are in the same queue
                        [self->_receiveQueue addOperations:@[[NSBlockOperation blockOperationWithBlock:^{
                            //make sure these handlers are called inside a db write transaction just like receiving a real error iq
                            //--> don't create a deadlock with 2 threads waiting for db write transaction and synchronized iqhandlers
                            //    in opposite order
                            [[DataLayer sharedInstance] createTransaction:^{
                                DDLogDebug(@"Calling iq handler with faked error iq: %@", errorIq);
                                if(iqHandler[@"handler"] != nil)
                                    $call(iqHandler[@"handler"], $ID(account, self), $ID(iqNode, errorIq));
                                else if(iqHandler[@"errorHandler"] != nil)
                                    ((monal_iq_handler_t) iqHandler[@"errorHandler"])(errorIq);
                            }];
                        }]] waitUntilFinished:NO];
                    }
                    else
                        DDLogError(@"%@: iq handler for '%@' vanished while switching to receive queue", self->_logtag, iqid);
                }
            }
            //now delete iqs marked for deletion
            for(NSString* iqid in idsToRemove)
                [self->_iqHandlers removeObjectForKey:iqid];
        }
        
        //update idle timers, too
        BOOL idleHandlerCalled = [[DataLayer sharedInstance] decrementIdleTimersForAccount:self];
        
        //make sure all state is persisted as soon as possible (we could have called handlers and we don't want to execute them twice!)
        //we also don't want to loose any state change that may have been triggered by the handler of some idle timer
        if(stateUpdated || idleHandlerCalled)
            [self persistState];
    }];
    } @finally {
        [lock unlock];
    }
}

-(void) delayIncomingMessageStanzasForArchiveJid:(NSString*) archiveJid
{
    self.inCatchup[archiveJid] = @YES;      //catchup not done and replay not finished
}

-(void) delayIncomingMessageStanzaUntilCatchupDone:(XMPPMessage*) originalParsedStanza
{
    NSString* archiveJid = self.connectionProperties.identity.jid;
    if([[originalParsedStanza findFirst:@"/@type"] isEqualToString:@"groupchat"])
        archiveJid = originalParsedStanza.fromUser;
    
    [[DataLayer sharedInstance] addDelayedMessageStanza:originalParsedStanza forArchiveJid:archiveJid andAccountID:self.accountID];
}

//this method is needed to not have a retain cycle (happens when using a block instead of this method in mamFinishedFor:)
-(void) _handleInternalMamFinishedFor:(NSString*) archiveJid
{
    if(self.accountState < kStateInitStarted)
    {
        DDLogWarn(@"Aborting delayed replay because not >= kStateInitStarted anymore! Remaining stanzas will be kept in DB and be handled after next smacks reconnect.");
        return;
    }
    
    [MLNotificationQueue queueNotificationsInBlock:^{
        DDLogVerbose(@"Creating db transaction for delayed stanza handling of jid %@", archiveJid);
        [[DataLayer sharedInstance] createTransaction:^{
            //don't write data to our tcp stream while inside this db transaction (all effects to the outside world should be transactional, too)
            [self freezeSendQueue];
            //pick the next delayed message stanza (will return nil if there isn't any left)
            MLXMLNode* delayedStanza = [[DataLayer sharedInstance] getNextDelayedMessageStanzaForArchiveJid:archiveJid andAccountID:self.accountID];
            [self logIncomingStanza:delayedStanza withPrefix:@"Got delayed stanza" andLoglevel:DDLogFlagDebug];
            if(delayedStanza == nil)
            {
                DDLogInfo(@"Catchup finished for jid %@", archiveJid);
                [self.inCatchup removeObjectForKey:archiveJid];     //catchup done and replay finished
                
                //handle cached mds data for this jid
                if(self->_mdsData[archiveJid] != nil)
                    [self handleMdsData:self->_mdsData[archiveJid] forJid:archiveJid];
                
                //handle old mamFinished code as soon as all delayed messages have been processed
                //we need to wait for all delayed messages because at least omemo needs the pep headline messages coming in during mam catchup
                if([self.connectionProperties.identity.jid isEqualToString:archiveJid])
                {
                    if(!self->_catchupDone)
                    {
                        DDLogVerbose(@"Now posting kMonalFinishedCatchup notification");
                        [self handleFinishedCatchup];
                    }
                }
                
                [self logCatchupStats];
            }
            else
            {
                //now *really* process delayed message stanza
                [self processInput:delayedStanza withDelayedReplay:YES];
                
                [self logIncomingStanza:delayedStanza withPrefix:@"Delayed Stanza finished processing" andLoglevel:DDLogFlagDebug];
                
                //add async processing of next delayed message stanza to receiveQueue
                //the async dispatching makes it possible to abort the replay by pushing a disconnect block etc. onto the receieve queue
                //and makes sure we process every delayed stanza in its own receive queue operation and its own db transaction
                [self->_receiveQueue addOperations:@[[NSBlockOperation blockOperationWithBlock:^{
                    [self _handleInternalMamFinishedFor:archiveJid];
                }]] waitUntilFinished:NO];
            }
        }];
        DDLogVerbose(@"Transaction for delayed stanza handling for jid %@ ended", archiveJid);
        [self unfreezeSendQueue];      //this will flush all stanzas added inside the db transaction and now waiting in the send queue
    } onQueue:@"delayedStanzaReplay"];
    [self persistState];        //make sure to persist all state changes triggered by the events in the notification queue
}

-(void) mamFinishedFor:(NSString*) archiveJid
{
    //we should be already in the receive queue, but just to make sure (sync dispatch will do nothing if we already are in the right queue)
    [self dispatchOnReceiveQueue:^{
        self.inCatchup[archiveJid] = @NO;       //catchup done, but replay not finished
        //handle delayed message stanzas delivered while the mam catchup was in progress
        //the first call and all subsequent self-invocations are handled by dispatching it async to the receiveQueue
        //the async dispatching makes it possible to abort the replay by pushing a disconnect block etc. onto the receieve queue
        //and makes sure we process every delayed stanza in its own receive queue operation and its own db transaction
        [self->_receiveQueue addOperations:@[[NSBlockOperation blockOperationWithBlock:^{
            [self _handleInternalMamFinishedFor:archiveJid];
        }]] waitUntilFinished:NO];
    }];
}

-(void) initCatchupStats
{
    self->_catchupStanzaCounter = 0;
    self->_catchupStartTime = [NSDate date];
}

-(void) logCatchupStats
{
    if(self->_catchupStartTime != nil)
    {
        NSDate* now = [NSDate date];
        DDLogInfo(@"%lu mam catchups running: Handled %u stanzas in %f seconds (%f stanzas per second)...", (unsigned long)self.inCatchup.count, self->_catchupStanzaCounter, [now timeIntervalSinceDate:self->_catchupStartTime], self->_catchupStanzaCounter / [now timeIntervalSinceDate:self->_catchupStartTime]);
    }
}

-(void) handleFinishedCatchup
{
    self->_catchupDone = YES;
    [self->_connectTiming mark:@"catchup"];     //isaCloud: medição
    [HelperTools isaCloudSpin:@"%@ catchup done (smacks=%@), parseQueue=%lu", self->_logtag, bool2str(self.connectionProperties.supportsSM3), (unsigned long)[self->_parseQueue operationCount]];
    self.isDoingFullReconnect = !self.connectionProperties.supportsSM3;
    
    //log catchup statistics
    [self logCatchupStats];
    
    //call all reconnection handlers and clear them afterwards
    @synchronized(_reconnectionHandlers) {
        NSArray* handlers = [_reconnectionHandlers copy];
        [_reconnectionHandlers removeAllObjects];
        for(MLHandler* handler in handlers)
            $call(handler, $ID(account, self));
    }
    [self persistState];

    //isaCloud circles: the list of our circles, after login and the roster (docs/contrato-circulos.md, section 4)
    [self isaCloudRefreshCircles];

    _accountState = kStateCatchupDone;
    //don't queue this notification because it should be handled INLINE inside the receive queue
    [[NSNotificationCenter defaultCenter] postNotificationName:kMonalFinishedCatchup object:self userInfo:nil];
    [self accountStatusChanged];
}

-(void) updateMdsData:(NSDictionary*) mdsData
{
    for(NSString* jid in mdsData)
    {
        //update cached data
        _mdsData[jid] = mdsData[jid];
        
        //handle mds update directly, if not in catchup for this jid
        //everything else will be handled once the catchup is finished
        NSString* catchupJid = self.connectionProperties.identity.jid;
        if([[DataLayer sharedInstance] isBuddyMuc:jid forAccount:self.accountID])
            catchupJid = jid;
        if(self.inCatchup[catchupJid] == nil && _mdsData[jid] != nil)
            [self handleMdsData:_mdsData[jid] forJid:jid];
    }
}

-(void) handleMdsData:(MLXMLNode*) data forJid:(NSString*) jid
{
    NSString* stanzaId = [data findFirst:@"{urn:xmpp:mds:displayed:0}displayed/{urn:xmpp:sid:0}stanza-id@id"];
    NSString* by = [data findFirst:@"{urn:xmpp:mds:displayed:0}displayed/{urn:xmpp:sid:0}stanza-id@by"];
    DDLogInfo(@"Got mds displayed element for chat %@ by %@: %@", jid, by, stanzaId);
    
    if([[DataLayer sharedInstance] isBuddyMuc:jid forAccount:self.accountID])
    {
        if(![jid isEqualToString:by])
        {
            DDLogWarn(@"Mds stanza-id by not equal to muc jid, ignoring!");
            return;
        }
        
        //NSString* ownNick = [[DataLayer sharedInstance] ownNickNameforMuc:jid forAccount:self.accountID]
        NSArray* unread = [[DataLayer sharedInstance] markMessagesAsReadForBuddy:jid andAccount:self.accountID tillStanzaId:stanzaId wasOutgoing:NO];
        DDLogDebug(@"Muc marked as read: %@", unread);
        
        //remove notifications of all remotely read messages (indicated by sending a display marker)
        [[MLNotificationQueue currentQueue] postNotificationName:kMonalDisplayedMessagesNotice object:self userInfo:@{@"messagesArray":unread}];
        
        //update unread count in active chats list
        [[MLNotificationQueue currentQueue] postNotificationName:kMonalContactRefresh object:self userInfo:@{
            @"contact": [MLContact createContactFromJid:jid andAccountID:self.accountID]
        }];
    }
    else
    {
        if(![self.connectionProperties.identity.jid isEqualToString:by])
        {
            DDLogWarn(@"Mds stanza-id by not equal to own bare jid, ignoring!");
            return;
        }
        
        NSArray* unread = [[DataLayer sharedInstance] markMessagesAsReadForBuddy:jid andAccount:self.accountID tillStanzaId:stanzaId wasOutgoing:NO];
        DDLogDebug(@"1:1 marked as read: %@", unread);
        
        //remove notifications of all remotely read messages (indicated by sending a display marker)
        [[MLNotificationQueue currentQueue] postNotificationName:kMonalDisplayedMessagesNotice object:self userInfo:@{@"messagesArray":unread}];
        
        //update unread count in active chats list
        [[MLNotificationQueue currentQueue] postNotificationName:kMonalContactRefresh object:self userInfo:@{
            @"contact": [MLContact createContactFromJid:jid andAccountID:self.accountID]
        }];
    }
}

-(void) addMessageToMamPageArray:(NSDictionary*) messageDictionary
{
    @synchronized(_mamPageArrays) {
        if(!_mamPageArrays[[messageDictionary[@"outerMessageNode"] findFirst:@"{urn:xmpp:mam:2}result@queryid"]])
            _mamPageArrays[[messageDictionary[@"outerMessageNode"] findFirst:@"{urn:xmpp:mam:2}result@queryid"]] = [NSMutableArray new];
        [_mamPageArrays[[messageDictionary[@"outerMessageNode"] findFirst:@"{urn:xmpp:mam:2}result@queryid"]] addObject:messageDictionary];
    }
}

-(NSMutableArray*) getOrderedMamPageFor:(NSString*) mamQueryId
{
    NSMutableArray* array;
    @synchronized(_mamPageArrays) {
        if(_mamPageArrays[mamQueryId] == nil)
            return [NSMutableArray new];       //return empty array if nothing can be found (after app crash etc.)
        array = _mamPageArrays[mamQueryId];
        [_mamPageArrays removeObjectForKey:mamQueryId];
    }
    return array;
}

-(void) publishMDSMarkerForMessage:(MLMessage*) msg
{
    NSString* max_items = @"255";       //fallback for servers not supporting "max"
    if(self.connectionProperties.supportsPubSubMax)
        max_items = @"max";
    [self.pubsub publishItem:[[MLXMLNode alloc] initWithElement:@"item" withAttributes:@{kId: msg.buddyName} andChildren:@[
        [[MLXMLNode alloc] initWithElement:@"displayed" andNamespace:@"urn:xmpp:mds:displayed:0" withAttributes:@{} andChildren:@[
            [[MLXMLNode alloc] initWithElement:@"stanza-id" andNamespace:@"urn:xmpp:sid:0" withAttributes:@{
                @"by": msg.isMuc ? msg.buddyName : self.connectionProperties.identity.jid,
                @"id": msg.stanzaId,
            } andChildren:@[] andData:nil]
        ] andData:nil]
    ] andData:nil] onNode:@"urn:xmpp:mds:displayed:0" withConfigOptions:@{
        @"pubsub#persist_items": @"true",
        @"pubsub#access_model": @"whitelist",
        @"pubsub#max_items": max_items,
        @"pubsub#send_last_published_item": @"never",
    }];
}

-(void) sendDisplayMarkerForMessages:(NSArray<MLMessage*>*) unread
{
    //ignore empty arrays
    if(unread.count == 0)
        return;
    
    //send displayed marker for last unread message *marked as wanting chat markers* (XEP-0333)
    MLMessage* lastMarkableMessage = nil;
    for(MLMessage* msg in unread)
        if(msg.displayMarkerWanted)
            lastMarkableMessage = msg;
    
    //last unread message used for mds
    MLMessage* lastUnreadMessage = [unread lastObject];
    
    if(![[HelperTools defaultsDB] boolForKey:@"SendDisplayedMarkers"])
    {
        DDLogVerbose(@"Not sending chat marker, configured to not do so...");
        [self publishMDSMarkerForMessage:lastUnreadMessage];      //always publish mds marker
        return;
    }
    
    //don't send chatmarkers in channels (all messages have the same muc attributes, randomly pick the last one)
    if(lastUnreadMessage.isMuc && [kMucTypeChannel isEqualToString:lastUnreadMessage.mucType])
    {
        DDLogVerbose(@"Not sending XEP-0333 chat marker in channel...");
        [self publishMDSMarkerForMessage:lastUnreadMessage];      //always publish mds marker
        return;
    }
    
    //all messages have the same contact, randomly pick the last one
    MLContact* contact = [MLContact createContactFromJid:lastUnreadMessage.buddyName andAccountID:lastUnreadMessage.accountID];
    //don't send chatmarkers to 1:1 chats with users in our contact list that did not subscribe us (e.g. are not allowed to see us)
    if(!contact.isMuc && !contact.isSubscribedFrom)
    {
        DDLogVerbose(@"Not sending chat marker, we are not subscribed from this contact...");
        [self publishMDSMarkerForMessage:lastUnreadMessage];      //always publish mds marker
        return;
    }
    
    //only send chatmarkers if requested by contact
    BOOL assistedMDS = [self.connectionProperties.accountDiscoFeatures containsObject:@"urn:xmpp:mds:server-assist:0"] && lastMarkableMessage == lastUnreadMessage;
    if(lastMarkableMessage != nil)
    {
        XMPPMessage* displayedNode = [[XMPPMessage alloc] initToContact:contact];
        [displayedNode setDisplayed:lastMarkableMessage.isMuc && lastMarkableMessage.stanzaId != nil ? lastMarkableMessage.stanzaId : lastMarkableMessage.messageId];
        if(assistedMDS)
            [displayedNode setMDSDisplayed:lastMarkableMessage.stanzaId withStanzaIdBy:(lastMarkableMessage.isMuc ? lastMarkableMessage.buddyName : self.connectionProperties.identity.jid)];
        [displayedNode setStoreHint];
        DDLogVerbose(@"Sending display marker: %@", displayedNode);
        [self send:displayedNode];
    }
    
    //send mds if not already done by server using mds-assist
    if(!assistedMDS)
        [self publishMDSMarkerForMessage:lastUnreadMessage];      //always publish mds marker
}

-(void) removeFromServerWithCompletion:(void (^)(NSString* _Nullable error)) completion
{
    XMPPIQ* remove = [[XMPPIQ alloc] initWithType:kiqSetType];
    [remove addChildNode:[[MLXMLNode alloc] initWithElement:@"query" andNamespace:@"jabber:iq:register" withAttributes:@{} andChildren:@[
        [[MLXMLNode alloc] initWithElement:@"remove"]
    ] andData:nil]];
    [self sendIq:remove withResponseHandler:^(XMPPIQ* result) {
        //disconnect account and throw away everything waiting to be processed
        //(for example the stream close coming from the server after removing the account on the server)
        [self disconnect:YES];  //this disconnect is needed to not show spurious errors on delete (technically the explicitLogout is not needed, but it doesn't hurt either)
        [[MLXMPPManager sharedInstance] removeAccountForAccountID:self.accountID];
        completion(nil);        //signal success to UI
    } andErrorHandler:^(XMPPIQ* error) {
        if(error != nil)        //don't report iq invalidation on disconnect as error
        {
            NSString* errorStr = [HelperTools extractXMPPError:error withDescription:NSLocalizedString(@"Server does not support account removal", @"")];
            completion(errorStr);   //signal error to UI
        }
    }];
}

-(void) markCapsQueryCompleteFor:(NSString*) ver
{
    [_runningCapsQueries removeObject:ver];
}

-(void) publishRosterName:(NSString* _Nullable) rosterName
{
    DDLogInfo(@"Publishing own nickname: '%@'", rosterName);
    if(!rosterName || !rosterName.length)
        [self.pubsub deleteNode:@"http://jabber.org/protocol/nick" andHandler:$newHandler(MLPubSubProcessor, rosterNameDeleted)];
    else
        [self.pubsub publishItem:
            [[MLXMLNode alloc] initWithElement:@"item" withAttributes:@{@"id": @"current"} andChildren:@[
                [[MLXMLNode alloc] initWithElement:@"nick" andNamespace:@"http://jabber.org/protocol/nick" withAttributes:@{} andChildren:@[] andData:rosterName]
            ] andData:nil]
        onNode:@"http://jabber.org/protocol/nick" withConfigOptions:@{
            @"pubsub#persist_items": @"true",
            @"pubsub#access_model": @"presence"
        } andHandler:$newHandler(MLPubSubProcessor, rosterNamePublished)];
}

-(void) publishAvatar:(UIImage*) image
{
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
        if(!image)
        {
            DDLogInfo(@"Retracting own avatar image");
            [self.pubsub deleteNode:@"urn:xmpp:avatar:metadata" andHandler:$newHandler(MLPubSubProcessor, avatarDeleted)];
            [self.pubsub deleteNode:@"urn:xmpp:avatar:data" andHandler:$newHandler(MLPubSubProcessor, avatarDeleted)];
            //publish empty metadata node, as per XEP-0084
            [self.pubsub publishItem:
                [[MLXMLNode alloc] initWithElement:@"item" withAttributes:@{} andChildren:@[
                    [[MLXMLNode alloc] initWithElement:@"metadata" andNamespace:@"urn:xmpp:avatar:metadata" withAttributes:@{} andChildren:@[] andData:nil]
                ] andData:nil]
            onNode:@"urn:xmpp:avatar:metadata" withConfigOptions:@{
                @"pubsub#persist_items": @"true",
                @"pubsub#access_model": [self avatarAccessModel]        //isaCloud: chosen visibility
            } andHandler:$newHandler(MLPubSubProcessor, avatarDeleted)];
        }
        else
        {
            //should work for ejabberd >= 19.02 and prosody >= 0.11
            NSData* imageData = [HelperTools resizeAvatarImage:image withCircularMask:NO toMaxBase64Size:60000];
            NSString* imageHash = [HelperTools hexadecimalString:[HelperTools sha1:imageData]];
            
            DDLogInfo(@"Publishing own avatar image with hash %@", imageHash);
            
            //publish data node (must be done *before* publishing the new metadata node)
            MLXMLNode* item = [[MLXMLNode alloc] initWithElement:@"item" withAttributes:@{@"id": imageHash} andChildren:@[
                [[MLXMLNode alloc] initWithElement:@"data" andNamespace:@"urn:xmpp:avatar:data" withAttributes:@{} andChildren:@[] andData:[HelperTools encodeBase64WithData:imageData]]
            ] andData:nil];
            
            [self.pubsub publishItem:item onNode:@"urn:xmpp:avatar:data" withConfigOptions:@{
                @"pubsub#persist_items": @"true",
                @"pubsub#access_model": [self avatarAccessModel]        //isaCloud: chosen visibility
            } andHandler:$newHandler(MLPubSubProcessor, avatarDataPublished, $ID(imageHash), $UINTEGER(imageBytesLen, imageData.length))];
        }
    });
}

//isaCloud: avatar visibility. The nick (display name) node keeps "presence" in any case.
+(NSString*) avatarPublicDefaultsKeyForAccountID:(NSNumber*) accountID
{
    return [NSString stringWithFormat:@"avatarPublic.%@", accountID];
}

-(NSString*) avatarAccessModel
{
    BOOL everybody = [[HelperTools defaultsDB] boolForKey:[[self class] avatarPublicDefaultsKeyForAccountID:self.accountID]];
    return everybody ? @"open" : @"presence";
}

-(void) applyAvatarVisibility
{
    //publishing with another access model would also reconfigure the nodes (see the precondition handling in MLPubSub), but only together
    //with a new image, and the image would be uploaded twice: this changes the nodes alone, with two small requests.
    NSString* accessModel = [self avatarAccessModel];
    DDLogInfo(@"Setting the access model of the avatar nodes to '%@'", accessModel);
    //the metadata node tells if there is an avatar on the server: if it is not there, the handler publishes the image we have (this creates the nodes)
    [self.pubsub configureNode:@"urn:xmpp:avatar:metadata" withConfigOptions:@{@"pubsub#access_model": accessModel} andHandler:$newHandler(MLPubSubProcessor, avatarVisibilityApplied)];
    [self.pubsub configureNode:@"urn:xmpp:avatar:data" withConfigOptions:@{@"pubsub#access_model": accessModel} andHandler:nil];
}

//isaCloud: reads the access model of the avatar nodes from the server, completion gets @YES (open), @NO (anything else) or NSNull (unknown: no avatar yet, error)
-(void) fetchAvatarVisibilityWithCompletion:(monal_id_block_t) completion
{
    XMPPIQ* query = [[XMPPIQ alloc] initWithType:kiqGetType];
    [query addChildNode:[[MLXMLNode alloc] initWithElement:@"pubsub" andNamespace:@"http://jabber.org/protocol/pubsub#owner" withAttributes:@{} andChildren:@[
        [[MLXMLNode alloc] initWithElement:@"configure" withAttributes:@{@"node": @"urn:xmpp:avatar:metadata"} andChildren:@[] andData:nil]
    ] andData:nil]];
    [self sendIq:query withResponseHandler:^(XMPPIQ* response) {
        XMPPDataForm* form = [response findFirst:@"{http://jabber.org/protocol/pubsub#owner}pubsub/configure/\\{http://jabber.org/protocol/pubsub#node_config}form\\"];
        NSString* model = form[@"pubsub#access_model"];
        DDLogInfo(@"Access model of the avatar metadata node: %@", model);
        completion(model != nil ? @([model isEqualToString:@"open"]) : (id)NSNull.null);
    } andErrorHandler:^(XMPPIQ* error) {
        DDLogWarn(@"Could not read the access model of the avatar metadata node: %@", error);
        completion(NSNull.null);
    }];
}

-(void) publishStatusMessage:(NSString*) message
{
    self.statusMessage = message;
    [self sendPresence];
}

-(AnyPromise*) pingPushserver
{
    NSString* selectedPushServer = [[HelperTools defaultsDB] objectForKey:@"selectedPushServer"];
    XMPPIQ* ping = [[XMPPIQ alloc] initWithType:kiqGetType to:selectedPushServer];
    [ping setPing];
    return [self sendIq:ping withErrorDescription:@"Ping error"];
}

-(NSString*) description
{
    return [NSString stringWithFormat:@"%@[%@]: %@", self.accountID, _internalID, self.connectionProperties.identity.jid];
}

@end
