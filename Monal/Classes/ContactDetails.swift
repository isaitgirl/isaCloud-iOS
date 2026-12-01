//
//  ContactDetails.swift
//  Monal
//
//  Created by Jan on 22.10.21.
//  Copyright © 2021 Monal.im. All rights reserved.
//

class ContactDetailsDefaultsDB: ObservableObject {
    @defaultsDB("showAdvancedUI")
    var showAdvancedUI: Bool
    
    @defaultsDB("useInlineSafari")
    var useInlineSafari: Bool
}

struct ContactDetails: View {
    @Environment(\.presentationMode) private var presentationMode
    @ObservedObject var contactDetailsDefaultsDB = ContactDetailsDefaultsDB()
    @State private var ownRole = kMucRoleParticipant
    @State private var ownAffiliation = kMucAffiliationNone
    @StateObject var contact: ObservableKVOWrapper<MLContact>
    @State private var showingRemoveAvatarConfirmation = false
    @State private var showingBlockContactConfirmation = false
    @State private var showingCannotBlockAlert = false
    @State private var showingRemoveContactConfirmation = false
    @State private var showingRemoveFromListConfirmation = false    //isaCloud: a group or channel we do not participate in, removed from the list
    @State private var showingAddContactConfirmation = false
    @State private var showingClearHistoryConfirmation = false
    @State private var showingResetOmemoSessionConfirmation = false
    @State private var showingCannotEncryptAlert = false
    @State private var showingShouldDisableEncryptionAlert = false
    @State private var showingNoDeviceListAccessAlert = false   //isaCloud: the contact's server does not share its devicelist with non-contacts
    @State private var waitingForDevices = false                //isaCloud: waiting for the devicelist answer before enabling encryption
    @State private var encryptionWaitId = 0                     //isaCloud: identifies the current wait (its timeout must not end a newer one)
    @State private var isEditingNickname = false
    @State private var showingRenameAlert = false       //isaCloud: only for mucs, renames from the pencil in the title
    @State private var renameText = ""                  //isaCloud: text of the rename alert
    @State private var inputImage: UIImage?
    @State private var showingImagePicker = false
    @State private var showingSheetEditSubject = false
    @State private var showingDestroyConfirmation = false
    @State private var alertPrompt = AlertPrompt(dismissLabel: Text("Close"))
    @State private var showAlert = false
    @State private var success = false
    @State private var successCallback: monal_void_block_t?
    @StateObject private var overlay = LoadingOverlayState()
    @State private var contactTimeZone: TimeZone? = nil     //isaCloud: contact's local time (XEP-0202)
    @State private var mucPersonCount = 0                   //isaCloud: members of a group / participants of a channel, shown next to the list button
    @State private var mamCatchupDays = 2                   //isaCloud: history window of public channels on connect (0 = all)
    @State private var mucLight = false                     //isaCloud muc-light: this room is a light channel (effective value, see DataLayer isMucLight)
    @State private var isaCloudCircleOfRoom: IsaCloudCircle? = nil     //isaCloud circles: the circle whose group this room is (nil for other rooms)
    @State private var isaCloudContactCircleName: String? = nil        //isaCloud circles: a circle this contact is in (removing the contact keeps it there)
    @State private var isaCloudContactCircleTags: [IsaCloudCircleTag] = []  //isaCloud circles: the tags of the circles this contact is in, under "Last seen"
    @State private var isaCloudOpenCircleTag: IsaCloudCircleTag? = nil      //isaCloud circles: the circle tag tapped under "Last seen", pushed as a destination
    var delegate: SheetDismisserProtocol?
    private var account: xmpp

    init(delegate: SheetDismisserProtocol?, contact: ObservableKVOWrapper<MLContact>) {
        self.delegate = delegate
        _contact = StateObject(wrappedValue: contact)
        self.account = contact.obj.account!
    }

    //isaCloud circles: the circle of this room (its group), or the first circle of this contact; read again when the circles change
    private func loadIsaCloudCircles() {
        if contact.isMuc {
            let room: String = contact.obj.contactJid
            isaCloudCircleOfRoom = IsaCloudCircle.circle(forRoom: room, account: account)
            isaCloudContactCircleName = nil
            isaCloudContactCircleTags = []
        } else if !contact.isSelf {
            let jid: String = contact.obj.contactJid
            let accountID: NSNumber = contact.obj.accountID
            let circles = DataLayer.sharedInstance().isaCloudCircles(forContact: jid, andAccount: accountID)
            isaCloudContactCircleName = circles.first?["name"] as? String
            isaCloudCircleOfRoom = nil
            var tags: [IsaCloudCircleTag] = []
            for circle in circles {
                guard let circleId = circle["circle_id"] as? String, let name = circle["name"] as? String else {
                    continue
                }
                tags.append(IsaCloudCircleTag(accountID: accountID.intValue, circleId: circleId, name: name, icon: circle["icon"] as? String ?? ""))
            }
            //the same order as the tags of the list: by name (case-insensitive), then by circle_id
            isaCloudContactCircleTags = tags.sorted { a, b in
                let nameA = a.name.lowercased()
                let nameB = b.name.lowercased()
                if nameA != nameB {
                    return nameA < nameB
                }
                return a.circleId < b.circleId
            }
        } else {
            isaCloudContactCircleTags = []
        }
    }

    //isaCloud circles: the sentence added to the leaving of a group that is the group of a circle (contract, section 6.5)
    private var isaCloudLeaveRoomNote: String {
        if isaCloudCircleOfRoom == nil {
            return ""
        }
        return "\n\n" + NSLocalizedString("You stay in the circle and in everyone's contacts. To leave the circle, use the circle screen.", comment: "isaCloud circles: leaving the group of a circle does not leave the circle")
    }

    //isaCloud circles: the sentence added to the removal of a contact that is in a circle: it stays in the circle
    private var isaCloudContactStaysNote: String {
        guard let circleName = isaCloudContactCircleName else {
            return ""
        }
        let name: String = isaCloudCircleContactName(contact.obj)
        return "\n\n" + String(format: NSLocalizedString("%1$@ stays in the circle %2$@. To leave the circle, use the circle screen.", comment: "isaCloud circles: a contact removed from the list stays in its circle"), name, circleName)
    }

