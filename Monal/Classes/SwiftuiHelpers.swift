//
//  ContactDetailsInterface.swift
//  Monal
//
//  Created by Jan on 22.10.21.
//  Copyright © 2021 Monal.im. All rights reserved.
//

//see https://davedelong.com/blog/2018/01/19/simplifying-swift-framework-development/ for explanation of @_exported
@_exported import Foundation
@_exported import CocoaLumberjack
//@_exported import CocoaLumberjackSwift
@_exported import Logging
@_exported import SwiftUI
@_exported import monalxmpp
@_exported import Combine
import PhotosUI
import Photos
import UniformTypeIdentifiers
import FLAnimatedImage
import CropViewController
import SafariServices
import WebKit
import NotificationBannerSwift

//see https://stackoverflow.com/a/62207329/3528174
//and https://www.hackingwithswift.com/forums/100-days-of-swiftui/extending-shapestyle-for-adding-colors-instead-of-extending-color/12324
public extension ShapeStyle where Self == Color {
    static var interpolatedWindowBackground: Color { Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor.systemBackground : UIColor.secondarySystemBackground }) }
    static var background: Color { Color(UIColor.systemBackground) }
}

@objcMembers
class MonalFloatingNotificationBanner: FloatingNotificationBanner {
    public init(title: String? = nil, subtitle: String? = nil, style: BannerStyle = .info, colors: BannerColorsProtocol? = nil) {
        super.init(
            title: title,
            subtitle: subtitle,
            style: style,
            colors: colors
        )
    }
    
    required public init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
        
class SheetDismisserProtocol: ObservableObject {
    weak var host: UIHostingController<AnyView>? = nil
    func dismiss() {
        host?.dismiss(animated: true)
    }
    func dismissWithoutAnimation() {
        host?.dismiss(animated: false)
    }
    func replace<V>(with view: V) where V: View {
        host?.rootView = AnyView(view)
    }
}

func getContactList(viewContact: (ObservableKVOWrapper<MLContact>?)) -> OrderedSet<ObservableKVOWrapper<MLContact>> {
    if let contact = viewContact {
        if(contact.isMuc) {
            //this uses the account the muc belongs to and treats every other account to be remote,
            //even when multiple accounts of the same monal instance are in the same group
            var contactList : OrderedSet<ObservableKVOWrapper<MLContact>> = OrderedSet()
            for memberInfo in Array(DataLayer.sharedInstance().getMembersAndParticipants(ofMuc: contact.contactJid, forAccountID: contact.accountID)) {
                //jid can be participant_jid (if currently joined to muc) or member_jid (if not joined but member of muc)
                guard let jid = memberInfo["participant_jid"] as? String ?? memberInfo["member_jid"] as? String else {
                    continue
                }
                contactList.append(ObservableKVOWrapper<MLContact>(MLContact.createContact(fromJid: jid, andAccountID: contact.accountID)))
            }
            return contactList
        } else {
            return [contact]
        }
    } else {
        return []
    }
}

//isaCloud: the number the lists behind "Group Members" / "Channel Participants" show (the channel list leaves out ourselves)
func countMucPersons(of contact: ObservableKVOWrapper<MLContact>, ownJid: String) -> Int {
    guard contact.isMuc else {
        return 0
    }
    if contact.obj.mucType == kMucTypeGroup {
        //exactly the list of the group members screen (it merges entries of the same contact)
        return getContactList(viewContact: contact).count
    }
    var nicks = Set<String>()
    for memberInfo in Array(DataLayer.sharedInstance().getMembersAndParticipants(ofMuc: contact.obj.contactJid, forAccountID: contact.obj.accountID)) {
        let jid = memberInfo["participant_jid"] as? String ?? memberInfo["member_jid"] as? String
        if let nick = memberInfo["room_nick"] as? String, jid != ownJid {
            nicks.insert(nick)
        }
    }
    return nicks.count
}

//isaCloud: "X members" for a group, "X participants" for a channel
func mucPersonCountLabel(isGroup: Bool, count: Int) -> String {
    if isGroup {
        return count == 1 ? NSLocalizedString("1 member", comment: "") : String(format: NSLocalizedString("%d members", comment: ""), count)
    }
    return count == 1 ? NSLocalizedString("1 participant", comment: "") : String(format: NSLocalizedString("%d participants", comment: ""), count)
}

func promisifyMucAction(account: xmpp, mucJid: String, action: @escaping () throws -> Void) -> Promise<monal_void_block_t?> {
    return Promise<monal_void_block_t?> { seal in
        //isaCloud: C22, the action closures are written inside SwiftUI view bodies, so they are isolated to the main actor; on iOS 27 running one
        //on a background queue traps in the runtime isolation check (crash inviting someone from the channel participants list, 11/11/2026).
        //The actions only send stanzas (ObjC, thread safe), so they run on the main queue now.
        DispatchQueue.main.async {
            account.mucProcessor.addUIHandler({_data in let data = _data as! NSDictionary
                let success : Bool = data["success"] as! Bool;
                if !success {
                    seal.reject(data["errorMessage"] as? String ?? "Unknown error!")
                } else {
                    if let callback = data["callback"] {
                        seal.fulfill(objcCast(callback) as monal_void_block_t)
                    } else {
                        seal.fulfill(nil)
                    }
                }
            }, forMuc:mucJid)
            do {
                try action()
            } catch {
                seal.reject(error)
            }
            
        }
    }
}

func mucAffiliationToString(_ affiliation: String?, _ role: String? = nil) -> String {
    if let affiliation = affiliation {
        if affiliation == kMucAffiliationOwner {
            return NSLocalizedString("Owner", comment:"muc affiliation")
        } else if affiliation == kMucAffiliationAdmin {
            return NSLocalizedString("Admin", comment:"muc affiliation")
        } else if affiliation == kMucAffiliationMember {
            return NSLocalizedString("Member", comment:"muc affiliation")
        } else if affiliation == kMucAffiliationNone {
            if role == kMucRoleParticipant {
                return NSLocalizedString("Participant", comment:"muc affiliation")
            } else if role == kMucRoleVisitor {
                return NSLocalizedString("Visitor", comment:"muc affiliation")
            } else {
                return NSLocalizedString("None", comment:"muc affiliation")
            }
        } else if affiliation == kMucAffiliationOutcast {
            return NSLocalizedString("Blocked", comment:"muc affiliation")
        } else if affiliation == kMucActionShowProfile {
            return NSLocalizedString("Open contact details", comment:"muc members list")
        } else if affiliation == kMucActionReinvite {
            return NSLocalizedString("Invite again", comment:"muc invite")
        }
    }
    return NSLocalizedString("<unknown>", comment:"muc affiliation")
}

func mucAffiliationToInt(_ affiliation: String?) -> Int {
    if let affiliation = affiliation {
        if affiliation == kMucAffiliationOwner {
            return 1
        } else if affiliation == kMucAffiliationAdmin {
            return 2
        } else if affiliation == kMucAffiliationMember {
            return 3
        } else if affiliation == kMucAffiliationNone {
            return 4
        } else if affiliation == kMucAffiliationOutcast {
            return 5
        } else if affiliation == kMucActionShowProfile {
            return 1000
        } else if affiliation == kMucActionReinvite {
            return 100
        }
    }
    return 0
}

func mucRoleToInt(_ role: String?) -> Int {
    if let role = role {
        if role == kMucRoleModerator {
            return 1
        } else if role == kMucRoleParticipant {
            return 2
        } else if role == kMucRoleVisitor {
            return 3
        } else if role == kMucRoleNone {
            return 4
        }
    }
    return 0
}

//isaCloud: the level of a member of a group, used to sort the member lists: owner, admin, moderator, member, visitor
func mucMemberLevel(_ affiliation: String?, _ role: String?) -> Int {
    if affiliation == kMucAffiliationOwner {
        return 0
    } else if affiliation == kMucAffiliationAdmin {
        return 1
    } else if role == kMucRoleModerator && (affiliation == kMucAffiliationMember || affiliation == kMucAffiliationNone) {
        return 2
    } else if affiliation == kMucAffiliationMember && role != kMucRoleVisitor {
        return 3
    }
    return 4
}

//isaCloud: names are sorted ignoring case and accents, as a person in pt-BR reads them
func isaCloudNameIsBefore(_ first: String, _ second: String) -> Bool {
    return first.compare(second, options: [.caseInsensitive, .diacriticInsensitive], range: nil, locale: Locale(identifier: "pt_BR")) == .orderedAscending
}

struct CollapsedPickerStyle: ViewModifier {
    let accessibilityLabel: Text
    func body(content: Content) -> some View {
        Menu {
            content
        } label: {
            Button(action: { }) {
                HStack {
                    Spacer().frame(width:8)
                    Image(systemName: "ellipsis")
                        .rotationEffect(.degrees(90))
                        .foregroundColor(.primary)
                    Spacer().frame(width:8)
                }
                .contentShape(Rectangle())
            }
            .frame(width: 24, height: 20)
            .accessibilityLabel(accessibilityLabel)
        }
    }
    
}
extension View {
    func collapsedPickerStyle(accessibilityLabel label: Text) -> some View {
        self.modifier(CollapsedPickerStyle(accessibilityLabel:label))
    }
}

struct TopRight<T: View>: ViewModifier {
    let overlay: T
    public func body(content: Content) -> some View {
        ZStack(alignment: .topLeading) {
            content
            VStack {
                HStack {
                    Spacer()
                    overlay
                }
                Spacer()
            }
        }
    }
}
extension View {
    func addTopRight<T: View>(view overlayClosure: @autoclosure @escaping () -> T) -> some View {
        modifier(TopRight(overlay:overlayClosure()))
    }
    func addTopRight(@ViewBuilder _ overlayClosure: @escaping () -> some View) -> some View {
        modifier(TopRight(overlay:overlayClosure()))
    }
}

struct MonalProminentButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(10)
            .background(Color.accentColor)
            .foregroundColor(Color(UIColor.systemBackground))
            .fontWeight(isEnabled ? .bold : .regular)
            .cornerRadius(10)
    }
}

