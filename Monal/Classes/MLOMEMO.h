//
//  MLOMEMO.h
//  Monal
//
//  Created by Friedrich Altheide on 21.06.20.
//  Copyright © 2020 Monal.im. All rights reserved.
//

#import <Foundation/Foundation.h>
#import <monalxmpp/OmemoState.h>
#import <monalxmpp/MLSignalStore.h>

NS_ASSUME_NONNULL_BEGIN

@class MLSignalStore;
@class SignalAddress;
@class xmpp;
@class XMPPMessage;
@class XMPPIQ;
@class MLXMLNode;

@interface MLOMEMO : NSObject
@property (nonatomic, strong) OmemoState* state;
@property (nonatomic) unsigned long openBundleFetchCnt;
@property (nonatomic) unsigned long closedBundleFetchCnt;

-(MLOMEMO*) initWithAccount:(xmpp*) account;
-(void) activate;

/*
 * encrypting / decrypting messages
 */
-(MLXMLNode* _Nullable) encryptString:(NSString* _Nullable) message toDeviceids:(NSDictionary<NSString*, NSSet<NSNumber*>*>*) contactDeviceMap;
//isaCloud: NO when the message must not be sent: it has a text, the destination has known devices and none of them got a key
//(e.g. right after our own OMEMO identity changed and there's no session yet); the message node is left without an envelope then
-(BOOL) encryptMessage:(XMPPMessage*) messageNode withMessage:(NSString* _Nullable) message toContact:(NSString*) toContact;
//isaCloud: keys of an envelope from encryptString:toDeviceids: for devices not in ownDevices (the ones in ownDevices go to keysForOwnDevices)
+(NSUInteger) isaCloudCountKeysInEnvelope:(MLXMLNode*) envelope ownDevices:(NSSet<NSNumber*>*) ownDevices keysForOwnDevices:(NSUInteger* _Nullable) keysForOwnDevices;
-(NSString* _Nullable) decryptOmemoEnvelope:(MLXMLNode*) envelope forSenderJid:(NSString*) senderJid inMuc:(NSString* _Nullable) mucJid andReturnErrorString:(BOOL) returnErrorString;
-(NSString* _Nullable) decryptMessage:(XMPPMessage*) messageNode withMucParticipantJid:(NSString* _Nullable) mucParticipantJid;
//isaCloud: decrypts an old message loaded from the archive (scrolling back) without touching the session; nil when it can't be decrypted
-(NSString* _Nullable) isaCloudDecryptHistoryMessage:(XMPPMessage*) messageNode withMucParticipantJid:(NSString* _Nullable) mucParticipantJid;
//isaCloud: a live message: same repair as decryptMessage:, but never an error text; nil when it can't be decrypted
//isDuplicate is set to YES only when the message was already decrypted before (the same message came as a second copy, e.g. a carbon and the direct delivery)
-(NSString* _Nullable) isaCloudDecryptLiveMessage:(XMPPMessage*) messageNode withMucParticipantJid:(NSString* _Nullable) mucParticipantJid isDuplicate:(BOOL* _Nullable) isDuplicate;

-(NSSet<NSNumber*>*) knownDevicesForAddressName:(NSString*) addressName;
-(NSSet<NSNumber*>*) knownDevicesForAddressName:(NSString*) addressName withRemovedDevices:(BOOL) removed;
-(BOOL) isTrustedIdentity:(SignalAddress*)address identityKey:(NSData*) identityKey;
-(void) addIdentityManually:(SignalAddress*) address identityKey:(NSData* _Nonnull) identityKey;
-(void) updateTrust:(BOOL) trust forAddress:(SignalAddress*) address;
-(NSNumber*) getTrustLevel:(SignalAddress*) address identityKey:(NSData*)identityKey;
-(BOOL) isExplicitlyTrusted:(NSString*) jid;
-(NSDate*) getLastSuccessfulDecryptTime:(SignalAddress*) address;
-(NSDate* _Nullable) getRemovedFromDevicelistTime:(SignalAddress* _Nonnull) address;
-(NSNumber* _Nullable) getTrustLevelForJid:(NSString*) jid andDeviceId:(NSNumber*) deviceid;
-(NSData*) getIdentityForAddress:(SignalAddress*) address;
-(BOOL) isSessionBrokenForJid:(NSString*) jid andDeviceId:(NSNumber*) rid;
-(void) deleteDeviceForSource:(NSString*) source andRid:(NSNumber*) rid;
-(void) forceDeleteDeviceForSource:(NSString*) source andRid:(NSNumber*) rid;

-(void) subscribeAndFetchDevicelistIfNoSessionExistsForJid:(NSString*) buddyJid;
-(void) checkIfSessionIsStillNeeded:(NSString*) buddyJid isMuc:(BOOL) isMuc;
-(NSNumber*) getDeviceId;
//isaCloud: removes all own devices from the devicelist except this one (returns how many were removed) and the current own device count
-(NSUInteger) isaCloudClearOtherOwnDevices;
-(NSUInteger) isaCloudOwnDeviceCount;
//isaCloud: fetches the devicelist of a jid (used for reports@, which is not a contact: the crash report sender needs it before encrypting)
-(void) queryOMEMODevices:(NSString*) jid withSubscribe:(BOOL) subscribe;
//isaCloud: last devicelist fetch error of a jid ("access", "notFound", "other") or nil if the last fetch succeeded (in memory only)
-(NSString* _Nullable) lastDevicelistFetchErrorForJid:(NSString*) jid;

-(void) untrustAllDevicesFrom:(NSString*) jid;

//debug button in contactdetails ui
-(void) clearAllSessionsForJid:(NSString*) jid;
@end

NS_ASSUME_NONNULL_END
