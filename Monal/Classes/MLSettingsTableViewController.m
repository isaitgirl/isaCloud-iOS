//
//  MLSettingsTableViewController.m
//  Monal
//
//  Created by Anurodh Pokharel on 12/26/17.
//  Copyright © 2017 Monal.im. All rights reserved.
//

#import "MLSettingsTableViewController.h"
#import <monalxmpp/monalxmpp-Swift.h>
#import "MLWebViewController.h"
#import "MLSwitchCell.h"
#import <monalxmpp/HelperTools.h>
#import <monalxmpp/DataLayer.h>
#import <monalxmpp/MLXMPPManager.h>
#import "XMPPEdit.h"
#import "MonalAppDelegate.h"
#import "ActiveChatsViewController.h"
#import <Monal-Swift.h>

@import SafariServices;

enum kSettingSection {
    kSettingSectionAccounts,
    kSettingSectionApp,
    kSettingSectionSupport,
    kSettingSectionAbout,
    kSettingSectionCount
};

enum SettingsAccountRows {
    QuickSettingsRow,
    SettingsAccountRowsCnt
};

enum SettingsAppRows {
    GeneralSettingsRow,
    SoundsRow,
    ImportMonalRow,     //isaCloud: bring the history of Monal over (user-facing; the debug screen has the same flow)
    SettingsAppRowsCnt
};

enum SettingsSupportRow {
    EmailRow,
    OpenFAQRow,
    SettingsSupportRowCnt
};

enum SettingsAboutRows {
    OpenSourceRow,
    PrivacyRow,
    AboutRow,
    IsaCloudNewsRow,        //isaCloud: "Novidades do isaCloud" (every release, see IsaCloudChangelogAll)
    LogRow,                 //isaCloud: "Logs and diagnostics" (always shown, the advanced options stay hidden, see DebugView)
    VersionRow,
    SettingsAboutRowsCnt
};

//this will hold all disabled rows of all enums (this is needed because the code below still references these rows)
enum DummySettingsRows {
    DummySettingsRowsBegin = 100,
    //isaCloud: "Submit A Bug" opened the issues of the Monal repository and "Rate Monal" the Monal page of the App Store:
    //both are hidden until isaCloud has its own bug tracker and its own App Store page
    SubmitABugRow,
    RateMonalRow,
};

@interface MLSettingsTableViewController () {
    int _tappedVersionInfo;
}

@property (nonatomic, strong) NSArray* sections;
@property (nonatomic, strong) NSArray* accountRows;
@property (nonatomic, strong) NSArray* appRows;
@property (nonatomic, strong) NSArray* supportRows;
@property (nonatomic, strong) NSDateFormatter* uptimeFormatter;

@property (nonatomic, strong) NSIndexPath* selected;

@end

@implementation MLSettingsTableViewController 


-(IBAction) close:(id) sender
{
    _tappedVersionInfo = 0;
    [self dismissViewControllerAnimated:YES completion:nil];
}

-(void) viewDidLoad
{
    [super viewDidLoad];
    [self setupAccountsView];
    // isaCloud: the first screen is titled with the app name, a little larger than the default inline title
    self.navigationItem.title = @"isaCloud";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    UILabel* titleLabel = [UILabel new];
    titleLabel.text = @"isaCloud";
    titleLabel.font = [UIFont systemFontOfSize:20 weight:UIFontWeightSemibold];
    [titleLabel sizeToFit];
    self.navigationItem.titleView = titleLabel;

    [self.tableView registerNib:[UINib nibWithNibName:@"MLSwitchCell" bundle:[NSBundle mainBundle]] forCellReuseIdentifier:@"AccountCell"];

    self.splitViewController.preferredDisplayMode = UISplitViewControllerDisplayModeOneBesideSecondary;
#if !TARGET_OS_MACCATALYST
    self.splitViewController.primaryBackgroundStyle = UISplitViewControllerBackgroundStyleSidebar;
#endif
}

-(void) viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];
    [self refreshAccountList];
    //isaCloud fediverse: asks once the links of the accounts whose state is not known yet (the rows are redrawn when they arrive)
    [FediverseLauncher refreshLinkStates];

    _tappedVersionInfo = 0;
    self.selected = nil;
    
    [self presentSplitPlaceholder];
}