@ViewBuilder
func buildNotificationStateLabel(_ description: Text, isWorking: Bool) -> some View {
    if(isWorking == true) {
        Label(title: {
            description
        }, icon: {
            Image(systemName: "checkmark.seal")
                .foregroundColor(.green)
        })
    } else {
        Label(title: {
            description
        }, icon: {
            Image(systemName: "xmark.seal")
                .foregroundColor(.red)
        })
    }
}

//see https://github.com/CH3COOH/TOCropViewController/blob/issue/421/Swift/CropViewControllerSwiftUIExample/ImageCropView.swift
public struct ImageCropView: UIViewControllerRepresentable {
    private let configureBlock: (CropViewController) -> Void
    private let originalImage: UIImage
    private let onCanceled: () -> Void
    private let onImageCropped: (UIImage,CGRect,Int) -> Void
    
    @Environment(\.presentationMode) private var presentationMode

    public init(originalImage: UIImage, configureBlock: @escaping (CropViewController) -> Void, onCanceled: @escaping () -> Void, success onImageCropped: @escaping (UIImage,CGRect,Int) -> Void) {
        self.originalImage = originalImage
        self.configureBlock = configureBlock
        self.onCanceled = onCanceled
        self.onImageCropped = onImageCropped
    }

    public func makeUIViewController(context: Context) -> CropViewController {
        let cropController = CropViewController(image: originalImage)
        cropController.delegate = context.coordinator
        configureBlock(cropController)
        return cropController
    }

    public func updateUIViewController(_ uiViewController: CropViewController, context: Context) {
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(
            onDismiss: { self.presentationMode.wrappedValue.dismiss() },
            onCanceled: self.onCanceled,
            onImageCropped: self.onImageCropped
        )
    }

    final public class Coordinator: NSObject, CropViewControllerDelegate {
        private let onDismiss: () -> Void
        private let onImageCropped: (UIImage,CGRect,Int) -> Void
        private let onCanceled: () -> Void

        init(onDismiss: @escaping () -> Void, onCanceled: @escaping () -> Void, onImageCropped: @escaping (UIImage,CGRect,Int) -> Void) {
            self.onDismiss = onDismiss
            self.onImageCropped = onImageCropped
            self.onCanceled = onCanceled
        }

        public func cropViewController(_ cropViewController: CropViewController, didCropToImage image: UIImage, withRect cropRect: CGRect, angle: Int) {
            self.onImageCropped(image, cropRect, angle)
            self.onDismiss()
        }
        
        public func cropViewController(_ cropViewController: CropViewController, didCropToCircularImage image: UIImage, withRect cropRect: CGRect, angle: Int) {
            self.onImageCropped(image, cropRect, angle)
            self.onDismiss()
        }
        
        public func cropViewController(_ cropViewController: CropViewController, didFinishCancelled cancelled: Bool) {
            self.onCanceled()
            self.onDismiss()
        }
    }
}

//see here for some ideas used herein: https://blog.logrocket.com/adding-gifs-ios-app-flanimatedimage-swiftui/#using-flanimatedimage-with-swift
struct GIFViewer: UIViewRepresentable {
    typealias UIViewType = FLAnimatedImageView
    @Binding var data: Data

    func makeUIView(context: Context) -> FLAnimatedImageView {
        let imageView = FLAnimatedImageView(frame:.zero)
        let animatedImage = FLAnimatedImage(animatedGIFData:data)
        imageView.animatedImage = animatedImage
        return imageView
    }

    func updateUIView(_ imageView: FLAnimatedImageView, context: Context) {
        let animatedImage = FLAnimatedImage(animatedGIFData:data)
        imageView.animatedImage = animatedImage
    }
    
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextField, context: Context) -> CGSize? {
        guard
            let width = proposal.width,
            let height = proposal.height
        else { return nil }
        return CGSize(width: width, height: height)
    }
}

/// isaCloud: the items of a gallery pick that could not be loaded or copied (see SystemMediaPicker)
struct PickerLoadFailures {
    /// how many items failed
    var count = 0
    /// true when one of them is only in iCloud and needs a connection to be downloaded
    var needsNetwork = false
    /// how many of the failed items are videos
    var videos = 0
}

