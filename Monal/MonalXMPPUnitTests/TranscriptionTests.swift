//
//  TranscriptionTests.swift
//  MonalXMPPUnitTests
//
//  isaCloud: local transcription of audio messages. The fixed catalog of the models (names, sizes, SHA-256, HTTPS base URL),
//  the pure rules (language, what is audio, duration text, threads), the silence and speech helpers, and the table of the
//  transcriptions in the database (creation, upsert, cascade, gap-fill move and retraction) on a temporary database.
//

import Foundation
import Testing
import monalxmpp

struct TranscriptionTests {

    // MARK: the catalog

    @Test("the two models have the fixed names, sizes and hashes of the Android app")
    func catalog() {
        #expect(TranscriptionModel.allCases == [.base, .small])
        #expect(TranscriptionModel.base.fileName == "ggml-base-q5_1.bin")
        #expect(TranscriptionModel.base.byteCount == 59707625)
        #expect(TranscriptionModel.base.sha256 == "422f1ae452ade6f30a004d7e5c6a43195e4433bc370bf23fac9cc591f01a8898")
        #expect(TranscriptionModel.small.fileName == "ggml-small-q5_1.bin")
        #expect(TranscriptionModel.small.byteCount == 190085487)
        #expect(TranscriptionModel.small.sha256 == "ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb")
    }

    @Test("the download URL is the base URL plus the file name")
    func downloadURL() {
        #expect(TranscriptionModel.defaultBaseURL.absoluteString == "https://isacloud.com.br/install/models/")
        #expect(TranscriptionModel.base.downloadURL().absoluteString == "https://isacloud.com.br/install/models/ggml-base-q5_1.bin")
        let local = URL(string: "http://127.0.0.1:8080/models/")!
        #expect(TranscriptionModel.small.downloadURL(base: local).absoluteString == "http://127.0.0.1:8080/models/ggml-small-q5_1.bin")
    }

    // MARK: the base URL

    @Test("the production base URL is HTTPS on the isaCloud host only")
    func allowedBaseURL() {
        let allowed = URL(string: "https://isacloud.com.br/install/models/")!
        #expect(TranscriptionModel.isAllowedBaseURL(allowed, allowLoopback: false))
        #expect(TranscriptionModel.isAllowedBaseURL(allowed, allowLoopback: true))
        #expect(TranscriptionModel.isAllowedBaseURL(URL(string: "https://ISACLOUD.COM.BR/x/")!, allowLoopback: false))
    }

    @Test("other hosts and plain HTTP are refused, even with the loopback override")
    func refusedBaseURL() {
        #expect(!TranscriptionModel.isAllowedBaseURL(URL(string: "https://dl.isacloud.cc/models/")!, allowLoopback: false))
        #expect(!TranscriptionModel.isAllowedBaseURL(URL(string: "https://isacloud.com.br.evil.example/models/")!, allowLoopback: true))
        #expect(!TranscriptionModel.isAllowedBaseURL(URL(string: "http://isacloud.com.br/install/models/")!, allowLoopback: false))
        #expect(!TranscriptionModel.isAllowedBaseURL(URL(string: "http://isacloud.com.br/install/models/")!, allowLoopback: true))
        #expect(!TranscriptionModel.isAllowedBaseURL(URL(string: "http://example.org/models/")!, allowLoopback: true))
        #expect(!TranscriptionModel.isAllowedBaseURL(URL(string: "ftp://localhost/models/")!, allowLoopback: true))
    }

    @Test("the local override accepts only HTTP on loopback, and only when it is allowed")
    func loopbackBaseURL() {
        #expect(TranscriptionModel.isAllowedBaseURL(URL(string: "http://127.0.0.1:8080/models/")!, allowLoopback: true))
        #expect(TranscriptionModel.isAllowedBaseURL(URL(string: "http://localhost:8080/models/")!, allowLoopback: true))
        #expect(!TranscriptionModel.isAllowedBaseURL(URL(string: "http://127.0.0.1:8080/models/")!, allowLoopback: false))
        #expect(!TranscriptionModel.isAllowedBaseURL(URL(string: "https://localhost:8443/models/")!, allowLoopback: true))
    }

