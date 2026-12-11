//
//  Stickers.swift
//  Monal
//
//  isaCloud: stickers (figurinhas) made from a photo. The library is kept on the device (in the group folder of the app). The picker
//  opens from the attachment menu of the chat (Favorites, All, Create) and sends a sticker at once. The editor crops the photo to a
//  square, can remove the background (Vision) and adds texts. The sticker goes out as a 512x512 PNG, uploaded like a
//  photo, with the XEP-0449 marker (see MLXMPPManager sendMessageAndAddToHistory and xmpp.m sendMessage). Only SwiftUI, Vision and CryptoKit.
//

import CoreImage
import CryptoKit
import PhotosUI
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass
import Vision

// MARK: - Library

/// isaCloud: one sticker of the library. `url` is its file: a PNG (512x512, transparent where there is no picture) or an animated GIF.
struct Sticker: Identifiable, Equatable {
    let id: String
    let created: Date
    let lastUsed: Date
    let favorite: Bool
    let sha256: String
    let url: URL
    /// true for an animated GIF sticker (see StickerLibrary.add(data:))
    let isAnimated: Bool
}

/// isaCloud: what index.json keeps for one sticker (its picture is `<id>.png`, or `<id>.gif` next to the index)
private struct StickerEntry: Codable {
    let id: String
    var created: Date
    var lastUsed: Date
    var favorite: Bool
    let sha256: String
    /// nil for a PNG, "gif" for an animated GIF. Indexes saved before GIF stickers have no field, so they are PNGs.
    var format: String? = nil
}

/// isaCloud: the stickers the person made, kept in `<app group>/stickers/`: one `<id>.png` or `<id>.gif` per sticker and an `index.json` with the
/// creation date, the last use, the favorite flag and the hash (so the same picture is not kept twice). The index is written atomically.
/// A damaged index starts the library empty, and an entry whose PNG is gone is dropped.
final class StickerLibrary: ObservableObject {
    static let shared = StickerLibrary()

    /// the stickers in no particular order (see `all`)
    @Published private var entries: [StickerEntry] = []
    private let folder: URL

    private var indexURL: URL {
        return folder.appendingPathComponent("index.json")
    }

    private init() {
        folder = HelperTools.getContainerURL(forPathComponents: ["stickers"])
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        load()
    }

    /// all stickers, the last used first (then the newest)
    var all: [Sticker] {
        return entries
            .sorted { ($0.lastUsed, $0.created) > ($1.lastUsed, $1.created) }
            .map { sticker(for: $0) }
    }

    /// the favorite stickers, in the order of `all`
    var favorites: [Sticker] {
        return all.filter { $0.favorite }
    }

    /// keeps a PNG in the library (the sticker editor makes PNGs); see add(data:)
    @discardableResult
    func add(pngData: Data) -> Sticker? {
        return add(data: pngData)
    }

    /// keeps a PNG or an animated GIF in the library. The format is read from the bytes (GIF8 or the PNG signature), not from a name,
    /// so a GIF saved from a chat is kept as a GIF. nil for any other data. A picture already there (same hash) is not kept twice: its
    /// sticker comes back instead.
    @discardableResult
    func add(data: Data) -> Sticker? {
        guard let format = StickerLibrary.format(of: data) else {
            DDLogError("Stickers: the data is neither a PNG nor a GIF")
            return nil
        }
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        if let existing = entries.first(where: { $0.sha256 == hash }) {
            return sticker(for: existing)
        }
        let id = UUID().uuidString
        // a PNG keeps no format (nil), so an index read by the builds before GIF stickers stays valid
        let stored: String? = format == "gif" ? "gif" : nil
        do {
            try data.write(to: fileURL(for: id, format: stored), options: .atomic)
        } catch {
            DDLogError("Stickers: could not write the picture: \(error)")
            return nil
        }
        let now = Date()
        let entry = StickerEntry(id: id, created: now, lastUsed: now, favorite: false, sha256: hash, format: stored)
        entries.append(entry)
        save()
        return sticker(for: entry)
    }

    /// the format of a picture from its first bytes: "gif" for GIF8, "png" for the PNG signature, nil for anything else
    static func format(of data: Data) -> String? {
        if data.starts(with: [0x47, 0x49, 0x46, 0x38]) {
            return "gif"
        }
        if data.starts(with: [0x89, 0x50, 0x4E, 0x47]) {
            return "png"
        }
        return nil
    }

    func toggleFavorite(_ id: String) {
        mutate(id) { $0.favorite.toggle() }
    }

    /// a sticker that was sent goes to the top of `all`
    func markUsed(_ id: String) {
        mutate(id) { $0.lastUsed = Date() }
    }

    func delete(_ id: String) {
        guard let entry = entries.first(where: { $0.id == id }) else {
            return
        }
        try? FileManager.default.removeItem(at: fileURL(for: id, format: entry.format))
        entries.removeAll { $0.id == id }
        save()
    }

    func url(of sticker: Sticker) -> URL {
        return sticker.url
    }