/// isaCloud: the system photo picker for chat attachments (photos and videos, any number). It replaces ExyteMediaPicker, whose grid
/// does not scroll on iOS 27 (the drag selection gesture steals the scroll gesture), and it needs no access to the photo library.
/// onLoadingStarted runs before the items are loaded (hasVideo: one of them is a video); onPicked gets the loaded items and the failures.
struct SystemMediaPicker: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    let onLoadingStarted: (_ hasVideo: Bool) -> Void
    let onPicked: ([(url: URL, isVideo: Bool)], _ failures: PickerLoadFailures) -> Void

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration(photoLibrary: .shared())
        config.filter = .any(of: [.images, .videos])
        config.selectionLimit = 0       //no limit
        config.preferredAssetRepresentationMode = .current      //send the original file, like before
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(isPresented: $isPresented, onLoadingStarted: onLoadingStarted, onPicked: onPicked)
    }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        @Binding var isPresented: Bool
        let onLoadingStarted: (_ hasVideo: Bool) -> Void
        let onPicked: ([(url: URL, isVideo: Bool)], _ failures: PickerLoadFailures) -> Void

        init(isPresented: Binding<Bool>, onLoadingStarted: @escaping (_ hasVideo: Bool) -> Void, onPicked: @escaping ([(url: URL, isVideo: Bool)], _ failures: PickerLoadFailures) -> Void) {
            _isPresented = isPresented
            self.onLoadingStarted = onLoadingStarted
            self.onPicked = onPicked
        }

        /// isaCloud: true when the error (or one of its underlying errors, a few levels down) says the item is only in iCloud and
        /// needs a connection: PHPhotosError.networkAccessRequired, or a network error of NSURLErrorDomain
        private static func isaCloudNeedsNetwork(_ error: Error?) -> Bool {
            var current = error as NSError?
            var depth = 0
            while let nsError = current, depth < 3 {
                if nsError.domain == PHPhotosErrorDomain && nsError.code == PHPhotosError.networkAccessRequired.rawValue {
                    return true
                }
                if nsError.domain == NSURLErrorDomain {
                    return true
                }
                current = nsError.userInfo[NSUnderlyingErrorKey] as? NSError
                depth += 1
            }
            return false
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            isPresented = false
            //isaCloud: diagnostic log for the gallery (what the system returned, and how many were copied)
            DDLogInfo("Gallery picker: \(results.count) result(s)")
            guard !results.isEmpty else {
                return
            }
            //isaCloud: the loads can take seconds (a video that is only in iCloud is downloaded first), so the chat shows "Preparing..." meanwhile
            let hasVideo = results.contains { $0.itemProvider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) }
            onLoadingStarted(hasVideo)
            let lock = NSLock()
            let group = DispatchGroup()
            var picked: [Int: (url: URL, isVideo: Bool)] = [:]
            var failures = PickerLoadFailures()
            for (index, result) in results.enumerated() {
                let provider = result.itemProvider
                let isVideo = provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier)
                let typeIdentifier = isVideo ? UTType.movie.identifier : UTType.image.identifier
                group.enter()
                provider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { url, error in
                    defer { group.leave() }
                    //isaCloud: an item that failed is counted, so the chat can tell the user (a video only in iCloud fails without a connection)
                    func recordFailure(_ reason: String, _ failure: Error?) {
                        let nsError = failure as NSError?
                        //the whole chain of underlying errors is logged: the system wraps the iCloud failure in several layers
                        var chain: [String] = []
                        var layer = nsError
                        while let current = layer, chain.count < 5 {
                            chain.append("\(current.domain) \(current.code)")
                            layer = current.userInfo[NSUnderlyingErrorKey] as? NSError
                        }
                        DDLogError("Gallery picker: could not load item \(index): \(nsError?.domain ?? "no error") \(nsError?.code ?? 0) (\(reason)), underlying: \(chain.dropFirst().joined(separator: " <- ").isEmpty ? "none" : chain.dropFirst().joined(separator: " <- "))")
                        lock.lock()
                        failures.count += 1
                        if isVideo {
                            failures.videos += 1
                        }
                        if Coordinator.isaCloudNeedsNetwork(failure) {
                            failures.needsNetwork = true
                        }
                        lock.unlock()
                    }
                    guard let url else {
                        recordFailure("no file", error)
                        return
                    }
                    //the system deletes this file as soon as the closure returns: keep a copy of it
                    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                    let copy = directory.appendingPathComponent(url.lastPathComponent)
                    do {
                        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                        try FileManager.default.copyItem(at: url, to: copy)
                    } catch {
                        DDLogError("Could not copy the picked media: \(error)")
                        recordFailure("copy failed", error)
                        return
                    }
                    lock.lock()
                    picked[index] = (url: copy, isVideo: isVideo)
                    lock.unlock()
                }
            }
            group.notify(queue: .main) { [onPicked] in
                lock.lock()
                let ordered = picked.keys.sorted().compactMap { picked[$0] }
                let failed = failures
                lock.unlock()
                DDLogInfo("Gallery picker: \(ordered.count) of \(results.count) copied, \(ordered.filter { $0.isVideo }.count) video(s)")
                onPicked(ordered, failed)
            }
        }
    }
}

/// isaCloud: the camera for a chat attachment (a photo or a video). The media is not saved to the photo library: it is handed over as
/// a temporary file, like the pictures of SystemMediaPicker. It uses the system's default video quality, so the upload stays small.
struct CameraPicker: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    var maximumVideoDuration: TimeInterval? = nil
    let onPicked: ([(url: URL, isVideo: Bool)]) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.mediaTypes = [UTType.image.identifier, UTType.movie.identifier]
        //isaCloud: a recording that would not fit the server limit is stopped by the system (see ChatView.cameraMaximumVideoDuration)
        if let maximumVideoDuration {
            picker.videoMaximumDuration = maximumVideoDuration
        }
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(isPresented: $isPresented, onPicked: onPicked)
    }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        @Binding var isPresented: Bool
        let onPicked: ([(url: URL, isVideo: Bool)]) -> Void

        init(isPresented: Binding<Bool>, onPicked: @escaping ([(url: URL, isVideo: Bool)]) -> Void) {
            _isPresented = isPresented
            self.onPicked = onPicked
        }

        //isaCloud: the front camera photo as JPEG data, mirrored when it is a selfie and the "Mirror selfies" option is on
        //(iOS hands the photo to the app without the "Mirror Front Camera" setting, see the docs)
        private func isaCloudPhotoData(_ original: UIImage, picker: UIImagePickerController, info: [UIImagePickerController.InfoKey: Any]) -> Data? {
            var isSelfie = picker.cameraDevice == .front
            if !isSelfie, let metadata = info[.mediaMetadata] as? [String: Any], let exif = metadata["{Exif}"] as? [String: Any], let lens = exif["LensModel"] as? String {
                isSelfie = lens.lowercased().contains("front")
            }
            guard isSelfie else {
                return original.jpegData(compressionQuality: 0.9)
            }
            if HelperTools.defaultsDB().bool(forKey: "mirrorFrontCameraPhotos") {
                DDLogInfo("Selfie mirrored before sending (front camera, option on)")
                return original.isaCloudMirroredHorizontally().jpegData(compressionQuality: 0.9)
            }
            DDLogInfo("Front camera photo sent as it is (option off)")
            return original.jpegData(compressionQuality: 0.9)
        }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            isPresented = false
            //the system deletes the video file as soon as the camera closes: keep a copy of it, in a folder of its own
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            } catch {
                DDLogError("Could not create the folder for the captured media: \(error)")
                return
            }
            if let movieURL = info[.mediaURL] as? URL {
                let copy = directory.appendingPathComponent(movieURL.lastPathComponent)
                do {
                    try FileManager.default.copyItem(at: movieURL, to: copy)
                    onPicked([(url: copy, isVideo: true)])
                } catch {
                    DDLogError("Could not copy the captured video: \(error)")
                }
            } else if let image = info[.originalImage] as? UIImage, let data = isaCloudPhotoData(image, picker: picker, info: info) {
                let url = directory.appendingPathComponent("IMG-\(UUID().uuidString).jpg")
                do {
                    try data.write(to: url)
                    onPicked([(url: url, isVideo: false)])
                } catch {
                    DDLogError("Could not save the captured photo: \(error)")
                }
            } else {
                DDLogError("The camera returned neither a photo nor a video")
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            isPresented = false
        }
    }
}

