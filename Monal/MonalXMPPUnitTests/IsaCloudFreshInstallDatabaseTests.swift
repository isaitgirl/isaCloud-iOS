//
//  IsaCloudFreshInstallDatabaseTests.swift
//  MonalXMPPUnitTests
//
//  isaCloud: the model database of the app (Monal/sworim.sqlite) has the flag dbversion only. The row device_id was not there, so the
//  UPDATE of the start did nothing and the OMEMO identity was regenerated at every start. The flag autodecrement~message_history was not
//  there either. These checks run on a copy of the real model and on a small database.
//

import Foundation
import Testing
import monalxmpp

struct IsaCloudFreshInstallDatabaseTests {

    private let deviceA = "11111111-2222-3333-4444-555555555555"
    private let deviceB = "66666666-7777-8888-9999-AAAAAAAAAAAA"

    /// the model database of the app, in the source tree (Monal/sworim.sqlite, next to the MonalXMPPUnitTests folder)
    private var modelPath: String {
        return URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("sworim.sqlite")
            .path
    }

    /// a copy of the model in the temporary folder, opened as the app opens it. The check fails with a message if the model is missing.
    private func makeModelCopy() throws -> (MLSQLite, String) {
        try #require(FileManager.default.fileExists(atPath: modelPath), "The model database Monal/sworim.sqlite is missing at \(modelPath): these checks need it")
        let path = NSTemporaryDirectory() + "fresh-install-\(UUID().uuidString).sqlite"
        try FileManager.default.copyItem(atPath: modelPath, toPath: path)
        let db = MLSQLite.sharedInstance(forFile: path) as! MLSQLite
        return (db, path)
    }

    /// a small database with the two tables the checks read (flags and message_history), empty
    private func makeSmallDatabase() -> MLSQLite {
        let path = NSTemporaryDirectory() + "fresh-install-small-\(UUID().uuidString).sqlite"
        let db = MLSQLite.sharedInstance(forFile: path) as! MLSQLite
        db.voidWriteTransaction {
            db.executeNonQuery("CREATE TABLE flags (name VARCHAR(32) NOT NULL PRIMARY KEY, value TEXT DEFAULT NULL);")
            db.executeNonQuery("CREATE TABLE message_history (message_history_id INTEGER PRIMARY KEY AUTOINCREMENT, account_id INTEGER NOT NULL, buddy_name TEXT NOT NULL);")
        }
        return db
    }

    private func readDeviceId(_ db: MLSQLite) -> String? {
        let value = db.idReadTransaction {
            db.executeScalar("SELECT value FROM flags WHERE name='device_id';")
        }
        return value as? String
    }

    private func countDeviceIdRows(_ db: MLSQLite) -> Int {
        let count = db.idReadTransaction {
            db.executeScalar("SELECT count(*) FROM flags WHERE name='device_id';")
        }
        return (count as? NSNumber)?.intValue ?? -1
    }

    private func readAutodecrement(_ db: MLSQLite) -> Int? {
        let value = db.idReadTransaction {
            db.executeScalar("SELECT CAST(value AS INTEGER) FROM flags WHERE name='autodecrement~message_history';")
        }
        return (value as? NSNumber)?.intValue
    }

    // MARK: the model

    @Test("the model has no device_id row: the app must insert it (this is where the new OMEMO identity came from)")
    func modelHasNoDeviceId() throws {
        // If Monal ever puts the row in its model, this check will fail: then the case can be removed, the fix stays harmless
        let (db, path) = try makeModelCopy()
        defer { try? FileManager.default.removeItem(atPath: path) }
        #expect(countDeviceIdRows(db) == 0)
        #expect(readDeviceId(db) == nil)
    }

    // MARK: device_id

    @Test("the device id stored in a copy of the model is read back: the old UPDATE lost it at every start")
    func deviceIdIsKept() throws {
        let (db, path) = try makeModelCopy()
        defer { try? FileManager.default.removeItem(atPath: path) }
        db.voidWriteTransaction {
            DataLayer.isaCloudStoreDeviceId(deviceA, inDatabase: db)
        }
        #expect(readDeviceId(db) == deviceA)
    }

    @Test("storing another device id replaces the value and keeps one row")
    func deviceIdIsReplaced() throws {
        let (db, path) = try makeModelCopy()
        defer { try? FileManager.default.removeItem(atPath: path) }
        db.voidWriteTransaction {
            DataLayer.isaCloudStoreDeviceId(deviceA, inDatabase: db)
        }
        db.voidWriteTransaction {
            DataLayer.isaCloudStoreDeviceId(deviceB, inDatabase: db)
        }
        #expect(readDeviceId(db) == deviceB)
        #expect(countDeviceIdRows(db) == 1)
    }

    // MARK: autodecrement~message_history

    @Test("without history the autodecrement flag is added as 0")
    func autodecrementWithoutHistory() {
        let db = makeSmallDatabase()
        db.voidWriteTransaction {
            DataLayer.isaCloudAddMissingAutodecrementFlag(inDatabase: db)
        }
        #expect(readAutodecrement(db) == 0)
    }

    @Test("with history the autodecrement flag is the lowest message_history_id, if it is negative")
    func autodecrementWithHistory() {
        let db = makeSmallDatabase()
        db.voidWriteTransaction {
            db.executeNonQuery("INSERT INTO message_history (message_history_id, account_id, buddy_name) VALUES (-5, 1, 'amiga@example.org'), (-2, 1, 'amiga@example.org');")
        }
        db.voidWriteTransaction {
            DataLayer.isaCloudAddMissingAutodecrementFlag(inDatabase: db)
        }
        #expect(readAutodecrement(db) == -5)
    }

    @Test("an existing autodecrement flag is kept")
    func autodecrementExistingIsKept() {
        let db = makeSmallDatabase()
        db.voidWriteTransaction {
            db.executeNonQuery("INSERT INTO flags (name, value) VALUES ('autodecrement~message_history', '-7');")
            db.executeNonQuery("INSERT INTO message_history (message_history_id, account_id, buddy_name) VALUES (-3, 1, 'amiga@example.org');")
        }
        db.voidWriteTransaction {
            DataLayer.isaCloudAddMissingAutodecrementFlag(inDatabase: db)
        }
        #expect(readAutodecrement(db) == -7)
    }
}
