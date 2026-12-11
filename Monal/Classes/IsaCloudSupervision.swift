//
//  IsaCloudSupervision.swift
//  monalxmpp
//
//  isaCloud supervision: which accounts are supervised, and the checks of the single supervised account
//  (docs/plano-restricoes-conta-supervisionada-ios.md, sections 0, 1 and 2). An account is supervised when its marker
//  (isacloud_supervised, set at the registration through the invite link) is on, or when the circles cache lists our own jid as supervised.
//  After every successful read of the circles the marker follows the server (turned on or off, see syncSupervisionMarker).
//  Before the first read the marker alone decides. Objective-C screens use this class.
//

import Foundation

@objc public class IsaCloudSupervision: NSObject {

    //isaCloud supervision: the marker of the account or the circles cache (our own jid, as supervised)
    @objc public static func isSupervised(accountID: NSNumber) -> Bool {
        if DataLayer.sharedInstance().isaCloudIsSupervised(forAccount: accountID) {
            return true
        }
        return cacheSaysSupervised(accountID: accountID)
    }

    //isaCloud supervision: true when any account of the list (disabled ones too) is supervised
    @objc public static func hasSupervisedAccount() -> Bool {
        return accountIDs(enabledOnly: false).contains { isSupervised(accountID: $0) }
    }

    //isaCloud supervision: there is an enabled account and every enabled account is supervised (for the screens that do not pick an account)
    @objc public static func allEnabledSupervised() -> Bool {
        let enabled = accountIDs(enabledOnly: true)
        return !enabled.isEmpty && enabled.allSatisfy { isSupervised(accountID: $0) }
    }

    //isaCloud supervision: how many accounts the device has (disabled ones count)
    @objc public static func accountCount() -> Int {
        return accountIDs(enabledOnly: false).count
    }

    //isaCloud supervision: nil when a new account can be added; otherwise the text the person reads why not (rules A and B)
    @objc public static func canAddAccount(supervised: Bool) -> String? {
        let ids = accountIDs(enabledOnly: false)
        let hasSupervised = ids.contains { isSupervised(accountID: $0) }
        switch IsaCloudSupervisionRules.refusal(accountCount: ids.count, hasSupervised: hasSupervised, newIsSupervised: supervised) {
        case .allowed:
            return nil
        case .supervisedNeedsEmptyDevice:
            return NSLocalizedString("This device already has an account. The supervised account has to be the only one on the device — delete the other account or use another device.", comment: "isaCloud supervision: a supervised account can not be added to a device that has an account")
        case .deviceHasSupervised:
            return NSLocalizedString("This device has a supervised account and does not accept other accounts.", comment: "isaCloud supervision: no other account can be added to a device with a supervised account")
        }
    }

    //isaCloud supervision: called after every successful read of the circles. The marker follows the server: it is turned on when the cache says
    //our own account is supervised (a link without the parameter, for example) and turned off when the cache does not say so (the supervision was removed).
    //A server without the feature leaves the marker alone. Writes only when the value changes.
    @objc public static func syncSupervisionMarker(accountID: NSNumber, serverSupportsSupervision: Bool) {
        let dataLayer = DataLayer.sharedInstance()
        let change = IsaCloudSupervisionRules.markerChange(
            serverSupportsSupervision: serverSupportsSupervision,
            markerIsSet: dataLayer.isaCloudIsSupervised(forAccount: accountID),
            cacheSaysSupervised: cacheSaysSupervised(accountID: accountID))
        switch change {
        case .unchanged:
            return
        case .turnOn:
            DDLogInfo("isaCloud supervision: account \(accountID) is supervised according to the circles cache, marking it")
            dataLayer.isaCloudSetSupervised(true, forAccount: accountID)
        case .turnOff:
            DDLogInfo("isaCloud supervision: account \(accountID) is no longer supervised according to the circles cache, clearing the marker")
            dataLayer.isaCloudSetSupervised(false, forAccount: accountID)
        }
    }

    //isaCloud supervision: enabled supervised accounts that have not seen the "Before you chat" reminder yet
    @objc public static func enabledSupervisedAccountIDsWithPendingTips() -> [NSNumber] {
        let dataLayer = DataLayer.sharedInstance()
        return accountIDs(enabledOnly: true).filter { accountID in
            isSupervised(accountID: accountID) && !dataLayer.isaCloudSafetyTipsSeen(forAccount: accountID)
        }
    }

    //isaCloud supervision: the person tapped "Understood" in the reminder of the account
    @objc public static func markSafetyTipsSeen(accountID: NSNumber) {
        DataLayer.sharedInstance().isaCloudSetSafetyTipsSeen(true, forAccount: accountID)
    }

    //isaCloud supervision: texts of the reminder "Before you chat" (the alert is built by the screens)
    @objc public static var safetyTipsTitle: String {
        return NSLocalizedString("Before you chat", comment: "isaCloud supervision: title of the safety reminder of a supervised account")
    }

    @objc public static var safetyTipsMessage: String {
        return NSLocalizedString("Only talk to people you know. Don't send your address, your school, passwords or photos you wouldn't show your family. If someone makes you uncomfortable, tell the person responsible for your account.", comment: "isaCloud supervision: body of the safety reminder of a supervised account")
    }

    @objc public static var understoodTitle: String {
        return NSLocalizedString("Understood", comment: "isaCloud supervision: the only button of the safety reminder")
    }

    //isaCloud supervision: the circles cache lists our own jid (username@domain) as a supervised member
    private static func cacheSaysSupervised(accountID: NSNumber) -> Bool {
        let dataLayer = DataLayer.sharedInstance()
        guard let details = dataLayer.details(forAccount: accountID),
              let username = details[kUsername] as? String,
              let domain = details[kDomain] as? String else {
            return false
        }
        let myJid = "\(username)@\(domain)".lowercased()
        for circle in dataLayer.isaCloudCircles(forAccount: accountID) {
            for member in (circle["members"] as? [NSDictionary]) ?? [] {
                let jid = (member["jid"] as? String)?.lowercased()
                let supervised = (member["supervised"] as? NSNumber)?.boolValue ?? false
                if jid == myJid && supervised {
                    return true
                }
            }
        }
        return false
    }

    //isaCloud supervision: the account ids of the list (or of the enabled accounts only)
    private static func accountIDs(enabledOnly: Bool) -> [NSNumber] {
        let dataLayer = DataLayer.sharedInstance()
        let rows = (enabledOnly ? dataLayer.enabledAccountList() : dataLayer.accountList()) as? [NSDictionary] ?? []
        return rows.compactMap { $0[kAccountID] as? NSNumber }
    }
}
