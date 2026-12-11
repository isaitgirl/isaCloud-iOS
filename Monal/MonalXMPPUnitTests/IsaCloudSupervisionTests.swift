//
//  IsaCloudSupervisionTests.swift
//  MonalXMPPUnitTests
//
//  The single supervised account: rule A (a supervised account only goes into a device without accounts) and rule B (a device with a
//  supervised account takes no other account). Disabled accounts count, so they are in the numbers the rules get.
//

import Testing

struct IsaCloudSupervisionTests {

    @Test("an empty device takes a supervised account (rule A allows it)")
    func emptyDeviceTakesSupervised() {
        #expect(IsaCloudSupervisionRules.refusal(accountCount: 0, hasSupervised: false, newIsSupervised: true) == .allowed)
    }

    @Test("an empty device takes a free account")
    func emptyDeviceTakesFree() {
        #expect(IsaCloudSupervisionRules.refusal(accountCount: 0, hasSupervised: false, newIsSupervised: false) == .allowed)
    }

    @Test("a free account on the device refuses a supervised one (rule A)")
    func freeAccountRefusesSupervised() {
        #expect(IsaCloudSupervisionRules.refusal(accountCount: 1, hasSupervised: false, newIsSupervised: true) == .supervisedNeedsEmptyDevice)
        #expect(IsaCloudSupervisionRules.refusal(accountCount: 3, hasSupervised: false, newIsSupervised: true) == .supervisedNeedsEmptyDevice)
    }

    @Test("a free account is allowed while there is no supervised one")
    func freeAccountsCoexist() {
        #expect(IsaCloudSupervisionRules.refusal(accountCount: 2, hasSupervised: false, newIsSupervised: false) == .allowed)
    }

    @Test("a supervised account refuses any other account (rule B)")
    func supervisedRefusesFree() {
        #expect(IsaCloudSupervisionRules.refusal(accountCount: 1, hasSupervised: true, newIsSupervised: false) == .deviceHasSupervised)
    }

    @Test("a supervised account refuses another supervised one (rule A comes first)")
    func supervisedRefusesSupervised() {
        #expect(IsaCloudSupervisionRules.refusal(accountCount: 1, hasSupervised: true, newIsSupervised: true) == .supervisedNeedsEmptyDevice)
    }

    @Test("a disabled supervised account still refuses a free account")
    func disabledSupervisedCounts() {
        #expect(IsaCloudSupervisionRules.refusal(accountCount: 1, hasSupervised: true, newIsSupervised: false) == .deviceHasSupervised)
    }

    @Test("a disabled free account still refuses a supervised one")
    func disabledFreeCounts() {
        #expect(IsaCloudSupervisionRules.refusal(accountCount: 1, hasSupervised: false, newIsSupervised: true) == .supervisedNeedsEmptyDevice)
    }

    @Test("the marker turns on when the cache says supervised and the marker is off")
    func markerTurnsOn() {
        #expect(IsaCloudSupervisionRules.markerChange(serverSupportsSupervision: true, markerIsSet: false, cacheSaysSupervised: true) == .turnOn)
    }

    @Test("the marker turns off when the supervision was removed on the server (cache no longer says so)")
    func markerTurnsOff() {
        #expect(IsaCloudSupervisionRules.markerChange(serverSupportsSupervision: true, markerIsSet: true, cacheSaysSupervised: false) == .turnOff)
    }

    @Test("the marker stays when it already agrees with the cache")
    func markerAgreesWithCache() {
        #expect(IsaCloudSupervisionRules.markerChange(serverSupportsSupervision: true, markerIsSet: true, cacheSaysSupervised: true) == .unchanged)
        #expect(IsaCloudSupervisionRules.markerChange(serverSupportsSupervision: true, markerIsSet: false, cacheSaysSupervised: false) == .unchanged)
    }

    @Test("a server without the feature never changes the marker (no turn on, no turn off)")
    func serverWithoutFeatureKeepsMarker() {
        #expect(IsaCloudSupervisionRules.markerChange(serverSupportsSupervision: false, markerIsSet: true, cacheSaysSupervised: false) == .unchanged)
        #expect(IsaCloudSupervisionRules.markerChange(serverSupportsSupervision: false, markerIsSet: false, cacheSaysSupervised: true) == .unchanged)
    }

    @Test("the deletion needs the username typed, and the case and the spaces at the ends do not count")
    func deleteConfirmation() {
        #expect(IsaCloudSupervisionRules.deleteConfirmationMatches(typed: "bia", username: "bia"))
        #expect(IsaCloudSupervisionRules.deleteConfirmationMatches(typed: " Bia ", username: "bia"))
        #expect(IsaCloudSupervisionRules.deleteConfirmationMatches(typed: "BIA", username: "bia"))
        #expect(!IsaCloudSupervisionRules.deleteConfirmationMatches(typed: "bia@isacloud.im", username: "bia"))
        #expect(!IsaCloudSupervisionRules.deleteConfirmationMatches(typed: "bi", username: "bia"))
        #expect(!IsaCloudSupervisionRules.deleteConfirmationMatches(typed: "", username: "bia"))
        #expect(!IsaCloudSupervisionRules.deleteConfirmationMatches(typed: "", username: ""))
    }
}
