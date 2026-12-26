//
//  StickerTransferView.swift
//  Monal
//
//  isaCloud: the screen that exports the stickers (figurinhas) to a ZIP file and imports them from one. The file format is in
//  StickerArchive.swift (the same contract as the Android app). The screen opens from the menu of the sticker picker (Stickers.swift).
//  The file goes to the Files app (export) or comes from it (import); nothing is sent over the network.
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// isaCloud: one sticker shown in the grid: the sticker of the library (export) or an entry of the file being imported (import)
struct StickerTransferItem: Identifiable {
    let id: String
    let number: Int
    let url: URL
}

/// isaCloud: the alert of the screen, and what the screen does when the person taps its button
struct StickerTransferNotice: Identifiable {
    enum Next {
        /// the alert only; the screen stays as it is
        case stay
        /// the OK button closes the screen
        case close
        /// the alert offers "Choose another file" (opens the file picker again) and "Cancel" (closes the screen)
        case chooseAnother
    }

    let id = UUID()
    let title: String
    let message: String
    let next: Next
}

/// isaCloud: the work of the transfer screen: the selection, the file being read, the export sheet and the temporary files.
/// Its deinit removes the export folder; the file read is kept in `inspection`, which removes its own folder when it is released.
@MainActor
final class StickerTransferModel: ObservableObject {
    struct PendingExport: Identifiable {
        let id = UUID()
        let url: URL
        let result: StickerArchive.ExportResult
    }

    /// the stickers of the library when the export screen opened
    @Published var stickers: [Sticker]
    /// the file being imported, read and checked; nil until one is chosen
    @Published var inspection: StickerArchive.Inspection?
    /// the ids of the selected items (the sticker id for an export, the sha256 for an import)
    @Published var selection: Set<String>
    /// the text of the action in progress; nil when the screen is idle
    @Published var busy: String?
    @Published var notice: StickerTransferNotice?
    /// the export sheet with the file to save; nil when it is closed
    @Published var pendingExport: PendingExport?
    /// the temporary folder of the export file
    private var exportFolder: URL?
    /// true once the screen is gone: late results are dropped
    private(set) var isClosed = false

    deinit {
        if let exportFolder {
            try? FileManager.default.removeItem(at: exportFolder)
        }
    }

    /// the stickers are there from the first drawing, so the grid does not change while the sheet rises
    init(stickers all: [Sticker]) {
        stickers = all
        selection = Set(all.map { $0.id })
    }

    func toggle(_ id: String) {
        if selection.contains(id) {
            selection.remove(id)
        } else {
            selection.insert(id)
        }
    }

    func toggleAll(_ ids: [String]) {
        if selection.count == ids.count {
            selection = []
        } else {
            selection = Set(ids)
        }
    }

    // MARK: - Export

    /// writes the selected stickers to a ZIP in a folder of its own; the sheet with the Files picker opens when it is ready
    func export() {
        guard busy == nil else {
            return
        }
        let chosen = stickers.filter { selection.contains($0.id) }
        guard !chosen.isEmpty else {
            return
        }
        removeExportFolder()
        let folder = StickerTransferModel.temporaryFolder()
        let file = folder.appendingPathComponent(StickerArchive.suggestedName())
        exportFolder = folder
        busy = NSLocalizedString("Exporting stickers…", comment: "")
        Task {
            let outcome = await Task.detached(priority: .userInitiated) { () -> Swift.Result<StickerArchive.ExportResult, Error> in
                do {
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    return .success(try StickerArchive.export(chosen, to: file))
                } catch {
                    return .failure(error)
                }
            }.value
            busy = nil
            if isClosed {
                removeExportFolder()
                return
            }
            switch outcome {
            case .success(let result):
                pendingExport = PendingExport(url: file, result: result)
            case .failure:
                removeExportFolder()
                notice = StickerTransferNotice(title: NSLocalizedString("Could not export the stickers.", comment: ""), message: "", next: .stay)
            }
        }
    }