    private func mutate(_ id: String, _ change: (inout StickerEntry) -> Void) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else {
            return
        }
        change(&entries[index])
        save()
    }

    private func sticker(for entry: StickerEntry) -> Sticker {
        return Sticker(id: entry.id, created: entry.created, lastUsed: entry.lastUsed, favorite: entry.favorite, sha256: entry.sha256,
                       url: fileURL(for: entry.id, format: entry.format), isAnimated: entry.format == "gif")
    }

    /// the file of a sticker: `<id>.gif` for an animated GIF, `<id>.png` otherwise (a nil format is a PNG)
    private func fileURL(for id: String, format: String?) -> URL {
        return folder.appendingPathComponent("\(id).\(format ?? "png")")
    }

    private func load() {
        guard let data = try? Data(contentsOf: indexURL) else {
            //no index yet: an empty library
            entries = []
            return
        }
        do {
            var loaded = try JSONDecoder().decode([StickerEntry].self, from: data)
            let count = loaded.count
            //a sticker whose picture is gone is dropped from the index
            loaded.removeAll { !FileManager.default.fileExists(atPath: fileURL(for: $0.id, format: $0.format).path) }
            entries = loaded
            if loaded.count != count {
                save()
            }
        } catch {
            //a damaged index starts the library empty (the pictures stay on disk)
            DDLogError("Stickers: the index is damaged, starting empty: \(error)")
            entries = []
        }
    }

    private func save() {
        do {
            let data = try JSONEncoder().encode(entries)
            try data.write(to: indexURL, options: .atomic)
        } catch {
            DDLogError("Stickers: could not write the index: \(error)")
        }
    }
}

/// isaCloud: the decoded stickers, so the grids and the chat do not read the PNG again on every redraw
enum StickerImageCache {
    private static let cache = NSCache<NSURL, UIImage>()

    static func image(at url: URL) -> UIImage? {
        if let image = cache.object(forKey: url as NSURL) {
            return image
        }
        guard let image = UIImage(contentsOfFile: url.path) else {
            return nil
        }
        cache.setObject(image, forKey: url as NSURL)
        return image
    }
}

/// isaCloud: whether a sticker file is an animated GIF, read from its first bytes, not from its name (with OMEMO the name becomes a UUID).
/// The answer is kept per URL, so a grid does not open the file again on every redraw.
enum StickerFileKind {
    private static let cache = NSCache<NSURL, NSNumber>()

    static func isGIF(at url: URL) -> Bool {
        if let known = cache.object(forKey: url as NSURL) {
            return known.boolValue
        }
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            return false
        }
        defer {
            try? handle.close()
        }
        let head = (try? handle.read(upToCount: 4)) ?? Data()
        let gif = StickerLibrary.format(of: head) == "gif"
        cache.setObject(NSNumber(value: gif), forKey: url as NSURL)
        return gif
    }
}

/// isaCloud: a sticker from a local file, fitted in its frame (the chat shows it without a bubble, the grids in squares). An animated
/// GIF sticker plays its animation; a PNG is a still image.
struct StickerImageView: View {
    let url: URL

    var body: some View {
        if StickerFileKind.isGIF(at: url) {
            AnimatedGifView(url: url, fit: true)
        } else if let image = StickerImageCache.image(at: url) {
            Image(uiImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
        } else {
            Color(uiColor: .secondarySystemBackground)
        }
    }
}

// MARK: - Picker

/// isaCloud: the sticker sheet of the chat input: Favorites, All (the last used first) and the button to create one.
/// A tap sends the sticker at once (the chat does it through `onPick`), and the sheet closes.
struct StickerPickerView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var library = StickerLibrary.shared
    var onPick: (Sticker) -> Void

    private enum Tab: Hashable {
        case favorites
        case all
    }

