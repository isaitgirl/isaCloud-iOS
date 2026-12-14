//
//  LogView.swift
//  Monal
//
//  Created by Zain Ashraf on 3/23/24.
//  Copyright © 2024 monal-im.org. All rights reserved.
//

import SwiftUI
import UniformTypeIdentifiers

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

    //isaCloud: optional long log (MLLongLog), off by default; the period is in hours (registered with the defaults)
    @defaultsDB("IsaCloudLogLongo")
    var longLogEnabled: Bool

    @defaultsDB("IsaCloudLogLongoHours")
    var longLogHours: Int
}

struct LogFilesView: View {
    @ObservedObject var defaultDB = DebugDefaultDB()
    @State private var sortedLogFileInfos: [DDLogFileInfo] = []
    @State private var showShareSheet:Bool = false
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

    func refreshSortedLogfiles() {
        //isaCloud C50: the rawlog files of the app and of the extensions (each process has its own files now)
        self.sortedLogFileInfos = HelperTools.isaCloudAllRawlogFileInfos()
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) {
            refreshSortedLogfiles()
        }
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
            Text("This can be used to export logfiles.\n[Learn how to read them](https://github.com/monal-im/Monal/wiki/Introduction-to-Monal-Logging#view-the-log).")
            List {
                Section(header: Text("Logfiles")) {
                    ForEach(sortedLogFileInfos, id: \.self) { (logFileInfo: DDLogFileInfo) in
                        Button(logFileInfo.fileName) {
                            self.fileURL = HelperTools.compressFile(atPath:logFileInfo.filePath, withLevel:9)
                        }
                    }
                }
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
                //isaCloud: optional long log (off by default): a second, filtered text log per process, kept for 12 to 24 hours
                Section(header: Text("Long Log"), footer: Text("Only turn this on when the team asks for it. It takes extra disk space (up to about 1 GB). It applies from the next time you open the app: close it and open it again.")) {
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
            .listStyle(.grouped)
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
        .onAppear {
            refreshSortedLogfiles()
        }
    }
}

struct UDPConfigView: View {
    @ObservedObject var defaultDB = DebugDefaultDB()
    
    var body: some View {
        VStack(alignment: .leading) {
            Text("The UDP logger allows you to livestream the log to the configured IP. Please use a secure key when streaming over the internet!\n[Learn how to receive the log stream](https://github.com/monal-im/Monal/wiki/Introduction-to-Monal-Logging#stream-the-log).")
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
            .padding(0)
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
            .listStyle(.grouped)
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

                //isaCloud: OMEMO section, one row per connected account (only accounts with an omemo object)
                //clears leftover own devices from the devicelist, see MLOMEMO isaCloudClearOtherOwnDevices
                Section(header: Text("OMEMO")) {
                    let accounts = MLXMPPManager.sharedInstance().connectedXMPP as? [xmpp] ?? []
                    ForEach(0..<accounts.count, id: \.self) { index in
                        OmemoClearDevicesRow(account: accounts[index])
                    }
                }
            }
            .listStyle(.grouped)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.interpolatedWindowBackground)
    }
}

//isaCloud: "Clear devices" for one account (same idea as Conversations): removes every own OMEMO device except this one.
//Runs on the main thread, like the other OMEMO actions called from the UI (e.g. clearAllSessions in ContactDetails).
struct OmemoClearDevicesRow: View {
    let account: xmpp
    @State private var deviceCount: Int = 0
    @State private var showConfirm = false
    @State private var showResult = false
    @State private var removedCount: Int = 0

    var body: some View {
        let omemoOptional: MLOMEMO? = account.omemo
        if let omemo = omemoOptional {
            Button {
                showConfirm = true
            } label: {
                VStack(alignment: .leading) {
                    Text("Clear Other OMEMO Devices…")
                        .foregroundColor(.red)
                    Text(verbatim: account.connectionProperties.identity.jid)
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("\(deviceCount) devices")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .onAppear {
                deviceCount = Int(omemo.isaCloudOwnDeviceCount())
            }
            .alert("Clear devices of \(account.connectionProperties.identity.jid)?", isPresented: $showConfirm) {
                Button("Clear", role: .destructive) {
                    removedCount = Int(omemo.isaCloudClearOtherOwnDevices())
                    deviceCount = Int(omemo.isaCloudOwnDeviceCount())
                    showResult = true
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("All other devices leave the OMEMO list of this account. Devices still in use add themselves back when they connect, but may not receive messages sent meanwhile.")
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
    
    var body: some View {
        TabView {
            LogFilesView()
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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
        .addLoadingOverlay(overlay)
        .navigationBarItems(trailing:Button("Reconnect All") {
            showLoadingOverlay(overlay, headline: "Reconnecting", description: "Will log out and reconnect all (enabled) accounts.") {
                MLXMPPManager.sharedInstance().reconnectAll()
                return after(seconds:3.0)
            }
        })
    }
}

#Preview {
    NavigationStack {
        DebugView()
    }
}
