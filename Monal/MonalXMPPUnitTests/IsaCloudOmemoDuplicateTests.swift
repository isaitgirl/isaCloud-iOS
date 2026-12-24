//
//  IsaCloudOmemoDuplicateTests.swift
//  MonalXMPPUnitTests
//
//  isaCloud: a message sent by an account to itself ("Notas para si mesmo") comes in two copies with the same id. The repeated copy
//  is found in the chat (no false "could not be opened" line), and the lines written by an older build are removed by migration 14,
//  only in the chat of the account's own jid.
//

import Foundation
import Testing
import monalxmpp

struct IsaCloudOmemoDuplicateTests {

    private let ownJid = "fulana@example.com"
    private let friendJid = "amiga@example.org"

    /// a database with the tables the checks read: account 1 is fulana (the own jid), account 2 is another account of this device's owner
    private func makeDatabase() -> MLSQLite {
        let path = NSTemporaryDirectory() + "omemo-duplicate-\(UUID().uuidString).sqlite"
        let db = MLSQLite.sharedInstance(forFile: path) as! MLSQLite
        db.voidWriteTransaction {
            db.executeNonQuery("CREATE TABLE account (account_id INTEGER PRIMARY KEY, username TEXT, domain TEXT);")
            db.executeNonQuery("INSERT INTO account (account_id, username, domain) VALUES (1, 'fulana', 'example.com'), (2, 'outra', 'example.org');")
            db.executeNonQuery("CREATE TABLE message_history (message_history_id INTEGER PRIMARY KEY AUTOINCREMENT, account_id INTEGER NOT NULL, buddy_name TEXT NOT NULL, inbound BOOL DEFAULT 0, messageid TEXT, message TEXT);")
        }
        return db
    }

    private func insert(_ db: MLSQLite, account: Int, buddy: String, inbound: Bool, messageId: String, text: String) {
        db.voidWriteTransaction {
            db.executeNonQuery("INSERT INTO message_history (account_id, buddy_name, inbound, messageid, message) VALUES (?, ?, ?, ?, ?);",
                               andArguments: [account, buddy, inbound ? 1 : 0, messageId, text])
        }
    }

    private func hasMessage(_ db: MLSQLite, _ ids: [String], chat: String, account: Int) -> Bool {
        return db.boolReadTransaction {
            DataLayer.isaCloudHasMessage(withId: ids, inChat: chat, onAccount: NSNumber(value: account), inDatabase: db)
        }
    }

    private func remainingIds(_ db: MLSQLite) -> String? {
        return db.idReadTransaction {
            db.executeScalar("SELECT group_concat(id) FROM (SELECT message_history_id AS id FROM message_history ORDER BY message_history_id);")
        } as? String
    }

    private func cleanUp(_ db: MLSQLite) {
        db.voidWriteTransaction {
            DataLayer.isaCloudRemoveFalseUndecryptableLines(inDatabase: db)
        }
    }

    // MARK: finding the repeated copy

    @Test("finds the message stored as sent, and the one stored as received")
    func findsSentAndReceived() {
        let db = makeDatabase()
        insert(db, account: 1, buddy: ownJid, inbound: false, messageId: "m-sent", text: "oi")
        insert(db, account: 1, buddy: ownJid, inbound: true, messageId: "m-received", text: "tudo bem")
        #expect(hasMessage(db, ["m-sent"], chat: ownJid, account: 1))
        #expect(hasMessage(db, ["m-received"], chat: ownJid, account: 1))
    }

    @Test("does not find another id, another chat, another account, or nothing to look for")
    func doesNotFindOthers() {
        let db = makeDatabase()
        insert(db, account: 1, buddy: ownJid, inbound: false, messageId: "m1", text: "oi")
        #expect(!hasMessage(db, ["outro-id"], chat: ownJid, account: 1))
        #expect(!hasMessage(db, ["m1"], chat: friendJid, account: 1))
        #expect(!hasMessage(db, ["m1"], chat: ownJid, account: 2))
        #expect(!hasMessage(db, [], chat: ownJid, account: 1))
    }

    @Test("finds the message when only the second id of the list is in the chat (a correction)")
    func findsTheReplacedId() {
        let db = makeDatabase()
        insert(db, account: 1, buddy: ownJid, inbound: false, messageId: "original", text: "oi")
        #expect(hasMessage(db, ["correcao", "original"], chat: ownJid, account: 1))
    }

    // MARK: removing the false lines

    @Test("removes the false lines of the own chat of the account, and keeps everything else")
    func removesOnlyTheFalseLinesOfTheOwnChat() {
        let db = makeDatabase()
        let undecryptable = "isaCloud-undecryptable"
        insert(db, account: 1, buddy: ownJid, inbound: true, messageId: undecryptable, text: "A message could not be opened on this device") // 1: removed
        insert(db, account: 1, buddy: friendJid, inbound: true, messageId: undecryptable, text: "A message could not be opened on this device") // 2: other person
        insert(db, account: 1, buddy: ownJid, inbound: false, messageId: "m1", text: "oi") // 3: a normal message of the own chat
        insert(db, account: 2, buddy: ownJid, inbound: true, messageId: undecryptable, text: "A message could not be opened on this device") // 4: chat with account 1's jid, but account 2
        cleanUp(db)
        #expect(remainingIds(db) == "2,3,4")
    }

    @Test("the own chat is found whatever the case of the username and the domain")
    func removesWithDifferentCase() {
        let db = makeDatabase()
        db.voidWriteTransaction {
            db.executeNonQuery("INSERT INTO account (account_id, username, domain) VALUES (3, 'Maria', 'Example.ORG');")
        }
        insert(db, account: 3, buddy: "maria@example.org", inbound: true, messageId: "isaCloud-undecryptable", text: "A message could not be opened on this device")
        insert(db, account: 3, buddy: "amiga@example.org", inbound: true, messageId: "isaCloud-undecryptable", text: "A message could not be opened on this device")
        cleanUp(db)
        #expect(remainingIds(db) == "2")
    }
}