    @State private var tab: Tab = .all
    @State private var showEditor = false
    /// isaCloud: the choice of the Create button: a GIF sticker (the GIF picker opens) or a sticker from an image (the editor)
    @State private var showCreateChoice = false
    @State private var pendingDelete: Sticker?
    /// isaCloud: the GIF choice is offered only when the build has a GIF provider key
    //isaCloud supervision: the sticker gallery is not tied to one account; a device with a supervised account has no other one, so "all enabled supervised" is the check
    private var canCreateWithGif: Bool {
        return GifKeys.fromBundle(Bundle.main.infoDictionary).resolved(stored: nil) != nil && !IsaCloudSupervision.allEnabledSupervised()
    }
    /// isaCloud: the sheet closes and the chat opens the GIF picker with the Sticker switch on
    var onCreateWithGif: () -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    init(onPick: @escaping (Sticker) -> Void, onCreateWithGif: @escaping () -> Void = {}) {
        self.onPick = onPick
        self.onCreateWithGif = onCreateWithGif
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Stickers", selection: $tab) {
                    Text("Favorites").tag(Tab.favorites)
                    Text("All stickers").tag(Tab.all)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding()
                content
            }
            .navigationTitle(Text("Stickers"))
            .navigationBarTitleDisplayMode(.inline)
            //isaCloud: iOS 26 and later draw the toolbar buttons and the choice dialog in neutral grey/black; the pink is set here, so every version looks the same
            .tint(Color("isaCloudPink"))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .tint(Color("isaCloudPink"))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showCreateChoice = true
                    } label: {
                        //a plain HStack: the toolbar of iOS 26 and later shows only the icon of a Label
                        HStack(spacing: 4) {
                            Image(systemName: "face.smiling")
                            Text("Create")
                        }
                        .foregroundStyle(Color("isaCloudPink"))
                    }
                    .tint(Color("isaCloudPink"))
                    .accessibilityLabel(Text("Create sticker"))
                }
            }
            .sheet(isPresented: $showEditor) {
                StickerEditorView()
            }
            .confirmationDialog("Delete sticker?", isPresented: deleteDialogBinding, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let sticker = pendingDelete {
                        library.delete(sticker.id)
                    }
                    pendingDelete = nil
                }
                Button("Cancel", role: .cancel) {
                    pendingDelete = nil
                }
            }
        }
        //isaCloud: our own choice card instead of a system dialog: iOS 26 and later draw that one in grey, with black text, and the app tint does not reach it.
        //It sits outside the NavigationStack, so the dimmed background covers the navigation bar too.
        .overlay {
            if showCreateChoice {
                createChoiceCard
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: showCreateChoice)
    }

    /// isaCloud: the two ways to create a sticker, over a dimmed background (a tap outside closes it)
    private var createChoiceCard: some View {
        ZStack {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
                .onTapGesture {
                    showCreateChoice = false
                }
                .accessibilityHidden(true)
            VStack(spacing: 12) {
                Text("Create sticker")
                    .font(.headline)
                    .padding(.bottom, 4)
                if canCreateWithGif {
                    Button {
                        showCreateChoice = false
                        onCreateWithGif()
                        dismiss()
                    } label: {
                        Label("With GIF", systemImage: "sparkles.rectangle.stack")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
                Button {
                    showCreateChoice = false
                    showEditor = true
                } label: {
                    Label("With image", systemImage: "photo")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                Button("Cancel") {
                    showCreateChoice = false
                }
                .padding(.top, 2)
            }
            .controlSize(.large)
            .tint(Color("isaCloudPink"))
            .padding(20)
            .frame(maxWidth: 320)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
            .shadow(color: .black.opacity(0.15), radius: 20, y: 8)
            .padding(.horizontal, 24)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
        }
    }

    private var deleteDialogBinding: Binding<Bool> {
        return Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        )
    }

    @ViewBuilder
    private var content: some View {
        let shown = tab == .favorites ? library.favorites : library.all
        if library.all.isEmpty {
            ContentUnavailableView {
                Label("No stickers yet", systemImage: "face.smiling")
            } actions: {
                Button("Create sticker") {
                    showCreateChoice = true
                }
                .buttonStyle(.borderedProminent)
            }
        } else if shown.isEmpty {
            ContentUnavailableView("No favorite stickers yet", systemImage: "star")
        } else {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(shown) { sticker in
                        StickerImageView(url: sticker.url)
                            .aspectRatio(1, contentMode: .fit)
                            .padding(4)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                onPick(sticker)
                                dismiss()
                            }
                            .contextMenu {
                                Button {
                                    library.toggleFavorite(sticker.id)
                                } label: {
                                    if sticker.favorite {
                                        Label("Remove from favorites", systemImage: "star.slash")
                                    } else {
                                        Label("Favorite", systemImage: "star")
                                    }
                                }
                                Button(role: .destructive) {
                                    pendingDelete = sticker
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                            .accessibilityElement()
                            .accessibilityLabel(Text("Sticker"))
                            .accessibilityAddTraits(.isButton)
                    }
                }
                .padding(8)
            }
        }
    }
}

// MARK: - Editor

/// isaCloud: the colours of the texts; index 1 is black (its outline is white, the others have a black outline)
enum StickerTextColors {
    static let all: [Color] = [.white, .black, .yellow, .pink, .blue]
    static let blackIndex = 1
}

/// isaCloud: a text on the sticker. Its centre and its size are fractions of the square (the preview and the PNG use the same numbers).
struct StickerText: Identifiable, Equatable {
    let id = UUID()
    var text: String
    var colorIndex: Int = 0
    /// the centre, from 0 to 1 of the side
    var x: CGFloat = 0.5
    var y: CGFloat = 0.5
    /// 1 is 11% of the side
    var scale: CGFloat = 1
}

/// isaCloud: the sticker as drawn on a square of `side` points: the photo cropped to the square (zoom and offset), and the texts over it.
/// The editor shows it at a few hundred points, and the PNG is drawn by ImageRenderer at 512 points; everything is a fraction of the side.
/// It has no background, so the transparent parts of the PNG stay transparent.
struct StickerCanvas: View {
    let side: CGFloat
    let photo: UIImage?
    let zoom: CGFloat
    /// the position of the photo, as a fraction of the side from its centre
    let offset: CGSize
    let texts: [StickerText]

    /// the margin around the crop square, as a fraction of the side
    static let margin: CGFloat = 0.06

    /// the size of the crop square on a square of `side` points
    static func frame(side: CGFloat) -> CGSize {
        let largest = side * (1 - 2 * margin)
        return CGSize(width: largest, height: largest)
    }

    var body: some View {
        ZStack {
            if let photo {
                let frame = StickerCanvas.frame(side: side)
                //isaCloud: contain, so the whole photo is visible at zoom 1 (smaller than the frame on one side if it is not square)
                let base = min(frame.width / photo.size.width, frame.height / photo.size.height)
                Image(uiImage: photo)
                    .resizable()
                    .frame(width: photo.size.width * base * zoom, height: photo.size.height * base * zoom)
                    .offset(x: offset.width * side, y: offset.height * side)
                    .frame(width: frame.width, height: frame.height)
                    .clipped()
            }
            ForEach(texts) { item in
                StickerTextView(item: item, side: side)
                    .offset(x: (item.x - 0.5) * side, y: (item.y - 0.5) * side)
            }
        }
        .frame(width: side, height: side)
    }
}

