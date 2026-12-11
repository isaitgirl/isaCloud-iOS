//
//  IsaCloudSupervisionRules.swift
//  monalxmpp
//
//  isaCloud supervision: the pure rules of the single supervised account (docs/plano-restricoes-conta-supervisionada-ios.md, section 1).
//  Rule A: a supervised account is only added to a device without any account. Rule B: a device with a supervised account takes no other account.
//  No database here: the unit tests compile this file alone (MonalXMPPUnitTests/IsaCloudSupervisionTests.swift).
//

import Foundation

//isaCloud supervision: why a new account can not be added (the raw values are read by Objective-C too)
@objc public enum IsaCloudSupervisionRefusal: Int {
    case allowed = 0
    //rule A: a supervised account needs a device without any account
    case supervisedNeedsEmptyDevice = 1
    //rule B: the device has a supervised account, so no other account is taken
    case deviceHasSupervised = 2
}

//isaCloud supervision: what the marker must become after a successful read of the circles (the marker follows the server)
enum IsaCloudSupervisionMarkerChange: Equatable {
    case unchanged
    case turnOn
    case turnOff
}

@objc public class IsaCloudSupervisionRules: NSObject {
    //isaCloud supervision: a server without the feature leaves the marker alone; otherwise the marker equals what the circles cache says
    static func markerChange(serverSupportsSupervision: Bool, markerIsSet: Bool, cacheSaysSupervised: Bool) -> IsaCloudSupervisionMarkerChange {
        if !serverSupportsSupervision {
            return .unchanged
        }
        if cacheSaysSupervised == markerIsSet {
            return .unchanged
        }
        return cacheSaysSupervised ? .turnOn : .turnOff
    }

    //isaCloud supervision: accountCount counts every account of the list, disabled ones too; hasSupervised says if any of them is supervised
    @objc public static func refusal(accountCount: Int, hasSupervised: Bool, newIsSupervised: Bool) -> IsaCloudSupervisionRefusal {
        if newIsSupervised && accountCount > 0 {
            return .supervisedNeedsEmptyDevice
        }
        if hasSupervised {
            return .deviceHasSupervised
        }
        return .allowed
    }

    //isaCloud supervision: the guardian types the username to delete the supervised account; spaces at the ends and the case do not count
    public static func deleteConfirmationMatches(typed: String, username: String) -> Bool {
        let typedClean = typed.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return !username.isEmpty && typedClean == username.lowercased()
    }
}
