//
//  ContactsView.swift
//  Monal
//
//  Created by Matthew Fennell <matthew@fennell.dev> on 10/08/2024.
//  Copyright © 2024 monal-im.org. All rights reserved.
//

//isaCloud circles: places the circle tags left to right and wraps to a new line when a tag does not fit in the row;
//a tag wider than the row takes the whole row (its Text truncates)
struct IsaCloudFlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.replacingUnspecifiedDimensions().width
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        var usedWidth: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                y += lineHeight + spacing
                x = 0
                lineHeight = 0
            }
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
            usedWidth = max(usedWidth, x - spacing)
        }
        return CGSize(width: min(usedWidth, maxWidth), height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var lineHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                y += lineHeight + spacing
                x = bounds.minX
                lineHeight = 0
            }
            let width = min(size.width, bounds.width)
            subview.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(width: width, height: size.height))
            x += width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}

struct ContactViewEntry: View {
    private let contact: MLContact
    @Binding private var selectedContactForContactDetails: MLContact?
    private let dismissWithContact: (MLContact) -> ()
    //isaCloud circles: the circles in common with this contact or room, and what a tap on one of them does (see ContactsView)
    private let circleTags: [IsaCloudCircleTag]
    private let onCircleTap: ((IsaCloudCircleTag) -> ())?

    @State private var shouldPresentRemoveContactAlert: Bool = false

    private var removeContactButtonText: LocalizedStringKey {
        if (!isDeletable) {
            return "Cannot delete notes to self"
        }
        return contact.isMuc ? "Remove Conversation" : "Remove Contact"
    }

    private var removeContactConfirmationTitle: LocalizedStringKey {
        contact.isMuc ? "Leave this converstion?" : "Remove \(contact.contactJid) from contacts?"
    }

    private var removeContactConfirmationDetail: LocalizedStringKey {
        contact.isMuc ? "" : "They will no longer see when you are online. They may not be able to access your encryption keys."
    }

    private var isDeletable: Bool {
        //we don't need the kvo observer here, because the selfchat status won't ever change for a given MLContact singleton
        !contact.isSelf
    }

    //isaCloud circles: a contact of a circle stays in it when removed from the list; the first circle of the contact is named (contract, section 6.5)
    private var circleStayNote: String? {
        guard !contact.isMuc && !contact.isSelf, let circle = circleTags.first else {
            return nil
        }
        return String(format: NSLocalizedString("%1$@ stays in the circle %2$@. To leave the circle, use the circle screen.", comment: "isaCloud circles: a contact removed from the list stays in its circle"), isaCloudCircleContactName(contact), circle.name)
    }

    init (contact: MLContact, selectedContactForContactDetails: Binding<MLContact?>, dismissWithContact: @escaping (MLContact) -> (), circleTags: [IsaCloudCircleTag] = [], onCircleTap: ((IsaCloudCircleTag) -> ())? = nil) {
        self.contact = contact
        self._selectedContactForContactDetails = selectedContactForContactDetails
        self.dismissWithContact = dismissWithContact
        self.circleTags = circleTags
        self.onCircleTap = onCircleTap
    }

    //isaCloud circles: a tag for each circle in common, under the name of the contact; a tap filters the list by that circle (its id, not its name)
    private func circleTagsLine(_ tags: [IsaCloudCircleTag]) -> some View {
        AnyLayout(IsaCloudFlowLayout(spacing: 6)) {
            ForEach(tags) { tag in
                Button {
                    onCircleTap?(tag)
                } label: {
                    //not a Label: inside a List it gets a wide icon column, far from the text
                    HStack(alignment: .center, spacing: 4) {
                        Image(systemName: IsaCloudCircles.symbol(tag.icon))
                            .imageScale(.small)
                        Text(tag.name)
                            .lineLimit(1)
                    }
                    .circleTagStyle()
                }
                //borderless: a tap on the tag filters the list and does not open the chat of the row
                .buttonStyle(.borderless)
                .accessibilityLabel(Text("Show only the circle \(tag.name)"))
            }
        }
    }

    //isaCloud circles: all the tags, left to right, wrapping to a new line when they do not fit in the row
    private var circleTagsView: some View {
        circleTagsLine(circleTags)
    }