    private func loadMucPersonCount() {
        mucPersonCount = isaCloudMucPersonCount()
    }

    //isaCloud: no devices of the contact known yet --> the devicelist fetch is started, the switch waits for its answer
    //(kMonalOmemoFetchingStateUpdate) and gives up after 15 seconds
    private func startWaitingForDevices() {
        waitingForDevices = true
        encryptionWaitId += 1
        let waitId = encryptionWaitId
        //this only starts the fetch (returns NO), the answer arrives via the notification
        _ = contact.obj.toggleEncryption(true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) {
            if waitingForDevices && encryptionWaitId == waitId {
                waitingForDevices = false
                showingCannotEncryptAlert = true
            }
        }
    }

    //isaCloud: the wrapper's dynamic members are read with an explicit type (see ObservableKVOWrapper)
    private var isArchivedContact: Bool {
        let archived: Bool = contact.isArchived
        return archived
    }

    //isaCloud: a private group (not a channel, not a contact), read with explicit types (see ObservableKVOWrapper)
    private var isaCloudIsGroup: Bool {
        let isMuc: Bool = contact.isMuc
        let mucType: String? = contact.obj.mucType
        return isMuc && mucType == kMucTypeGroup
    }

    //isaCloud: removes the contact (or group/channel) from the list and leaves it, then dismisses this view
    private func removeFromListAndDismiss() {
        contact.obj.removeFromRoster()      //this will dismiss the chatview via kMonalContactRemoved notification
        //NOTE: since we can get opened from objc through active chats,
        //NOTE: we still need to support our SheetDismisserProtocol
        if let delegate = self.delegate {
            delegate.dismiss()
        } else {
            self.presentationMode.wrappedValue.dismiss()
        }
    }

    private func isaCloudMucPersonCount() -> Int {
        return countMucPersons(of: contact, ownJid: account.connectionProperties.identity.jid)
    }

    //isaCloud: history window of a public channel (7 days by default)
    private func loadMamCatchupDays() {
        //isaCloud muc-light: the effective value of the light channel setting, shown by the toggle of any group or channel
        if contact.isMuc {
            let lightRoom: String = contact.obj.contactJid
            let lightAccountID: NSNumber = contact.obj.accountID
            mucLight = DataLayer.sharedInstance().isMucLight(lightRoom, forAccount: lightAccountID)
        }
        guard contact.isMuc && contact.obj.mucType == kMucTypeChannel else {
            return
        }
        mamCatchupDays = DataLayer.sharedInstance().mamCatchupDays(forMuc: contact.obj.contactJid, andAccount: contact.obj.accountID)
    }

    //isaCloud: ask every device of the contact for its local time (XEP-0202) and use the first answer
    private func loadContactLocalTime() {
        guard !contact.isSelf && !contact.isMuc else {
            return
        }
        let jid = contact.obj.contactJid
        for resource in DataLayer.sharedInstance().resources(for: contact.obj) {
            account.getEntityTime("\(jid)/\(resource)") { timezone in
                guard let timezone = timezone else {
                    return
                }
                DispatchQueue.main.async {
                    if self.contactTimeZone == nil {
                        self.contactTimeZone = timezone
                    }
                }
            }
        }
    }

    //isaCloud: "15:49 (UTC−03:00)"
    private func formatLocalTime(_ date: Date, in timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = timeZone
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        let seconds = timeZone.secondsFromGMT(for: date)
        let offset = String(format: "UTC%@%02d:%02d", seconds < 0 ? "\u{2212}" : "+", abs(seconds) / 3600, (abs(seconds) % 3600) / 60)
        return "\(formatter.string(from: date)) (\(offset))"
    }

    private func updateRoleAndAffiliation() {
        if contact.isMuc {
            self.ownRole = DataLayer.sharedInstance().getOwnRole(inGroupOrChannel: contact.obj) ?? kMucRoleNone
            self.ownAffiliation = DataLayer.sharedInstance().getOwnAffiliation(inGroupOrChannel:contact.obj) ?? kMucAffiliationNone
        } else {
            self.ownRole = kMucRoleNone
            self.ownAffiliation = kMucAffiliationNone
        }
    }
    
    private func errorAlert(title: Text, message: Text = Text("")) {
        alertPrompt.title = title
        alertPrompt.message = message
        showAlert = true
    }
    
    private func successAlert(title: Text, message: Text = Text("")) {
        alertPrompt.title = title
        alertPrompt.message = message
        showAlert = true
        success = true // < dismiss entire view on close
    }
    
    private func showImagePicker() {
#if targetEnvironment(macCatalyst)
        let picker = DocumentPickerViewController(
            supportedTypes: [UTType.image], 
            onPick: { url in
                if let imageData = try? Data(contentsOf: url) {
                    if let loadedImage = UIImage(data: imageData) {
                            self.inputImage = loadedImage
                    }
                }
            },
            onDismiss: {
                //do nothing on dismiss
            }
        )
        UIApplication.shared.windows.first?.rootViewController?.present(picker, animated: true)
#else
        showingImagePicker = true
#endif
    }
    