/// isaCloud: one text of the sticker: white by default, with an outline (black, or white for black text), in a rounded heavy font.
/// A text that would pass 90% of the side is drawn smaller (see fittedFontSize). The size is measured with UIKit and not left to
/// minimumScaleFactor: the fill and the outline are 9 Texts, and each one would shrink on its own.
struct StickerTextView: View {
    let item: StickerText
    let side: CGFloat

    /// the box of the text, as a fraction of the side
    static let fitFraction: CGFloat = 0.9
    /// the font size at scale 1, as a fraction of the side
    static let fontFraction: CGFloat = 0.11

    /// isaCloud: the width where the lines break, proportional to the font size. The break width follows the font, so pinching only
    /// changes the size and keeps the same lines (the manual Enter and the automatic breaks).
    static func wrapWidth(_ fontSize: CGFloat) -> CGFloat {
        fontSize * (fitFraction / fontFraction)
    }

    var body: some View {
        let fontSize = StickerTextView.fittedFontSize(item.text, side: side, scale: item.scale)
        let font = Font.system(size: fontSize, weight: .heavy, design: .rounded)
        let fill = StickerTextColors.all[item.colorIndex]
        let outline: Color = item.colorIndex == StickerTextColors.blackIndex ? .white : .black
        let thickness = max(1, side * 0.008 * item.scale)
        ZStack {
            //the outline is the same text drawn in eight directions behind the fill
            ForEach(0..<8, id: \.self) { step in
                let angle = Double(step) * Double.pi / 4
                Text(item.text)
                    .font(font)
                    .foregroundStyle(outline)
                    .offset(x: CGFloat(cos(angle)) * thickness, y: CGFloat(sin(angle)) * thickness)
            }
            Text(item.text)
                .font(font)
                .foregroundStyle(fill)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: Self.wrapWidth(fontSize))
        .fixedSize(horizontal: false, vertical: true)
    }

    /// isaCloud: the box of a text on a square of `side` points, as the text is drawn: the font size of fittedFontSize and the same line
    /// breaks (the break width follows the font, see wrapWidth). The pinch uses it to find the text under the fingers.
    static func textSize(_ text: String, side: CGFloat, scale: CGFloat) -> CGSize {
        let size = fittedFontSize(text, side: side, scale: scale)
        let plain = UIFont.systemFont(ofSize: size, weight: .heavy)
        let font = plain.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? plain
        let wrap = wrapWidth(size)
        let box = (text as NSString).boundingRect(
            with: CGSize(width: wrap, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font],
            context: nil
        )
        return CGSize(width: min(box.width, wrap), height: box.height)
    }

    /// the font size of the text: the size of its scale, made smaller by steps of 0.85 until the text fits the box (9 tries at most).
    /// It is measured with the same rounded heavy font as the Text, so the preview (320) and the PNG (512) break the lines the same way.
    static func fittedFontSize(_ text: String, side: CGFloat, scale: CGFloat) -> CGFloat {
        let limit = side * fitFraction
        var size = side * fontFraction * scale
        for _ in 0..<9 {
            let plain = UIFont.systemFont(ofSize: size, weight: .heavy)
            let font = plain.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? plain
            let wrap = wrapWidth(size)
            let box = (text as NSString).boundingRect(
                with: CGSize(width: wrap, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: font],
                context: nil
            )
            //a word wider than the break width does not fit either; the box above breaks it in the middle, so each word is measured alone
            let widestWord = text.split(whereSeparator: { $0.isWhitespace }).map {
                (String($0) as NSString).size(withAttributes: [.font: font]).width
            }.max() ?? 0
            if box.width <= limit && box.height <= limit && widestWord <= wrap {
                return size
            }
            size *= 0.85
        }
        return size
    }
}

/// isaCloud: the transparent area of the picture is drawn as a chequered background, in the editor only
private struct Checkerboard: View {
    var body: some View {
        Canvas { context, size in
            let cell: CGFloat = 12
            let columns = Int((size.width / cell).rounded(.up))
            let rows = Int((size.height / cell).rounded(.up))
            for row in 0..<rows {
                for column in 0..<columns where (row + column) % 2 == 0 {
                    let rect = CGRect(x: CGFloat(column) * cell, y: CGFloat(row) * cell, width: cell, height: cell)
                    context.fill(Path(rect), with: .color(Color(uiColor: .systemGray5)))
                }
            }
        }
        .background(Color(uiColor: .systemBackground))
    }
}

/// isaCloud: the pinch of the preview, in UIKit. The SwiftUI MagnifyGesture lost to the ScrollView and to the gestures of the texts and
/// the photo, so it worked only on some points of the square. A UIPinchGestureRecognizer on the superview takes the two fingers from
/// anywhere on the square (see PinchCatcherView).
private struct PinchCatcher: UIViewRepresentable {
    /// the point between the fingers (in points, from the top-left corner of the square) when the pinch begins
    var onBegan: (CGPoint) -> Void
    /// the scale since the pinch began (1 at the start) and the point between the fingers
    var onChanged: (CGFloat, CGPoint) -> Void
    var onEnded: () -> Void

    func makeCoordinator() -> Coordinator {
        return Coordinator()
    }

    func makeUIView(context: Context) -> PinchCatcherView {
        let view = PinchCatcherView()
        view.coordinator = context.coordinator
        context.coordinator.catcher = view
        return view
    }

    func updateUIView(_ view: PinchCatcherView, context: Context) {
        //the closures of the newest view are kept, so they read the newest state
        context.coordinator.onBegan = onBegan
        context.coordinator.onChanged = onChanged
        context.coordinator.onEnded = onEnded
    }