//see https://www.hackingwithswift.com/books/ios-swiftui/importing-an-image-into-swiftui-using-phpickerviewcontroller
struct ImagePicker: UIViewControllerRepresentable {
    @Binding var image: UIImage?

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration()
        config.filter = .images
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {

    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let parent: ImagePicker

        init(_ parent: ImagePicker) {
            self.parent = parent
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)

            guard let provider = results.first?.itemProvider else { return }

            if provider.canLoadObject(ofClass: UIImage.self) {
                provider.loadObject(ofClass: UIImage.self) { image, _ in
                    self.parent.image = image as? UIImage
                }
            }
        }
    }
}

//see https://stackoverflow.com/a/60452526
class DocumentPickerViewController: UIDocumentPickerViewController {
    private let onDismiss: () -> Void
    private let onPick: (URL) -> ()

    init(supportedTypes: [UTType], onPick: @escaping (URL) -> Void, onDismiss: @escaping () -> Void) {
        self.onDismiss = onDismiss
        self.onPick = onPick

        super.init(forOpeningContentTypes:supportedTypes, asCopy:true)

        allowsMultipleSelection = false
        delegate = self
    }

    required init?(coder: NSCoder) {
        unreachable("init(coder:) has not been implemented")
    }
}

extension DocumentPickerViewController: UIDocumentPickerDelegate {
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        onPick(urls.first!)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        onDismiss()
    }
}

struct ActivityViewController: UIViewControllerRepresentable {
    var activityItems: [Any]
    var applicationActivities: [UIActivity]? = nil

    func makeUIViewController(context: UIViewControllerRepresentableContext<ActivityViewController>) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: activityItems, applicationActivities: applicationActivities)
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: UIViewControllerRepresentableContext<ActivityViewController>) {
        
    }
}

struct WebView: UIViewRepresentable {
    var url: URL
 
    func makeUIView(context: Context) -> WKWebView {
        return WKWebView()
    }
 
    func updateUIView(_ webView: WKWebView, context: Context) {
        var request = URLRequest(url: url)
        if HelperTools.defaultsDB().bool(forKey:"useDnssecForAllConnections") {
            request.requiresDNSSECValidation = true;
        }
        webView.load(request)
    }
}

// clear button for text fields, see https://stackoverflow.com/a/58896723/3528174
struct ClearButton: ViewModifier {
    let isEditing: Bool
    @Binding var text: String
    
    public func body(content: Content) -> some View {
        HStack {
            content
                .accessibilitySortPriority(2)
            
            if isEditing, !text.isEmpty {
                Button {
                    self.text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(Color(UIColor.tertiaryLabel))
                        .accessibilityLabel(Text("Clear text"))
                }
                .padding(.trailing, 8)
                .accessibilitySortPriority(1)
            }
        }
    }
}
//this extension contains the easy-access view modifier
extension View {
    /// Puts the view in an HStack and adds a clear button to the right when the text is not empty.
    func addClearButton(isEditing: Bool, text: Binding<String>) -> some View {
        modifier(ClearButton(isEditing: isEditing, text:text))
    }
}

//see https://exyte.com/blog/swiftui-tutorial-popupview-library
struct FrameGetterModifier: ViewModifier {
    @Binding var frame: CGRect
    func body(content: Content) -> some View {
        content
        .background(
            GeometryReader { proxy -> AnyView in
                let rect = proxy.frame(in: .global)
                // This avoids an infinite layout loop
                if rect.integral != self.frame.integral {
                    DispatchQueue.main.async {
                        self.frame = rect
                    }
                }
                return AnyView(EmptyView())
            }
        )
    }
}
extension View { 
    func frameGetter(_ frame: Binding<CGRect>) -> some View {
        modifier(FrameGetterModifier(frame: frame))
    }
}

struct NumberlessBadge: View {
    @Binding var notificationCount: Int
    private let size: Int
    private let inset: Int

    var badgeSize: CGFloat {
        CGFloat(integerLiteral: size)
    }

    var edgeInset: CGFloat {
        CGFloat(integerLiteral: inset)
    }

    init(_ notificationCount: Binding<Int>, size: Int = 7, inset: Int = 1) {
        self._notificationCount = notificationCount
        self.size = size
        self.inset = inset
    }

    var body: some View {
        HStack {
            Spacer()
            VStack {
                if notificationCount > 0 {
                    Image(systemName: "circle.fill")
                        .resizable()
                        .frame(width: badgeSize, height: badgeSize)
                        .tint(.red)
                        .padding(.trailing, edgeInset)
                        .padding(.top, edgeInset)
                }
                Spacer()
            }
        }
        .animation(.default, value: notificationCount)
    }
}

struct LinkedText: View {
    let attributed: AttributedString

    init(_ text: String) {
        self.attributed = text.linkify()
    }

    var body: some View {
        Text(attributed)
    }
}

//see https://sarunw.com/posts/sfsafariviewcontroller-in-swiftui/
struct SFSafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: UIViewControllerRepresentableContext<Self>) -> SFSafariViewController {
        return SFSafariViewController(url: url)
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: UIViewControllerRepresentableContext<Self>) {
        
    }
}

//see https://www.avanderlee.com/swiftui/sfsafariviewcontroller-open-webpages-in-app/
struct ExternalLinkViewModifier: ViewModifier {
    @State private var urlToOpen: URL?