-(void) viewWillDisappear:(BOOL) animated
{
    [super viewWillDisappear:animated];
    [((MonalAppDelegate*)UIApplication.sharedApplication.delegate).activeChats sheetDismissed];
}

-(void) presentSplitPlaceholder
{
    // only show placeholder if we use a split view
    if(!self.splitViewController.collapsed)
    {
        DDLogVerbose(@"Presenting Settings Placeholder...");
        UIViewController* detailsViewController = [[SwiftuiInterface new] makeViewWithName:@"ChatPlaceholder"];
        [self showDetailViewController:detailsViewController sender:self];
    }
}

#pragma mark - key commands

-(BOOL) canBecomeFirstResponder
{
    return YES;
}

-(NSArray<UIKeyCommand*>*) keyCommands
{
    return @[[UIKeyCommand keyCommandWithInput:UIKeyInputEscape modifierFlags:0 action:@selector(close:)]];
}

#pragma mark - Table view data source

-(NSInteger) numberOfSectionsInTableView:(UITableView*) tableView
{
    return kSettingSectionCount;
}

-(NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
    switch(section)
    {
        //isaCloud supervision: with a supervised account on the device, "Add Account" is not shown (rule B)
        case kSettingSectionAccounts: return [self getAccountNum] + ([IsaCloudSupervision hasSupervisedAccount] ? 0 : SettingsAccountRowsCnt);
        case kSettingSectionApp: return SettingsAppRowsCnt;
        case kSettingSectionSupport: return SettingsSupportRowCnt;
        case kSettingSectionAbout: return SettingsAboutRowsCnt;
        default:
            unreachable();
    }
    return 0;
}

-(void) prepareForSegue:(UIStoryboardSegue*) segue sender:(id) sender
{
    if([segue.identifier isEqualToString:@"showOpenSource"])
    {
        UINavigationController* nav = (UINavigationController*) segue.destinationViewController;
        MLWebViewController* web = (MLWebViewController*) nav.topViewController;

        NSBundle* mainBundle = [NSBundle mainBundle];
        NSString* myFile = [mainBundle pathForResource: @"opensource" ofType: @"html"];

        [web initViewWithUrl:[NSURL fileURLWithPath:myFile]];
    }
    else if([segue.identifier isEqualToString:@"showAbout"])
    {
        UINavigationController* nav = (UINavigationController*) segue.destinationViewController;
        MLWebViewController* web = (MLWebViewController*) nav.topViewController;

        [web initViewWithUrl:[NSURL URLWithString:@"https://isacloud.com.br"]];
    }
    else if([segue.identifier isEqualToString:@"showPrivacy"])
    {
        UINavigationController* nav = (UINavigationController*) segue.destinationViewController;
        MLWebViewController* web = (MLWebViewController*) nav.topViewController;

        [web initViewWithUrl:[NSURL URLWithString:@"https://isacloud.com.br/politica-de-privacidade.html"]];
    }
    else if([segue.identifier isEqualToString:@"showBug"])
    {
        UINavigationController* nav = (UINavigationController*) segue.destinationViewController;
        MLWebViewController* web = (MLWebViewController*) nav.topViewController;

        [web initViewWithUrl:[NSURL URLWithString:@"https://github.com/monal-im/Monal/issues"]];
    }
    else if([segue.identifier isEqualToString:@"showFAQ"])
    {
        UINavigationController* nav = (UINavigationController*) segue.destinationViewController;
        MLWebViewController* web = (MLWebViewController*) nav.topViewController;

        [web initViewWithUrl:[NSURL URLWithString:@"https://isacloud.com.br/faq.html"]];
    }
    else if([segue.identifier isEqualToString:@"editXMPP"])
    {
        XMPPEdit* editor = (XMPPEdit*) segue.destinationViewController.childViewControllers.firstObject; // segue.destinationViewController;

        if(self.selected && self.selected.row >= (int) [self getAccountNum])
        {
            editor.accountID = [NSNumber numberWithInt:-1];
        }
        else
        {
            MLAssert(self.selected != nil, @"self.selected must not be nil");
            editor.originIndex = self.selected;
            editor.accountID = [self getAccountIDByIndex:self.selected.row];
        }
    }
}

