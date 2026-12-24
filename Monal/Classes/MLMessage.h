//
//  MLMessage.h
//  Monal
//
//  Created by Anurodh Pokharel on 11/27/19.
//  Copyright © 2019 Monal.im. All rights reserved.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@protocol MLContactProtocol;
@class xmpp;
@class MLContact;
@class MLReactionsEntry;
@class MLFiletransferInfo;

/**
 message object intended to be passed around and eventually used to render
 */
@interface MLMessage : NSObject <NSSecureCoding>

+(MLMessage*) createMessageFromHistoryID:(NSNumber*) historyID;
//isaCloud: C40, nil when the row is gone (e.g. moved by the muc-light gap fill) instead of the MLAssert of createMessageFromHistoryID:
+(MLMessage* _Nullable) isaCloudOptionalMessageFromHistoryID:(NSNumber* _Nullable) historyID;
+(NSArray<MLMessage*>*) createMessagesFromHistoryIDs:(NSArray<NSNumber*>*) historyIDs;
+(MLMessage*) createNewStatusMessageForContact:(MLContact*) contact withText:(NSString*) text;
-(void) deleteLocally;

+(BOOL) supportsSecureCoding;

@property (readonly) NSString* id;     //for Identifiable protocol

/**
 account number in the database should be an integer
 */
@property (nonatomic, copy) NSNumber* accountID;

/**
  jid of the contact that this msg corresponds to
 */
@property (nonatomic, copy) NSString* buddyName;

/**
  indicating if the message was send from buddyName
 */
@property (nonatomic, assign) BOOL inbound;

/**
 The message's local  unique identifier
 */
@property (nonatomic, copy) NSString* messageId;

/**
 The id for the message as provided by the xmpp server
 */
@property (nonatomic, copy) NSString* _Nullable stanzaId;

/**
The of the message in the DB , should be int
 */
@property (nonatomic, copy) NSNumber* messageDBId;

/**
 Actual sender will differ from the "from" when in a group chat
 */
@property (nonatomic, copy) NSString* actualFrom;
@property (nonatomic, readonly) BOOL isMuc;
@property (nonatomic, readonly) NSString* contactDisplayName;

@property (nonatomic, copy) NSString* messageType;
@property (nonatomic, readonly) NSString* mucType;
@property (nonatomic, copy) NSString* _Nullable participantJid;
@property (nonatomic, copy) NSString* _Nullable occupantId;

@property (nonatomic, readonly) MLFiletransferInfo* fileInfo;

@property (nonatomic, copy) NSString* messageText;

@property (atomic, copy) NSArray<MLReactionsEntry*>* reactions;     //isaCloud C53: atomic, the chat list reads it in the background too

@property (nonatomic, assign) BOOL retracted;

/**
 Sometimes a message is deleted from the db, but its MLMessage instance remains in memory
 e.g. when a filetransfer message is deleted while its file is being downloaded.
 This property allows handling thoses cases properly.
 */
@property (nonatomic, assign) BOOL deletedLocally;

//TODO: remove, once our old chatview gets removed
@property (nonatomic, copy) NSURL* url;

/**
 path to preview image for image type
 */
@property (nonatomic, copy) NSURL* _Nullable previewImage;
@property (nonatomic, copy) NSString* _Nullable previewText;

@property (nonatomic, copy) NSDate* timestamp;

/*
 usually used to indicate if the message was  encrypted on the wire, not in this payload
 */
@property (nonatomic, assign) BOOL encrypted;

/*
 whether the text was acked by the server
 */
@property (nonatomic, assign) BOOL hasBeenSent;

/*
 Whether a message was recieved by the device on the other end
 */
@property (nonatomic, assign) BOOL hasBeenReceived;
@property (nonatomic, assign) BOOL hasBeenDisplayed;

/**
 values only set if in a response the message was marked as error.
 if hasBeenReceived is true, these should be ignored
 */
@property (nonatomic, copy) NSString* _Nullable errorType;
@property (nonatomic, copy) NSString* _Nullable errorReason;

/*
 the message has not been marked as read in the db
 */
@property (nonatomic, assign) BOOL unread;
@property (nonatomic, assign) BOOL displayMarkerWanted;
//isaCloud: the message is a sticker (XEP-0449 marker, column isacloud_sticker): it is shown without a bubble
@property (nonatomic, assign) BOOL isSticker;
//isaCloud: the id of the message this one replies to, whatever its type (element urn:xmpp:reply:0, or urn:isacloud:quote:0 for a photo, a GIF or a sticker; column isacloud_quote_id)
@property (nonatomic, copy) NSString* _Nullable quotedMessageId;
//isaCloud: a poll message (urn:fluux:poll:0, column isacloud_poll): the JSON of its definition, decoded by PollDefinition (Polls.swift). nil if it is not a poll
@property (nonatomic, copy) NSString* _Nullable poll;
//isaCloud: the <poll-closed> carried by a closing message (column isacloud_poll_closed), as JSON, decoded by PollClosedInfo (Polls.swift)
@property (nonatomic, copy) NSString* _Nullable pollClosed;
//isaCloud: when the poll message was closed by its creator (column isacloud_poll_closed_at). nil while the poll is open
@property (nonatomic, copy) NSDate* _Nullable pollClosedAt;

@property (nonatomic, readonly) xmpp* _Nullable account;
@property (nonatomic, readonly) id<MLContactProtocol> contact;
@property (nonatomic, readonly) MLContact* chatContact;

-(BOOL) isEqualToContact:(id<MLContactProtocol>) contact;
-(BOOL) isEqualToMessage:(MLMessage*) message;
-(BOOL) isEqual:(id _Nullable) object;

@property (strong, readonly) NSString* description;

@end

NS_ASSUME_NONNULL_END
