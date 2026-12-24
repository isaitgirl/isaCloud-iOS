//
//  LogView.swift
//  Monal
//
//  Created by Zain Ashraf on 3/23/24.
//  Copyright © 2024 monal-im.org. All rights reserved.
//

import SwiftUI
import UniformTypeIdentifiers
import monalxmpp

class DebugDefaultDB: ObservableObject {
    @defaultsDB("udpLoggerEnabled")
    var udpLoggerEnabled: Bool
    
    @defaultsDB("udpLoggerPort")
    var udpLoggerPort: String
    
    @defaultsDB("udpLoggerHostname")
    var udpLoggerHostname: String
    
    @defaultsDB("udpLoggerKey")
    var udpLoggerKey: String
    
    @defaultsDB("hasCompletedOnboarding")
    var hasCompletedOnboarding: Bool
    
    @defaultsDB("showNewChatView")
    var showNewChatView: Bool
    
    @defaultsDB("debugDtmfSending")
    var debugDtmfSending: Bool
    
    @defaultsDB("debugNSNotifications")
    var debugNSNotifications: Bool

    //isaCloud: optional long log (MLLongLog), on by default; the period is in hours (registered with the defaults)
    @defaultsDB("IsaCloudLogLongo")
    var longLogEnabled: Bool

    @defaultsDB("IsaCloudLogLongoHours")
    var longLogHours: Int
}

//isaCloud: the log files of the app and of the extensions, the long log, and one archive (.tar.gz) of the selected ones:
//sent to reports@ (encrypted, see MLCrashReporter sendLogArchive) or shared. The rawlog can contain text of messages and
//addresses; the long log does not contain text of messages.
struct LogFilesView: View {
    //isaCloud: false while the advanced options are hidden: the database files and the caches stay in the advanced screen
    let showsAdvanced: Bool
    @ObservedObject var defaultDB = DebugDefaultDB()
    @State private var sortedLogFileInfos: [DDLogFileInfo] = []
    //isaCloud: the selected logs by file path (a selection survives the refresh of the list) and the long log
    @State private var selectedPaths: Set<String> = []
    @State private var longLogSelected = false
    //isaCloud: the size of the long log of the chosen period, before the gzip (0: nothing written yet)
    @State private var longLogSize: UInt64 = 0
    @State private var didSetLongLogDefault = false
    //isaCloud: one archive being prepared or sent, and the share sheet of it
    @State private var archiveBusy = false
    @State private var archiveBusyText = ""
    @State private var pendingArchive: URL?
    @State private var showShareArchive = false
    @State private var showConfirmSend = false
    @State private var showOutcome = false
    @State private var outcomeTitle = ""
    @State private var outcomeMessage = ""
    @State private var outcomeCanShare = false
    @State private var fileURL: URL?
    @State private var showingDBExportFailedAlert = false
    //isaCloud: importing a database (the file service can not write to the root of the app group container, see HelperTools)
    @State private var showDBImporter = false
    @State private var showingDBImportDoneAlert = false
    @State private var showingDBImportFailedAlert = false
    @State private var showingAvatarResetDoneAlert = false
    @State private var showingMetricsExportFailedAlert = false
    @State private var showingNoMeasurementsAlert = false
    @State private var showingNoLongLogAlert = false

    //isaCloud: the list is read again every 4 seconds while the screen is open; the task stops when the screen closes
    func refreshSortedLogfiles() {
        //isaCloud C50: the rawlog files of the app and of the extensions (each process has its own files now)
        let infos = HelperTools.isaCloudAllRawlogFileInfos()
        sortedLogFileInfos = infos
        longLogSize = MLLongLog.size(forHours: defaultDB.longLogHours)
        //a file that is gone leaves the selection
        selectedPaths = selectedPaths.intersection(Set(infos.map { $0.filePath }))
    }

    private var longLogTitle: String {
        return String(format: NSLocalizedString("Long log (last %ld h)", comment: "debug screen: the long log of the last hours, selectable for the archive"), defaultDB.longLogHours)
    }