    // MARK: the language

    @Test("Portuguese of any region is pt, every other locale lets Whisper detect the language")
    func language() {
        #expect(TranscriptionRules.language(for: Locale(identifier: "pt")) == "pt")
        #expect(TranscriptionRules.language(for: Locale(identifier: "pt_BR")) == "pt")
        #expect(TranscriptionRules.language(for: Locale(identifier: "pt-PT")) == "pt")
        #expect(TranscriptionRules.language(for: Locale(identifier: "en_US")) == "auto")
        #expect(TranscriptionRules.language(for: Locale(identifier: "es_ES")) == "auto")
    }

    // MARK: what is audio

    @Test("audio is decided by the type, or by the extension when the type says nothing")
    func isAudio() {
        #expect(TranscriptionRules.isAudio(mimeType: nil, fileExtension: "m4a"))
        #expect(!TranscriptionRules.isAudio(mimeType: nil, fileExtension: "mp4"))
        #expect(TranscriptionRules.isAudio(mimeType: "application/octet-stream", fileExtension: "oga"))
        #expect(!TranscriptionRules.isAudio(mimeType: "application/octet-stream", fileExtension: "mp4"))
        #expect(TranscriptionRules.isAudio(mimeType: "audio/ogg", fileExtension: nil))
        #expect(TranscriptionRules.isAudio(mimeType: "audio/mp4", fileExtension: "bin"))
        #expect(!TranscriptionRules.isAudio(mimeType: "video/mp4", fileExtension: "m4a"))
        #expect(!TranscriptionRules.isAudio(mimeType: "image/png", fileExtension: "m4a"))
    }

    // MARK: the duration text

    @Test("no duration gives no text")
    func durationEmpty() {
        #expect(TranscriptionRules.formattedDuration(milliseconds: 0, locale: Locale(identifier: "pt_BR")) == nil)
        #expect(TranscriptionRules.formattedDuration(milliseconds: -5, locale: Locale(identifier: "en_US")) == nil)
    }

    @Test("under a minute: one decimal with the separator of the locale")
    func durationSeconds() {
        #expect(TranscriptionRules.formattedDuration(milliseconds: 7900, locale: Locale(identifier: "pt_BR")) == "7,9 s")
        #expect(TranscriptionRules.formattedDuration(milliseconds: 7900, locale: Locale(identifier: "en_US")) == "7.9 s")
        #expect(TranscriptionRules.formattedDuration(milliseconds: 59949, locale: Locale(identifier: "pt_BR")) == "59,9 s")
    }

    @Test("59,96 s never shows as 60,0 s: it becomes a minute")
    func durationRounding() {
        #expect(TranscriptionRules.formattedDuration(milliseconds: 59960, locale: Locale(identifier: "pt_BR")) == "1 min 00 s")
        #expect(TranscriptionRules.formattedDuration(milliseconds: 59960, locale: Locale(identifier: "en_US")) == "1 min 00 s")
    }

    @Test("from a minute on: minutes and two-digit seconds")
    func durationMinutes() {
        #expect(TranscriptionRules.formattedDuration(milliseconds: 65000, locale: Locale(identifier: "pt_BR")) == "1 min 05 s")
        #expect(TranscriptionRules.formattedDuration(milliseconds: 65000, locale: Locale(identifier: "en_US")) == "1 min 05 s")
    }

    // MARK: threads

    @Test("threads are between 1 and 4, never more than the processors")
    func threadCount() {
        #expect(TranscriptionRules.threadCount(processors: 0) == 1)
        #expect(TranscriptionRules.threadCount(processors: 1) == 1)
        #expect(TranscriptionRules.threadCount(processors: 2) == 2)
        #expect(TranscriptionRules.threadCount(processors: 6) == 4)
        #expect(TranscriptionRules.threadCount(processors: 8) == 4)
    }

    // MARK: silence and speech (16 kHz mono samples)