    func body(content: Content) -> some View {
        content
            .environment(\.openURL, OpenURLAction { url in
                //isaCloud: any isaCloud Meet link follows its own setting (isaCloudMeetOpenExternally), not useInlineSafari. A public link
                //of a room this device created opens the host link instead (the room is run by its host); the host link itself (from the
                //local note) opens as it is. In the external browser the user can switch back to the chat during the call.
                if IsaCloudConference.isMeetURL(url) {
                    var target = url
                    if let roomID = IsaCloudConference.roomID(from: url), let hostURL = IsaCloudConferenceStore.hostURL(forRoomID: roomID) {
                        target = hostURL
                    }
                    if HelperTools.defaultsDB().bool(forKey:"isaCloudMeetOpenExternally") {
                        UIApplication.shared.open(target)
                    } else {
                        urlToOpen = target
                    }
                    return .handled
                }
                let openableInSFSafariView = url.scheme == "http" || url.scheme == "https"
                if openableInSFSafariView && HelperTools.defaultsDB().bool(forKey:"useInlineSafari") {
                    urlToOpen = url
                    return .handled
                } else {
                    return .systemAction
                }
            })
            .fullScreenCover(isPresented: $urlToOpen.optionalMappedToBool(), onDismiss: {
                urlToOpen = nil
            }, content: {
                SFSafariView(url: urlToOpen!)
                    .ignoresSafeArea()
            })
    }
}
extension View {
    func canContainExternalLinks() -> some View {
        modifier(ExternalLinkViewModifier())
    }
}

// //see https://stackoverflow.com/a/68291983
// struct OverflowContentViewModifier: ViewModifier {
//     @State private var contentOverflow: Bool = false
//     func body(content: Content) -> some View {
//         GeometryReader { geometry in
//             content
//             .background(
//                 GeometryReader { contentGeometry in
//                     Color.clear.onAppear {
//                         contentOverflow = contentGeometry.size.height > geometry.size.height
//                     }
//                 }
//             )
//             .wrappedInScrollView(when: contentOverflow)
//         }
//     }
// }
// 
// extension View {
//     @ViewBuilder
//     func wrappedInScrollView(when condition: Bool) -> some View {
//         if condition {
//             ScrollView {
//                 self
//             }
//         } else {
//             self
//         }
//     }
// }
// 
// extension View {
//     func scrollOnOverflow() -> some View {
//         modifier(OverflowContentViewModifier())
//     }
// }

// lazy loading of views (e.g. when used inside a NavigationLink) with the additional ability to use a closure to modify/wrap them
// see https://stackoverflow.com/a/61234030/3528174
struct LazyClosureView<Content: View>: View {
    let build: () -> Content
    init(_ build: @autoclosure @escaping () -> Content) {
        self.build = build
    }
    init(withClosure build: @escaping () -> Content) {
        self.build = build
    }
    var body: Content {
        build()
    }
}

// use this to wrap a view into NavigationStack, if it should be the outermost swiftui view of a new view stack
struct AddTopLevelNavigation<Content: View>: View {
    @Environment(\.presentationMode) private var presentationMode
    @StateObject private var sizeClass: ObservableKVOWrapper<SizeClassWrapper>
    let build: () -> Content
    let delegate: SheetDismisserProtocol?
    
    init(withDelegate delegate: SheetDismisserProtocol?, to build: @autoclosure @escaping () -> Content) {
        self.build = build
        self.delegate = delegate

        let activeChats = (UIApplication.shared.delegate as! MonalAppDelegate).activeChats!
        self._sizeClass = StateObject(wrappedValue: ObservableKVOWrapper<SizeClassWrapper>(activeChats.sizeClass))
    }
    
    var body: some View {
        NavigationStack {
            build()
                .navigationBarTitleDisplayMode(.automatic)
                .navigationBarBackButtonHidden(true) // will not be shown because swiftui does not know we navigated here from UIKit
                .toolbar {
#if targetEnvironment(macCatalyst)
                    let shouldDisplayBackButton = true
#else
                    let shouldDisplayBackButton = UIUserInterfaceSizeClass(rawValue: sizeClass.horizontal) == .compact
#endif
                    if shouldDisplayBackButton {
                        ToolbarItem(placement: .topBarLeading) {
                            Button(action : {
                                //NOTE: since we can get opened from objc, we still need to support our SheetDismisserProtocol
                                if let delegate = self.delegate {
                                    delegate.dismiss()
                                } else {
                                    self.presentationMode.wrappedValue.dismiss()
                                }
                            }) {
                                Image(systemName: "arrow.backward")
                            }
                            .keyboardShortcut(.escape, modifiers: [])
                        }
                    }
                }
        }
    }
}

// TODO: fix those workarounds as soon as we have no storyboards anymore
struct UIKitWorkaround<Content: View>: View {
    let build: () -> Content
    @StateObject private var sizeClass: ObservableKVOWrapper<SizeClassWrapper>
    init(_ build: @autoclosure @escaping () -> Content) {
        self.build = build
        let activeChats = (UIApplication.shared.delegate as! MonalAppDelegate).activeChats!
        self._sizeClass = StateObject(wrappedValue: ObservableKVOWrapper<SizeClassWrapper>(activeChats.sizeClass))
    }
    init(withClosure build: @escaping () -> Content) {
        self.build = build
        let activeChats = (UIApplication.shared.delegate as! MonalAppDelegate).activeChats!
        self._sizeClass = StateObject(wrappedValue: ObservableKVOWrapper<SizeClassWrapper>(activeChats.sizeClass))
    }
    var body: some View {
        let isCompact = UIUserInterfaceSizeClass(rawValue: sizeClass.horizontal) == .compact
        if isCompact || ProcessInfo().isMacCatalystApp {
            // The app is running on an iPhone in portrait mode, or on a Mac
            build().navigationBarTitleDisplayMode(.inline)
        } else {
            // The app is running on an iPad or a big iPhone in landscape mode
            NavigationStack {
                build()
                .navigationBarTitleDisplayMode(.automatic)
            }
        }
    }
}

// properties for use in Alert
struct AlertPrompt {
    var title: Text = Text("")
    var message: Text = Text("")
    var dismissLabel: Text = Text("Close")
    var dismissCallback: monal_void_block_t? = nil
}

// properties for use in actionSheet
struct ConfirmationPrompt {
    var title: Text = Text("")
    var message: Text = Text("")
    var buttons: [ActionSheet.Button] = []
}

extension View {
    /// Applies the given transform.
    ///
    /// Useful for availability branching on view modifiers. Do not branch with any properties that may change during runtime as this will cause errors.
    /// - Parameters:
    ///   - transform: The transform to apply to the source `View`.
    /// - Returns: The view transformed by the transform.
    func applyClosure<Content: View>(@ViewBuilder _ transform: (Self) -> Content) -> some View {
        transform(self)
    }
}

public extension UIViewController {
    private struct AssociatedKeys {
        static var DisposeCallbackKey = "ml_disposeCallbackKey"
    }
    
    private class DisposeCallback : NSObject {
        let callback: monal_void_block_t
        
        init(withCallback callback: @escaping monal_void_block_t) {
            self.callback = callback
        }
        
        deinit {
            self.callback()
        }
    }
    
    @objc
    var ml_disposeCallback: monal_void_block_t {
        get {
            return withUnsafePointer(to: &AssociatedKeys.DisposeCallbackKey) { pointer in
                if let callback = (objc_getAssociatedObject(self, pointer) as? DisposeCallback)?.callback {
                    return callback
                }
                unreachable("You can't get what you did not set!")
            }
        }
        set {
            withUnsafePointer(to: &AssociatedKeys.DisposeCallbackKey) { pointer in
                objc_setAssociatedObject(self, pointer, DisposeCallback(withCallback: newValue), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            }
        }
    }
}

// Interfaces between ObjectiveC/Storyboards and SwiftUI
@objc
class SwiftuiInterface : NSObject {
    let activeChats = (UIApplication.shared.delegate as! MonalAppDelegate).activeChats!