    /// the person saved the file. The picker closes itself, before or after this call, so the result waits until the sheet is gone
    func exportSaved(_ result: StickerArchive.ExportResult) {
        pendingExport = nil
        removeExportFolder()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            self?.reportExport(result)
        }
    }

    /// back to the selection. The file is removed only here, after a save or when the screen closes, never while it may still be copied
    func exportCancelled() {
        pendingExport = nil
        removeExportFolder()
    }

    private func reportExport(_ result: StickerArchive.ExportResult) {
        guard !isClosed else {
            return
        }
        var message = StickerTransferModel.line("Exported: %lld", result.exported)
        if result.skipped > 0 {
            message += "\n" + StickerTransferModel.line("Skipped: %lld", result.skipped)
        }
        notice = StickerTransferNotice(title: NSLocalizedString("Stickers exported", comment: ""), message: message, next: .close)
    }

    private func removeExportFolder() {
        if let exportFolder {
            try? FileManager.default.removeItem(at: exportFolder)
        }
        exportFolder = nil
    }

    // MARK: - Import

    /// reads the file the person chose, off the main thread, and keeps its stickers as the choice
    func read(_ source: URL) {
        guard busy == nil else {
            return
        }
        inspection?.cleanUp()
        inspection = nil
        selection = []
        busy = NSLocalizedString("Reading file…", comment: "")
        Task {
            let outcome = await Task.detached(priority: .userInitiated) { () -> Swift.Result<StickerArchive.Inspection, Error> in
                StickerTransferModel.inspect(source)
            }.value
            busy = nil
            if isClosed {
                return
            }
            switch outcome {
            case .success(let found):
                if found.entries.isEmpty {
                    found.cleanUp()
                    notice = StickerTransferNotice(title: NSLocalizedString("This file has no valid stickers.", comment: ""), message: "", next: .chooseAnother)
                } else {
                    inspection = found
                    selection = Set(found.entries.map { $0.id })
                }
            case .failure(let error):
                var isInvalid = false
                if let archiveError = error as? StickerArchive.ArchiveError, case .invalid = archiveError {
                    isInvalid = true
                }
                let title = isInvalid
                    ? NSLocalizedString("This is not a sticker file, or it is damaged.", comment: "")
                    : NSLocalizedString("Could not read the selected file.", comment: "")
                notice = StickerTransferNotice(title: title, message: "", next: .chooseAnother)
            }
        }
    }

    /// the Files picker could not hand over the file
    func readFailed() {
        notice = StickerTransferNotice(title: NSLocalizedString("Could not read the selected file.", comment: ""), message: "", next: .chooseAnother)
    }

    /// imports the selected stickers into the library
    func importSelected() async {
        guard busy == nil, let inspection else {
            return
        }
        let chosen = inspection.entries.filter { selection.contains($0.id) }
        guard !chosen.isEmpty else {
            return
        }
        busy = NSLocalizedString("Importing stickers…", comment: "")
        let result = await StickerLibrary.shared.importEntries(chosen)
        busy = nil
        if isClosed {
            return
        }
        guard let result else {
            notice = StickerTransferNotice(title: NSLocalizedString("Could not import the stickers.", comment: ""), message: "", next: .stay)
            return
        }
        var message = StickerTransferModel.line("Imported: %lld", result.imported)
        if result.alreadyThere > 0 {
            message += "\n" + StickerTransferModel.line("Already in library: %lld", result.alreadyThere)
        }
        let invalid = inspection.invalidCount + result.invalid
        if invalid > 0 {
            message += "\n" + StickerTransferModel.line("Invalid: %lld", invalid)
        }
        notice = StickerTransferNotice(title: NSLocalizedString("Stickers imported", comment: ""), message: message, next: .close)
    }

    /// the screen closes: nothing it made stays on the disk, and late results are dropped
    func close() {
        isClosed = true
        inspection?.cleanUp()
        inspection = nil
        removeExportFolder()
    }

    // MARK: - Helpers (off the main thread)

    /// a folder of its own in the temporary folder, for one export or one copy of an imported file
    nonisolated static func temporaryFolder() -> URL {
        return FileManager.default.temporaryDirectory.appendingPathComponent("isacloud-stickers-transfer-\(UUID().uuidString)", isDirectory: true)
    }

    /// the file the person chose is read through the file coordinator (it may be in iCloud Drive), copied out, and the copy is inspected.
    /// The copy and its folder are removed afterwards; the inspection keeps its own folder until it is cleaned up.
    nonisolated static func inspect(_ source: URL) -> Swift.Result<StickerArchive.Inspection, Error> {
        let folder = temporaryFolder()
        defer {
            try? FileManager.default.removeItem(at: folder)
        }
        let copyURL = folder.appendingPathComponent("sticker-file.zip")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let scoped = source.startAccessingSecurityScopedResource()
            defer {
                if scoped {
                    source.stopAccessingSecurityScopedResource()
                }
            }
            var coordinationError: NSError?
            var copyError: Error?
            NSFileCoordinator().coordinate(readingItemAt: source, options: [.withoutChanges], error: &coordinationError) { readURL in
                do {
                    try FileManager.default.copyItem(at: readURL, to: copyURL)
                } catch {
                    copyError = error
                }
            }
            if let coordinationError {
                throw coordinationError
            }
            if let copyError {
                throw copyError
            }
            return .success(try StickerArchive.inspect(copyURL))
        } catch {
            return .failure(error)
        }
    }

    /// a line of an alert with a number, in the language of the app
    static func line(_ key: String, _ value: Int) -> String {
        return String(format: NSLocalizedString(key, comment: ""), value)
    }
}