    /// isaCloud: the target and the delegate of the recognizer. Only the touches inside the square count, and the pinch does not stop the
    /// taps and the drags of the texts and the photo.
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onBegan: (CGPoint) -> Void = { _ in }
        var onChanged: (CGFloat, CGPoint) -> Void = { _, _ in }
        var onEnded: () -> Void = {}
        weak var catcher: UIView?

        @objc func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
            guard let catcher else {
                return
            }
            switch recognizer.state {
            case .began:
                onBegan(recognizer.location(in: catcher))
            case .changed:
                //one finger alone is not a pinch: this update is ignored
                guard recognizer.numberOfTouches >= 2 else {
                    return
                }
                onChanged(recognizer.scale, recognizer.location(in: catcher))
            case .ended, .cancelled, .failed:
                onEnded()
            default:
                break
            }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let catcher else {
                return false
            }
            return catcher.bounds.contains(touch.location(in: catcher))
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            return true
        }
    }
}

/// isaCloud: the pinch recognizer of the preview. The sheet (drag to close) and the ScrollView have their own pans, and they started to move
/// before the pinch was recognized. So when the second finger lands on the square, the pans of the ancestors are switched off (switching a
/// pan off cancels it), and reset (the end, the failure or the cancel of the pinch) switches them on again.
private final class StickerPinchRecognizer: UIPinchGestureRecognizer {
    /// the square: its ancestors (the sheet, the ScrollView, the window) are searched for the pans
    weak var catcher: UIView?
    private var disabledPans: [UIPanGestureRecognizer] = []

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        //one finger alone is not a pinch yet: the pans stay on until the second finger lands on the square
        guard numberOfTouches >= 2, let catcher else {
            return
        }
        var view: UIView? = catcher.superview
        while let current = view {
            for other in current.gestureRecognizers ?? [] {
                if other !== self, let pan = other as? UIPanGestureRecognizer, pan.isEnabled {
                    pan.isEnabled = false
                    disabledPans.append(pan)
                }
            }
            view = current.superview
        }
    }

    override func reset() {
        super.reset()
        for pan in disabledPans {
            pan.isEnabled = true
        }
        disabledPans.removeAll()
    }
}

/// isaCloud: the UIView of PinchCatcher. It takes no touches (hitTest is nil), so the texts and the photo under it keep them. Its only job is
/// to keep the pinch recognizer on its window: the recognizer is added once when the view is in a window, and taken off when it leaves.
private final class PinchCatcherView: UIView {
    weak var coordinator: PinchCatcher.Coordinator?
    private weak var recognizerHost: UIView?
    private var recognizer: UIPinchGestureRecognizer?

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        return nil
    }

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        attachIfNeeded()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        attachIfNeeded()
    }

    private func attachIfNeeded() {
        //the recognizer goes on the window: the touches on the square are hit-tested to SwiftUI's hosting view, an ancestor of this
        //view and not a descendant of its superview, so a recognizer on the superview would never see them (the delegate keeps the square)
        guard superview != nil, let host = window else {
            detach()
            return
        }
        guard host !== recognizerHost, let coordinator else {
            return
        }
        detach()
        let pinch = StickerPinchRecognizer(target: coordinator, action: #selector(PinchCatcher.Coordinator.handlePinch(_:)))
        pinch.catcher = self
        pinch.delegate = coordinator
        pinch.cancelsTouchesInView = false
        pinch.delaysTouchesBegan = false
        host.addGestureRecognizer(pinch)
        recognizer = pinch
        recognizerHost = host
    }

    private func detach() {
        if let recognizer, let host = recognizerHost {
            host.removeGestureRecognizer(recognizer)
        }
        recognizer = nil
        recognizerHost = nil
    }
}

/// isaCloud: the texts of the editor over the picture. A tap selects a text (its field shows below the picture) and a drag moves it.
/// The pinch is not here: the preview of StickerEditorView resizes the selected text. A text can be anywhere on the square: over the picture or in its transparent margin.
private struct EditableTextLayer: View {
    let side: CGFloat
    @Binding var texts: [StickerText]
    @Binding var selected: UUID?
    //not private: the memberwise initializer is used by StickerEditorView (same file)
    @State var dragID: UUID?
    @State var dragStart = CGPoint.zero

    var body: some View {
        ZStack {
            ForEach(texts) { item in
                StickerTextView(item: EditableTextLayer.shown(item), side: side)
                    .padding(4)
                    //isaCloud: the selected text has a light background, so it is easy to see which text the pinch changes
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(selected == item.id ? 0.15 : 0)))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color.accentColor, lineWidth: 2)
                            .opacity(selected == item.id ? 1 : 0)
                    )
                    .offset(x: (item.x - 0.5) * side, y: (item.y - 0.5) * side)
                    .onTapGesture {
                        selected = item.id
                    }
                    .gesture(
                        DragGesture()
                            .onChanged { value in
                                move(item.id, value.translation)
                            }
                            .onEnded { _ in
                                dragID = nil
                            }
                    )
            }
        }
        .frame(width: side, height: side)
    }

    /// an empty text shows its placeholder, so it can be found and selected
    static func shown(_ item: StickerText) -> StickerText {
        var copy = item
        if copy.text.isEmpty {
            copy.text = NSLocalizedString("Text", comment: "placeholder of a new text on a sticker, shown until it is typed")
        }
        return copy
    }

    private func move(_ id: UUID, _ translation: CGSize) {
        guard let index = texts.firstIndex(where: { $0.id == id }) else {
            return
        }
        if dragID != id {
            dragID = id
            dragStart = CGPoint(x: texts[index].x, y: texts[index].y)
        }
        texts[index].x = clampValue(dragStart.x + translation.width / side, 0, 1)
        texts[index].y = clampValue(dragStart.y + translation.height / side, 0, 1)
    }
}