    var body: some View {
        // Apple's list dividers only extend as far left as the left-most text in the view.
        // This means, by default, that the dividers on this screen would not extend all the way to the left of the view.
        // This combination of HStack with spacing of 0, and empty text at the left of the view, is a workaround to override this behaviour.
        // See https://stackoverflow.com/a/76698909
        HStack(spacing: 0) {
            Text("").frame(maxWidth: 0)
            Button(action: { dismissWithContact(contact) }) {
                HStack {
                    //isaCloud circles: one tag per circle in common, always visible, under the texts of the contact (aligned with the name, not with the avatar)
                    ContactEntry(contact: contact).showingAccount(of: contact).showingArchivedLabel()
                        .showingFooter(circleTags.isEmpty ? nil : AnyView(circleTagsView))
                    Spacer()
                    Button {
                        selectedContactForContactDetails = contact
                    } label: {
                        Image(systemName: "info.circle")
                            .imageScale(.large)
                    }
                    .accessibilityLabel("Open contact details")
                }
            }
        }
        .swipeActions(allowsFullSwipe: false) {
            // We do not use a Button with destructive role here as we would like to display the confirmation dialog first.
            // A destructive role would dismiss the row immediately, without waiting for the confirmation.
            Button(removeContactButtonText) {
                shouldPresentRemoveContactAlert = true
            }
            .tint(isDeletable ? .red : .gray)
            .disabled(!isDeletable)
        }
        .confirmationDialog(removeContactConfirmationTitle, isPresented: $shouldPresentRemoveContactAlert, titleVisibility: .visible) {
            Button(role: .cancel) {} label: {
                Text("No")
            }
            Button(role: .destructive) {
                MLXMPPManager.sharedInstance().remove(contact)
            } label: {
                Text("Yes")
            }
        } message: {
            Text(removeContactConfirmationDetail)
            if let circleStayNote = circleStayNote {
                Text(verbatim: circleStayNote)
            }
        }
    }
}

//isaCloud: one pending contact request: who it is and what to do with it
struct ContactRequestRow: View {
    let contact: MLContact

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ContactEntry(contact: contact).showingAccount(of: contact)
            HStack(spacing: 8) {
                //accepting does not leave this screen, so several requests can be answered in a row
                Button {
                    MLXMPPManager.sharedInstance().add(contact)
                } label: {
                    Text("Accept").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color("isaCloudPink"))

                Button {
                    //isaCloud: only refuses the request, a contact we already added stays in the list
                    MLXMPPManager.sharedInstance().rejectContactRequest(contact)
                } label: {
                    Text("Decline").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(Color("isaCloudPink"))

                Menu {
                    Button {
                        let appDelegate = UIApplication.shared.delegate as! MonalAppDelegate
                        appDelegate.openChat(of: contact)
                    } label: {
                        Label("Open Conversation", systemImage: "text.bubble")
                    }
                    Button(role: .destructive) {
                        // deny the request and block the contact
                        MLXMPPManager.sharedInstance().remove(contact)
                        MLXMPPManager.sharedInstance().block(true, contact: contact)
                    } label: {
                        Label("Decline and Block", systemImage: "person.crop.circle.badge.xmark")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title2)
                        .frame(width: 36, height: 32)
                }
                .tint(Color("isaCloudPink"))
                .accessibilityLabel("More options")
            }
        }
        .padding(.vertical, 4)
    }
}

//isaCloud: one pending invite to a group or channel (see MLMucProcessor, isaCloud part): the room, who invited and what to do with it.
//Nothing joins the room before the user accepts. The row is read from the pending invites of the DataLayer (a dictionary with the columns as keys).
struct PendingInviteRow: View {
    let invite: NSDictionary
    //closes the contacts sheet on the chat of the room, once it is joined (the same as the rooms joined from the public channels list)
    let onJoined: (MLContact) -> ()
    //isaCloud: the room refused the join (an invite cancelled or expired, for example): the contacts list shows the reason in an alert, not in a banner
    let onJoinFailed: (String) -> ()
    @State private var shouldShowNotConnectedAlert: Bool = false
    @State private var askedRoomInfo: Bool = false

    private var room: String { invite["room"] as? String ?? "" }
    private var invitedBy: String { invite["invited_by"] as? String ?? "" }
    private var accountID: NSNumber { invite["account_id"] as? NSNumber ?? NSNumber(value: 0) }
    private var roomName: String? {
        guard let name = invite["room_name"] as? String, !name.isEmpty else { return nil }
        return name
    }
    private var isChannel: Bool { (invite["is_channel"] as? NSNumber)?.boolValue ?? false }
    private var localPart: String { room.components(separatedBy: "@").first ?? room }
    //isaCloud circles: a circle invite has the circle id and name (see docs/contrato-circulos.md, section 7)
    private var circleId: String { invite["circle_id"] as? String ?? "" }
    private var circleName: String { invite["circle_name"] as? String ?? "" }
    private var circleIcon: String? { invite["circle_icon"] as? String }
    private var isCircle: Bool { !circleId.isEmpty && !circleName.isEmpty }

    //an occupant jid (room/nick) of the room itself: the room hid who invited, so only the nick is known
    private var inviterIsOccupant: Bool { HelperTools.splitJid(invitedBy)["user"] == room }
    private var inviterText: String {
        if inviterIsOccupant {
            return HelperTools.splitJid(invitedBy)["resource"] ?? invitedBy
        }
        return invitedBy
    }

    //the connected account of this invite (nil while it is disconnected: the invite stays and the user is told)
    private var account: xmpp? {
        return (MLXMPPManager.sharedInstance().connectedXMPP as! [xmpp]).first { $0.accountID.intValue == accountID.intValue }
    }