    var body: some View {
        Form {
            Section {
                VStack(spacing: 20) {
                    if !contact.isSelf {
                        Image(uiImage: contact.avatar)
                            .resizable()
                            .scaledToFit()
                            .applyClosure {view in
                                if contact.isMuc {
                                    if ownAffiliation == kMucAffiliationOwner {
                                        view.accessibilityLabel((contact.mucType == kMucTypeGroup) ? Text("Change Group Avatar") : Text("Change Channel Avatar"))
                                            .onTapGesture {
                                                showImagePicker()
                                            }
                                            .addTopRight {
                                                if contact.hasAvatar {
                                                    Button(action: {
                                                        showingRemoveAvatarConfirmation = true
                                                    }, label: {
                                                        Image(systemName: "xmark.circle.fill")
                                                            .resizable()
                                                            .frame(width: 24.0, height: 24.0)
                                                            .accessibilityLabel((contact.mucType == kMucTypeGroup) ? Text("Remove Group Avatar") : Text("Remove Channel Avatar"))
                                                            .symbolRenderingMode(.palette)
                                                            .foregroundStyle(.white, .red)
                                                    })
                                                    .buttonStyle(.borderless)
                                                    .offset(x: 8, y: -8)
                                                } else {
                                                    Button(action: {
                                                        showImagePicker()
                                                    }, label: {
                                                        Image(systemName: "pencil.circle.fill")
                                                            .resizable()
                                                            .frame(width: 24.0, height: 24.0)
                                                            .accessibilityLabel((contact.mucType == kMucTypeGroup) ? Text("Change Group Avatar") : Text("Change Channel Avatar"))
                                                    })
                                                    .buttonStyle(.borderless)
                                                    .offset(x: 8, y: -8)
                                                }
                                            }
                                    } else {
                                        view.accessibilityLabel((contact.mucType == kMucTypeGroup) ? Text("Group Avatar") : Text("Channel Avatar"))
                                    }
                                } else {
                                    view.accessibilityLabel(Text("Avatar"))
                                }
                            }
                            .frame(width: 150, height: 150, alignment: .center)
                            .shadow(radius: 7)
                            .actionSheet(isPresented: $showingRemoveAvatarConfirmation) {
                                ActionSheet(
                                    title: Text("Really remove avatar?"),
                                    message: Text("This will remove the current avatar image and revert this group/channel to the default one."),
                                    buttons: [
                                        .cancel(),
                                        .destructive(
                                            Text("Yes"),
                                            action: {
                                                showPromisingLoadingOverlay(overlay, headlineView:Text("Removing avatar..."), descriptionView:Text("")) {
                                                    self.account.mucProcessor.publishAvatar(nil, forMuc: contact.contactJid)
                                                }.catch { error in
                                                    let nsError = error as NSError
                                                    let description: String = nsError.userInfo[NSLocalizedDescriptionKey] as? String ?? NSLocalizedString("Could not remove avatar. Please try again.", comment:"")
                                                    errorAlert(title: Text("Error removing avatar!"), message: Text(description))
                                                    hideLoadingOverlay(overlay)
                                                }
                                            }
                                        )
                                    ]
                                )
                            }
                    }
                    
                    //isaCloud: a group's address is a random string that means nothing to people (and nobody enters a group by its address): only
                    //contacts and channels show it (with ObservableKVOWrapper, read with an explicit type)
                    if !isaCloudIsGroup {
                    Button {
                        UIPasteboard.general.setValue(contact.contactJid as String, forPasteboardType:UTType.utf8PlainText.identifier as String)
                        UIAccessibility.post(notification: .announcement, argument: "JID Copied")
                    } label: {
                        HStack {
                            Text(contact.contactJid as String)
                            
                            Image(systemName: "doc.on.doc")
                                .foregroundColor(.primary)
                                .accessibilityHidden(true)
                        }
                        .accessibilityHint("Copies JID")
                    }
                    .buttonStyle(.borderless)
                    }
                    
//                     //TODO: wait for account edit to become swiftui
//                     if contact.isSelf {
//                         Button {
//                             //TODO: open account edit
//                         } label: {
//                             Text("Open account settings")
//                             .accessibilityHint("Open account settings")
//                         }
//                         .buttonStyle(.borderless)
//                     }
                    
                    
                    //only show account jid if more than one is configured
                    if MLXMPPManager.sharedInstance().connectedXMPP.count > 1 && !contact.isSelf {
                        Text("Account: \(account.connectionProperties.identity.jid)")
                    }
                    
                    if !contact.isSelf && !contact.isMuc {
                        if let lastInteractionTime = contact.lastInteractionTime as Date? {
                            if lastInteractionTime.timeIntervalSince1970 > 0 {
                                Text(String(format: NSLocalizedString("Last seen: %@", comment: ""),
                                    DateFormatter.localizedString(from: lastInteractionTime, dateStyle: DateFormatter.Style.short, timeStyle: DateFormatter.Style.short)))
                            } else {
                                Text(String(format: NSLocalizedString("Last seen: %@", comment: ""), NSLocalizedString("now", comment: "")))
                            }
                        } else {
                            Text(String(format: NSLocalizedString("Last seen: %@", comment: ""), NSLocalizedString("unknown", comment: "")))
                        }
                        
                        //isaCloud: contact's local time (XEP-0202), only shown if one of the contact's devices answered
                        if let contactTimeZone = contactTimeZone {
                            TimelineView(.everyMinute) { timeline in
                                Text(String(format: NSLocalizedString("Local time: %@", comment: ""), formatLocalTime(timeline.date, in: contactTimeZone)))
                            }
                        }

                        //isaCloud circles: the tags of the circles this contact is in, under "Last seen" (same look as the list); a tap opens the circle
                        if !isaCloudContactCircleTags.isEmpty {
                            AnyLayout(IsaCloudFlowLayout(spacing: 6)) {
                                ForEach(isaCloudContactCircleTags) { tag in
                                    //isaCloud circles: a Button instead of a NavigationLink, so a tap in a Form row opens only this circle (no chevron)
                                    Button {
                                        isaCloudOpenCircleTag = tag
                                    } label: {
                                        HStack(alignment: .center, spacing: 4) {
                                            Image(systemName: IsaCloudCircles.symbol(tag.icon))
                                                .imageScale(.small)
                                            Text(tag.name)
                                                .lineLimit(1)
                                        }
                                        .circleTagStyle()
                                    }
                                    .buttonStyle(.borderless)
                                    .accessibilityLabel(Text("Circle: \(tag.name)"))
                                }
                            }
                        }
                    }
                    
                    if !contact.isMuc, let statusMessage = contact.statusMessage as String?, statusMessage.count > 0 {
                        VStack {
                            Text("Status message:")
                                .underline()
                                .frame(maxWidth: .infinity, alignment: .leading)
                            
                            Text(contact.statusMessage as String)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    
                    if contact.isMuc && ((contact.groupSubject as String).count > 0 || ownRole == kMucRoleModerator) {
                        VStack {
                            //isaCloud: the subject without a label, the room name is in the title (renamed by the pencil there)
                            //isaCloud: without a subject the text says so, and the pencil stays next to it
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                if (contact.groupSubject as String).count > 0 {
                                    LinkedText(contact.groupSubject)
                                        .canContainExternalLinks()
                                        .fixedSize(horizontal: false, vertical: true)
                                } else {
                                    Text("No subject")
                                        .foregroundColor(.secondary)
                                }
                                if ownRole == kMucRoleModerator {
                                    Button {
                                        showingSheetEditSubject.toggle()
                                    } label: {
                                        Image(systemName: "pencil")
                                            .foregroundColor(.primary)
                                    }
                                    .buttonStyle(.borderless)
                                    .accessibilityLabel(contact.obj.mucType == kMucTypeGroup ? Text("Edit Group Subject") : Text("Edit Channel Subject"))
                                }
                                Spacer(minLength: 0)
                            }
                        }
                    }
                }
                .foregroundColor(.primary)
                .padding([.top, .bottom])
                .frame(maxWidth: .infinity)
            }
            
            if ownRole == kMucRoleVisitor {
                Section {
                    Text("You currently aren't allowed to write messages in this Channel.")
                    Button {
                        let _ = showPromisingLoadingOverlay(overlay, headline:"Requesting Voice") {
                            Guarantee { $0(account.mucProcessor.requestVoice(inMuc:contact.obj.contactJid)) }
                        }
                    } label: {
                        Label {
                            Text("Request Voice")
                        } icon: {
                            Image(systemName: "lightbulb")
                        }
                        .foregroundStyle(Color.green)
                    }
                }
            }
            
            // info/nondestructive buttons
            Section {
                //isaCloud: an archived chat is hidden from the chat list; unarchive brings it back (groups and channels stay archived until then)
                if isArchivedContact {
                    Label {
                        Text("Archived")
                    } icon: {
                        Image(systemName: "tray.and.arrow.down.fill")
                    }
                    //isaCloud: light gray, because this line is only information (the action is "Unarchive" below)
                    .foregroundStyle(Color(UIColor.tertiaryLabel))
                    Button {
                        DataLayer.sharedInstance().unarchiveBuddy(contact.obj.contactJid, forAccount: contact.obj.accountID)
                        contact.obj.refresh()
                        MLNotificationQueue.current().post(
                            name: Notification.Name(kMonalUpdateUnread),
                            object: nil
                        )
                        MLNotificationQueue.current().post(
                            name: Notification.Name(kMonalContactRefresh),
                            object: contact.obj.account,
                            userInfo: ["contact": contact.obj, "archivedChanged": true]
                        )
                    } label: {
                        Label {
                            Text("Unarchive")
                        } icon: {
                            Image(systemName: "tray.and.arrow.up.fill")
                        }
                    }
                }

                //isaCloud: an archived chat is totally silent whatever its own setting, so the setting is shown as disabled (it comes back on unarchive)
                if !contact.isSelf && isArchivedContact {
                    Label {
                        Text("Notifications disabled while archived")
                    } icon: {
                        Image(systemName: "bell.slash.fill")
                    }
                    .foregroundStyle(Color.secondary)
                } else if !contact.isSelf {
                    Button {
                        if contact.isMuc {
                            if !contact.isMuted && !contact.isMentionOnly {
                                contact.obj.toggleMentionOnly(true)
                            } else if !contact.isMuted && contact.isMentionOnly {
                                contact.obj.toggleMentionOnly(false)
                                contact.obj.toggleMute(true)
                            } else {
                                contact.obj.toggleMentionOnly(false)
                                contact.obj.toggleMute(false)
                            }
                        } else {
                            contact.obj.toggleMute(!contact.isMuted)
                        }
                    } label: {
                        if contact.isMuted  {
                            Label {
                                contact.isMuc ? Text("Notifications disabled") : Text("Contact is muted")
                            } icon: {
                                Image(systemName: "bell.slash.fill")
                            }
                            .foregroundStyle(Color.red)
                        } else if contact.isMuc && contact.isMentionOnly {
                            Label {
                                Text("Notify only when mentioned")
                            } icon: {
                                Image(systemName: "bell.badge")
                            }
                            .foregroundStyle(Color.primary)
                        } else {
                            Label {
                                contact.isMuc ? Text("Notify on all messages") : Text("Contact is not muted")
                            } icon: {
                                Image(systemName: "bell.fill")
                            }
                            .foregroundStyle(Color.green)
                        }
                    }
                }
                
#if !DISABLE_OMEMO
                if (!contact.isMuc || (contact.isMuc && contact.mucType == kMucTypeGroup)) && !HelperTools.isContactBlacklistedForEncryption(contact.obj) {
                    Button {
                        if contact.isEncrypted {
                            showingShouldDisableEncryptionAlert = true
                        } else if !contact.obj.isMuc && account.omemo.knownDevices(forAddressName: contact.obj.contactJid).isEmpty {
                            //isaCloud: no devices known yet --> wait for the server's answer before telling the user
                            startWaitingForDevices()
                        } else {
                            showingCannotEncryptAlert = !contact.obj.toggleEncryption(!contact.isEncrypted)
                        }
                    } label: {
                        HStack {
                            if contact.isEncrypted {
                                Label {
                                    Text("Messages are encrypted")
                                } icon: {
                                    Image(systemName: "lock.fill")
                                }
                                .foregroundStyle(Color.green)
                            } else {
                                Label {
                                    Text("Messages are NOT encrypted")
                                } icon: {
                                    Image(systemName: "lock.open.fill")
                                }
                                .foregroundStyle(Color.red)
                            }
                            if waitingForDevices {
                                Spacer()
                                ProgressView()
                                    .controlSize(.small)
                            }
                        }
                        //isaCloud: on another view than the alert below, because two alerts on the same view can hide each other
                        .alert(isPresented: $showingNoDeviceListAccessAlert) {
                            Alert(title: Text("Encryption Not Possible"), message: Text("The server of this contact does not allow people who are not contacts to read the list of devices, so encrypted messages are not possible."), dismissButton: .default(Text("Close")))
                        }
                    }
                    .disabled(waitingForDevices)
                    .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name(kMonalOmemoFetchingStateUpdate)).receive(on: RunLoop.main)) { notification in
                        //isaCloud: devicelist fetch of this contact finished --> try to enable encryption once more
                        guard waitingForDevices,
                              let xmppAccount = notification.object as? xmpp,
                              xmppAccount.accountID == contact.obj.accountID,
                              notification.userInfo?["jid"] as? String == contact.obj.contactJid,
                              let isFetching = notification.userInfo?["isFetching"] as? Bool,
                              !isFetching
                        else { return }
                        waitingForDevices = false
                        if contact.obj.toggleEncryption(true) {
                            return
                        }
                        if notification.userInfo?["fetchError"] as? String == "access" {
                            showingNoDeviceListAccessAlert = true
                        } else {
                            showingCannotEncryptAlert = true
                        }
                    }
                    .alert(isPresented: $showingCannotEncryptAlert) {
                        Alert(title: Text("Encryption Not Supported"), message: Text("This contact does not appear to have any devices that support encryption, please try again later if you think this is wrong."), dismissButton: .default(Text("Close")))
                    }
                    .actionSheet(isPresented: $showingShouldDisableEncryptionAlert) {
                        ActionSheet(
                            title: Text("Disable encryption?"),
                            message: Text("Do you really want to disable encryption for this contact?"),
                            buttons: [
                                .cancel(
                                    Text("No, keep encryption activated"),
                                    action: { }
                                ),
                                .destructive(
                                    Text("Yes, deactivate encryption"),
                                    action: {
                                        showingCannotEncryptAlert = !contact.obj.toggleEncryption(!contact.isEncrypted)
                                    }
                                )
                            ]
                        )
                    }
                    //.buttonStyle(BorderlessButtonStyle())
                }
#endif

                if (contact.isMuc && ownAffiliation != kMucAffiliationOwner) || (!contact.isMuc && !contact.isSelf) {
                    TextField(NSLocalizedString("Rename Contact", comment: "placeholder text in contact details"), text: $contact.nickNameView, onEditingChanged: {
                        isEditingNickname = $0
                    })
                    .accessibilityLabel(Text("Nickname"))
                    .addClearButton(isEditing: isEditingNickname, text: $contact.nickNameView)
                }
                
                //isaCloud: nickname of this account in this group or channel only (the display name of the account does not change)
                if contact.isMuc {
                    NavigationLink(destination: LazyClosureView(MucNickEditView(account: account, mucJid: contact.contactJid as String))) {
                        HStack {
                            Text("Display Name")
                            Spacer()
                            Text(verbatim: DataLayer.sharedInstance().ownNickNameforMuc(contact.contactJid as String, forAccount: account.accountID) ?? "")
                                .foregroundColor(.secondary)
                        }
                    }
                }

                Toggle(isOn: Binding(get: {
                    contact.isPinned
                }, set: {
                    contact.obj.togglePinnedChat($0)
                })) {
                    Text("Pin Chat")
                }
                
#if !DISABLE_OMEMO
                if !HelperTools.isContactBlacklistedForEncryption(contact.obj) && !contact.isSelf {
                    if !contact.isMuc || contact.mucType == kMucTypeGroup {
                        NavigationLink(destination: LazyClosureView(OmemoKeysView(omemoKeys: OmemoKeysForChat(viewContact: contact)))) {
                            Text("Encryption Keys")
                        }
                    }
                }
#endif
                
                if contactDetailsDefaultsDB.showAdvancedUI && !contact.isMuc && !contact.isSelf {
                    NavigationLink(destination: LazyClosureView(ContactResources(contact: contact))) {
                        Text("Resources")
                    }
                }
                
                let accountJid = account.connectionProperties.identity.jid
                let displayName = contact.contactDisplayName as String
                let sharedUrl = HelperTools.getSharedDocumentsURL(forPathComponents:[accountJid, displayName])
                if UIApplication.shared.canOpenURL(sharedUrl) && FileManager.default.fileExists(atPath:sharedUrl.path) {
                    NavigationLink(destination: LazyClosureView{MediaGalleryView(contact: contact.contactJid as String, accountID: contact.accountID)}) {
                        Text("Shared Media")
                    }

                    Button(action: {
                            UIApplication.shared.open(sharedUrl, options:[:])
                    }) {
                        Text("Shared Files")
                    }
                }
                
                NavigationLink(destination: LazyClosureView(BackgroundSettings(contact:contact))) {
                    Text("Change Chat Background")
                }
                
                if contact.obj.isMuc && contact.obj.mucType == kMucTypeGroup {
                    NavigationLink(destination: LazyClosureView(MemberList(mucContact:contact))) {
                        Text(verbatim: "\(NSLocalizedString("Group Members", comment: "")) (\(mucPersonCount))")
                    }
                } else if contact.obj.isMuc && contact.obj.mucType == kMucTypeChannel {
                    if [kMucAffiliationOwner, kMucAffiliationAdmin].contains(ownAffiliation) {
                        NavigationLink(destination: LazyClosureView(MemberList(mucContact:contact))) {
                            Text(verbatim: "\(NSLocalizedString("Channel Participants", comment: "")) (\(mucPersonCount))")
                        }
                    } else {
                        NavigationLink(destination: LazyClosureView(ChannelMemberList(mucContact:contact))) {
                            Text(verbatim: "\(NSLocalizedString("Channel Participants", comment: "")) (\(mucPersonCount))")
                        }
                    }
                }

                //isaCloud circles: the group of a circle opens the circle (its details), the room itself stays in the chat
                if let circle = isaCloudCircleOfRoom {
                    NavigationLink(destination: LazyClosureView(CircleDetailView(account: account, circleId: circle.circleId, dismissWithContact: { _ in
                        self.presentationMode.wrappedValue.dismiss()
                    }))) {
                        Label {
                            Text("Circle group \(circle.name)")
                        } icon: {
                            Image(systemName: IsaCloudCircles.symbol(circle.icon))
                                .foregroundStyle(Color("isaCloudPink"))
                        }
                    }
                }

                //isaCloud: how much of the channel's history to catch up on connect
                if contact.obj.isMuc && contact.obj.mucType == kMucTypeChannel {
                    Picker(selection: $mamCatchupDays) {
                        Text("2 days").tag(2)
                        Text("7 days").tag(7)
                        Text("1 month").tag(30)
                        Text("All").tag(0)
                    } label: {
                        Text("Sync history on connect")
                    }
                    .pickerStyle(.menu)
                    .onChange(of: mamCatchupDays) { _, newDays in
                        DataLayer.sharedInstance().setMamCatchupDays(newDays, forMuc: contact.obj.contactJid, andAccount: contact.obj.accountID)
                    }
                    Text("Public channels only download the messages of this period when you connect. \"All\" downloads the whole history the server keeps, which can be slow on busy channels. A change applies the next time the app reconnects to the channel.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                //isaCloud muc-light: a light channel only gets its mentions in the background, the rest is fetched when the app opens
                //isaCloud: only channels show it, private groups (circles included) do not
                if contact.obj.isMuc && contact.obj.mucType == kMucTypeChannel {
                    Toggle(isOn: Binding(
                        get: { mucLight },
                        set: { newValue in
                            //written only when the person changes it: an untouched room keeps its automatic setting
                            mucLight = newValue
                            let lightRoom: String = contact.obj.contactJid
                            let lightAccountID: NSNumber = contact.obj.accountID
                            DataLayer.sharedInstance().setMucLightSetting(NSNumber(value: newValue), forMuc: lightRoom, andAccount: lightAccountID)
                            NotificationCenter.default.post(name: NSNotification.Name(kIsaCloudMucLightChanged), object: nil, userInfo: ["accountID": lightAccountID, "contact": contact.obj])
                        }
                    )) {
                        Text("Light channel")
                    }
                    Text("In the background, only mentions arrive from a light channel; the rest is downloaded when you open the app. Saves battery on busy channels.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .listStyle(.plain)

            Section { // the destructive section...
                if !contact.isSelf {
                    Button(action: {
                        if !contact.isBlocked {
                            showingBlockContactConfirmation = true
                        } else {
                            showingCannotBlockAlert = !contact.obj.toggleBlocked(!contact.isBlocked)
                        }
                    }) {
                        if !contact.isBlocked {
                            Text("Block Contact")
                                .foregroundColor(.red)
                        } else {
                            Text("Unblock Contact")
                        }
                    }
                    .alert(isPresented: $showingCannotBlockAlert) {
                        Alert(title: Text("Blocking/Unblocking Not Supported"), message: Text("The server does not support blocking (XEP-0191)."), dismissButton: .default(Text("Close")))
                    }
                    .actionSheet(isPresented: $showingBlockContactConfirmation) {
                        ActionSheet(
                            title: Text("Block Contact"),
                            message: Text("Do you really want to block this contact? You won't receive any messages from this contact."),
                            buttons: [
                                .cancel(),
                                .destructive(
                                    Text("Yes"),
                                    action: {
                                        showingCannotBlockAlert = !contact.obj.toggleBlocked(!contact.isBlocked)
                                    }
                                )
                            ]
                        )
                    }

                    Group {
                        if contact.isInRoster {
                            Button(action: {
                                showingRemoveContactConfirmation = true
                            }) {
                                if contact.isMuc {
                                    if contact.mucType == kMucTypeGroup {
                                        Text("Leave Group")
                                            .foregroundColor(.red)
                                    } else {
                                        Text("Leave Channel")
                                            .foregroundColor(.red)
                                    }
                                } else {
                                    Text("Remove from contacts")
                                        .foregroundColor(.red)
                                }
                            }
                            .actionSheet(isPresented: $showingRemoveContactConfirmation) {
                                if contact.isMuc {
                                    //isaCloud: a group or channel can be kept in the list (left, can be joined again) or removed from the list
                                    return ActionSheet(
                                        title: Text(contact.mucType == kMucTypeGroup ? NSLocalizedString("Leave Group", comment: "") : NSLocalizedString("Leave Channel", comment: "")),
                                        message: Text((contact.mucType == kMucTypeGroup ? NSLocalizedString("You will stop participating. Do you want to remove this group from your list?", comment: "") : NSLocalizedString("You will stop participating. Do you want to remove this channel from your list?", comment: "")) + isaCloudLeaveRoomNote),
                                        buttons: [
                                            .destructive(
                                                Text("Remove from list"),
                                                action: {
                                                    removeFromListAndDismiss()
                                                }
                                            ),
                                            .default(
                                                Text("Keep in list"),
                                                action: {
                                                    //isaCloud: the view stays open, the button changes to "Join Group" / "Join Channel"
                                                    contact.obj.leaveMucKeepingInList()
                                                }
                                            ),
                                            .cancel()
                                        ]
                                    )
                                }
                                return ActionSheet(
                                    title: Text(contact.isMuc ? NSLocalizedString("Leave this conversation", comment: "") : String(format: NSLocalizedString("Remove %@ from contacts?", comment: ""), contact.contactJid)),
                                        message: Text((contact.isMuc ? NSLocalizedString("You will no longer receive messages from this conversation", comment: "") : NSLocalizedString("They will no longer see when you are online. They may not be able to send you encrypted messages.", comment: "")) + isaCloudContactStaysNote),
                                    buttons: [
                                        .cancel(),
                                        .destructive(
                                            Text("Yes"),
                                            action: {
                                                removeFromListAndDismiss()
                                            }
                                        )
                                    ]
                                )
                            }
                        } else {
                            Button(action: {
                                showingAddContactConfirmation = true
                            }) {
                                if contact.isMuc {
                                    if contact.mucType == kMucTypeGroup {
                                        Text("Join Group")
                                    } else {
                                        Text("Join Channel")
                                    }
                                } else {
                                    Text("Add to contacts")
                                }
                            }
                            .actionSheet(isPresented: $showingAddContactConfirmation) {
                                ActionSheet(
                                    title: Text(contact.isMuc ? (contact.mucType == kMucTypeGroup ? NSLocalizedString("Join Group", comment: "") : NSLocalizedString("Join Channel", comment: "")) : String(format: NSLocalizedString("Add %@ to your contacts?", comment: ""), contact.contactJid)),
                                    message: Text(contact.isMuc ? NSLocalizedString("You will receive subsequent messages from this conversation", comment: "") : NSLocalizedString("They will see when you are online. They will be able to send you encrypted messages.", comment: "")),
                                    buttons: [
                                        .cancel(),
                                        .default(
                                            Text("Yes"),
                                            action: {
                                                contact.obj.addToRoster()
                                            }
                                        ),
                                    ]
                                )
                            }
                            //isaCloud: a group or channel we do not participate in can also be removed from the list
                            if contact.isMuc {
                                Button(action: {
                                    showingRemoveFromListConfirmation = true
                                }) {
                                    Text("Remove from list")
                                        .foregroundColor(.red)
                                }
                                .actionSheet(isPresented: $showingRemoveFromListConfirmation) {
                                    ActionSheet(
                                        title: Text("Remove from list"),
                                        message: Text(NSLocalizedString("This conversation will be removed from your list.", comment: "")),
                                        buttons: [
                                            .destructive(
                                                Text("Yes"),
                                                action: {
                                                    removeFromListAndDismiss()
                                                }
                                            ),
                                            .cancel()
                                        ]
                                    )
                                }
                            }
                        }
                    }
                }

                if ownAffiliation == kMucAffiliationOwner {
                    Section {
                        Button(action: {
                            showingDestroyConfirmation = true
                        }) {
                            if contact.mucType == kMucTypeGroup {
                                Text("Destroy Group").foregroundColor(.red)
                            } else {
                                Text("Destroy Channel").foregroundColor(.red)
                            }
                        }
                        .actionSheet(isPresented: $showingDestroyConfirmation) {
                            ActionSheet(
                                title: contact.mucType == kMucTypeGroup ? Text("Destroy Group") : Text("Destroy Channel"),
                                message: contact.mucType == kMucTypeGroup ? Text("Do you really want to destroy this group? Every member will be kicked out and it will be destroyed afterwards.") : Text("Do you really want to destroy this channel? Every member will be kicked out and it will be destroyed afterwards."),
                                buttons: [
                                    .cancel(),
                                    .destructive(
                                        Text("Yes"),
                                        action: {
                                            showPromisingLoadingOverlay(overlay, headlineView:contact.mucType == kMucTypeGroup ? Text("Destroying group...") : Text("Destroying channel..."), descriptionView:Text("")) {
                                                promisifyMucAction(account:account, mucJid:contact.contactJid) {
                                                    self.account.mucProcessor.destroyRoom(contact.contactJid as String)
                                                }
                                            }.done { callback in
                                                if let callback = callback {
                                                    self.successCallback = callback
                                                }
                                                successAlert(title: Text("Success"), message: contact.mucType == kMucTypeGroup ? Text("Successfully destroyed group.") : Text("Successfully destroyed channel."))
                                            }.catch { error in
                                                errorAlert(title: Text("Error destroying group!"), message: Text(error.localizedDescription))
                                            }
                                        }
                                    )
                                ]
                            )
                        }
                    }
                }
                
                Button(action: {
                    showingClearHistoryConfirmation = true
                }) {
                    if contact.isMuc {
                        if contact.obj.mucType == kMucTypeGroup {
                            Text("Clear chat history of this group")
                        } else {
                            Text("Clear chat history of this channel")
                        }
                    } else {
                        Text("Clear chat history of this contact")
                    }
                }
                .foregroundColor(.red)
                .actionSheet(isPresented: $showingClearHistoryConfirmation) {
                    ActionSheet(
                        title: Text("Clear History"),
                        message: Text("Do you really want to clear all messages exchanged in this conversation? If using OMEMO you won't even be able to load them from your server again."),
                        buttons: [
                            .cancel(),
                            .destructive(
                                Text("Yes"),
                                action: {
                                    contact.obj.clearHistory()
                                }
                            )
                        ]
                    )
                }
            }
            
#if !DISABLE_OMEMO
            //omemo debug stuff, should be removed in a few months
            Section {
                // only display omemo session reset button on 1:1 and private groups
                //isaCloud: always visible (not only with "Show advanced options in UI"), it is the way to recover
                //a contact whose devices got marked as removed (e.g. "no device supporting encryption"); it still asks for confirmation
                if (contact.obj.isMuc == false || (contact.isMuc && contact.mucType == kMucTypeGroup)) {
                    Button(action: {
                        showingResetOmemoSessionConfirmation = true
                    }) {
                        Text("Reset OMEMO session")
                            .foregroundColor(.red)
                    }
                    .actionSheet(isPresented: $showingResetOmemoSessionConfirmation) {
                        ActionSheet(
                            title: Text("Reset OMEMO session"),
                            message: Text("Do you really want to reset the OMEMO session? You should only reset the session if you know what you are doing!"),
                            buttons: [
                                .cancel(),
                                .destructive(
                                    Text("Yes"),
                                    action: {
                                        self.account.omemo.clearAllSessions(forJid:contact.contactJid);
                                    }
                                )
                            ]
                        )
                    }
                }
            }
#endif
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .tint(Color.primary)
        .addLoadingOverlay(overlay)
        .navigationBarTitle(contact.contactDisplayName as String, displayMode:.inline)
        .toolbar {
            //isaCloud: owners and admins rename the room with the pencil next to its title
            if contact.isMuc && [kMucAffiliationOwner, kMucAffiliationAdmin].contains(ownAffiliation) {
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 6) {
                        Text(contact.contactDisplayName as String)
                            .font(.headline)
                            .lineLimit(1)
                        Button {
                            let currentName: String = contact.fullNameView
                            renameText = currentName
                            showingRenameAlert = true
                        } label: {
                            Image(systemName: "pencil")
                                .foregroundColor(.primary)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(contact.obj.mucType == kMucTypeGroup ? Text("Rename Group") : Text("Rename Channel"))
                    }
                }
            }
        }
        //isaCloud circles: one destination for the tapped circle tag, so the back button returns to these details
        .navigationDestination(item: $isaCloudOpenCircleTag) { tag in
            CircleDetailView(account: account, circleId: tag.circleId, dismissWithContact: { _ in
                self.presentationMode.wrappedValue.dismiss()
            })
        }
        .alert(contact.obj.mucType == kMucTypeGroup ? LocalizedStringKey("Rename Group") : LocalizedStringKey("Rename Channel"), isPresented: $showingRenameAlert) {
            TextField("", text: $renameText)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                //isaCloud: an empty name is not saved
                let newName: String = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !newName.isEmpty {
                    contact.fullNameView = newName
                }
            }
        }
        .alert(isPresented: $showAlert) {
            Alert(title: alertPrompt.title, message: alertPrompt.message, dismissButton:.default(Text("Close"), action: {
                showAlert = false
                if self.success == true {
                    if let callback = self.successCallback {
                        callback()
                    }
                    //close muc ui and leave chat ui of this muc
                    if let activeChats = (UIApplication.shared.delegate as! MonalAppDelegate).activeChats {
                        activeChats.presentChat(with:nil)
                    }
                }
            }))
        }
        .sheet(isPresented: $showingSheetEditSubject) {
            LazyClosureView(EditGroupSubject(contact: contact))
        }
        .sheet(isPresented:$showingImagePicker) {
            ImagePicker(image:$inputImage)
        }
        .sheet(isPresented: $inputImage.optionalMappedToBool()) {
            ImageCropView(originalImage: inputImage!, configureBlock: { cropViewController in
                cropViewController.aspectRatioPreset = .presetSquare
                cropViewController.aspectRatioLockEnabled = true
                cropViewController.aspectRatioPickerButtonHidden = true
                cropViewController.resetAspectRatioEnabled = false
            }, onCanceled: {
                inputImage = nil
            }) { (image, cropRect, angle) in
                showPromisingLoadingOverlay(overlay, headlineView:Text("Uploading avatar..."), descriptionView:Text("")) {
                    self.account.mucProcessor.publishAvatar(image, forMuc: contact.contactJid)
                }.catch { error in
                    let nsError = error as NSError
                    let description: String = nsError.userInfo[NSLocalizedDescriptionKey] as? String ?? NSLocalizedString("Could not remove avatar. Please try again.", comment:"")
                    errorAlert(title: Text("Error changing avatar!"), message: Text(description))
                    hideLoadingOverlay(overlay)
                }
            }
        }
        .onAppear {
            self.updateRoleAndAffiliation()
            self.loadContactLocalTime()     //isaCloud
            self.loadMamCatchupDays()       //isaCloud
            self.loadMucPersonCount()       //isaCloud
            self.loadIsaCloudCircles()      //isaCloud circles
        }
        //isaCloud circles: the cache of the circles changed (see xmpp.m)
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name(kMonalIsaCloudCirclesUpdated)).receive(on: RunLoop.main)) { _ in
            self.loadIsaCloudCircles()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name(kMonalMucParticipantsAndMembersUpdated)).receive(on: RunLoop.main)) { notification in
            if let xmppAccount = notification.object as? xmpp, let notificationContact = notification.userInfo?["contact"] as? MLContact {
                DDLogVerbose("Got muc participants/members update from account \(xmppAccount)...")
                if notificationContact == contact {
                    self.updateRoleAndAffiliation()
                    self.loadMucPersonCount()       //isaCloud
                }
            }
        }
    }
}