/// isaCloud: the editor of a sticker: choose the photo, crop it (square, drag and pinch), remove the background (optional),
/// add texts, and save the 512x512 PNG to the library.
struct StickerEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var pickerItem: PhotosPickerItem?
    @State private var showPhotoPicker = false
    /// the picture as chosen, and the one in use (the same, or the one without its background)
    @State private var originalPhoto: UIImage?
    @State private var photo: UIImage?
    @State private var backgroundRemoved = false
    @State private var removingBackground = false
    @State private var showRemovalFailed = false
    @State private var showSaveFailed = false
    @State private var zoom: CGFloat = 1
    @State private var zoomStart: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var offsetStart: CGSize = .zero
    @State private var texts: [StickerText] = []
    @State private var selectedText: UUID?
    @FocusState private var textFocused: Bool
    /// isaCloud: the target of the pinch, chosen when it starts: the selected text, or else the photo (nil)
    @State private var pinching = false
    @State private var pinchTarget: UUID?
    @State private var textScaleStart: CGFloat = 1
    /// isaCloud: the point between the fingers at the start of the pinch, as a fraction of the side from the centre
    @State private var pinchCentroidStart = CGPoint.zero

    /// the side of the preview, in points (the PNG is 512 pixels)
    private static let previewSide: CGFloat = 320
    private static let outputSide: CGFloat = 512

    var body: some View {
        NavigationStack {
            Group {
                if photo == nil {
                    ContentUnavailableView {
                        Label("Choose photo", systemImage: "photo.on.rectangle")
                    } actions: {
                        Button("Choose photo") {
                            showPhotoPicker = true
                        }
                        .buttonStyle(.borderedProminent)
                    }
                } else {
                    editor
                }
            }
            .navigationTitle(Text("Create sticker"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        save()
                    }
                    .disabled(photo == nil || removingBackground)
                }
            }
            .photosPicker(isPresented: $showPhotoPicker, selection: $pickerItem, matching: .images)
            //choosing a photo is the only way to start, so the picker opens at once (a moment later: the sheet must be up to present it)
            .onAppear {
                if photo == nil {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        showPhotoPicker = true
                    }
                }
            }
            .onChange(of: pickerItem) { _, item in
                Task {
                    await load(item)
                }
            }
            .alert("Could not remove the background", isPresented: $showRemovalFailed) {
                Button("Close", role: .cancel) {}
            }
            .alert("Could not save the sticker", isPresented: $showSaveFailed) {
                Button("Close", role: .cancel) {}
            }
        }
    }

    private var editor: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(spacing: 16) {
                preview

                //while a text is typed the buttons are not needed: without them the field and its colours stay above the keyboard
                if !textFocused {
                VStack(spacing: 8) {
                    Button {
                        showPhotoPicker = true
                    } label: {
                        Label("Choose photo", systemImage: "photo.on.rectangle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        toggleBackground()
                    } label: {
                        if backgroundRemoved {
                            Label("Restore background", systemImage: "photo")
                                .frame(maxWidth: .infinity)
                        } else {
                            Label("Remove background", systemImage: "scissors")
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(removingBackground)

                    Button {
                        addText()
                    } label: {
                        Text("Aa")
                            .font(.title3.weight(.bold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(Text("Text"))
                }
                }

                if let index = selectedIndex {
                    textRow(index)
                        .id("textRow")
                }
            }
            .padding()
        }
        //isaCloud: no scrolling while the preview is pinched (the pan of the ScrollView would fight the pinch)
        .scrollDisabled(pinching)
        //the keyboard only keeps the field in sight: the colours below it are scrolled into sight too (after the keyboard is up)
        .onChange(of: textFocused) { _, focused in
            if focused {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    withAnimation {
                        proxy.scrollTo("textRow", anchor: .bottom)
                    }
                }
            }
        }
        //isaCloud: a text that grows (new lines) keeps its field in sight while it is typed
        .onChange(of: selectedTextValue) { _, _ in
            if textFocused {
                withAnimation {
                    proxy.scrollTo("textRow", anchor: .bottom)
                }
            }
        }
        }
    }

    /// the square where the sticker is made: the chequered background, the picture, the guide of the crop square, and the texts
    private var preview: some View {
        ZStack {
            Checkerboard()
            StickerCanvas(side: Self.previewSide, photo: photo, zoom: zoom, offset: offset, texts: [])
            let frame = StickerCanvas.frame(side: Self.previewSide)
            //isaCloud: a black dashed line, as on Android, over a thin white line: the black shows on the chequered background and on light
            //photos, the white on dark photos and on the dark chequered background of dark mode
            ZStack {
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(Color.white.opacity(0.7), lineWidth: 1.5)
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(Color.black.opacity(0.75), style: StrokeStyle(lineWidth: 1.5, dash: [6, 6]))
            }
            .frame(width: frame.width, height: frame.height)
            .allowsHitTesting(false)
            EditableTextLayer(side: Self.previewSide, texts: $texts, selected: $selectedText)
            if removingBackground {
                ProgressView()
            }
        }
        .frame(width: Self.previewSide, height: Self.previewSide)
        //isaCloud: the pinch is UIKit (see PinchCatcher): the catcher takes no touches, so the texts and the photo keep their taps and drags
        .overlay {
            PinchCatcher(
                onBegan: { centroid in
                    beginPinch(at: centroid)
                },
                onChanged: { scale, centroid in
                    updatePinch(scale: scale, centroid: centroid)
                },
                onEnded: {
                    endPinch()
                }
            )
            .frame(width: Self.previewSide, height: Self.previewSide)
            //isaCloud: the catcher is a representable inside the ZStack, and SwiftUI would take the taps and drags of the texts for it
            .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture()
                .onChanged { value in
                    //while the pinch runs, the drag of one finger does not move the photo
                    guard !pinching else {
                        return
                    }
                    let limit = photoLimit(at: zoom)
                    offset = CGSize(
                        width: clampValue(offsetStart.width + value.translation.width / Self.previewSide, -limit.width, limit.width),
                        height: clampValue(offsetStart.height + value.translation.height / Self.previewSide, -limit.height, limit.height)
                    )
                }
                .onEnded { _ in
                    offsetStart = offset
                }
        )
        //isaCloud: the double tap is declared first, so the single tap waits for it; the texts take their own taps (they are over this view)
        .onTapGesture(count: 2) {
            withAnimation {
                zoom = 1
                zoomStart = 1
                offset = .zero
                offsetStart = .zero
            }
        }
        .onTapGesture {
            selectedText = nil
            textFocused = false
        }
    }

    /// the field and the colours of the selected text, and the button that deletes it
    @ViewBuilder
    private func textRow(_ index: Int) -> some View {
        //the field takes the whole line (with the delete button), the colours go below it
        let id = texts[index].id
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                //isaCloud: several lines (Enter makes a new line, up to 4), 60 characters counted as graphemes (an emoji is 1)
                TextField("Text", text: $texts[index].text, axis: .vertical)
                    .lineLimit(1...4)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: .infinity)
                    .focused($textFocused)
                    .onChange(of: texts[index].text) { _, _ in
                        //found by id: the list may have changed while the text was typed; a pasted text is cut too
                        if let current = texts.firstIndex(where: { $0.id == id }), texts[current].text.count > 60 {
                            texts[current].text = String(texts[current].text.prefix(60))
                        }
                    }
                Button {
                    textFocused = false
                    selectedText = nil
                } label: {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title2)
                }
                .accessibilityLabel(Text("Finish text"))
                Button(role: .destructive) {
                    texts.remove(at: index)
                    selectedText = nil
                } label: {
                    Image(systemName: "trash")
                }
                .accessibilityLabel(Text("Delete"))
            }
            HStack(spacing: 14) {
                colorButtons(index)
            }
        }
    }

    /// the colours of the selected text
    @ViewBuilder
    private func colorButtons(_ index: Int) -> some View {
            ForEach(0..<StickerTextColors.all.count, id: \.self) { colorIndex in
                Circle()
                    .fill(StickerTextColors.all[colorIndex])
                    .overlay(Circle().stroke(Color.secondary.opacity(0.6), lineWidth: 1))
                    .frame(width: 26, height: 26)
                    .overlay(
                        Circle()
                            .stroke(Color.accentColor, lineWidth: texts[index].colorIndex == colorIndex ? 3 : 0)
                            .padding(-3)
                    )
                    .onTapGesture {
                        texts[index].colorIndex = colorIndex
                    }
            }
    }

    private var selectedIndex: Int? {
        return texts.firstIndex { $0.id == selectedText }
    }

    /// the text of the selected text (empty when none), to follow its changes
    private var selectedTextValue: String {
        return selectedIndex.map { texts[$0].text } ?? ""
    }

    /// how far the photo can move from the centre at this zoom (fractions of the side). A side that is bigger than the frame keeps
    /// the frame covered; a side that is smaller can move inside the frame (so the photo is never cut by an empty gap)
    private func photoLimit(at zoom: CGFloat) -> CGSize {
        guard let photo else {
            return .zero
        }
        let frame = StickerCanvas.frame(side: 1)
        let base = min(frame.width / photo.size.width, frame.height / photo.size.height)
        return CGSize(
            width: abs(photo.size.width * base * zoom - frame.width) / 2,
            height: abs(photo.size.height * base * zoom - frame.height) / 2
        )
    }

    private func clampedOffset(_ value: CGSize, at zoom: CGFloat) -> CGSize {
        let limit = photoLimit(at: zoom)
        return CGSize(
            width: clampValue(value.width, -limit.width, limit.width),
            height: clampValue(value.height, -limit.height, limit.height)
        )
    }

    /// isaCloud: the pinch begins: the selected text is its target, or else the photo; the start values are kept for the whole pinch
    private func beginPinch(at centroid: CGPoint) {
        pinching = true
        //isaCloud: a pinch on a text that is not selected yet selects the text under the fingers, and the pinch changes it
        if selectedText == nil {
            selectedText = textUnder(centroid)
        }
        pinchTarget = selectedText
        zoomStart = zoom
        offsetStart = offset
        textScaleStart = selectedIndex.map { texts[$0].scale } ?? 1
        pinchCentroidStart = pinchFraction(centroid)
    }

    /// isaCloud: the text under a point of the preview (in points, from the top-left corner), with a margin of 16 points around its box so it
    /// is easy to hit. Texts that overlap: the last one (drawn on top) wins. nil when the point is over no text.
    private func textUnder(_ point: CGPoint) -> UUID? {
        let margin: CGFloat = 16
        var found: UUID?
        for item in texts {
            let size = StickerTextView.textSize(EditableTextLayer.shown(item).text, side: Self.previewSide, scale: item.scale)
            let centre = CGPoint(x: item.x * Self.previewSide, y: item.y * Self.previewSide)
            let box = CGRect(
                x: centre.x - size.width / 2 - margin,
                y: centre.y - size.height / 2 - margin,
                width: size.width + 2 * margin,
                height: size.height + 2 * margin
            )
            if box.contains(point) {
                found = item.id
            }
        }
        return found
    }

    /// isaCloud: the pinch goes on: the text is scaled, or the photo is zoomed around the point between the fingers
    private func updatePinch(scale: CGFloat, centroid: CGPoint) {
        if let id = pinchTarget {
            if let index = texts.firstIndex(where: { $0.id == id }) {
                texts[index].scale = clampValue(textScaleStart * scale, 0.4, 3)
            }
            return
        }
        let newZoom = clampValue(zoomStart * scale, 1, 4)
        let now = pinchFraction(centroid)
        let ratio = newZoom / zoomStart
        //the point of the photo that was under the fingers at the start stays under them, and the photo follows them when they move
        let newOffset = CGSize(
            width: now.x - (pinchCentroidStart.x - offsetStart.width) * ratio,
            height: now.y - (pinchCentroidStart.y - offsetStart.height) * ratio
        )
        zoom = newZoom
        offset = clampedOffset(newOffset, at: newZoom)
    }

    private func endPinch() {
        pinching = false
        pinchTarget = nil
        zoomStart = zoom
        offsetStart = offset
    }

    /// a point of the preview (in points, from its top-left corner) as a fraction of the side from the centre
    private func pinchFraction(_ point: CGPoint) -> CGPoint {
        return CGPoint(x: point.x / Self.previewSide - 0.5, y: point.y / Self.previewSide - 0.5)
    }

    private func load(_ item: PhotosPickerItem?) async {
        guard let item, let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
            return
        }
        let normalized = StickerPhoto.normalized(image, maxSide: 2048)
        originalPhoto = normalized
        photo = normalized
        backgroundRemoved = false
        zoom = 1
        zoomStart = 1
        offset = .zero
        offsetStart = .zero
    }

    private func toggleBackground() {
        if backgroundRemoved {
            photo = originalPhoto
            backgroundRemoved = false
            offset = clampedOffset(offset, at: zoom)
            offsetStart = offset
            return
        }
        guard let original = originalPhoto else {
            return
        }
        removingBackground = true
        Task {
            let result = await StickerPhoto.removeBackground(from: original)
            removingBackground = false
            if let result {
                photo = result
                backgroundRemoved = true
                offset = clampedOffset(offset, at: zoom)
                offsetStart = offset
            } else {
                showRemovalFailed = true
            }
        }
    }

    private func addText() {
        let item = StickerText(text: "")
        texts.append(item)
        selectedText = item.id
        textFocused = true
    }

    /// renders the square at 512 points (a PNG of 512 pixels, transparent outside the picture and the texts) and adds it to the library
    private func save() {
        let shown = texts.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let renderer = ImageRenderer(content: StickerCanvas(side: Self.outputSide, photo: photo, zoom: zoom, offset: offset, texts: shown))
        renderer.scale = 1
        guard let image = renderer.uiImage, let png = image.pngData(), StickerLibrary.shared.add(pngData: png) != nil else {
            DDLogError("Stickers: could not render the sticker")
            showSaveFailed = true
            return
        }
        dismiss()
    }
}