    @objc
    func makeChatView(for contact: MLContact) -> UIViewController {
        return makeChatView(for: contact, atMessage: nil)
    }

    //isaCloud: opens the chat at a message found by the search in the messages (history id of the message; nil: the newest messages)
    @objc(makeChatViewFor:atMessage:)
    func makeChatView(for contact: MLContact, atMessage historyId: NSNumber?) -> UIViewController {
        let host = UIHostingController(rootView:AnyView(EmptyView()))
        let isCompact = UIUserInterfaceSizeClass(rawValue: activeChats.sizeClass.horizontal.rawValue) == .compact
        @ViewBuilder
        var chatView: some View {
            if isCompact {
                ChatView(contact:ObservableKVOWrapper<MLContact>(contact), jumpToHistoryId: historyId)
            } else {
                NavigationStack {
                    ChatView(contact:ObservableKVOWrapper<MLContact>(contact), jumpToHistoryId: historyId)
                }
            }
        }
        host.rootView = AnyView(chatView)
        // Clip to bounds to avoid the overflowing of the chat background during the chat opening animation
        // (due to the use of .scaledToFill() on the background image)
        host.view.clipsToBounds = true;
        return host
    }
    
    @objc(makeAccountPickerForContacts:andCallType:)
    func makeAccountPicker(for contacts: [MLContact], and callType: UInt) -> UIViewController {
        let delegate = SheetDismisserProtocol()
        let host = UIHostingController(rootView:AnyView(EmptyView()))
        delegate.host = host
        host.rootView = AnyView(AddTopLevelNavigation(withDelegate:delegate, to:AccountPicker(contacts:contacts, callType:MLCallType(rawValue: callType)!)))
        return host
    }
    
    // isaCloud: the call type sheet (iPhone, iOS 26+); the detent is as high as the content at the width of the screen, without the bottom safe area
    @objc(makeCallTypeSheetWithChoose:cancel:)
    func makeCallTypeSheet(choose: @escaping (UInt) -> Void, cancel: @escaping () -> Void) -> UIViewController {
        let width = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first?.screen.bounds.width ?? 390
        let measurer = UIHostingController(rootView: CallTypeSheetBody(disabled: false, audio: {}, video: {}, cancel: {}))
        let contentHeight = measurer.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude)).height
        let host = UIHostingController(rootView: AnyView(CallTypeSheet(choose: { callType in choose(callType.rawValue) }, cancel: cancel)))
        host.modalPresentationStyle = .pageSheet
        if let sheet = host.sheetPresentationController {
            sheet.prefersGrabberVisible = true
            sheet.detents = [.custom(identifier: .init("callType")) { context in min(contentHeight, context.maximumDetentValue) }]
        }
        return host
    }
    
    @objc(makeCallScreenForCall:)
    func makeCallScreen(for call: MLCall) -> UIViewController {
        let delegate = SheetDismisserProtocol()
        let host = UIHostingController(rootView:AnyView(EmptyView()))
        delegate.host = host
        host.rootView = AnyView(AVCallUI(delegate:delegate, call:call))
        return host
    }
    
    @objc
    func makeContactDetails(_ contact: MLContact) -> UIViewController {
        let delegate = SheetDismisserProtocol()
        let host = UIHostingController(rootView:AnyView(EmptyView()))
        delegate.host = host
        host.rootView = AnyView(AddTopLevelNavigation(withDelegate:delegate, to:ContactDetails(delegate:delegate, contact:ObservableKVOWrapper<MLContact>(contact))))
        return host
    }
    
    @objc(makeImageViewerForCurrentItem:allItems:)
    func makeImageViewerFor(currentItem:MLFiletransferInfo, allItems: [MLFiletransferInfo]) -> UIViewController {
        let delegate = SheetDismisserProtocol()
        let host = UIHostingController(rootView:AnyView(EmptyView()))
        delegate.host = host
        host.rootView = AnyView(MediaItemSwipeView(currentItem: currentItem, allItems: allItems))
        return host
    }
    
    @objc
    func makeOwnOmemoKeyView(_ ownContact: MLContact?) -> UIViewController {
        let host = UIHostingController(rootView:AnyView(EmptyView()))

        @ViewBuilder
        var omemoKeysView: some View {
            if(ownContact == nil) {
                OmemoKeysView(omemoKeys: OmemoKeysForChat(viewContact: nil))
            } else {
                OmemoKeysView(omemoKeys: OmemoKeysForChat(viewContact: ObservableKVOWrapper<MLContact>(ownContact!)))
            }
        }
        host.rootView = AnyView(UIKitWorkaround(omemoKeysView))
        return host
    }

    @objc
    func makeChangePasswordView(for accountID: NSNumber) -> UIViewController {
        let host = UIHostingController(rootView:AnyView(EmptyView()))
            host.rootView = AnyView(UIKitWorkaround(ChangePassword(accountID: accountID)))
        return host
    }

    @objc
    func makeAccountRegistration(_ registerData: [String:AnyObject]?) -> UIViewController {
        let delegate = SheetDismisserProtocol()
        let host = UIHostingController(rootView:AnyView(EmptyView()))
        delegate.host = host
        host.rootView = AnyView(AddTopLevelNavigation(withDelegate:delegate, to:RegisterAccount(delegate:delegate, registerData:registerData)))
        return host
    }

    @objc
    func makeServerDetailsView(for xmppAccount: xmpp) -> UIViewController {
        let host = UIHostingController(rootView:AnyView(EmptyView()))
        host.rootView = AnyView(UIKitWorkaround(ServerDetails(xmppAccount: ObservableKVOWrapper<xmpp>(xmppAccount))))
        return host
    }

    @objc
    func makeBlockedUsersView(for xmppAccount: xmpp) -> UIViewController {
        let host = UIHostingController(rootView:AnyView(EmptyView()))
        host.rootView = AnyView(UIKitWorkaround(BlockedUsers(xmppAccount: xmppAccount)))
        return host
    }

    //isaCloud fediverse: pushed from the settings of the account (UIKit), so no NavigationStack of its own: the back button is the one of the navigation controller
    @objc
    func makeFediverseView(for xmppAccount: xmpp) -> UIViewController {
        let host = UIHostingController(rootView:AnyView(EmptyView()))
        host.rootView = AnyView(UIKitWorkaround(FediverseView(account: xmppAccount)))
        return host
    }

    @objc
    //isaCloud: the user-facing "bring my Monal history" screen (Settings → App)
    func makeImportFromMonal() -> UIViewController {
        return UIHostingController(rootView: ImportFromMonalView())
    }

    @objc
    func makePasswordMigration(_ needingMigration: [[String:NSObject]]) -> UIViewController {
        let delegate = SheetDismisserProtocol()
        let host = UIHostingController(rootView:AnyView(EmptyView()))
        delegate.host = host
        host.rootView = AnyView(AddTopLevelNavigation(withDelegate:delegate, to:PasswordMigration(delegate:delegate, needingMigration:needingMigration)))
        return host
    }
    
    @objc(makeAddContactViewWithDismisser:)
    func makeAddContactView(dismisser: @escaping (MLContact) -> ()) -> UIViewController {
        let delegate = SheetDismisserProtocol()
        let host = UIHostingController(rootView:AnyView(EmptyView()))
        delegate.host = host
        host.rootView = AnyView(AddTopLevelNavigation(withDelegate: delegate, to: AddContactMenu(delegate: delegate, dismissWithNewContact: dismisser)))
        return host
    }
    
    @objc
    func makeAddContactView(forJid jid:String, preauthToken: String?, prefillAccount: xmpp?, andOmemoFingerprints omemoFingerprints: [NSNumber:Data]?, withDismisser dismisser: @escaping (MLContact) -> ()) -> UIViewController {
        let delegate = SheetDismisserProtocol()
        let host = UIHostingController(rootView:AnyView(EmptyView()))
        delegate.host = host
        host.rootView = AnyView(AddTopLevelNavigation(withDelegate: delegate, to: AddContactMenu(delegate: delegate, dismissWithNewContact: dismisser, prefillJid: jid, preauthToken: preauthToken, prefillAccount: prefillAccount, omemoFingerprints: omemoFingerprints)))
        return host
    }

    @objc(makeContactsViewWithDismisser:onButton:)
    func makeContactsView(dismisser: @escaping (MLContact) -> (), button: UIBarButtonItem) -> UIViewController {
        let delegate = SheetDismisserProtocol()
        let host = UIHostingController(rootView: AnyView(EmptyView()))
        let contactsView = ContactsView(contacts: Contacts(), delegate: delegate, dismissWithContact: dismisser)
        delegate.host = host
        host.rootView = AnyView(AddTopLevelNavigation(withDelegate: delegate, to: contactsView))
        host.modalPresentationStyle = .popover
        host.popoverPresentationController?.sourceItem = button
        host.preferredContentSize = host.sizeThatFits(in: CGSize(width: 400, height: 600))
        return host
    }

    @objc
    func makeView(name: String) -> UIViewController {
        let delegate = SheetDismisserProtocol()
        var host: UIHostingController<AnyView>? = nil
        //let host = UIHostingController(rootView:AnyView(EmptyView()))
        switch(name) { // TODO names are currently taken from the segue identifier, an enum would be nice once everything is ported to SwiftUI
            case "DebugView":
                host = UIHostingController(rootView:AnyView(UIKitWorkaround(DebugView())))
            case "WelcomeLogIn":
                host = UIHostingController(rootView:AnyView(AddTopLevelNavigation(withDelegate:delegate, to:WelcomeLogIn(delegate:delegate))))
            case "LogIn":
                host = UIHostingController(rootView:AnyView(UIKitWorkaround(WelcomeLogIn(delegate:delegate))))
            case "AdvancedLogIn":
                host = UIHostingController(rootView:AnyView(UIKitWorkaround(WelcomeLogIn(advancedMode: true, delegate: delegate))))
            case "ChatPlaceholder":
                host = UIHostingController(rootView:AnyView(ChatPlaceholder()))
            case "GeneralSettings" :
                host = UIHostingController(rootView:AnyView(UIKitWorkaround(GeneralSettings())))
            case "ActiveChatsGeneralSettings":
                host = UIHostingController(rootView:AnyView(AddTopLevelNavigation(withDelegate: delegate, to: GeneralSettings())))
            case "ActiveChatsNotificationSettings":
                host = UIHostingController(rootView:AnyView(AddTopLevelNavigation(withDelegate: delegate, to: NotificationSettings())))
            case "OnboardingView":
                host = UIHostingController(rootView:AnyView(createOnboardingView(delegate:delegate)))
            case "OneClickRegistration":
               host = UIHostingController(rootView:AnyView(AddTopLevelNavigation(withDelegate:delegate, to:OneClickRegistration(delegate:delegate))))
            //isaCloud: "Novidades do isaCloud": the news of the chats list item (batch), and every release (Settings → About, pushed)
            case "IsaCloudChangelog":
                //isaCloud: like a chat: on the iPhone the back arrow is the one of the list navigation (AddTopLevelNavigation added a second one)
                host = UIHostingController(rootView:AnyView(UIKitWorkaround(IsaCloudChangelogView(showAll:false))))
            case "IsaCloudChangelogAll":
                host = UIHostingController(rootView:AnyView(IsaCloudChangelogView(showAll:true)))

            default:
                unreachable()
        }
        delegate.host = host!
        return host!
    }
}

