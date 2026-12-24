//
//  IsaCloudAvatarRaceTests.swift
//  MonalXMPPUnitTests
//
//  isaCloud C53: the avatar of a channel participant is read by the main thread and by the background comparison of the
//  chat list at the same time. Without the lock these tests end in EXC_BAD_ACCESS or give different images.
//

import Testing
import UIKit
@testable import monalxmpp

@Suite(.serialized) struct IsaCloudAvatarRaceTests {

    @Test func firstReadsFromManyThreadsGiveTheSameImage() {
        for round in 0..<60 {
            let contact = MLChannelContact()
            contact.setValue("Ana \(round)", forKey: "nick")
            let lock = NSLock()
            var images: [ObjectIdentifier] = []
            var kept: [UIImage] = []
            DispatchQueue.concurrentPerform(iterations: 8) { _ in
                let image = contact.isaCloudInitialsAvatar()
                lock.lock()
                images.append(ObjectIdentifier(image))
                kept.append(image)
                lock.unlock()
            }
            #expect(Set(images).count == 1)
            #expect(kept.count == 8)
        }
    }

    @Test func colorsFromManyThreadsAreSafe() {
        DispatchQueue.concurrentPerform(iterations: 4000) { index in
            let jid = "canal@example.com/pessoa\(index % 1000)"
            #expect(HelperTools.generateColor(fromJid: jid) == HelperTools.generateColor(fromJid: jid))
        }
    }

    @Test func readsWhileTheNickChangesAreSafe() {
        let contact = MLChannelContact()
        contact.setValue("Ana", forKey: "nick")
        DispatchQueue.concurrentPerform(iterations: 800) { index in
            if index % 4 == 0 {
                contact.setValue(index % 8 == 0 ? "Ana" : "Bia", forKey: "nick")
            }
            #expect(contact.isaCloudInitialsAvatar().size.width == 200)
        }
    }
}