/// isaCloud: photo helpers of the editor: the upright picture, and the background removal with Vision (the foreground subject)
enum StickerPhoto {
    /// the picture turned upright and made smaller than `maxSide` (a 512 sticker does not need more pixels)
    static func normalized(_ image: UIImage, maxSide: CGFloat) -> UIImage {
        let longest = max(image.size.width, image.size.height)
        guard longest > 0 else {
            return image
        }
        let scale = min(1, maxSide / longest)
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    /// the picture with its background removed (transparent), or nil when Vision can not do it (the simulator may not)
    static func removeBackground(from image: UIImage) async -> UIImage? {
        guard let cgImage = image.cgImage else {
            return nil
        }
        return await Task.detached(priority: .userInitiated) { () -> UIImage? in
            let request = VNGenerateForegroundInstanceMaskRequest()
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
                guard let observation = request.results?.first, !observation.allInstances.isEmpty else {
                    return nil
                }
                let buffer = try observation.generateMaskedImage(ofInstances: observation.allInstances, from: handler, croppedToInstancesExtent: true)
                let ciImage = CIImage(cvPixelBuffer: buffer)
                let context = CIContext()
                guard let output = context.createCGImage(ciImage, from: ciImage.extent) else {
                    return nil
                }
                return UIImage(cgImage: output)
            } catch {
                DDLogError("Stickers: background removal failed: \(error)")
                return nil
            }
        }.value
    }
}

/// isaCloud: a value kept between two limits
private func clampValue<T: Comparable>(_ value: T, _ lower: T, _ upper: T) -> T {
    return min(upper, max(lower, value))
}