//isaCloud: hide the keyboard when tapping outside of text fields or when scrolling
//use .dismissKeyboardOnTapOrScroll() on screens with forms (WelcomeLogIn, RegisterAccount)
struct DismissKeyboardOnTapOrScroll: ViewModifier {
    func body(content: Content) -> some View {
        content
            .scrollDismissesKeyboard(.immediately)
            .onAppear { KeyboardDismissTapHandler.shared.enable() }
            .onDisappear { KeyboardDismissTapHandler.shared.disable() }
    }
}

extension View {
    func dismissKeyboardOnTapOrScroll() -> some View {
        modifier(DismissKeyboardOnTapOrScroll())
    }
}

//tap and pan recognizers on the key window, only active while at least one screen using the modifier above is visible
//(nested screens like WelcomeLogIn -> RegisterAccount are counted, so the order of onAppear/onDisappear does not matter)
private final class KeyboardDismissTapHandler: NSObject, UIGestureRecognizerDelegate {
    static let shared = KeyboardDismissTapHandler()
    private var users = 0
    private weak var recognizer: UITapGestureRecognizer?
    private weak var panRecognizer: UIPanGestureRecognizer?     //scrolling: .scrollDismissesKeyboard does not reach nested Forms

    func enable() {
        users += 1
        if recognizer == nil, let window = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .flatMap({ $0.windows })
            .first(where: { $0.isKeyWindow }) {
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
            tap.cancelsTouchesInView = false        //buttons and links keep working
            tap.delegate = self
            window.addGestureRecognizer(tap)
            recognizer = tap

            let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
            pan.cancelsTouchesInView = false        //scroll views keep scrolling
            pan.delegate = self
            window.addGestureRecognizer(pan)
            panRecognizer = pan
        }
        recognizer?.isEnabled = true
        panRecognizer?.isEnabled = true
    }

    func disable() {
        users = max(0, users - 1)
        recognizer?.isEnabled = users > 0
        panRecognizer?.isEnabled = users > 0
    }

    @objc private func tapped(_ sender: UITapGestureRecognizer) {
        sender.view?.endEditing(true)
    }

    @objc private func panned(_ sender: UIPanGestureRecognizer) {
        if sender.state == .began {
            sender.view?.endEditing(true)
        }
    }

    //touches on text inputs are ignored, so moving from one field to another does not close and reopen the keyboard
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var view = touch.view
        while let current = view {
            if current is UITextField || current is UITextView {
                return false
            }
            view = current.superview
        }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        return true
    }
}