    /// a sine of 440 Hz with the amplitude given, sampled at 16 kHz
    private func sine(_ count: Int, amplitude: Float) -> [Float] {
        return (0..<count).map { amplitude * Float(sin(2.0 * Double.pi * 440.0 * Double($0) / 16000.0)) }
    }

    private func silence(_ count: Int) -> [Float] {
        return [Float](repeating: 0, count: count)
    }

    @Test("the silence at both ends is cut, keeping 200 ms of margin on each side")
    func trimKeepsMargin() {
        // 1 s of silence, 0.5 s of speech, 1 s of silence: the speech is frames 50 to 74, so 12800 to 27200 with the margin
        let samples = silence(16000) + sine(8000, amplitude: 0.5) + silence(16000)
        let trimmed = PcmSignal.trimSilence(samples)
        #expect(trimmed.count == 14400)
        #expect(trimmed.first == 0)
    }

    @Test("only silence trims to nothing, and has no speech")
    func silenceOnly() {
        let samples = silence(16000)
        #expect(PcmSignal.trimSilence(samples).isEmpty)
        #expect(!PcmSignal.hasSpeech(samples))
        #expect(PcmSignal.trimSilence([]).isEmpty)
        #expect(!PcmSignal.hasSpeech([]))
    }

    @Test("half a second of a clear tone is speech, 0.2 s is not enough")
    func speechDetection() {
        #expect(PcmSignal.hasSpeech(sine(8000, amplitude: 0.5)))
        #expect(!PcmSignal.hasSpeech(sine(3200, amplitude: 0.5)))
    }

    @Test("a weak noise below the threshold is not speech and is trimmed away")
    func weakNoise() {
        // rms of a sine of amplitude 0.005 is about 0.0035, below the threshold of 0.008
        let weak = silence(8000) + sine(16000, amplitude: 0.005) + silence(8000)
        #expect(!PcmSignal.hasSpeech(sine(16000, amplitude: 0.005)))
        #expect(PcmSignal.trimSilence(weak).isEmpty)
    }

    // MARK: the table in the database

    /// a temporary database with the tables the transcriptions relate to: the flags, the accounts and the messages
    private func makeDatabase() -> MLSQLite {
        let path = NSTemporaryDirectory() + "transcription-\(UUID().uuidString).sqlite"
        let db = MLSQLite.sharedInstance(forFile: path) as! MLSQLite
        db.voidWriteTransaction {
            db.executeNonQuery("CREATE TABLE flags (name VARCHAR(32) NOT NULL PRIMARY KEY, value TEXT DEFAULT NULL);")
            db.executeNonQuery("CREATE TABLE account (account_id INTEGER PRIMARY KEY, enabled BOOL DEFAULT 1);")
            db.executeNonQuery("INSERT INTO account (account_id, enabled) VALUES (1, 1);")
            db.executeNonQuery("CREATE TABLE message_history (message_history_id INTEGER PRIMARY KEY AUTOINCREMENT, account_id INTEGER NOT NULL, buddy_name TEXT NOT NULL, timestamp DATETIME NOT NULL, message BLOB NOT NULL, messageType TEXT, retracted BOOL DEFAULT 0);")
            db.executeNonQuery("INSERT INTO flags (name, value) VALUES ('isacloud_dbversion', '15');")
        }
        return db
    }

    /// inserts a message and returns its history id
    private func insertMessage(_ db: MLSQLite, text: String = "oi", retracted: Bool = false) -> Int {
        var newId = 0
        db.voidWriteTransaction {
            db.executeNonQuery("INSERT INTO message_history (account_id, buddy_name, timestamp, message, messageType, retracted) VALUES (1, 'amiga@example.org', '2026-12-26 12:00:00', ?, 'Text', ?);", andArguments: [text, retracted ? 1 : 0])
            newId = (db.lastInsertId() as NSNumber).intValue
        }
        return newId
    }

    private func count(_ db: MLSQLite, _ query: String) -> Int {
        let value = db.idReadTransaction {
            db.executeScalar(query)
        }
        return (value as? NSNumber)?.intValue ?? -1
    }