-(UITableViewCell*) tableView:(UITableView*) tableView cellForRowAtIndexPath:(NSIndexPath*) indexPath
{
    MLSwitchCell* cell = [tableView dequeueReusableCellWithIdentifier:@"AccountCell" forIndexPath:indexPath];
    //isaCloud fediverse: a reused cell must not keep the label of an account (VoiceOver read the address of an account in other rows)
    cell.accessibilityLabel = nil;
    switch((int)indexPath.section)
    {
        case kSettingSectionAccounts: {
            if(indexPath.row < (int) [self getAccountNum])
            {
                // User selected an account
                [self initContactCell:cell forAccNo:indexPath.row];
            }
            else
            {
                MLAssert(indexPath.row - [self getAccountNum] < SettingsAccountRowsCnt, @"Tried to tap onto a row meant to be for a concrete account, not for quick or advanced settings");
                
                // User selected one of the 'add account' promts
                switch(indexPath.row - [self getAccountNum]) {
                    case QuickSettingsRow:
                        [cell initTapCell:NSLocalizedString(@"Add Account", @"")];
                        break;
                    default:
                        unreachable();
                }
            }
            break;
        }
        case kSettingSectionApp: {
            switch(indexPath.row) {
                case GeneralSettingsRow:
                    [cell initTapCell:NSLocalizedString(@"General Settings", @"")];
                    break;
                case SoundsRow:
                    [cell initTapCell:NSLocalizedString(@"Sounds", @"")];
                    break;
                case ImportMonalRow:
                    [cell initTapCell:NSLocalizedString(@"Import from Monal", @"")];
                    break;
                default:
                    unreachable();
            }
            break;
        }
        case kSettingSectionSupport: {
            switch(indexPath.row) {
                case EmailRow:
                    [cell initTapCell:NSLocalizedString(@"Email Support", @"")];
                    break;
                case SubmitABugRow:
                    [cell initTapCell:NSLocalizedString(@"Submit A Bug", @"")];
                    break;
                case OpenFAQRow:
                    [cell initTapCell:NSLocalizedString(@"Frequently Asked Questions", @"")];
                    break;
                default:
                    unreachable();
            }
            break;
        }
        case kSettingSectionAbout: {
            switch(indexPath.row) {
                case RateMonalRow: {
                    [cell initTapCell:NSLocalizedString(@"Rate Monal", @"")];
                    break;
                }
                case OpenSourceRow: {
                    [cell initTapCell:NSLocalizedString(@"Open Source", @"")];
                    break;
                }
                case PrivacyRow: {
                    [cell initTapCell:NSLocalizedString(@"Privacy", @"")];
                    break;
                }
                case AboutRow: {
                    [cell initTapCell:NSLocalizedString(@"About", @"")];
                    break;
                }
                case IsaCloudNewsRow: {
                    [cell initTapCell:NSLocalizedString(@"isaCloud news", @"")];
                    break;
                }
                //isaCloud: the logs and the diagnostics are one row above the version, in debug and release builds
                case LogRow: {
                    [cell initTapCell:NSLocalizedString(@"Logs and diagnostics", @"")];
                    break;
                }
                case VersionRow: {
                    [cell initCell:NSLocalizedString(@"Version", @"") withLabel:[HelperTools appBuildVersionInfoFor:MLVersionTypeIQ]];
                    break;
                }
                default: {
                    unreachable();
                }
            }
            break;
        }
        default:
            unreachable();
    }
    return cell;
}

//isaCloud: the sections look like the ones of the SwiftUI settings screens (inset cards, headers in mixed case, vertically centered);
//the accounts list has no header at all
-(CGFloat) tableView:(UITableView*) tableView heightForHeaderInSection:(NSInteger) section
{
    if(section == kSettingSectionAccounts)
        return 12;
    return 44;
}