struct ContactDetails_Previews: PreviewProvider {
    static var previews: some View {
        ContactDetails(delegate:nil, contact:ObservableKVOWrapper<MLContact>(MLContact.makeDummyContact(0)))
        ContactDetails(delegate:nil, contact:ObservableKVOWrapper<MLContact>(MLContact.makeDummyContact(1)))
        ContactDetails(delegate:nil, contact:ObservableKVOWrapper<MLContact>(MLContact.makeDummyContact(2)))
        ContactDetails(delegate:nil, contact:ObservableKVOWrapper<MLContact>(MLContact.makeDummyContact(3)))
        ContactDetails(delegate:nil, contact:ObservableKVOWrapper<MLContact>(MLContact.makeDummyContact(4)))
    }
}


//isaCloud: edit the nickname of this account in ONE group or channel. The display name of the account is not touched.
struct MucNickEditView: View {
    let account: xmpp
    let mucJid: String
    @Environment(\.dismiss) private var dismiss
    @State private var nick: String = ""
    @State private var isSaving = false
    @State private var errorMessage: String?

    private var accountNick: String {
        return MLContact.ownDisplayName(forAccount: account)
    }

    var body: some View {
        Form {
            Section(footer: Text("Only this group/channel sees this nickname. Your account name does not change.")) {
                TextField("Nickname", text: $nick)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .disabled(isSaving)
                if nick != accountNick {
                    //a shortcut, not an action: small and plain so that "Save" stays the main button
                    Button {
                        nick = accountNick
                    } label: {
                        Text("Use the Account Name")
                            .font(.footnote)
                            .foregroundColor(.primary)
                    }
                    .disabled(isSaving)
                }
            }
            if let errorMessage = errorMessage {
                Section {
                    Text(errorMessage).foregroundColor(.red)
                }
            }
            Section {
                Button(action: save) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Text("Save")
                    }
                }
                .disabled(isSaving || MLMucProcessor.validatedNick(nick) == nil)
            }
        }
        .navigationTitle(Text("Display Name"))
        .onAppear {
            nick = DataLayer.sharedInstance().ownNickNameforMuc(mucJid, forAccount: account.accountID) ?? accountNick
        }
    }

    private func save() {
        errorMessage = nil
        isSaving = true
        let jid = mucJid
        let newNick = nick
        promisifyMucAction(account: account, mucJid: jid) {
            self.account.mucProcessor.changeNick(ofMuc: jid, to: newNick)
        }.done { _ in
            isSaving = false
            dismiss()
        }.catch { error in
            isSaving = false
            //the muc processor rejects with the text of the error as a String
            errorMessage = (error as? String) ?? error.localizedDescription
        }
    }
}