    private var selectedInfos: [DDLogFileInfo] {
        return sortedLogFileInfos.filter { selectedPaths.contains($0.filePath) }
    }

    private var logGroups: [(label: String, infos: [DDLogFileInfo])] {
        let infos = sortedLogFileInfos
        return IsaCloudLogArchive.groups(forFileNames: infos.map { $0.fileName }).map { group in
            (label: group.label, infos: group.indexes.map { infos[$0] })
        }
    }

    private var anythingSelected: Bool {
        return !selectedPaths.isEmpty || longLogSelected
    }

    private var allSelected: Bool {
        return longLogSelected && sortedLogFileInfos.allSatisfy { selectedPaths.contains($0.filePath) }
    }

    private func selectAll() {
        if allSelected {
            selectedPaths = []
            longLogSelected = false
        } else {
            selectedPaths = Set(sortedLogFileInfos.map { $0.filePath })
            longLogSelected = true
        }
    }

    private func toggle(_ path: String) {
        if selectedPaths.contains(path) {
            selectedPaths.remove(path)
        } else {
            selectedPaths.insert(path)
        }
    }

    //one line: a check mark at the left, the short name, the size at the right; the whole line toggles the selection
    @ViewBuilder private func selectionRow(title: String, detail: String?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundColor(selected ? .accentColor : .secondary)
                    .accessibilityHidden(true)
                Text(title)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let detail = detail {
                    Text(detail)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(detail == nil ? title : "\(title), \(detail ?? "")")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private func sizeText(_ info: DDLogFileInfo) -> String {
        return ByteCountFormatter.string(fromByteCount: Int64(info.fileSize), countStyle: .file)
    }

    //the selected logs in one archive, built in the background; the result comes back on the main queue
    private func buildArchive(busyText: String, then done: @escaping (Swift.Result<URL, Error>) -> Void) {
        discardPendingArchive()
        let infos = selectedInfos
        let includeLongLog = longLogSelected
        let hours = defaultDB.longLogHours
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        archiveBusyText = busyText
        archiveBusy = true
        DispatchQueue.global(qos: .userInitiated).async {
            var entries: [IsaCloudLogArchive.Entry] = []
            let names = IsaCloudLogArchive.archiveEntryNames(forFileNames: infos.map { $0.fileName })
            for (index, info) in infos.enumerated() {
                entries.append(IsaCloudLogArchive.Entry(url: URL(fileURLWithPath: info.filePath), name: names[index]))
            }
            //the long log is exported as a .gz file in the temporary folder: it goes into the archive and is removed after it
            var longLogURL: URL? = nil
            if includeLongLog {
                longLogURL = MLLongLog.export(forHours: hours)
                if let url = longLogURL {
                    entries.append(IsaCloudLogArchive.Entry(url: url, name: url.lastPathComponent))
                }
            }
            var result: Swift.Result<URL, Error>
            if entries.isEmpty {
                result = .failure(LogArchiveNothingToSend.noLongLog)
            } else {
                do {
                    let archive = try IsaCloudLogArchive.makeArchive(entries: entries, archiveName: IsaCloudLogArchive.archiveFileName(build: build, date: Date()))
                    result = .success(archive)
                } catch {
                    result = .failure(error)
                }
            }
            if let url = longLogURL {
                try? FileManager.default.removeItem(at: url)
            }
            DispatchQueue.main.async {
                archiveBusy = false
                done(result)
            }
        }
    }

    private func archiveFailed(_ error: Error) {
        if let nothing = error as? LogArchiveNothingToSend, nothing == .noLongLog {
            showingNoLongLogAlert = true
        } else if let archiveError = error as? IsaCloudLogArchive.ArchiveError, archiveError == .noSpace {
            outcomeTitle = NSLocalizedString("Not enough free space", comment: "debug screen: the logs need more free space to be prepared")
            outcomeMessage = NSLocalizedString("There is not enough free space on the phone to prepare the logs. Free some space and try again.", comment: "debug screen: no free space for the logs")
            outcomeCanShare = false
            showOutcome = true
        } else {
            outcomeTitle = NSLocalizedString("The logs could not be prepared", comment: "debug screen: the archive of the logs failed")
            outcomeMessage = NSLocalizedString("Try again. If it keeps happening, select fewer logs.", comment: "debug screen: the archive of the logs failed, what to do")
            outcomeCanShare = false
            showOutcome = true
        }
    }

    private func sendSelected() {
        buildArchive(busyText: NSLocalizedString("Preparing the logs…", comment: "debug screen: the logs are being archived")) { result in
            switch result {
            case .failure(let error):
                archiveFailed(error)
            case .success(let url):
                pendingArchive = url
                archiveBusyText = NSLocalizedString("Sending the logs…", comment: "debug screen: the logs are being uploaded")
                archiveBusy = true
                MLCrashReporter.sendLogArchive(url) { sent, reason in
                    archiveBusy = false
                    if sent {
                        outcomeTitle = NSLocalizedString("Logs sent. Thank you!", comment: "debug screen: the logs reached the team")
                        outcomeMessage = ""
                        outcomeCanShare = false
                    } else {
                        outcomeTitle = NSLocalizedString("The logs were not sent", comment: "debug screen: the logs did not reach the team")
                        outcomeMessage = reason ?? ""
                        outcomeCanShare = true
                    }
                    showOutcome = true
                }
            }
        }
    }

    private func shareSelected() {
        buildArchive(busyText: NSLocalizedString("Preparing the logs…", comment: "debug screen: the logs are being archived")) { result in
            switch result {
            case .failure(let error):
                archiveFailed(error)
            case .success(let url):
                pendingArchive = url
                showShareArchive = true
            }
        }
    }

    //the archive of the last action goes when its share sheet is closed, or when its message is closed without sharing
    private func discardPendingArchive() {
        if let url = pendingArchive {
            try? FileManager.default.removeItem(at: url)
        }
        pendingArchive = nil
    }

    private var sendConfirmText: String {
        var text = NSLocalizedString("The logs are encrypted for reports@isacloud.im and deleted within 30 days.", comment: "debug screen: what happens to the logs sent to the team")
        if !selectedInfos.isEmpty {
            text += "\n\n" + NSLocalizedString("The rawlog files can contain text of messages.", comment: "debug screen: warning when a rawlog file is sent")
        }
        return text
    }

    //isaCloud: exports the samples collected by MetricsCollector (memory, CPU, battery/thermal, database size)
    //together with the MetricKit payloads, for the harness in tools/metrics-harness
    @ViewBuilder private var deviceMetricsSection: some View {
        Section(header: Text("Device Metrics")) {
            Button("Export Metrics") {
                if let url = MetricsCollector.exportMetrics() {
                    self.fileURL = url
                } else {
                    self.showingMetricsExportFailedAlert = true
                }
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading) {
            List {
                //isaCloud: the introduction scrolls with the list; the boxes have the margins and corners of the other settings screens
                Section(footer: Text("This can be used to export logfiles.\n[Learn how to read them](https://github.com/monal-im/Monal/wiki/Introduction-to-Monal-Logging#view-the-log).").font(.subheadline)) {}
                Section(header: HStack {
                    Text("Logfiles")
                    Spacer()
                    Button(allSelected ? "Unselect all" : "Select all") {
                        selectAll()
                    }
                    .textCase(nil)
                }, footer: Text("The rawlog files can contain text of messages and addresses. The long log does not contain text of messages.")) {
                    selectionRow(title: longLogTitle, detail: longLogSize > 0 ? ByteCountFormatter.string(fromByteCount: Int64(longLogSize), countStyle: .file) : nil, selected: longLogSelected) {
                        longLogSelected.toggle()
                    }
                }
                //isaCloud: one box per origin: the app, the notifications, then any other extension
                ForEach(logGroups, id: \.label) { group in
                    Section(header: Text(verbatim: group.label)) {
                        ForEach(group.infos, id: \.filePath) { (logFileInfo: DDLogFileInfo) in
                            selectionRow(title: IsaCloudLogArchive.dateTitle(forFileName: logFileInfo.fileName) ?? logFileInfo.fileName, detail: sizeText(logFileInfo), selected: selectedPaths.contains(logFileInfo.filePath)) {
                                toggle(logFileInfo.filePath)
                            }
                        }
                    }
                }
                Section(header: Text("Send or share")) {
                    if archiveBusy {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(archiveBusyText)
                        }
                    }
                    Button("Send to the isaCloud team") {
                        showConfirmSend = true
                    }
                    .disabled(!anythingSelected || archiveBusy)
                    Button("Share…") {
                        shareSelected()
                    }
                    .disabled(!anythingSelected || archiveBusy)
                }
                if showsAdvanced {
                    Section(header: Text("Database Files")) {
                        Button("Main Database") {
                            if let dbFile = DataLayer.sharedInstance().exportDB() {
                                self.fileURL = HelperTools.compressFile(atPath:dbFile, withLevel:4)
                            } else {
                                showingDBExportFailedAlert = true
                            }
                        }
                        Button("IPC Database") {
                            if let dbFile = HelperTools.exportIPCDatabase() {
                                self.fileURL = HelperTools.compressFile(atPath:dbFile, withLevel:4)
                            } else {
                                showingDBExportFailedAlert = true
                            }
                        }
                        //isaCloud: replaces the main database with a file chosen here; it is applied when the app is opened again
                        Button("Import Database…") {
                            showDBImporter = true
                        }
                    }
                }
                deviceMetricsSection
                //isaCloud: the small timing file written by HelperTools isaCloudSpin (queue backlog, saves, server answer times);
                //it has no message content or addresses, so it can be shared instead of the big logfiles
                Section(header: Text("Performance Measurements"), footer: Text("Times for opening the app, sending messages and uploading files. Contains no messages or contacts.")) {
                    Button("Share Measurements") {
                        if let url = HelperTools.isaCloudExportSpinLog() {
                            self.fileURL = url
                        } else {
                            showingNoMeasurementsAlert = true
                        }
                    }
                }
                //isaCloud: optional long log (on by default, without the text of messages): a second, filtered text log per process
                Section(header: Text("Long Log"), footer: Text("It is on by default and keeps the recent activity of the app and its extensions, without the text of messages. It uses up to about 500 MB in total. Turning it on or off applies from the next time you open the app: close it and open it again.")) {
                    Toggle(isOn: $defaultDB.longLogEnabled) {
                        Text("Enable long log")
                    }
                    Picker("Period", selection: $defaultDB.longLogHours) {
                        Text("2 h").tag(2)
                        Text("6 h").tag(6)
                        Text("12 h").tag(12)
                        Text("24 h").tag(24)
                    }
                    Button("Share long log") {
                        if let url = MLLongLog.export(forHours: defaultDB.longLogHours) {
                            self.fileURL = url
                        } else {
                            showingNoLongLogAlert = true
                        }
                    }
                }
                //isaCloud: the OMEMO devices of each account (one row per account): always shown, with or without the advanced options
                Section(header: Text("Devices of your account"), footer: Text("Use if the list grew for no reason, for example after reinstalling the app. Your chats are not deleted.")) {
                    let accounts = MLXMPPManager.sharedInstance().connectedXMPP as? [xmpp] ?? []
                    ForEach(0..<accounts.count, id: \.self) { index in
                        OmemoClearDevicesRow(account: accounts[index])
                    }
                }
                if showsAdvanced {
                    Section(header: Text("Caches")) {
                        //isaCloud: the cached avatars live outside the database; this makes the app download them again (useful after
                        //importing a database, which brings the hashes but not the images)
                        Button("Reset Avatar Cache") {
                            DataLayer.sharedInstance().clearAvatarHashCache()
                            HelperTools.clearAvatarImageCache()
                            showingAvatarResetDoneAlert = true
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .onChange(of: defaultDB.longLogHours) { _ in
                refreshSortedLogfiles()
            }
            .sheet(isPresented: $showShareArchive, onDismiss: {
                discardPendingArchive()
            }) {
                if let url = pendingArchive {
                    ActivityViewController(activityItems: [url])
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.interpolatedWindowBackground)
        .alert(isPresented: $showingDBExportFailedAlert) {
            Alert(title: Text("Database Export Failed"), message: Text("Failed to export the database, please check the logfile for errors and try again."), dismissButton: .default(Text("Close")))
        }
        .sheet(isPresented:$fileURL.optionalMappedToBool()) {
            if let fileURL = fileURL {
                ActivityViewController(activityItems: [fileURL])
            }
        }
        //isaCloud: the chosen file is copied into the app group as "import-sworim.sqlite" and swapped in when the app opens again
        .fileImporter(isPresented: $showDBImporter, allowedContentTypes: [.data, .item]) { result in
            switch result {
                case .success(let url):
                    let accessing = url.startAccessingSecurityScopedResource()
                    defer {
                        if accessing {
                            url.stopAccessingSecurityScopedResource()
                        }
                    }
                    let destination = HelperTools.getContainerURL(forPathComponents: ["import-sworim.sqlite"])
                    let fm = FileManager.default
                    try? fm.removeItem(at: destination)
                    do {
                        try fm.copyItem(at: url, to: destination)
                        print("Database copied for import: \(destination.path)")
                        showingDBImportDoneAlert = true
                    } catch {
                        print("Could not copy the database for import: \(error)")
                        showingDBImportFailedAlert = true
                    }
                case .failure:
                    showingDBImportFailedAlert = true
            }
        }
        .alert("Database imported", isPresented: $showingDBImportDoneAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Close and open the app to apply it. The current database (accounts, chats and messages) will be replaced, and the app will migrate the imported one on the next start.")
        }
        .alert("No measurements yet", isPresented: $showingNoMeasurementsAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Use the app for a while (open it, send a message or a photo) and try again.")
        }
        .alert("No long log yet", isPresented: $showingNoLongLogAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Turn on the long log, close and open the app, use it for a while and try again.")
        }
        .alert("Metrics export failed", isPresented: $showingMetricsExportFailedAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The app could not build the metrics file. Try again after using the app for a while.")
        }
        .alert("Avatar cache cleared", isPresented: $showingAvatarResetDoneAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Close and open the app, or wait for the contacts to come online again, so the avatars are downloaded.")
        }
        .alert("Database import failed", isPresented: $showingDBImportFailedAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Check the logfile and try again.")
        }
        .alert("Send the logs to the isaCloud team?", isPresented: $showConfirmSend) {
            Button("Send") {
                sendSelected()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(sendConfirmText)
        }
        .alert(outcomeTitle, isPresented: $showOutcome) {
            if outcomeCanShare {
                Button("Share…") {
                    showShareArchive = true
                }
            }
            Button("OK", role: .cancel) {
                discardPendingArchive()
            }
        } message: {
            Text(outcomeMessage)
        }
        .task {
            while !Task.isCancelled {
                refreshSortedLogfiles()
                try? await Task.sleep(nanoseconds: 4_000_000_000)
            }
        }
        .onAppear {
            //isaCloud: the long log is selected at the first opening when it is on
            if !didSetLongLogDefault {
                longLogSelected = defaultDB.longLogEnabled
                didSetLongLogDefault = true
            }
        }
    }
}

//isaCloud: why there is no archive to make (the long log was asked but never written)
enum LogArchiveNothingToSend: Error, Equatable {
    case noLongLog
}

struct UDPConfigView: View {
    @ObservedObject var defaultDB = DebugDefaultDB()
    
    var body: some View {
        VStack(alignment: .leading) {
            Text("The UDP logger allows you to livestream the log to the configured IP. Please use a secure key when streaming over the internet!\n[Learn how to receive the log stream](https://github.com/monal-im/Monal/wiki/Introduction-to-Monal-Logging#stream-the-log).")
                .padding(.horizontal, 20)
                .padding(.top, 12)
            Form {
                Section(header: Text("UDP Logger Configuration")) {
                    Toggle(isOn: $defaultDB.udpLoggerEnabled) {
                        Text("Enable")
                    }
                    LabeledContent("Logserver IP:") {
                        TextField("Logserver IP", text: $defaultDB.udpLoggerHostname, prompt: Text("Required"))
                    }
                    LabeledContent("Logserver Port:") {
                        TextField("Logserver Port", text: $defaultDB.udpLoggerPort, prompt: Text("Required"))
                    }.keyboardType(.numberPad)
                    LabeledContent("AES Encryption Key:") {
                        TextField("AES Encryption Key", text: $defaultDB.udpLoggerKey, prompt: Text("Required"))
                    }
                }
            }
            .textFieldStyle(.roundedBorder)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.interpolatedWindowBackground)
    }
}

struct CrashTestingView: View {
    var body: some View {
        VStack(alignment: .leading) {
            Text("The following buttons allow you to forcefully crash the app using several different methods to test the crash handling.")
                .padding(.horizontal, 20)
                .padding(.top, 12)
            List {
                Button("Try to call unknown handler method") {
                    DispatchQueue.global(qos: .default).async(execute: {
                        let handler = MLHandler(delegate: self, handlerName: "IDontKnowThis", andBoundArguments: [:])
                        handler.call(withArguments: nil)
                    })
                }
                Button("Bad Access Crash") {
                    let delegate: AnyClass? = NSClassFromString("MonalAppDelegate")
                    print(delegate.unsafelyUnwrapped.audiovisualTypes())
                }
                Button("MLAssert Crash") {
                    HelperTools.flushLogs(withTimeout: 0.100)
                    MLAssert(false, "MLAssert_example")
                }
                Button("Assertion Crash") {
                    assert(false)
                }
                Button("Fatal Error Crash") {
                    fatalError("fatalError_example")
                }
                Button("Nil Crash") {
                    let crasher:Int? = nil
                    print(crasher!)
                }
                //isaCloud: debug only. A real crash (KSCrash writes the report, the app sends it to reports@ on the next launch, see MLCrashReporter.m)
                Button("Real crash and report (test of the XMPP sending)") {
                    HelperTools.flushLogs(withTimeout: 0.100)
                    fatalError("isaCloud: crash to test the report sent by XMPP")
                }
            }
            .foregroundColor(.red)
            .listStyle(.insetGrouped)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.interpolatedWindowBackground)
    }
}

struct ExtraSettingsView: View {
    @State private var showClearedShareAlert = false
    @State private var clearedShareItems = 0
    @ObservedObject var defaultDB = DebugDefaultDB()

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Text("Patch level: \(HelperTools.patchLevel())")
                    .textSelection(.enabled)
                Button {
                    UIPasteboard.general.setValue(HelperTools.patchLevel(), forPasteboardType:UTType.utf8PlainText.identifier as String)
                    UIAccessibility.post(notification: .announcement, argument: "Patch Level ID Copied")
                } label: {
                    Image(systemName: "doc.on.doc")
                        .foregroundColor(.primary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Copy patch level")
                .accessibilityHint("Copies the patch level ID to the clipboard")
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            List {
                Section(header: Text("Some debug settings:")) {
                    Toggle(isOn: $defaultDB.hasCompletedOnboarding) {
                        Text("Don't show onboarding")
                    }

                    Toggle(isOn: $defaultDB.showNewChatView) {
                        Text("Show new SwiftUI ChatView")
                    }

                    Toggle(isOn: $defaultDB.debugDtmfSending) {
                        Text("Automatically play DTMF tones in all calls")
                    }

                    Toggle(isOn: $defaultDB.debugNSNotifications) {
                        Text("Log *all* NSNotifications")
                    }

                    Button("Reset the state of all accounts") {
                        MLXMPPManager.sharedInstance().resetAllAccountStates()
                    }

                    Button("Clear share sheet queue") {
                        clearedShareItems = Int(DataLayer.sharedInstance().clearShareSheetOutbox())
                        showClearedShareAlert = true
                    }
                    .alert("Share sheet queue cleared", isPresented: $showClearedShareAlert) {
                        Button("OK", role: .cancel) {}
                    } message: {
                        Text("\(clearedShareItems) items removed")
                    }

                    Button("Change app icon to christmas") {
                        UIApplication.shared.setAlternateIconName("AlphaAppIcon-Christmas")
                    }

                    Button("Change app icon to default") {
                        UIApplication.shared.setAlternateIconName(nil)
                    }
                }

            }
            .listStyle(.insetGrouped)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.interpolatedWindowBackground)
    }
}

//isaCloud: "Remove old devices" for one account (same idea as Conversations): removes every own OMEMO device except this one.
//It is in the logs and diagnostics screen, always shown. The button needs the account connected and more than one device listed.
//Runs on the main thread, like the other OMEMO actions called from the UI (e.g. clearAllSessions in ContactDetails).
struct OmemoClearDevicesRow: View {
    let account: xmpp
    @State private var deviceCount: Int = 0
    @State private var showConfirm = false
    @State private var showResult = false
    @State private var removedCount: Int = 0

    private var isConnected: Bool {
        return account.accountState.rawValue >= xmppState.stateBound.rawValue
    }

    var body: some View {
        let omemoOptional: MLOMEMO? = account.omemo
        if let omemo = omemoOptional {
            let canRemove = isConnected && deviceCount > 1
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: account.connectionProperties.identity.jid)
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text("\(deviceCount) devices")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Button {
                    showConfirm = true
                } label: {
                    Text("Remove old devices…")
                }
                .disabled(!canRemove)
                if !canRemove {
                    Text(isConnected ? "Only this device" : "Connect this account first")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            //the count and the connection are read again every 4 seconds while the screen is open
            .task {
                while !Task.isCancelled {
                    deviceCount = Int(omemo.isaCloudOwnDeviceCount())
                    try? await Task.sleep(nanoseconds: 4_000_000_000)
                }
            }
            .alert(String(format: NSLocalizedString("Remove the old devices of %@?", comment: "debug screen: confirmation before removing the other OMEMO devices of an account"), account.connectionProperties.identity.jid), isPresented: $showConfirm) {
                Button(NSLocalizedString("Remove", comment: "debug screen: confirms the removal of the other OMEMO devices"), role: .destructive) {
                    removedCount = Int(omemo.isaCloudClearOtherOwnDevices())
                    deviceCount = Int(omemo.isaCloudOwnDeviceCount())
                    showResult = true
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Only this iPhone stays in the list. The other devices you still use come back by themselves when they connect, but may not be able to read what is sent in the meantime. Open each of them soon after.")
            }
            .alert("OMEMO", isPresented: $showResult) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("\(removedCount) devices removed.")
            }
        }
    }
}

struct DebugView: View {
    @StateObject private var overlay = LoadingOverlayState()
    //isaCloud: the advanced options (UDP logger, crash testing, extra settings, reconnect) are unlocked by 17 taps on the version
    //(MLSettingsTableViewController). Until then the screen shows the logs and the diagnostics only, without tabs
    private var showsAdvanced: Bool {
        return HelperTools.defaultsDB().bool(forKey: "showLogInSettings")
    }

    var body: some View {
        Group {
            if showsAdvanced {
                TabView {
                    LogFilesView(showsAdvanced: true)
                        .tabItem {
                            Image(systemName: "list.bullet")
                            Text("Logs")
                        }
                    UDPConfigView()
                        .tabItem {
                            Image(systemName: "gear")
                            Text("UDP Logger")
                        }
                    CrashTestingView()
                        .tabItem {
                            Image(systemName: "bolt.fill")
                            Text("Crash Testing")
                        }
                    ExtraSettingsView()
                        .tabItem {
                            Image(systemName: "gearshape")
                            Text("Extra Settings")
                        }
                }
                .navigationBarItems(trailing:Button("Reconnect All") {
                    showLoadingOverlay(overlay, headline: "Reconnecting", description: "Will log out and reconnect all (enabled) accounts.") {
                        MLXMPPManager.sharedInstance().reconnectAll()
                        return after(seconds:3.0)
                    }
                })
            } else {
                LogFilesView(showsAdvanced: false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationBarTitle(Text("Logs and diagnostics"), displayMode: .inline)
        .addLoadingOverlay(overlay)
    }
}

#Preview {
    NavigationStack {
        DebugView()
    }
}