-(UIView*) tableView:(UITableView*) tableView viewForHeaderInSection:(NSInteger) section
{
    NSString* title = [self tableView:tableView titleForHeaderInSection:section];
    if(title == nil)
        return nil;
    UIView* header = [UIView new];
    UILabel* label = [UILabel new];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.text = title;
    //semibold like the headers of the SwiftUI settings screens, and it grows with the text size of the system
    label.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleTitle3] scaledFontForFont:[UIFont systemFontOfSize:20 weight:UIFontWeightSemibold]];
    label.textColor = [UIColor secondaryLabelColor];
    label.adjustsFontForContentSizeCategory = YES;
    [header addSubview:label];
    [NSLayoutConstraint activateConstraints:@[
        [label.leadingAnchor constraintEqualToAnchor:header.layoutMarginsGuide.leadingAnchor constant:4],
        [label.trailingAnchor constraintEqualToAnchor:header.layoutMarginsGuide.trailingAnchor],
        [label.centerYAnchor constraintEqualToAnchor:header.centerYAnchor constant:2],
    ]];
    return header;
}

-(NSString*) tableView:(UITableView*) tableView titleForHeaderInSection:(NSInteger) section
{
    switch(section) {
        case kSettingSectionAccounts:
            return nil;             //isaCloud: the accounts list starts directly, without a section heading
        case kSettingSectionApp:
            return NSLocalizedString(@"App", @"");
        case kSettingSectionSupport:
            return NSLocalizedString(@"Support", @"");
        case kSettingSectionAbout:
            return NSLocalizedString(@"About", @"");
        default:
            unreachable();
    }
    return nil;     //needed to make the compiler happy
}

-(void)tableView:(UITableView*) tableView didSelectRowAtIndexPath:(NSIndexPath*) indexPath
{
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    switch(indexPath.section)
    {
        case kSettingSectionAccounts: {
            self.selected = indexPath;
            if(indexPath.row < (int) [self getAccountNum])
                [self performSegueWithIdentifier:@"editXMPP" sender:self];
            else
            {
                switch(indexPath.row - [self getAccountNum]) {
                    case QuickSettingsRow: {
                        UIViewController* loginView = [[SwiftuiInterface new] makeViewWithName:@"LogIn"];
                        [self showDetailViewController:loginView sender:self];
                        break;
                    }
                    default:
                        unreachable();
                }
            }
            break;
        }
        case kSettingSectionApp: {
            switch(indexPath.row) {
                    
                case GeneralSettingsRow: {
                    UIViewController* privacyViewController = [[SwiftuiInterface new] makeViewWithName:@"GeneralSettings"];
                    [self showDetailViewController:privacyViewController sender:self];
                    break;
                }
                case SoundsRow:
                    [self performSegueWithIdentifier:@"showSounds" sender:self];
                    break;
                case ImportMonalRow: {
                    UIViewController* importViewController = [[SwiftuiInterface new] makeImportFromMonal];
                    [self.navigationController pushViewController:importViewController animated:YES];
                    break;
                }
                default:
                    unreachable();
            }
            break;
        }
        case kSettingSectionSupport: {
            switch(indexPath.row) {
                case EmailRow:
                    [self composeMail];
                    break;
                case SubmitABugRow:
                    [self performSegueWithIdentifier:@"showBug" sender:self];
                    break;
                case OpenFAQRow:
                    [self performSegueWithIdentifier:@"showFAQ" sender:self];
                    break;
                default:
                    unreachable();
            }
            break;
        }
        case kSettingSectionAbout: {
            switch(indexPath.row) {
                case RateMonalRow:
#if TARGET_OS_MACCATALYST
                    [self openStoreProductViewControllerWithITunesItemIdentifier:1637078500];
#else
                    [self openStoreProductViewControllerWithITunesItemIdentifier:317711500];
#endif
                    break;
                case OpenSourceRow:
                    [self performSegueWithIdentifier:@"showOpenSource" sender:self];
                    break;
                case PrivacyRow:
                    [self performSegueWithIdentifier:@"showPrivacy" sender:self];
                    break;
                case AboutRow:
                    [self performSegueWithIdentifier:@"showAbout" sender:self];
                    break;
                case IsaCloudNewsRow: {
                    //isaCloud: pushed like the import screen, with every release of the changelog
                    UIViewController* newsViewController = [[SwiftuiInterface new] makeViewWithName:@"IsaCloudChangelogAll"];
                    [self.navigationController pushViewController:newsViewController animated:YES];
                    break;
                }
                case LogRow:{
                    UIViewController* logView = [[SwiftuiInterface new] makeViewWithName:@"DebugView"];
                    [self showDetailViewController:logView sender:self];
                    break;
                }
                case VersionRow: {
                    //isaCloud: 17 taps unlock the advanced options of the debug screen, in debug builds too (the .dev build tests the same way)
                    if(![[HelperTools defaultsDB] boolForKey:@"showLogInSettings"])
                    {
                        if(_tappedVersionInfo >= 16)
                        {
                            [[HelperTools defaultsDB] setBool:YES forKey:@"showLogInSettings"];
                            [tableView reloadData];
                            UIAlertController* alert = [UIAlertController alertControllerWithTitle:NSLocalizedString(@"Advanced options unlocked", @"isaCloud: shown when the 17th tap on the version unlocks the advanced debug options") message:nil preferredStyle:UIAlertControllerStyleAlert];
                            [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"OK", @"") style:UIAlertActionStyleDefault handler:nil]];
                            [self presentViewController:alert animated:YES completion:nil];
                        }
                        else
                            _tappedVersionInfo++;
                    }
                    UIPasteboard* pastboard = UIPasteboard.generalPasteboard;
                    pastboard.string = [HelperTools appBuildVersionInfoFor:MLVersionTypeIQ];
                    break;
                }
                default:
                    unreachable();
            }
            break;
        }
        default:
            unreachable();
    }
}