/// isaCloud: what the search bar of the home screen finds: the names of contacts, groups and channels, and, when the person asks for it,
/// the messages that have the words
final class ChatListSearchModel : ObservableObject {
    @Published var query = ""
    @Published var results: [MLContact] = []
    /// the list shows the messages found instead of the names
    @Published var showMessages = false
    let messages = MessageSearchModel()

    func update(query: String) {
        self.query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        results = self.query.isEmpty ? [] : (DataLayer.sharedInstance().searchContacts(with: self.query) as? [MLContact] ?? [])
        if self.query.isEmpty {
            showMessages = false
            messages.search("")
        } else if showMessages {
            messages.search(self.query)
        }
    }

    func setShowMessages(_ show: Bool) {
        showMessages = show
        if show {
            messages.search(query, immediately: true)
        }
    }
}

struct ChatListSearchResults : View {
    @ObservedObject var model: ChatListSearchModel
    let onSelect: (MLContact) -> Void
    let onSelectMessage: (MLContact, NSNumber) -> Void

    var body: some View {
        if model.query.isEmpty {
            EmptyView()
        } else {
            VStack(spacing: 0) {
                //two fixed tabs: the names of contacts, groups and channels, or the text of the messages
                Picker("", selection: Binding(get: { model.showMessages }, set: { model.setShowMessages($0) })) {
                    Text("Names").tag(false)
                    Text("Messages in search").tag(true)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)
                if model.showMessages {
                    MessageSearchResultsList(model: model.messages, onSelect: onSelectMessage)
                } else if model.results.isEmpty {
                    ContentUnavailableShimView.search(text: model.query)
                } else {
                    List(Array(model.results.enumerated()), id: \.offset) { _, contact in
                        Button {
                            onSelect(contact)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(contact.contactDisplayNameWithoutSelfnotesPrefix)
                                Text(contact.contactJid)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                //isaCloud: with more than one account enabled, tell which account the result belongs to (like the messages tab)
                                if let accountJid = HelperTools.accountJidToShow(forAccountID: contact.accountID) {
                                    HStack(spacing: 3) {
                                        Image(systemName: "person.crop.circle")
                                        Text(accountJid)
                                    }
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            //the tabs stay at the top, also when there is nothing to show (the view would center what is smaller than the screen)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
}

/// isaCloud: the results view of the home screen's search controller, used by ActiveChatsViewController
@objc
class ChatListSearch : NSObject {
    private let model: ChatListSearchModel
    @objc let resultsController: UIViewController

    @objc
    init(onSelect: @escaping (MLContact) -> Void, onSelectMessage: @escaping (MLContact, NSNumber) -> Void) {
        let model = ChatListSearchModel()
        self.model = model
        resultsController = UIHostingController(rootView: ChatListSearchResults(model: model, onSelect: onSelect, onSelectMessage: onSelectMessage))
        super.init()
    }

    @objc
    func update(query: String) {
        model.update(query: query)
    }

}

/// isaCloud: scene lifecycle (required on iOS 27). The window is still owned by the app delegate, so the scene only hands it over.
class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    //isaCloud: with scenes, UIKit no longer calls the app delegate's lifecycle methods; they are forwarded from here
    private var hasEnteredForeground = false
    private var appDelegate: UIApplicationDelegate? {
        return UIApplication.shared.delegate
    }

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else {
            return
        }
        if window == nil {
            window = windowScene.windows.first
        }
        (UIApplication.shared.delegate as? MonalAppDelegate)?.window = window
        for context in connectionOptions.urlContexts {
            _ = appDelegate?.application?(UIApplication.shared, open: context.url, options: [:])
        }
        for activity in connectionOptions.userActivities {
            _ = appDelegate?.application?(UIApplication.shared, continue: activity, restorationHandler: { _ in })
        }
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        appDelegate?.applicationDidBecomeActive?(UIApplication.shared)
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        //the app state is "background" while a scene launches, so the first foreground has to be handled, too (otherwise the accounts stay in the background state and never connect)
        //isaCloud: the shortcut is only for a real launch. A process that lived in the background first (woken by a background task, accounts frozen) comes back to the foreground here for the first time:
        //that is a normal return, and the accounts have to be unfrozen and reconnected (seen on 07/11/2026: accounts stayed frozen for 96 s)
        let wasFrozen = (UIApplication.shared.delegate as? MonalAppDelegate)?.isaCloudWasFrozen ?? false
        if !hasEnteredForeground && !wasFrozen {
            //launch: everything else was set up by didFinishLaunching, only the flags have to learn that we are in the foreground
            //(unfreezing the accounts here waits for their receive queues, which can be busy for a long time and froze the app)
            hasEnteredForeground = true
            MLXMPPManager.sharedInstance().nowForegroundedAtLaunch()
            return
        }
        hasEnteredForeground = true
        appDelegate?.applicationWillEnterForeground?(UIApplication.shared)
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        appDelegate?.applicationDidEnterBackground?(UIApplication.shared)
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        for context in URLContexts {
            _ = appDelegate?.application?(UIApplication.shared, open: context.url, options: [:])
        }
    }

    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        _ = appDelegate?.application?(UIApplication.shared, continue: userActivity, restorationHandler: { _ in })
    }
}

//isaCloud: user-facing version of the database import (the debug screen has the same flow for us). It brings the history of
//Monal over: the app copies the chosen file into the app group and swaps it in on the next start (see HelperTools).
struct ImportFromMonalView: View {
    @State private var showImporter = false
    @State private var showDone = false
    @State private var showFailed = false

    var body: some View {
        List {
            Section {
                Text("No Monal, abra **Ajustes → Depuração → Arquivos do banco → Banco principal** e escolha **Salvar em Arquivos**.")
                Text("Volte para cá e toque no botão abaixo para escolher esse arquivo.")
                Text("Feche e abra o isaCloud. Ele vai migrar o banco importado — as contas, conversas e mensagens de agora serão substituídas.")
            } header: {
                Text("Passo a passo")
            } footer: {
                Text("As senhas das contas não vêm junto (ficam no chaveiro do Monal). Depois de importar, o isaCloud pede a senha de cada conta uma vez.")
            }
            Section {
                Button {
                    showImporter = true
                } label: {
                    Label("Escolher o arquivo do banco…", systemImage: "doc.badge.plus")
                }
            }
        }
        .navigationTitle(Text("Importar do Monal"))
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.data, .item]) { result in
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
                        showDone = true
                    } catch {
                        showFailed = true
                    }
                case .failure:
                    showFailed = true
            }
        }
        .alert("Banco importado", isPresented: $showDone) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Feche e abra o isaCloud para aplicar. O banco atual será substituído e o importado será migrado na abertura.")
        }
        .alert("Não foi possível importar", isPresented: $showFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Confira se o arquivo é o banco principal do Monal e tente de novo.")
        }
    }
}

extension UIImage {
    //isaCloud: the same pixels mirrored horizontally, with orientation .up. The mirror is written in the pixels,
    //not in an EXIF orientation tag (Android reads that tag wrong, and "Never resize" sends the file as it is)
    func isaCloudMirroredHorizontally() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { context in
            context.cgContext.translateBy(x: size.width, y: 0)
            context.cgContext.scaleBy(x: -1, y: 1)
            //draw(in:) already applies the orientation of the photo
            self.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