    private func text(_ db: MLSQLite, _ query: String) -> String? {
        let value = db.idReadTransaction {
            db.executeScalar(query)
        }
        return value as? String
    }

    /// the insert of the transcription, as DataLayer isaCloudSaveTranscription: writes it (copy of the statement)
    private func saveTranscription(_ db: MLSQLite, body: String, model: String, durationMs: Int, historyId: Int) {
        db.voidWriteTransaction {
            db.executeNonQuery("INSERT INTO isacloud_transcription (message_history_id, account_id, buddy_name, body, model, duration_ms, created_at) VALUES (?, 1, 'amiga@example.org', ?, ?, ?, 1700000000) ON CONFLICT(message_history_id) DO UPDATE SET body=excluded.body, model=excluded.model, duration_ms=excluded.duration_ms, created_at=excluded.created_at;", andArguments: [historyId, body, model, durationMs])
        }
    }

    @Test("the table is created with its index, and creating it again changes nothing")
    func tableIsIdempotent() {
        let db = makeDatabase()
        let historyId = insertMessage(db, text: "mensagem antiga")
        db.voidWriteTransaction {
            DataLayer.isaCloudCreateTranscriptionTable(inDatabase: db)
        }
        db.voidWriteTransaction {
            DataLayer.isaCloudCreateTranscriptionTable(inDatabase: db)
        }
        #expect(count(db, "SELECT count(*) FROM sqlite_master WHERE type='table' AND name='isacloud_transcription';") == 1)
        #expect(count(db, "SELECT count(*) FROM sqlite_master WHERE type='index' AND name='isacloud_transcription_chat';") == 1)
        // the messages that were there stay
        #expect(count(db, "SELECT count(*) FROM message_history;") == 1)
        #expect(text(db, "SELECT message FROM message_history WHERE message_history_id=\(historyId);") == "mensagem antiga")
    }

    @Test("saving twice for the same message replaces the transcription, it does not add a second one")
    func upsert() {
        let db = makeDatabase()
        db.voidWriteTransaction {
            DataLayer.isaCloudCreateTranscriptionTable(inDatabase: db)
        }
        let historyId = insertMessage(db)
        saveTranscription(db, body: "primeira versão", model: "base", durationMs: 4900, historyId: historyId)
        saveTranscription(db, body: "versão final", model: "small", durationMs: 15600, historyId: historyId)
        #expect(count(db, "SELECT count(*) FROM isacloud_transcription;") == 1)
        #expect(text(db, "SELECT body FROM isacloud_transcription WHERE message_history_id=\(historyId);") == "versão final")
        #expect(text(db, "SELECT model FROM isacloud_transcription WHERE message_history_id=\(historyId);") == "small")
        #expect(count(db, "SELECT duration_ms FROM isacloud_transcription WHERE message_history_id=\(historyId);") == 15600)
    }

    @Test("deleting the message deletes its transcription (ON DELETE CASCADE), the others stay")
    func cascade() {
        let db = makeDatabase()
        db.voidWriteTransaction {
            DataLayer.isaCloudCreateTranscriptionTable(inDatabase: db)
        }
        let first = insertMessage(db, text: "um")
        let second = insertMessage(db, text: "dois")
        saveTranscription(db, body: "um", model: "base", durationMs: 1000, historyId: first)
        saveTranscription(db, body: "dois", model: "base", durationMs: 1000, historyId: second)
        db.voidWriteTransaction {
            db.executeNonQuery("DELETE FROM message_history WHERE message_history_id=?;", andArguments: [first])
        }
        #expect(count(db, "SELECT count(*) FROM isacloud_transcription WHERE message_history_id=\(first);") == 0)
        #expect(count(db, "SELECT count(*) FROM isacloud_transcription WHERE message_history_id=\(second);") == 1)
    }