/// isaCloud: the Files picker that saves the exported ZIP (a copy of the temporary file). The sheet closes by itself after the choice.
struct StickerExportPicker: UIViewControllerRepresentable {
    let url: URL
    let onSaved: () -> Void
    let onCancelled: () -> Void

    func makeCoordinator() -> Coordinator {
        return Coordinator(onSaved: onSaved, onCancelled: onCancelled)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {
    }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onSaved: () -> Void
        let onCancelled: () -> Void

        init(onSaved: @escaping () -> Void, onCancelled: @escaping () -> Void) {
            self.onSaved = onSaved
            self.onCancelled = onCancelled
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onSaved()
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onCancelled()
        }
    }
}

/// isaCloud: the screen to export the stickers (its file goes to the Files app, with no password) or to import them from a ZIP file.
/// Everything is selected at first; the person can choose which stickers go in the file or come into the library.
struct StickerTransferView: View {
    enum Mode: String, Identifiable {
        case export
        case importing

        var id: String {
            return rawValue
        }
    }

    @Environment(\.dismiss) private var dismiss
    @StateObject private var model: StickerTransferModel
    @State private var showImporter = false
    /// the file picker opens by itself only once
    @State private var didAskForFile = false
    private let mode: Mode

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    init(mode: Mode) {
        self.mode = mode
        _model = StateObject(wrappedValue: StickerTransferModel(stickers: mode == .export ? StickerLibrary.shared.all : []))
    }

    private var title: LocalizedStringKey {
        return mode == .export ? "Export stickers" : "Import stickers"
    }

    private var items: [StickerTransferItem] {
        if mode == .export {
            return model.stickers.enumerated().map { StickerTransferItem(id: $0.element.id, number: $0.offset + 1, url: $0.element.url) }
        }
        let entries = model.inspection?.entries ?? []
        return entries.enumerated().map { StickerTransferItem(id: $0.element.id, number: $0.offset + 1, url: $0.element.url) }
    }

    private var invalidCount: Int {
        return model.inspection?.invalidCount ?? 0
    }