    private func accept() {
        guard let account = account else {
            shouldShowNotConnectedAlert = true
            return
        }
        let room = self.room
        let onJoined = self.onJoined
        let onJoinFailed = self.onJoinFailed
        //isaCloud: the result of the join comes back here (MLMucProcessor calls this handler once, on success or on error), so an error is
        //not a red banner, and a refused room does not open its old chat (its buddylist entry stays after the refusal)
        account.mucProcessor.addUIHandler({ _data in
            let data = _data as! NSDictionary
            let success: Bool = (data["success"] as? Bool) ?? false
            DispatchQueue.main.async {
                if success {
                    //the chat opens only once the room is in the buddylist as a muc: before that the contact would be taken for a 1:1 chat
                    isaCloudWaitForMucJoin(room: room, account: account, attempt: 0, onJoined: onJoined)
                } else {
                    onJoinFailed(data["errorMessage"] as? String ?? NSLocalizedString("Unknown error!", comment: ""))
                }
            }
        }, forMuc: room)
        account.mucProcessor.isaCloudAcceptInvite(toRoom: room)
    }

    //isaCloud circles: who invited, as a name (the contact's display name), or the nick when the room hid who it was
    private var circleInviterText: String {
        if inviterIsOccupant {
            return inviterText
        }
        let bareInviter = HelperTools.splitJid(invitedBy)["user"] ?? invitedBy
        return MLContact.createContact(fromJid: bareInviter, andAccountID: accountID).contactDisplayName as String
    }

    private func decline() {
        guard let account = account else {
            shouldShowNotConnectedAlert = true
            return
        }
        account.mucProcessor.isaCloudDeclineInvite(toRoom: room)
    }