-(void) openLink:(NSString *) link
{
    NSURL* url = [NSURL URLWithString:link];
    
    if ([url.scheme isEqualToString:@"http"] || [url.scheme isEqualToString:@"https"]) {
        SFSafariViewController* safariView = [[ SFSafariViewController alloc] initWithURL:url];
        [self presentViewController:safariView animated:YES completion:nil];
    }
}

#pragma mark - Actions


-(void) openStoreProductViewControllerWithITunesItemIdentifier:(NSInteger) iTunesItemIdentifier {
    SKStoreProductViewController *storeViewController = [SKStoreProductViewController new];
    
    storeViewController.delegate = self;
    
    NSNumber* identifier = [NSNumber numberWithInteger:iTunesItemIdentifier];
    //, @"action":@"write-review"
    NSDictionary* parameters = @{ SKStoreProductParameterITunesItemIdentifier:identifier};
    
    [storeViewController loadProductWithParameters:parameters
                                   completionBlock:^(BOOL result, NSError *error) {
                                       if (result)
                                           [self presentViewController:storeViewController
                                                              animated:YES
                                                            completion:nil];
                                       else NSLog(@"SKStoreProductViewController: %@", error);
                                   }];
    
    
}

-(void) composeMail
{
    if([MFMailComposeViewController canSendMail]) {
        MFMailComposeViewController* composeVC = [MFMailComposeViewController new];
        composeVC.mailComposeDelegate = self;
        [composeVC setToRecipients:@[@"sysadmin@isacloud.cc"]];
        [self presentViewController:composeVC animated:YES completion:nil];
    }
    else
    {
        UIAlertController* messageAlert = [UIAlertController alertControllerWithTitle:NSLocalizedString(@"Error", @"") message:NSLocalizedString(@"There is no configured email account. Please email sysadmin@isacloud.cc .", @"") preferredStyle:UIAlertControllerStyleAlert];
        UIAlertAction* closeAction = [UIAlertAction actionWithTitle:NSLocalizedString(@"Close", @"") style:UIAlertActionStyleCancel handler:^(UIAlertAction* action __unused) {
        }];
        [messageAlert addAction:closeAction];
        
        [self presentViewController:messageAlert animated:YES completion:nil];
    }
    
}

#pragma mark - Message ui delegate
- (void)mailComposeController:(MFMailComposeViewController *)controller
          didFinishWithResult:(MFMailComposeResult)result
                        error:(NSError *)error
{
    [controller dismissViewControllerAnimated:YES completion:nil];
}


#pragma mark - SKStoreProductViewControllerDelegate

-(void)productViewControllerDidFinish:(SKStoreProductViewController *)viewController {
    [viewController dismissViewControllerAnimated:YES completion:nil];
}
@end