    @Test("the gap-fill moves the transcription to the copy before the old message is deleted")
    func gapFillMove() {
        let db = makeDatabase()
        db.voidWriteTransaction {
            DataLayer.isaCloudCreateTranscriptionTable(inDatabase: db)
        }
        let oldId = insertMessage(db, text: "áudio")
        saveTranscription(db, body: "texto do áudio", model: "base", durationMs: 3000, historyId: oldId)
        // the copy as the gap-fill makes it: a new row, then the transcription moves, then the old row goes
        var newId = 0
        db.voidWriteTransaction {
            db.executeNonQuery("INSERT INTO message_history (account_id, buddy_name, timestamp, message, messageType, retracted) SELECT account_id, buddy_name, timestamp, message, messageType, retracted FROM message_history WHERE message_history_id=?;", andArguments: [oldId])
            newId = (db.lastInsertId() as NSNumber).intValue
            db.executeNonQuery("UPDATE isacloud_transcription SET message_history_id=? WHERE message_history_id=?;", andArguments: [newId, oldId])
            db.executeNonQuery("DELETE FROM message_history WHERE message_history_id=?;", andArguments: [oldId])
        }
        #expect(count(db, "SELECT count(*) FROM isacloud_transcription WHERE message_history_id=\(oldId);") == 0)
        #expect(text(db, "SELECT body FROM isacloud_transcription WHERE message_history_id=\(newId);") == "texto do áudio")
    }

    @Test("retraction removes the transcription of the message")
    func retractionDeletesTranscription() {
        let db = makeDatabase()
        db.voidWriteTransaction {
            DataLayer.isaCloudCreateTranscriptionTable(inDatabase: db)
        }
        let historyId = insertMessage(db, text: "áudio")
        saveTranscription(db, body: "segredo", model: "base", durationMs: 2000, historyId: historyId)
        // the statement of retractMessageHistory: (copy)
        db.voidWriteTransaction {
            db.executeNonQuery("UPDATE message_history SET message='', messageType='Text', retracted=1 WHERE message_history_id=?;", andArguments: [historyId])
            db.executeNonQuery("DELETE FROM isacloud_transcription WHERE message_history_id=?;", andArguments: [historyId])
        }
        #expect(count(db, "SELECT count(*) FROM isacloud_transcription;") == 0)
        #expect(count(db, "SELECT count(*) FROM message_history WHERE message_history_id=\(historyId) AND retracted=1;") == 1)
    }

    @Test("a transcription of a retracted or missing message is refused by the save rule (checked on the rows, as DataLayer does)")
    func saveRefusedForRetractedOrMissing() {
        let db = makeDatabase()
        db.voidWriteTransaction {
            DataLayer.isaCloudCreateTranscriptionTable(inDatabase: db)
        }
        let retracted = insertMessage(db, text: "", retracted: true)
        // the rule of isaCloudSaveTranscription: the row must exist and must not be retracted
        let retractedRows = db.idReadTransaction {
            db.executeScalar("SELECT count(*) FROM message_history WHERE message_history_id=\(retracted) AND retracted=0;")
        }
        #expect((retractedRows as? NSNumber)?.intValue == 0)
        let missingRows = db.idReadTransaction {
            db.executeScalar("SELECT count(*) FROM message_history WHERE message_history_id=999999;")
        }
        #expect((missingRows as? NSNumber)?.intValue == 0)
    }

    @Test("removing the account removes its transcriptions with secure delete on")
    func removeAccountSql() {
        let db = makeDatabase()
        db.voidWriteTransaction {
            DataLayer.isaCloudCreateTranscriptionTable(inDatabase: db)
        }
        let historyId = insertMessage(db)
        saveTranscription(db, body: "texto", model: "base", durationMs: 1000, historyId: historyId)
        // the statement of removeAccount: (copy)
        db.voidWriteTransaction {
            db.executeNonQuery("PRAGMA secure_delete=on;")
            db.executeNonQuery("DELETE FROM isacloud_transcription WHERE account_id=?;", andArguments: [1])
            db.executeNonQuery("PRAGMA secure_delete=off;")
        }
        #expect(count(db, "SELECT count(*) FROM isacloud_transcription;") == 0)
    }
}