    private func declineAndBlock() {
        guard let account = account else {
            shouldShowNotConnectedAlert = true
            return
        }
        //the person who invited is blocked: only possible when the room told us who it was (see inviterIsOccupant)
        let inviter = HelperTools.splitJid(invitedBy)["user"] ?? invitedBy
        MLXMPPManager.sharedInstance().block(true, contact: MLContact.createContact(fromJid: inviter, andAccountID: accountID))
        account.mucProcessor.isaCloudDeclineInvite(toRoom: room)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                //isaCloud circles: a circle invite stands out from a plain group invite: its symbol in white on a filled pink disc
                if isCircle {
                    Image(systemName: IsaCloudCircles.symbol(circleIcon))
                        .font(.title2)
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .background(Circle().fill(Color("isaCloudPink")))
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: isChannel ? "number" : "person.3.fill")
                        .font(.title2)
                        .foregroundStyle(Color("isaCloudPink"))
                        .frame(width: 36)
                }
                VStack(alignment: .leading, spacing: 2) {
                    //isaCloud: text sizes people read without effort (headline and subheadline, not caption), and no address of the room:
                    //a group's address is a random string that means nothing to people
                    if isCircle {
                        //the name of the circle and a "Circle" badge in the style of the circle tags of the contacts list
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(circleName)
                                .font(.headline)
                            Text("Circle")
                                .circleTagStyle()
                        }
                        Text("\(circleInviterText) invited you to the circle \(circleName)")
                            .font(.subheadline)
                        //our own text, not the reason of the server: what the person gets when accepting
                        Text("When you accept, you will show up in each other's contacts and see when each one is online.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(roomName ?? (isChannel ? localPart : NSLocalizedString("Group", comment: "")))
                            .font(.headline)
                        //a channel's address can mean something (people share it); a group's cannot
                        if isChannel {
                            Text(room)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Text("Invited by \(inviterText)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    if DataLayer.sharedInstance().enabledAccountCnts().intValue > 1, let jid = account?.connectionProperties.identity.jid {
                        Text("Account: \(jid)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            HStack(spacing: 8) {
                Button {
                    accept()
                } label: {
                    Text("Join").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color("isaCloudPink"))

                Button {
                    decline()
                } label: {
                    Text("Decline").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(Color("isaCloudPink"))

                Menu {
                    //an invite from an occupant jid cannot be blocked: we do not know the person behind it
                    if !inviterIsOccupant {
                        Button(role: .destructive) {
                            declineAndBlock()
                        } label: {
                            Label("Decline and Block", systemImage: "person.crop.circle.badge.xmark")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title2)
                        .frame(width: 36, height: 32)
                }
                .tint(Color("isaCloudPink"))
                .accessibilityLabel("More options")
            }
        }
        .padding(.vertical, 4)
        .onAppear {
            //the name and the kind of the room come from its disco#info, asked once while they are unknown: is_channel is set by every answer,
            //even one without a name, so a room without a name is not asked again and again (each answer reloads the list)
            if invite["is_channel"] as? NSNumber == nil && !askedRoomInfo, let account = account {
                askedRoomInfo = true
                account.mucProcessor.isaCloudQueryInfo(ofPendingRoom: room)
            }
        }
        .alert("Account is not connected", isPresented: $shouldShowNotConnectedAlert) {
            Button("OK") {}
        }
    }
}

//isaCloud: filter of the segmented control under the search bar
enum ContactsFilter: Int, CaseIterable, Identifiable {
    case all, contacts, groups, channels
    var id: Int { rawValue }
    var title: LocalizedStringKey {
        switch self {
        case .all: return "Filter: all"
        case .contacts: return "Filter: contacts"
        case .groups: return "Filter: groups"
        case .channels: return "Filter: channels"
        }
    }
}

struct ContactsView: View {
    @Environment(\.colorScheme) var colorScheme
    @ObservedObject private var contacts: Contacts
    @State private var searchText: String = ""
    @State private var filter: ContactsFilter = .all
    @State private var showingAddContact = false
    @State private var showingCreateGroup = false
    @State private var showingPublicChannels = false
    @State private var showingCircles = false          //isaCloud circles: the list of our circles (CirclesView), opened by the Circles button, left of the fediverse button
    @State private var showingFediverse = false        //isaCloud fediverse: the friends found on the fediverse (FediverseView), opened by the button between the circles button and the "+" button
    @State private var isaCloudFediverseAvailable = false  //isaCloud fediverse: an account can find friends (kept here, the check of the supervision reads the database)
    @State private var showingAddMenu = false          //isaCloud (TEST): the popover of the "+" button
    @State private var isaCloudSupervisedAll = false   //isaCloud supervision: every enabled account is supervised, so the "+" button is not shown (see IsaCloudSupervision.swift)
    @State private var showingInvitation = false       //isaCloud: invite someone (moved here from the add contact screen)
    @State private var showingQRCodeScanner = false    //isaCloud: add via QR code (moved here from the add contact screen)
    @State private var selectedContactForContactDetails: MLContact? = nil
    @State private var inviteJoinError: String? = nil     //isaCloud: why accepting a pending invite failed (shown in an alert)
    @State private var circleFilter: IsaCloudCircleTag? = nil     //isaCloud circles: only the contacts and rooms of this circle (by its id), on top of the other filters
    private let delegate: SheetDismisserProtocol
    private let dismissWithContact: (MLContact) -> ()

    init(contacts: Contacts, delegate: SheetDismisserProtocol, dismissWithContact: @escaping (MLContact) -> ()) {
        self.contacts = contacts
        self.delegate = delegate
        self.dismissWithContact = dismissWithContact
    }

    private static func isNotSelfChatContact(contact: MLContact) -> Bool {
        return !contact.isSelf && ContactsView.shouldDisplayContact(contact)
    }
    
    private static func shouldDisplayContact(_ contact: MLContact) -> Bool {
        //isaCloud: a group or channel left with "keep in list" is no longer "subscribed" (not in muc_favorites), but stays in the list
        return contact.isMuc || contact.isSubscribedTo || contact.hasOutgoingContactRequest || contact.isSubscribedFrom
    }

    private var contactList: [MLContact] {
        // we want to display an empty contact list if we only have a self-chat
        // that way the image and text explaining how to add contacts will be visible
        let withoutSelfChats = contacts.contacts.filter(ContactsView.isNotSelfChatContact)
        if withoutSelfChats.count == 0 {
            return []
        }
        return contacts.contacts
            .filter(ContactsView.shouldDisplayContact)
            .sorted { ContactsView.sortingCriteria($0) < ContactsView.sortingCriteria($1) }
    }

    private func matchesFilter(_ contact: MLContact) -> Bool {
        switch filter {
        case .all: return true
        case .contacts: return !contact.isMuc
        case .groups: return contact.isMuc && contact.mucType == kMucTypeGroup
        case .channels: return contact.isMuc && contact.mucType == kMucTypeChannel
        }
    }

    //isaCloud: requests are shown for "all" and "contacts", and not while searching or filtering by a circle
    private var showRequests: Bool {
        return !contacts.requests.isEmpty && searchText.isEmpty && circleFilter == nil && (filter == .all || filter == .contacts)
    }

    //isaCloud: pending group and channel invites are shown for "all", "groups" and "channels", and not while searching or filtering by a circle
    private var showInvites: Bool {
        return !contacts.invites.isEmpty && searchText.isEmpty && circleFilter == nil && (filter == .all || filter == .groups || filter == .channels)
    }

    //isaCloud circles: a pending invite is a circle invite when it has the id and the name of its circle (see PendingInviteRow.isCircle)
    private static func isCircleInvite(_ invite: NSDictionary) -> Bool {
        let circleId = invite["circle_id"] as? String ?? ""
        let circleName = invite["circle_name"] as? String ?? ""
        return !circleId.isEmpty && !circleName.isEmpty
    }
    private var circleInvites: [NSDictionary] { contacts.invites.filter { ContactsView.isCircleInvite($0) } }
    private var roomInvites: [NSDictionary] { contacts.invites.filter { !ContactsView.isCircleInvite($0) } }

    //isaCloud circles: the contact or room has a tag of the circle of the filter (same account and same circle id)
    private func matchesCircle(_ contact: MLContact) -> Bool {
        guard let circle = circleFilter else {
            return true
        }
        return contacts.tags(for: contact).contains { $0.id == circle.id }
    }

    private var searchResults: [MLContact] {
        return contactList.filter { matchesFilter($0) && matchesCircle($0) && (searchText.isEmpty || searchMatchesContact(contact: $0, search: searchText)) }
    }

    //isaCloud: the account breaks the tie of the same contact or room in several accounts (the contacts come from a Set, without order)
    private static func sortingCriteria(_ contact: MLContact) -> (String, String, Int) {
        return (contact.contactDisplayName.lowercased(), contact.contactJid.lowercased(), contact.accountID.intValue)
    }

    private func searchMatchesContact(contact: MLContact, search: String) -> Bool {
        let jid = contact.contactJid.lowercased()
        let name = contact.contactDisplayName.lowercased()
        let search = search.lowercased()

        return jid.contains(search) || name.contains(search)
    }

    private func addMenuRow(_ title: LocalizedStringKey, icon: String, action: @escaping () -> Void) -> some View {
        Button {
            showingAddMenu = false
            //let the popover go away before opening the next screen
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: action)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .foregroundStyle(Color("isaCloudPink"))
                    .frame(width: 30)
                Text(title)
                    .foregroundStyle(.primary)
                Spacer()
            }
            .font(.callout)     //one point under the body text (16 pt instead of 17 pt), still following the text size of the system
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    var body: some View {
        List {
            //isaCloud: the contact requests are at the top of the list, where they cannot be missed
            if showRequests {
                Section {
                    ForEach(contacts.requests, id: \.self) { request in
                        ContactRequestRow(contact: request)
                    }
                } header: {
                    Text("Contact requests (\(contacts.requests.count))")
                } footer: {
                    Text("Allowing someone to add you as a contact lets them see your profile picture and when you are online.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            //isaCloud: the pending invites come right after the contact requests
            //isaCloud circles: the circle invites have a section of their own, before the group and channel invites, with a tinted background
            if showInvites && !circleInvites.isEmpty {
                Section {
                    ForEach(circleInvites, id: \.self) { invite in
                        PendingInviteRow(invite: invite, onJoined: dismissWithContact, onJoinFailed: { message in inviteJoinError = message })
                            .listRowBackground(Color("isaCloudPink").opacity(0.08))
                    }
                } header: {
                    Text("Circle invites (\(circleInvites.count))")
                }
            }
            if showInvites && !roomInvites.isEmpty {
                Section {
                    ForEach(roomInvites, id: \.self) { invite in
                        PendingInviteRow(invite: invite, onJoined: dismissWithContact, onJoinFailed: { message in inviteJoinError = message })
                    }
                } header: {
                    Text("Group and channel invites (\(roomInvites.count))")
                }
            }
            ForEach(searchResults, id: \.self) { contact in
                //isaCloud circles: tapping a tag of the row filters by that circle; tapping the same tag again clears the filter
                ContactViewEntry(contact: contact, selectedContactForContactDetails: $selectedContactForContactDetails, dismissWithContact: dismissWithContact, circleTags: contacts.tags(for: contact), onCircleTap: { tag in
                    circleFilter = (circleFilter?.id == tag.id) ? nil : tag
                })
            }
        }
        .animation(.default, value: contactList)
        //isaCloud circles: the filter goes away with its circle when the cache no longer has it
        .onChange(of: contacts.circleTags) { _, circleTags in
            guard let circle = circleFilter else {
                return
            }
            let stillThere = circleTags.values.contains { tags in tags.contains { $0.id == circle.id } }
            if !stillThere {
                circleFilter = nil
            }
        }
        .navigationTitle(Text("Contacts"))
        .navigationBarTitleDisplayMode(.inline) //isaCloud: inline, like the title of the home screen
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                //isaCloud: one list for contacts, groups and channels, switched by this control
                Picker("Filter", selection: $filter) {
                    ForEach(ContactsFilter.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)
                //isaCloud circles: the strip of the circle filter, under the picker; the X clears it
                if let circle = circleFilter {
                    HStack {
                        Image(systemName: IsaCloudCircles.symbol(circle.icon))
                        Text("Circle: \(circle.name)")
                        Spacer()
                        Button {
                            circleFilter = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                        }
                        .accessibilityLabel("Clear circle filter")
                    }
                    .font(.footnote)
                    .foregroundStyle(Color("isaCloudPink"))
                    .padding(.horizontal)
                    .padding(.bottom, 8)
                }
            }
            .background(.bar)
        }
        .listStyle(.plain)
        .applyClosure { view in
            if contactList.isEmpty {
                view
            } else {
                view.searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always))
            }
        }
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .keyboardType(.emailAddress)
        .overlay {
            if contactList.isEmpty && contacts.requests.isEmpty && contacts.invites.isEmpty {
                ZStack {
                    Color.contacts
                    ContentUnavailableShimView("You need friends for this ride", image: colorScheme == .dark ? .friendsDark : .friends, description: Text("Add new contacts with the + button above. Your friends will pop up here when they can talk"))
                }
            } else if searchResults.isEmpty && !showRequests && !showInvites {
                ZStack {
                    Color.contacts
                    ContentUnavailableShimView.search(text:searchText)
                }
            }
        }
        .toolbar {
            //isaCloud circles: only when a connected account's server has the feature; the first of the buttons, on the left
            if (MLXMPPManager.sharedInstance().connectedXMPP as! [xmpp]).contains(where: { $0.supportsCircles() }) {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingCircles = true
                    } label: {
                        Image(systemName: "circle.hexagongrid.fill")
                    }
                    .tint(Color("isaCloudPink"))
                    .accessibilityLabel("Circles")
                }
            }
            //isaCloud fediverse: only when an account can find friends on the fediverse; placed between the circles button and the "+" button, as in the Android app
            if isaCloudFediverseAvailable {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingFediverse = true
                    } label: {
                        Image("FediverseIcon")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 22, height: 22)
                    }
                    .tint(Color("isaCloudPink"))
                    .accessibilityLabel("Find friends on the fediverse")
                }
            }
            //isaCloud supervision: with a supervised account, the popover has no item left (add contact, invite, QR code, group, channels), so the button goes
            if !isaCloudSupervisedAll {
            ToolbarItem(placement: .topBarTrailing) {
                //isaCloud (TEST): a popover with a width of its own instead of the system Menu, whose width the system decides (labels broke in two lines)
                Button {
                    showingAddMenu = true
                } label: {
                    //isaCloud: no badge here: the pending contact requests are at the top of this list
                    Image(systemName: "plus")
                }
                .tint(Color("isaCloudPink"))
                .accessibilityLabel("Add contact, group or channel")
                .popover(isPresented: $showingAddMenu) {
                    VStack(alignment: .leading, spacing: 0) {
                        addMenuRow("Add New Contact", icon: "person.fill.badge.plus") { showingAddContact = true }
                        Divider()
                        //isaCloud: the invitation and the QR code scanner used to be icons in the toolbar of the add contact screen
                        addMenuRow("Invite to isaCloud", icon: "square.and.arrow.up") { showingInvitation = true }
                        Divider()
                        addMenuRow("Add via QR code", icon: "camera.fill") { showingQRCodeScanner = true }
                        Divider()
                        addMenuRow("Create contact group", icon: "person.3.fill") { showingCreateGroup = true }
                        Divider()
                        addMenuRow("List channels", icon: "number") { showingPublicChannels = true }
                    }
                    .frame(width: 310)
                    .padding(.vertical, 6)
                    .presentationCompactAdaptation(.popover)
                }
            }
            }
        }
        //isaCloud supervision: recalculated when the view appears and when the circles cache changes
        .onAppear {
            isaCloudSupervisedAll = IsaCloudSupervision.allEnabledSupervised()
            isaCloudFediverseAvailable = !FediverseService.availableAccounts().isEmpty
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name(kMonalIsaCloudCirclesUpdated)).receive(on: RunLoop.main)) { _ in
            isaCloudSupervisedAll = IsaCloudSupervision.allEnabledSupervised()
            isaCloudFediverseAvailable = !FediverseService.availableAccounts().isEmpty
        }
        //isaCloud fediverse: an account that connected with this screen open may have the feature
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name(kMonalFinishedCatchup)).receive(on: RunLoop.main)) { _ in
            isaCloudFediverseAvailable = !FediverseService.availableAccounts().isEmpty
        }
        .navigationDestination(isPresented: $showingAddContact) {
            AddContactMenu(delegate: SheetDismisserProtocol(), dismissWithNewContact: dismissWithContact)
        }
        .navigationDestination(isPresented: $showingInvitation) {
            InvitationMenu()
        }
        .sheet(isPresented: $showingQRCodeScanner) {
            NavigationStack {
                MLQRCodeScanner(handleClose: {
                    self.showingQRCodeScanner = false
                })
                .navigationTitle(Text("QR-Code Scanner"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(content: {
                    ToolbarItem(placement: .navigationBarLeading, content: {
                        Button(action: {
                            self.showingQRCodeScanner = false
                        }, label: {
                            Text("Close")
                        })
                    })
                })
            }
        }
        .navigationDestination(isPresented: $showingCreateGroup) {
            CreateGroupMenu(delegate: SheetDismisserProtocol())
        }
        .navigationDestination(isPresented: $showingPublicChannels) {
            PublicChannelsView(dismissWithContact: dismissWithContact)
        }
        //isaCloud circles: the list of our circles, with the creation and the details of each one (CirclesView.swift)
        .navigationDestination(isPresented: $showingCircles) {
            CirclesView(dismissWithContact: dismissWithContact)
        }
        //isaCloud fediverse: the friends found on the fediverse (FediverseView.swift), opened by the button between the circles button and the "+" button
        .navigationDestination(isPresented: $showingFediverse) {
            FediverseView()
        }
        //isaCloud: a pending invite that could not be joined (the reason comes from MLMucProcessor, see PendingInviteRow.accept)
        .alert(Text("Could not join"), isPresented: Binding(get: { inviteJoinError != nil }, set: { if !$0 { inviteJoinError = nil } })) {
            Button("OK", role: .cancel) { inviteJoinError = nil }
        } message: {
            Text(inviteJoinError ?? "")
        }
        .sheet(item: $selectedContactForContactDetails) { selectedContact in
            AnyView(AddTopLevelNavigation(withDelegate: delegate, to: ContactDetails(delegate:delegate, contact:ObservableKVOWrapper<MLContact>(selectedContact))))
        }
    }
}