    private var allSelected: Bool {
        return !items.isEmpty && model.selection.count == items.count
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if mode == .export {
                    Label("This file has no password: anyone who gets it can see the stickers.", systemImage: "lock.open")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                } else if invalidCount > 0 {
                    Label("Invalid stickers in this file, which will be left out: \(invalidCount)", systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                if items.isEmpty {
                    if model.busy != nil {
                        ProgressView()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if mode == .importing {
                        //the file picker opens by itself; this is for the case where it was closed and the screen stayed
                        Button("Choose a file") {
                            showImporter = true
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        Spacer()
                    }
                } else {
                    selectionBar
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 8) {
                            ForEach(items) { item in
                                cell(item)
                            }
                        }
                        .padding(8)
                    }
                    .disabled(model.busy != nil)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            //isaCloud: iOS 26 and later draw the toolbar buttons in neutral grey; the pink is set here, so every version looks the same
            .tint(Color("isaCloudPink"))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .tint(Color("isaCloudPink"))
                    .disabled(model.busy != nil)
                }
            }
            .safeAreaInset(edge: .bottom) {
                actionBar
            }
            .alert(model.notice?.title ?? "", isPresented: noticeBinding, presenting: model.notice) { notice in
                if notice.next == .chooseAnother {
                    Button("Choose another file") {
                        model.notice = nil
                        //(a moment later: a picker opened while the alert is closing does not appear)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                            showImporter = true
                        }
                    }
                    Button("Cancel", role: .cancel) {
                        dismiss()
                    }
                } else {
                    Button("OK", role: .cancel) {
                        if notice.next == .close {
                            dismiss()
                        }
                    }
                }
            } message: { notice in
                Text(verbatim: notice.message)
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.zip], allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first {
                        model.read(url)
                    }
                case .failure:
                    model.readFailed()
                }
            } onCancellation: {
                //nothing was read: there is nothing to choose from, so the screen closes
                if model.inspection == nil && model.busy == nil {
                    dismiss()
                }
            }
            .sheet(item: $model.pendingExport) { pending in
                StickerExportPicker(url: pending.url, onSaved: {
                    model.exportSaved(pending.result)
                }, onCancelled: {
                    model.exportCancelled()
                })
                .ignoresSafeArea()
            }
            .interactiveDismissDisabled(model.busy != nil)
            .task {
                //the file picker is still rising when the screen appears, so it opens after a short wait
                if mode == .importing, !didAskForFile {
                    didAskForFile = true
                    try? await Task.sleep(for: .milliseconds(400))
                    showImporter = true
                }
            }
            .onDisappear {
                //the export sheet makes the screen disappear on some versions: the screen is closed only when no sheet is open
                if model.pendingExport == nil {
                    model.close()
                }
            }
        }
    }

    private var noticeBinding: Binding<Bool> {
        return Binding(
            get: { model.notice != nil },
            set: { if !$0 { model.notice = nil } }
        )
    }

    /// the count of the selection and the button that selects all or none
    private var selectionBar: some View {
        let toggleTitle: LocalizedStringKey = allSelected ? "Deselect all" : "Select all"
        return HStack {
            Text("Selected: \(model.selection.count)")
                .font(.subheadline)
            Spacer()
            Button {
                model.toggleAll(items.map { $0.id })
            } label: {
                Text(toggleTitle)
            }
            .tint(Color("isaCloudPink"))
            .disabled(model.busy != nil)
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    private func cell(_ item: StickerTransferItem) -> some View {
        let selected = model.selection.contains(item.id)
        return Button {
            model.toggle(item.id)
        } label: {
            ZStack(alignment: .topTrailing) {
                StickerImageView(url: item.url)
                    .aspectRatio(1, contentMode: .fit)
                    .opacity(selected ? 1 : 0.45)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    //a white check over the pink, and a white ring: the picture behind must not show through
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(Color.white, selected ? Color("isaCloudPink") : Color.white)
                    .shadow(color: .black.opacity(0.5), radius: 1.5)
                    .padding(2)
            }
            .padding(4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Sticker \(item.number)"))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    /// the text of the work in progress, and the button of the action (disabled with nothing selected or while it works)
    private var actionBar: some View {
        let count = model.selection.count
        return VStack(spacing: 8) {
            if let busy = model.busy {
                Text(verbatim: busy)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Button {
                if mode == .export {
                    model.export()
                } else {
                    Task {
                        await model.importSelected()
                    }
                }
            } label: {
                Group {
                    if mode == .export {
                        Text("Export (\(count))")
                    } else {
                        Text("Import (\(count))")
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(Color("isaCloudPink"))
            .disabled(count == 0 || model.busy != nil)
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(.bar)
    }
}
