//
//  MLChannelContact.h
//  monalxmpp
//
//  Created by Thilo Molitor on 03.12.25.
//  Copyright © 2025 monal-im.org. All rights reserved.
//

#import <monalxmpp/MLContactProtocol.h>

#ifndef MLChannelContact_h
#define MLChannelContact_h

NS_ASSUME_NONNULL_BEGIN

@interface MLChannelContact : NSObject <NSSecureCoding, MLContactProtocol>

+(MLChannelContact*) createChannelContactFromOccupantId:(NSString*) occupantId withNick:(NSString*) nick inMuc:(MLContact*) mucContact;

@property (atomic, readonly) NSString* nick;        //isaCloud C53: atomic, read by the chat list in the background too
@property (nonatomic, readonly) NSString* occupantId;
@property (nonatomic, readonly) MLContact* mucContact;

//isaCloud C53: the avatar with the initials of the nick, generated once per nick; safe to call from any thread
-(UIImage*) isaCloudInitialsAvatar;

@end

NS_ASSUME_NONNULL_END

#endif /* MLChannelContact_h */