//isaCloud: creates an invitation to the server of an account (XEP-0401) and shows it as a QR code and a link to share. It used to be an
//icon in the toolbar of the add contact screen; now it is an item of the "+" menu of the contacts.
struct InvitationMenu: View {
    @State private var accounts: [xmpp]
    @State private var selectedAccount: Int = 0
    @State private var result: [String:AnyObject]? = nil
    @State private var errorMessage: String? = nil
    @State private var isCreating = false

    init() {
        //only the accounts whose server can create invitations
        self._accounts = State(wrappedValue: (MLXMPPManager.sharedInstance().connectedXMPP as! [xmpp]).filter {
            $0.connectionProperties.discoveredAdhocCommands["urn:xmpp:invite#invite"] != nil
        })
    }

    private func createInvitation() {
        guard accounts.indices.contains(selectedAccount) else {
            return
        }
        let account = accounts[selectedAccount]
        let host = HelperTools.splitJid(account.connectionProperties.identity.jid)["host"] ?? ""
        DDLogVerbose("Trying to create invitation for: \(host)")
        result = nil
        errorMessage = nil
        isCreating = true
        account.createInvitation(completion: {
            let creationResult = $0 as! [String:AnyObject]
            DispatchQueue.main.async {
                isCreating = false
                DDLogVerbose("Got invitation result: \(String(describing:creationResult))")
                if creationResult["success"] as? Bool == true {
                    result = creationResult
                } else {
                    errorMessage = creationResult["error"] as? String ?? ""
                }
            }
        })
    }

