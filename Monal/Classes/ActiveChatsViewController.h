//
//  ActiveChatsViewController.h
//  Monal
//
//  Created by Anurodh Pokharel on 6/14/13.
//
//

#import <UIKit/UIKit.h>
#import <monalxmpp/MLConstants.h>
#import <monalxmpp/MLContact.h>
#import <monalxmpp/MLCall.h>
#import <DZNEmptyDataSet/UIScrollView+EmptyDataSet.h>

NS_ASSUME_NONNULL_BEGIN

@class UIHostingControllerWorkaround;
@class chatViewController;
@class MLCall;

@interface SizeClassWrapper: NSObject
@property (atomic) UIUserInterfaceSizeClass horizontal;
@end

@interface ActiveChatsViewController : UITableViewController  <DZNEmptyDataSetSource, DZNEmptyDataSetDelegate>

@property (nonatomic, strong) UITableView* chatListTable;
@property (nonatomic, weak) IBOutlet UIBarButtonItem* settingsButton;
@property (strong, nonatomic) IBOutlet UIBarButtonItem* spinnerButton;   //isaCloud: strong, because the button is taken out of the navigation bar while nothing syncs
@property (nonatomic, weak) IBOutlet UIBarButtonItem* composeButton;
@property (nonatomic, strong) UIActivityIndicatorView* spinner;
//isaCloud: the sync indicator bar item is only in the bar while syncing (an empty bar item shows as an empty circle on iOS 26+)
-(void) setSyncIndicatorVisible:(BOOL) visible;
//isaCloud: the small pulsing pink dot after the "Chats" title while the accounts connect or catch up (see MonalAppDelegate isaCloudCatchupDotTick:)
-(void) setCatchupDotVisible:(BOOL) visible;
@property (atomic, strong) SizeClassWrapper* sizeClass;
@property (atomic, readonly) chatViewController* _Nullable currentChatView;

-(void) showCallContactNotFoundAlert:(NSString*) jid;
-(void) callContact:(MLContact*) contact withUIKitSender:(_Nullable id) sender;
-(void) callContact:(MLContact*) contact withCallType:(MLCallType) callType;
-(void) presentAccountPickerForContacts:(NSArray<MLContact*>*) contacts andCallType:(MLCallType) callType;
-(void) presentCall:(MLCall*) call;
-(void) presentChatWithContact:(MLContact* _Nullable) contact;
-(void) presentChatWithContact:(MLContact* _Nullable) contact andCompletion:(monal_id_block_t _Nullable) completion;
-(void) presentSplitPlaceholder;
-(void) refreshDisplay;

//isaCloud: accounts whose chats are hidden from the chat list (the eye button in the accounts screen). Only in memory on purpose:
//it is not saved anywhere, so every launch starts with all accounts visible.
+(NSSet<NSNumber*>*) hiddenChatListAccountIDs;
+(BOOL) isChatListAccountHidden:(NSNumber*) accountID;
+(void) setChatListAccount:(NSNumber*) accountID hidden:(BOOL) hidden;

-(void) showContacts;
-(void) deleteConversation;
-(void) showSettings;
-(void) showGeneralSettings;
-(void) prependGeneralSettings;
-(void) prependOneClickRegistration;
-(void) showNotificationSettings;
-(void) showDetails;
-(void) showRegisterWithUsername:(NSString*) username onHost:(NSString*) host withToken:(NSString* _Nullable) token usingCompletion:(monal_id_block_t _Nullable) callback;
-(void) showRegisterWithUsername:(NSString*) username onHost:(NSString*) host withToken:(NSString* _Nullable) token isaCloudSupervised:(BOOL) isaCloudSupervised usingCompletion:(monal_id_block_t _Nullable) callback;
-(void) showAddContactWithJid:(NSString*) jid preauthToken:(NSString* _Nullable) preauthToken prefillAccount:(xmpp* _Nullable) account andOmemoFingerprints:(NSDictionary* _Nullable) fingerprints;
-(void) showAddContact;
-(void) sheetDismissed;

-(void) segueToIntroScreensIfNeeded;
-(void) resetViewQueue;
-(void) dismissCompleteViewChainWithAnimation:(BOOL) animation andCompletion:(monal_void_block_t _Nullable) completion;
-(void) updateSizeClass;

@end

NS_ASSUME_NONNULL_END