    var body: some View {
        Form {
            if accounts.isEmpty {
                Text("None of your connected accounts can create invitations.")
                    .foregroundColor(.secondary)
            } else {
                if accounts.count > 1 {
                    Section {
                        Picker("Use account", selection: $selectedAccount) {
                            ForEach(Array(accounts.enumerated()), id: \.element) { idx, account in
                                Text(account.connectionProperties.identity.jid).tag(idx)
                            }
                        }
                        .onChange(of: selectedAccount) {
                            createInvitation()
                        }
                    }
                }
                Section {
                    if isCreating {
                        HStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
                    } else if let result = result, let landing = result["landing"] as? String {
                        VStack {
                            Image(uiImage: createQrCode(value: landing))
                                .interpolation(.none)
                                .resizable()
                                .scaledToFit()
                                .aspectRatio(1, contentMode: .fit)
                            if let expires = result["expires"] as? Date {
                                Text("This invitation will expire on \(expires.formatted(date:.numeric, time:.shortened))")
                                    .font(.footnote)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        if let url = URL(string: landing) {
                            ShareLink("Share invitation link", item: url)
                        }
                    } else if let errorMessage = errorMessage {
                        Text("Failed to create invitation")
                            .foregroundColor(.red)
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .navigationTitle(Text("Invite to isaCloud"))
        .navigationBarTitleDisplayMode(.inline)
        //isaCloud: on iOS 27 the title above disappeared when the screen was opened a second time, so it is also placed in the bar by hand
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("Invite to isaCloud").font(.headline)
            }
        }
        .onAppear {
            if result == nil && !isCreating {
                createInvitation()
            }
        }
    }
}

class Contacts: ObservableObject {
    @Published var contacts: Set<MLContact>
    @Published var requestCount: Int
    @Published var requests: [MLContact]       //isaCloud: the pending contact requests, shown at the top of the list
    @Published var invites: [NSDictionary]     //isaCloud: the pending group and channel invites (DataLayer, table isacloud_pending_invites), shown after the requests
    //isaCloud circles: the tags of each contact or room that shares a circle with us, key "accountID|jid in lowercase" (never the roster groups)
    @Published var circleTags: [String: [IsaCloudCircleTag]] = [:]
    private var subscriptions: Set<AnyCancellable> = Set()

    init() {
        self.contacts = Set(DataLayer.sharedInstance().contactList())
        let requests = DataLayer.sharedInstance().allContactRequests() as! [MLContact]
        self.requests = requests
        self.requestCount = requests.count
        self.invites = DataLayer.sharedInstance().isaCloudPendingInvites() as [NSDictionary]
        subscriptions = [
            NotificationCenter.default.publisher(for: NSNotification.Name(kMonalContactRefresh))
                .receive(on: DispatchQueue.main)
                .sink() { _ in self.refreshContacts() },
            NotificationCenter.default.publisher(for: NSNotification.Name(kMonalContactRemoved))
                .receive(on: DispatchQueue.main)
                .sink() { _ in self.refreshContacts() },
            NotificationCenter.default.publisher(for: NSNotification.Name(kMonalIsaCloudPendingInvitesUpdated))
                .receive(on: DispatchQueue.main)
                .sink() { _ in self.refreshInvites() },
            //isaCloud circles: the cache of the circles changed (see xmpp.m)
            NotificationCenter.default.publisher(for: NSNotification.Name(kMonalIsaCloudCirclesUpdated))
                .receive(on: DispatchQueue.main)
                .sink() { _ in self.refreshCircles() },
        ]
        refreshCircles()
    }
    
    private func refreshContacts() {
        self.contacts = Set(DataLayer.sharedInstance().contactList())
        let requests = DataLayer.sharedInstance().allContactRequests() as! [MLContact]
        self.requests = requests
        self.requestCount = requests.count
        refreshInvites()
        refreshCircles()
    }
    
    private func refreshInvites() {
        self.invites = DataLayer.sharedInstance().isaCloudPendingInvites() as [NSDictionary]
    }

    //isaCloud circles: builds the tags from the cache of each account of our contacts; a circle is identified by its circle_id, never by its name
    private func refreshCircles() {
        var tagsByKey: [String: [IsaCloudCircleTag]] = [:]
        let accountIDs = Set(contacts.map { $0.accountID.intValue })
        for accountID in accountIDs {
            let circles = DataLayer.sharedInstance().isaCloudCircles(forAccount: NSNumber(value: accountID))
            for circle in circles {
                guard let circleId = circle["circle_id"] as? String, let name = circle["name"] as? String else {
                    continue
                }
                let tag = IsaCloudCircleTag(accountID: accountID, circleId: circleId, name: name, icon: circle["icon"] as? String ?? "")
                //the members and the room of the circle get the tag: the room shows up in the filter too
                var jids: [String] = []
                for member in (circle["members"] as? [NSDictionary]) ?? [] {
                    if let jid = member["jid"] as? String {
                        jids.append(jid)
                    }
                }
                if let room = circle["room"] as? String {
                    jids.append(room)
                }
                for jid in jids {
                    tagsByKey["\(accountID)|\(jid.lowercased())", default: []].append(tag)
                }
            }
        }
        //the order of the tags is the same on every refresh: by name (case-insensitive), then by circle_id
        let sortedTags = tagsByKey.mapValues { tags in
            tags.sorted { a, b in
                let nameA = a.name.lowercased()
                let nameB = b.name.lowercased()
                if nameA != nameB {
                    return nameA < nameB
                }
                return a.circleId < b.circleId
            }
        }
        //this runs on every contact refresh: publish only a real change, so the list is not drawn again for nothing
        if sortedTags != circleTags {
            circleTags = sortedTags
        }
    }

    //isaCloud circles: the circles this contact or room is in, for the account of the contact; our own chat gets the circles of our account (its JID is a member of them)
    func tags(for contact: MLContact) -> [IsaCloudCircleTag] {
        return circleTags["\(contact.accountID.intValue)|\(contact.contactJid.lowercased())"] ?? []
    }
}

//isaCloud circles: the pill of a circle tag (the same space around the content on every side)
extension View {
    func circleTagStyle() -> some View {
        self
            .font(.caption.weight(.medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color("isaCloudPink").opacity(0.15)))
            .foregroundStyle(Color("isaCloudPink"))
    }
}

//isaCloud circles: the SF Symbol of a circle's icon key (the keys of docs/contrato-circulos.md, section 3); an unknown key gets the users symbol
enum IsaCloudCircles {
    static func symbol(_ key: String?) -> String {
        switch key ?? "" {
        case "home": return "house.fill"
        case "heart": return "heart.fill"
        case "users": return "person.2.fill"
        case "star": return "star.fill"
        case "briefcase": return "briefcase.fill"
        case "school": return "graduationcap.fill"
        case "ball": return "soccerball"
        case "paw": return "pawprint.fill"
        case "plane": return "airplane"
        case "music": return "music.note"
        default: return "person.2.fill"
        }
    }
}

//isaCloud circles: one circle in the tags of a contact, and the filter of the list. The identity is the account and the circle_id (two circles named "Família" are two tags).
struct IsaCloudCircleTag: Hashable, Identifiable {
    let accountID: Int
    let circleId: String
    let name: String
    let icon: String
    var id: String { "\(accountID)|\(circleId)" }
}

//isaCloud: the wait after a join is asked for (the invites and the circles): same wait as PublicChannelsView, up to 20 s.
//When the room does not show up in time, onGaveUp is called (if any); without it the wait just ends (the room still joins and shows up in the lists).
func isaCloudWaitForMucJoin(room: String, account: xmpp, attempt: Int, onJoined: @escaping (MLContact) -> (), onGaveUp: (() -> ())? = nil) {
    if DataLayer.sharedInstance().isBuddyMuc(room, forAccount: account.accountID) {
        DataLayer.sharedInstance().addActiveBuddies(room, forAccount: account.accountID)
        onJoined(MLContact.createContact(fromJid: room, andAccountID: account.accountID))
        return
    }
    guard attempt < 80 else {
        onGaveUp?()
        return
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
        isaCloudWaitForMucJoin(room: room, account: account, attempt: attempt + 1, onJoined: onJoined, onGaveUp: onGaveUp)
    }
}
