//
//  CirclesView.swift
//  isaCloud
//
//  isaCloud circles: the screens of the circles of contacts (docs/contrato-circulos.md, docs/implementacao-circulos-ios.md, step 7).
//

import SwiftUI

//isaCloud circles: one member of a circle, as the cache has it (jid in lowercase)
struct IsaCloudCircleMember: Hashable {
    let jid: String
    let role: String
    let supervised: Bool      //isaCloud supervision: a supervised account (under 16), seen by everyone of the circle
    let guardian: String?     //isaCloud supervision: only on our own member, the jid of the guardian (lowercase)
}

//isaCloud circles: a pending invite of a circle (only the ones that have not expired are read)
struct IsaCloudCirclePending: Hashable {
    let id: String
    let kind: String          //"new" (an invite link) or "existing" (an account that already exists)
    let invitedBy: String     //jid in lowercase
    let expires: Date
    let jid: String?          //only for "existing": the account invited, in lowercase
    let created: Date?        //isaCloud invite label: when the invite was made, nil when the server does not say it
    let supervised: Bool      //isaCloud invite label: an invite of a supervised account (only link invites)
    let label: String?        //isaCloud invite label: the description of the invite, nil when there is none
}

//isaCloud circles: one circle of ours, read from the cache (the commands read the cache again after each success)
struct IsaCloudCircle: Identifiable, Hashable {
    let accountID: Int
    let circleId: String
    let name: String
    let icon: String
    let myRole: String
    let room: String
    let members: [IsaCloudCircleMember]
    let pending: [IsaCloudCirclePending]
    var id: String { "\(accountID)|\(circleId)" }

    //the circles of the account: by name (case-insensitive), then by circle_id, so the order is the same on every read
    static func load(for account: xmpp) -> [IsaCloudCircle] {
        let now = Date()
        var circles: [IsaCloudCircle] = []
        for item in DataLayer.sharedInstance().isaCloudCircles(forAccount: account.accountID) {
            guard let circleId = item["circle_id"] as? String, !circleId.isEmpty else {
                continue
            }
            var members: [IsaCloudCircleMember] = []
            for member in (item["members"] as? [NSDictionary]) ?? [] {
                guard let jid = member["jid"] as? String, !jid.isEmpty else {
                    continue
                }
                members.append(IsaCloudCircleMember(
                    jid: jid.lowercased(),
                    role: member["role"] as? String ?? "member",
                    supervised: (member["supervised"] as? NSNumber)?.boolValue ?? false,
                    guardian: (member["guardian"] as? String)?.lowercased()))
            }
            var pending: [IsaCloudCirclePending] = []
            for invite in (item["pending"] as? [NSDictionary]) ?? [] {
                guard let inviteId = invite["id"] as? String, let expires = invite["expires"] as? NSNumber else {
                    continue
                }
                let expiresDate = Date(timeIntervalSince1970: expires.doubleValue)
                //an invite that already expired is not shown
                if expiresDate < now {
                    continue
                }
                pending.append(IsaCloudCirclePending(
                    id: inviteId,
                    kind: invite["kind"] as? String ?? "new",
                    invitedBy: (invite["invited_by"] as? String ?? "").lowercased(),
                    expires: expiresDate,
                    jid: (invite["jid"] as? String)?.lowercased(),
                    created: (invite["created"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) },
                    supervised: (invite["supervised"] as? NSNumber)?.boolValue ?? false,
                    label: (invite["label"] as? String).flatMap { $0.isEmpty ? nil : $0 }))
            }
            circles.append(IsaCloudCircle(
                accountID: account.accountID.intValue,
                circleId: circleId,
                name: item["name"] as? String ?? "",
                icon: item["icon"] as? String ?? "",
                myRole: item["role"] as? String ?? "member",
                room: item["room"] as? String ?? "",
                members: members,
                pending: pending))
        }
        circles.sort { a, b in
            let nameA = a.name.lowercased()
            let nameB = b.name.lowercased()
            if nameA != nameB {
                return nameA < nameB
            }
            return a.circleId < b.circleId
        }
        return circles
    }

    //isaCloud circles: the circle whose group is this room (nil when the room is not the group of a circle of the account)
    static func circle(forRoom room: String, account: xmpp) -> IsaCloudCircle? {
        let lowerRoom = room.lowercased()
        return load(for: account).first { $0.room.lowercased() == lowerRoom }
    }

    //isaCloud supervision: the guardian of our own account when it is supervised ("" when the cache has none), nil when it is not
    static func selfGuardian(for account: xmpp) -> String? {
        let myJid = account.connectionProperties.identity.jid.lowercased()
        for circle in load(for: account) {
            if let me = circle.members.first(where: { $0.jid == myJid && $0.supervised }) {
                return me.guardian ?? ""
            }
        }
        return nil
    }

    //isaCloud supervision: our own account is supervised (no circle to create, no invites to make)
    static func isSelfSupervised(for account: xmpp) -> Bool {
        return selfGuardian(for: account) != nil
    }

    //the role of a person in the circle, as the person reads it
    static func roleName(_ role: String) -> String {
        switch role {
        case "owner": return NSLocalizedString("Owner", comment: "isaCloud circles: role of the owner")
        case "admin": return NSLocalizedString("Admin", comment: "isaCloud circles: role of an admin")
        default: return NSLocalizedString("Member", comment: "isaCloud circles: role of a member")
        }
    }

    //owner first, then admins, then members
    static func roleRank(_ role: String) -> Int {
        switch role {
        case "owner": return 0
        case "admin": return 1
        default: return 2
        }
    }
}

//isaCloud circles: the name of a contact as people read it; the jid only when there is no name
func isaCloudCircleContactName(_ contact: MLContact) -> String {
    let name: String? = contact.contactDisplayName
    if let name = name, !name.isEmpty {
        return name
    }
    return contact.contactJid
}

//isaCloud circles: how a person is shown in the circle: "You" for us, otherwise the name of the contact
func isaCloudCirclePersonName(_ jid: String, account: xmpp) -> String {
    let lowerJid = jid.lowercased()
    if lowerJid == account.connectionProperties.identity.jid.lowercased() {
        return NSLocalizedString("You", comment: "isaCloud circles: us, in the list of people of a circle")
    }
    let contact = MLContact.createContact(fromJid: lowerJid, andAccountID: account.accountID)
    return isaCloudCircleContactName(contact)
}

//isaCloud supervision: bridge for Objective-C screens (account details banner)
@objc class IsaCloudSupervisionInfo: NSObject {
    //nil when the account is not supervised; otherwise the guardian's display name ("" when the guardian is unknown)
    @objc static func guardianName(for account: xmpp) -> String? {
        guard let guardian = IsaCloudCircle.selfGuardian(for: account) else {
            //isaCloud supervision: the local marker without the circles cache yet: the card shows the title only (and "Safety tips")
            return IsaCloudSupervision.isSupervised(accountID: account.accountID) ? "" : nil
        }
        if guardian.isEmpty { return "" }
        return isaCloudCirclePersonName(guardian, account: account)
    }
}

//isaCloud circles: the icon of a circle, a symbol in white on a filled pink disc (the same look as the circle invite card of the contacts)
struct IsaCloudCircleIcon: View {
    let icon: String
    let size: CGFloat

    var body: some View {
        Image(systemName: IsaCloudCircles.symbol(icon))
            .font(size >= 64 ? Font.largeTitle : Font.title2)
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(Color("isaCloudPink")))
            .accessibilityHidden(true)
    }
}

//isaCloud circles: the list of our circles, opened from the "+" menu of the contacts. Each circle opens its details.
struct CirclesView: View {
    let dismissWithContact: (MLContact) -> ()
    @State private var accounts: [xmpp]
    @State private var selectedAccount: Int = 0
    @State private var circles: [IsaCloudCircle] = []
    @State private var selfGuardian: String? = nil     //isaCloud supervision: nil when our account is not supervised, "" or the guardian's jid when it is
    @State private var showingNewCircle = false

    init(dismissWithContact: @escaping (MLContact) -> ()) {
        self.dismissWithContact = dismissWithContact
        //only the accounts whose server has the feature
        self._accounts = State(wrappedValue: (MLXMPPManager.sharedInstance().connectedXMPP as! [xmpp]).filter {
            $0.supportsCircles()
        })
    }

    private var currentAccount: xmpp? {
        accounts.indices.contains(selectedAccount) ? accounts[selectedAccount] : nil
    }

    private func reload() {
        if let account = currentAccount {
            circles = IsaCloudCircle.load(for: account)
            selfGuardian = IsaCloudCircle.selfGuardian(for: account)
        } else {
            circles = []
            selfGuardian = nil
        }
    }

    var body: some View {
        List {
            if accounts.count > 1 {
                Section {
                    Picker("Use account", selection: $selectedAccount) {
                        ForEach(accounts.indices, id: \.self) { idx in
                            Text(accounts[idx].connectionProperties.identity.jid).tag(idx)
                        }
                    }
                }
            }
            if let account = currentAccount {
                //isaCloud supervision: a supervised account has no circle of its own to create
                if let guardian = selfGuardian {
                    supervisedSection(account, guardian: guardian)
                }
                if circles.isEmpty {
                    if selfGuardian == nil {
                        emptySection
                    }
                } else {
                    circlesSection(account)
                }
            } else {
                Section {
                    Text("Circles are not available for this account.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(Text("Circles"))
        .navigationBarTitleDisplayMode(.inline)
        //isaCloud: on iOS 27 the title above disappeared when the screen was opened a second time, so it is also placed in the bar by hand
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("Circles").font(.headline)
            }
            if currentAccount != nil && selfGuardian == nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingNewCircle = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .tint(Color("isaCloudPink"))
                    .accessibilityLabel("Create circle")
                }
            }
        }
        .sheet(isPresented: $showingNewCircle) {
            if let account = currentAccount {
                NavigationStack {
                    NewCircleView(account: account, editing: nil)
                }
            }
        }
        .onAppear {
            reload()
        }
        .onChange(of: selectedAccount) {
            reload()
        }
        //isaCloud circles: the cache of the circles changed (see xmpp.m)
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name(kMonalIsaCloudCirclesUpdated)).receive(on: DispatchQueue.main)) { _ in
            reload()
        }
    }

    //the state without circles: what a circle is for, and the button to create the first one
    private var emptySection: some View {
        Section {
            VStack(spacing: 16) {
                Image(systemName: "person.3.fill")
                    .font(.largeTitle)
                    .foregroundStyle(Color("isaCloudPink"))
                    .accessibilityHidden(true)
                Text("Bring your family or your group together in a circle: everyone is in everyone's contacts right away.")
                    .font(.body)
                    .multilineTextAlignment(.center)
                Button {
                    showingNewCircle = true
                } label: {
                    Text("Create circle")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color("isaCloudPink"))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
        }
    }

    //isaCloud supervision: the line on top of the list of a supervised account, with its guardian
    private func supervisedSection(_ account: xmpp, guardian: String) -> some View {
        Section {
            Label {
                if guardian.isEmpty {
                    Text("Supervised account")
                } else {
                    Text("Supervised account, responsible: \(isaCloudCirclePersonName(guardian, account: account))")
                }
            } icon: {
                Image(systemName: "lock.shield")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
    }

    private func circlesSection(_ account: xmpp) -> some View {
        Section {
            ForEach(circles) { circle in
                NavigationLink {
                    CircleDetailView(account: account, circleId: circle.circleId, dismissWithContact: dismissWithContact)
                } label: {
                    HStack(spacing: 12) {
                        IsaCloudCircleIcon(icon: circle.icon, size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(circle.name)
                                .font(.headline)
                            //one person is "1 person", not "1 people" (two literals, so both stay localized keys)
                            Group {
                                if circle.members.count == 1 {
                                    Text("\(IsaCloudCircle.roleName(circle.myRole)) · 1 person")
                                } else {
                                    Text("\(IsaCloudCircle.roleName(circle.myRole)) · \(circle.members.count) people")
                                }
                            }
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }
}

//isaCloud circles: the ten icons of a circle, in the order of the grid. The label is what VoiceOver reads.
private struct IsaCloudIconChoice: Identifiable {
    let key: String
    let label: LocalizedStringKey
    var id: String { key }
}

private let isaCloudIconChoices: [IsaCloudIconChoice] = [
    IsaCloudIconChoice(key: "home", label: "House"),
    IsaCloudIconChoice(key: "heart", label: "Heart"),
    IsaCloudIconChoice(key: "users", label: "People"),
    IsaCloudIconChoice(key: "star", label: "Star"),
    IsaCloudIconChoice(key: "briefcase", label: "Briefcase"),
    IsaCloudIconChoice(key: "school", label: "School"),
    IsaCloudIconChoice(key: "ball", label: "Ball"),
    IsaCloudIconChoice(key: "paw", label: "Paw"),
    IsaCloudIconChoice(key: "plane", label: "Plane"),
    IsaCloudIconChoice(key: "music", label: "Music"),
]

//isaCloud circles: creates a circle (editing nil) or renames one (editing is the circle). The same form for both.
struct NewCircleView: View {
    let account: xmpp
    let editing: IsaCloudCircle?
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var icon: String
    @State private var isSaving = false
    @State private var errorText: String? = nil

    init(account: xmpp, editing: IsaCloudCircle?) {
        self.account = account
        self.editing = editing
        self._name = State(initialValue: editing?.name ?? "")
        self._icon = State(initialValue: editing?.icon ?? "users")
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool {
        !trimmedName.isEmpty && !isSaving
    }

    private var titleKey: LocalizedStringKey {
        editing == nil ? "Create circle" : "Rename circle"
    }

    private var saveKey: LocalizedStringKey {
        editing == nil ? "Create" : "Save"
    }

    private var failureTitleKey: LocalizedStringKey {
        editing == nil ? "Could not create the circle" : "Could not save"
    }

    //the limits come from the server (discovery of the account); they are not written in the code
    private var maxMembers: Int? {
        let info: [AnyHashable: Any]? = account.connectionProperties.isaCloudCircleInfo
        return (info?["max-members"] as? NSNumber)?.intValue
    }

    private var maxOwned: Int? {
        let info: [AnyHashable: Any]? = account.connectionProperties.isaCloudCircleInfo
        return (info?["max-owned"] as? NSNumber)?.intValue
    }

    private func save() {
        let newName = trimmedName
        if let editing = editing {
            //only what changed is sent; when nothing changed there is nothing to do
            let changedName: String? = newName != editing.name ? newName : nil
            let changedIcon: String? = icon != editing.icon ? icon : nil
            if changedName == nil && changedIcon == nil {
                dismiss()
                return
            }
            isSaving = true
            account.isaCloudRenameCircle(editing.circleId, name: changedName, icon: changedIcon) { _, failure in
                isSaving = false
                if let failure = failure {
                    errorText = failure
                } else {
                    dismiss()
                }
            }
        } else {
            isSaving = true
            account.isaCloudCreateCircleNamed(newName, icon: icon) { _, failure in
                isSaving = false
                if let failure = failure {
                    errorText = failure
                } else {
                    dismiss()
                }
            }
        }
    }

    private func iconButton(_ choice: IsaCloudIconChoice) -> some View {
        let selected = icon == choice.key
        return Button {
            icon = choice.key
        } label: {
            Image(systemName: IsaCloudCircles.symbol(choice.key))
                .font(.title2)
                .foregroundStyle(selected ? Color.white : Color("isaCloudPink"))
                .frame(width: 52, height: 52)
                .background(Circle().fill(selected ? Color("isaCloudPink") : Color("isaCloudPink").opacity(0.15)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(choice.label))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .disabled(isSaving)
    }

    var body: some View {
        Form {
            Section {
                TextField("Family, Friends, Work…", text: $name)
                    .disabled(isSaving)
                    .onChange(of: name) {
                        //40 characters at most, and no line break
                        let cleaned = String(name.filter { $0 != "\n" && $0 != "\r" }.prefix(40))
                        if cleaned != name {
                            name = cleaned
                        }
                    }
            } header: {
                Text("Name")
            }
            Section {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 12) {
                    ForEach(isaCloudIconChoices) { choice in
                        iconButton(choice)
                    }
                }
                .padding(.vertical, 4)
            } footer: {
                if editing == nil {
                    Text("People in the circle see when the others are online.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            if editing == nil && (maxMembers != nil || maxOwned != nil) {
                Section {
                    if let maxMembers = maxMembers {
                        Text("Up to \(maxMembers) people per circle, counting the invites.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if let maxOwned = maxOwned {
                        Text("You can create up to \(maxOwned) circles.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle(titleKey)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    dismiss()
                }
                .disabled(isSaving)
            }
            ToolbarItem(placement: .confirmationAction) {
                if isSaving {
                    ProgressView()
                } else {
                    Button(saveKey) {
                        save()
                    }
                    .disabled(!canSave)
                }
            }
        }
        .alert(failureTitleKey, isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })) {
            Button("OK", role: .cancel) { errorText = nil }
        } message: {
            Text(errorText ?? "")
        }
    }
}

//isaCloud circles: the actions that ask first whether it is only from the circle or also from the contacts (contract, sections 6.8 to 6.10)
enum IsaCloudScopeAction {
    case remove(IsaCloudCircleMember)
    case leave
    case delete
}

//isaCloud circles: the details of one circle: the header, the invites, the people and the invites waiting for an answer.
//It reads the cache again on every change of the circles.
struct CircleDetailView: View {
    let account: xmpp
    let circleId: String
    let dismissWithContact: (MLContact) -> ()
    @Environment(\.dismiss) private var dismiss
    @State private var circle: IsaCloudCircle? = nil
    @State private var loaded = false
    @State private var invitesLeft: Int? = nil
    @State private var showingRename = false
    @State private var inviteToCancel: IsaCloudCirclePending? = nil
    @State private var cancelError: String? = nil
    @State private var busy = false                                     //a command is on its way: the screen is disabled
    @State private var memberToTransfer: IsaCloudCircleMember? = nil   //the owner is asked before handing the circle over
    @State private var scopeAction: IsaCloudScopeAction? = nil         //remove, leave or delete: asks the scope first
    @State private var commandError: String? = nil
    @State private var joiningGroup = false                            //the group is being joined again: the button waits
    @State private var selfSupervised = false                          //isaCloud supervision: our account is supervised, so no invites here
    @State private var supervisionToRemove: IsaCloudCircleMember? = nil   //the owner is asked before the supervision is removed
    @State private var supervisionToPass: IsaCloudCircleMember? = nil     //the owner picks the new guardian of a supervised member
    @State private var passwordResetJid: String? = nil                     //isaCloud supervision: the reset link of a supervised member is shown on a sheet
    @State private var accountToDelete: IsaCloudCircleMember? = nil       //isaCloud supervision: the guardian types the username before the account is deleted
    @State private var deleteTyped = ""                                    //isaCloud supervision: the text typed in the delete alert, cleared on open and close
    @State private var accountDeleted = false                              //isaCloud supervision: the notice after the account was deleted
    @State private var copyingInviteId: String? = nil                      //isaCloud circles: the link of this pending invite is being read again
    @State private var copiedInviteId: String? = nil                       //isaCloud circles: the link of this pending invite was copied (the mark goes away after 2 s)
    @State private var copyLinkError: String? = nil                        //isaCloud circles: the link could not be copied

    //isaCloud circles: the group left the list. It is joined like a pending invite (no roster request for the room), then opened.
    private func joinGroup(room: String) {
        joiningGroup = true
        account.mucProcessor.addUIHandler({ _data in
            let data = _data as! NSDictionary
            let success: Bool = (data["success"] as? Bool) ?? false
            DispatchQueue.main.async {
                if success {
                    //the chat opens only once the room is in the buddylist as a muc: before that the contact would be taken for a 1:1 chat
                    isaCloudWaitForMucJoin(room: room, account: account, attempt: 0, onJoined: { contact in
                        joiningGroup = false
                        dismissWithContact(contact)
                    }, onGaveUp: {
                        joiningGroup = false
                        commandError = NSLocalizedString("Unknown error!", comment: "")
                    })
                } else {
                    joiningGroup = false
                    commandError = data["errorMessage"] as? String ?? NSLocalizedString("Unknown error!", comment: "")
                }
            }
        }, forMuc: room)
        account.joinMuc(room)
    }

    private func reload() {
        circle = IsaCloudCircle.load(for: account).first { $0.circleId == circleId }
        selfSupervised = IsaCloudCircle.isSelfSupervised(for: account)
        if let left = DataLayer.sharedInstance().isaCloudCirclesInvitesLeft(forAccount: account.accountID) {
            invitesLeft = left.intValue
        } else {
            invitesLeft = nil
        }
        loaded = true
    }

    private var myJid: String {
        account.connectionProperties.identity.jid.lowercased()
    }

    //the owner and the admins can cancel any invite; the others only the invites they made
    private func canCancel(_ invite: IsaCloudCirclePending, in circle: IsaCloudCircle) -> Bool {
        circle.myRole == "owner" || circle.myRole == "admin" || invite.invitedBy == myJid
    }

    private func cancel(_ invite: IsaCloudCirclePending) {
        account.isaCloudCancelInvite(invite.id, ofCircle: circleId) { _, failure in
            if let failure = failure {
                cancelError = failure
            }
        }
    }

    //isaCloud circles: only the invites of a new person keep a link, and the server must have the command (same permission as cancel)
    private func canCopyLink(_ invite: IsaCloudCirclePending, in circle: IsaCloudCircle) -> Bool {
        invite.kind == "new" && canCancel(invite, in: circle) && account.supportsInviteLink()
    }

    //isaCloud circles: reads the landing link of the pending invite again and copies it (the completion comes on the main queue)
    private func copyLink(_ invite: IsaCloudCirclePending) {
        guard copyingInviteId == nil else {
            return
        }
        copyingInviteId = invite.id
        copyLinkError = nil
        account.isaCloudInviteLink(invite.id, ofCircle: circleId) { result, failure in
            copyingInviteId = nil
            if let failure = failure {
                copyLinkError = failure
                return
            }
            //the values come back as text; read them as Any so a missing field is just nil
            let landingValue: Any? = result?["landing-url"]
            let uriValue: Any? = result?["uri"]
            var link = landingValue as? String ?? ""
            if link.isEmpty {
                link = uriValue as? String ?? ""
            }
            guard !link.isEmpty else {
                copyLinkError = NSLocalizedString("Something went wrong. Try again in a moment.", comment: "isaCloud circles: generic error")
                return
            }
            UIPasteboard.general.string = link
            copiedInviteId = invite.id
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                if copiedInviteId == invite.id {
                    copiedInviteId = nil
                }
            }
        }
    }

    private var isDeleteScope: Bool {
        if case .delete = scopeAction {
            return true
        }
        return false
    }

    //the title of the scope dialog: what is removed, left or deleted, and from which circle
    private func scopeTitle(in circle: IsaCloudCircle) -> LocalizedStringKey {
        guard let action = scopeAction else {
            return ""
        }
        switch action {
        case .remove(let member):
            let name = isaCloudCirclePersonName(member.jid, account: account)
            return "Remove \(name) from \(circle.name)?"
        case .leave:
            return "Leave \(circle.name)?"
        case .delete:
            return "Delete \(circle.name)?"
        }
    }

    private func transferTitle(_ circle: IsaCloudCircle) -> LocalizedStringKey {
        guard let member = memberToTransfer else {
            return ""
        }
        let name = isaCloudCirclePersonName(member.jid, account: account)
        return "Transfer \(circle.name) to \(name)? You will become an admin."
    }

    //the title of the dialog that asks before the supervision of a member is removed
    private func supervisionRemoveTitle(_ member: IsaCloudCircleMember) -> LocalizedStringKey {
        let name = isaCloudCirclePersonName(member.jid, account: account)
        return "\(name)'s account will be able to talk to anyone. Continue?"
    }

    private func removeSupervision(_ member: IsaCloudCircleMember) {
        busy = true
        account.isaCloudUnsupervise(member.jid) { _, failure in
            commandDone(failure, dismissOnSuccess: false)
        }
    }

    private func passSupervision(_ member: IsaCloudCircleMember, to guardian: IsaCloudCircleMember) {
        busy = true
        account.isaCloudTransferSupervision(of: member.jid, to: guardian.jid) { _, failure in
            commandDone(failure, dismissOnSuccess: false)
        }
    }

    //isaCloud supervision: the Delete button of the alert works only with the username typed
    private var deleteEnabled: Bool {
        guard let member = accountToDelete else {
            return false
        }
        return IsaCloudSupervisionRules.deleteConfirmationMatches(typed: deleteTyped, username: deleteUsername(member))
    }

    //isaCloud supervision: the username is the part of the jid before the @
    private func deleteUsername(_ member: IsaCloudCircleMember) -> String {
        member.jid.components(separatedBy: "@").first ?? member.jid
    }

    private func deleteTitle(_ member: IsaCloudCircleMember?) -> LocalizedStringKey {
        guard let member = member else {
            return ""
        }
        let name = isaCloudCirclePersonName(member.jid, account: account)
        return "Delete \(name)'s account?"
    }

    private func closeDelete() {
        accountToDelete = nil
        deleteTyped = ""
    }

    //isaCloud supervision: the guardian deletes the account for good (contract section 13.9); the typed name is checked again here, not only by the disabled button
    private func deleteAccount(_ member: IsaCloudCircleMember) {
        guard IsaCloudSupervisionRules.deleteConfirmationMatches(typed: deleteTyped, username: deleteUsername(member)) else {
            return
        }
        closeDelete()
        busy = true
        account.isaCloudDeleteSupervised(member.jid) { _, failure in
            commandDone(failure, dismissOnSuccess: false)
            if failure == nil {
                accountDeleted = true
            }
        }
    }

    //the actions on a person of the circle, as the table of permissions of the contract (section 3); never on me
    @ViewBuilder
    private func memberActions(_ member: IsaCloudCircleMember, in circle: IsaCloudCircle) -> some View {
        if member.jid != myJid {
            if circle.myRole == "owner" {
                //isaCloud supervision: a supervised account is never admin nor the owner, and the owner of the circle is its guardian
                if member.supervised {
                    Button("Remove supervision") {
                        supervisionToRemove = member
                    }
                    if circle.members.contains(where: { !$0.supervised && $0.jid != myJid }) {
                        Button("Transfer supervision") {
                            supervisionToPass = member
                        }
                    }
                    if account.supportsSupervision() {
                        Button("Generate password reset link") {
                            passwordResetJid = member.jid
                        }
                        //isaCloud supervision: the guardian deletes the account, after typing its username in the alert of the people section
                        Button("Delete account", role: .destructive) {
                            deleteTyped = ""
                            accountToDelete = member
                        }
                    }
                }
                if !member.supervised && member.role == "member" {
                    Button("Make admin") {
                        setRole("admin", of: member)
                    }
                }
                if !member.supervised && member.role == "admin" {
                    Button("Remove admin") {
                        setRole("member", of: member)
                    }
                }
                if !member.supervised {
                    Button("Transfer the circle") {
                        memberToTransfer = member
                    }
                }
                Button("Remove from circle", role: .destructive) {
                    scopeAction = .remove(member)
                }
            } else if circle.myRole == "admin" && member.role == "member" {
                Button("Remove from circle", role: .destructive) {
                    scopeAction = .remove(member)
                }
            }
        }
    }

    //every command ends here: the screen is enabled again; a failure is shown, and a leave or a delete closes the screen
    private func commandDone(_ failure: String?, dismissOnSuccess: Bool) {
        busy = false
        if let failure = failure {
            commandError = failure
        } else if dismissOnSuccess {
            dismiss()
        }
    }

    private func setRole(_ role: String, of member: IsaCloudCircleMember) {
        busy = true
        account.isaCloudSetRole(role, ofMember: member.jid, inCircle: circleId) { _, failure in
            commandDone(failure, dismissOnSuccess: false)
        }
    }

    private func transfer(_ member: IsaCloudCircleMember) {
        busy = true
        account.isaCloudTransferCircle(circleId, to: member.jid) { _, failure in
            commandDone(failure, dismissOnSuccess: false)
        }
    }

    private func run(_ action: IsaCloudScopeAction, alsoContacts: Bool) {
        busy = true
        switch action {
        case .remove(let member):
            account.isaCloudRemoveMember(member.jid, fromCircle: circleId, alsoContacts: alsoContacts) { _, failure in
                commandDone(failure, dismissOnSuccess: false)
            }
        case .leave:
            account.isaCloudLeaveCircle(circleId, alsoContacts: alsoContacts) { _, failure in
                commandDone(failure, dismissOnSuccess: true)
            }
        case .delete:
            account.isaCloudDeleteCircle(circleId, alsoContacts: alsoContacts) { _, failure in
                commandDone(failure, dismissOnSuccess: true)
            }
        }
    }

    private func pendingTitle(_ invite: IsaCloudCirclePending) -> String {
        if invite.kind == "existing", let jid = invite.jid, !jid.isEmpty {
            return isaCloudCirclePersonName(jid, account: account)
        }
        return NSLocalizedString("Invite link", comment: "isaCloud circles: an invite made as a link, for a person who is not in the server yet")
    }

    //the date and the time of an invite, in the order of the phone's language and always in 24 h
    private static let pendingDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.timeZone = .current
        formatter.dateFormat = DateFormatter.dateFormat(fromTemplate: "ddMMyyyyHHmmss", options: 0, locale: .current)
        return formatter
    }()

    private func pendingDateText(_ date: Date) -> String {
        return CircleDetailView.pendingDateFormatter.string(from: date)
    }

    var body: some View {
        Group {
            if let circle = circle {
                content(circle)
            } else if loaded {
                Text("This circle does not exist anymore.")
                    .font(.body)
                    .multilineTextAlignment(.center)
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle(circle?.name ?? "")
        .onAppear {
            reload()
        }
        //isaCloud circles: the cache of the circles changed (see xmpp.m)
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name(kMonalIsaCloudCirclesUpdated)).receive(on: DispatchQueue.main)) { _ in
            reload()
        }
    }

    private func content(_ circle: IsaCloudCircle) -> some View {
        let room = circle.room
        let roomContact: MLContact? = room.isEmpty ? nil : MLContact.createContact(fromJid: room, andAccountID: account.accountID)
        let canOpenGroup = roomContact != nil && DataLayer.sharedInstance().isBuddyMuc(room, forAccount: account.accountID)
        let canManage = circle.myRole == "owner" || circle.myRole == "admin"
        let members = circle.members.sorted { a, b in
            let rankA = IsaCloudCircle.roleRank(a.role)
            let rankB = IsaCloudCircle.roleRank(b.role)
            if rankA != rankB {
                return rankA < rankB
            }
            return isaCloudNameIsBefore(isaCloudCirclePersonName(a.jid, account: account), isaCloudCirclePersonName(b.jid, account: account))
        }

        return List {
            //the header: the circle, its name, my role, and the actions on the circle itself
            Section {
                VStack(spacing: 12) {
                    IsaCloudCircleIcon(icon: circle.icon, size: 64)
                    Text(circle.name)
                        .font(.title2.bold())
                        .multilineTextAlignment(.center)
                    Text(IsaCloudCircle.roleName(circle.myRole))
                        .circleTagStyle()
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                if canManage {
                    Button {
                        showingRename = true
                    } label: {
                        Label("Rename", systemImage: "pencil")
                    }
                }
                if roomContact != nil, !canOpenGroup {
                    //isaCloud circles: the group was removed from the list, so it is joined again (as "Join Group" in the contact details) and then opened
                    Button {
                        joinGroup(room: room)
                    } label: {
                        Label {
                            Text("Join group")
                        } icon: {
                            if joiningGroup {
                                ProgressView()
                            } else {
                                Image(systemName: "person.3.fill")
                            }
                        }
                    }
                    .disabled(joiningGroup)
                } else {
                    Button {
                        if let roomContact = roomContact {
                            dismissWithContact(roomContact)
                        }
                    } label: {
                        Label("Open group", systemImage: "bubble.left.and.bubble.right")
                    }
                    .disabled(!canOpenGroup)
                }
            }
            //isaCloud supervision: the notice after a deletion (the member is gone from the list when the circles are read again)
            .alert("Account deleted.", isPresented: $accountDeleted) {
                Button("OK", role: .cancel) { accountDeleted = false }
            }
            //the invites: a new person by a link, or an account that already exists (not for a supervised account)
            if !selfSupervised {
                Section {
                    NavigationLink {
                        CircleInvitationView(account: account, circleId: circleId, circleName: circle.name, canSupervise: circle.myRole == "owner" && account.supportsSupervision())
                    } label: {
                        Label("Invite someone new", systemImage: "qrcode")
                    }
                    NavigationLink {
                        CircleAddContactView(account: account, circle: circle)
                    } label: {
                        Label("Add an existing contact", systemImage: "person.badge.plus")
                    }
                } footer: {
                    if let invitesLeft = invitesLeft {
                        Text("Invites left: \(invitesLeft)")
                    }
                }
            }
            //the people of the circle, owner first; the actions on them follow the table of permissions (contract, section 3)
            Section {
                ForEach(members, id: \.self) { member in
                    HStack {
                        Text(isaCloudCirclePersonName(member.jid, account: account))
                        if member.supervised {
                            Text("Supervised")
                                .circleTagStyle()
                        }
                        Spacer()
                        Text(IsaCloudCircle.roleName(member.role))
                            .foregroundStyle(.secondary)
                    }
                    .swipeActions(edge: .trailing) {
                        memberActions(member, in: circle)
                    }
                    .contextMenu {
                        memberActions(member, in: circle)
                    }
                }
            } header: {
                Text("People")
            }
            //isaCloud supervision: the alert of the deletion sits on this section, where the actions of the members are (one alert per view)
            .alert(deleteTitle(accountToDelete), isPresented: Binding(get: { accountToDelete != nil }, set: { if !$0 { closeDelete() } })) {
                TextField("Username", text: $deleteTyped)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Cancel", role: .cancel) {
                    closeDelete()
                }
                Button("Delete", role: .destructive) {
                    if let member = accountToDelete {
                        deleteAccount(member)
                    }
                }
                .disabled(!deleteEnabled)
            } message: {
                Text("The account, its messages and files will be deleted for good, and it leaves every circle. This cannot be undone. To confirm, type \(accountToDelete.map { deleteUsername($0) } ?? "").")
            }
            //the invites waiting for an answer, only the ones not expired
            if !circle.pending.isEmpty {
                Section {
                    ForEach(circle.pending, id: \.self) { invite in
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                //isaCloud invite label: the description of the invite, when it has one
                                Text(invite.label ?? pendingTitle(invite))
                                    .font(.body)
                                if invite.supervised {
                                    HStack(spacing: 4) {
                                        Image(systemName: "shield.lefthalf.filled")
                                        Text("Supervised account")
                                    }
                                    .font(.caption)
                                    .foregroundStyle(Color("isaCloudPink"))
                                }
                                //the inviter is only shown when it is not the own account
                                if invite.invitedBy != myJid {
                                    Text("Invited by: \(isaCloudCirclePersonName(invite.invitedBy, account: account))")
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                                if let created = invite.created {
                                    Text("Created: \(pendingDateText(created))")
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                                Text("Expires: \(pendingDateText(invite.expires))")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            //isaCloud circles: the link of a pending invite of a new person can be copied again
                            if canCopyLink(invite, in: circle) {
                                Button {
                                    copyLink(invite)
                                } label: {
                                    if copyingInviteId == invite.id {
                                        ProgressView()
                                    } else if copiedInviteId == invite.id {
                                        Image(systemName: "checkmark")
                                    } else {
                                        Image(systemName: "doc.on.doc")
                                    }
                                }
                                .buttonStyle(.borderless)
                                .tint(Color("isaCloudPink"))
                                .disabled(copyingInviteId != nil)
                                .accessibilityLabel(Text("Copy link"))
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            if canCancel(invite, in: circle) {
                                Button("Cancel invite", role: .destructive) {
                                    inviteToCancel = invite
                                }
                            }
                        }
                        .contextMenu {
                            if canCopyLink(invite, in: circle) {
                                Button {
                                    copyLink(invite)
                                } label: {
                                    Label("Copy link", systemImage: "doc.on.doc")
                                }
                            }
                            if canCancel(invite, in: circle) {
                                Button("Cancel invite", role: .destructive) {
                                    inviteToCancel = invite
                                }
                            }
                        }
                    }
                } header: {
                    Text("Waiting for an answer")
                }
                //isaCloud circles: the alert of the copy sits on this section, where the pending invites are (one alert per view)
                .alert("Could not copy the link", isPresented: Binding(get: { copyLinkError != nil }, set: { if !$0 { copyLinkError = nil } })) {
                    Button("OK", role: .cancel) { copyLinkError = nil }
                } message: {
                    Text(copyLinkError ?? "")
                }
            }
            //leaving (anyone) and deleting (the owner only) ask the scope first
            Section {
                Button("Leave circle", role: .destructive) {
                    scopeAction = .leave
                }
                if circle.myRole == "owner" {
                    Button("Delete circle", role: .destructive) {
                        scopeAction = .delete
                    }
                }
            }
        }
        .disabled(busy)
        .sheet(isPresented: $showingRename) {
            NavigationStack {
                NewCircleView(account: account, editing: circle)
            }
        }
        //isaCloud supervision: the link to choose a new password of a supervised member, a sheet so it works inside the menus of the people
        .sheet(isPresented: Binding(get: { passwordResetJid != nil }, set: { if !$0 { passwordResetJid = nil } })) {
            if let jid = passwordResetJid {
                NavigationStack {
                    CirclePasswordResetView(account: account, jid: jid)
                }
            }
        }
        .confirmationDialog("Cancel this invite?", isPresented: Binding(get: { inviteToCancel != nil }, set: { if !$0 { inviteToCancel = nil } }), titleVisibility: .visible) {
            Button("Cancel invite", role: .destructive) {
                if let invite = inviteToCancel {
                    cancel(invite)
                }
                inviteToCancel = nil
            }
            Button("Keep", role: .cancel) {
                inviteToCancel = nil
            }
        }
        .alert("Could not cancel the invite", isPresented: Binding(get: { cancelError != nil }, set: { if !$0 { cancelError = nil } })) {
            Button("OK", role: .cancel) { cancelError = nil }
        } message: {
            Text(cancelError ?? "")
        }
        .confirmationDialog(scopeTitle(in: circle), isPresented: Binding(get: { scopeAction != nil }, set: { if !$0 { scopeAction = nil } }), titleVisibility: .visible) {
            Button("Only from the circle") {
                if let action = scopeAction {
                    scopeAction = nil
                    run(action, alsoContacts: false)
                }
            }
            Button("Also from everyone's contacts", role: .destructive) {
                if let action = scopeAction {
                    scopeAction = nil
                    run(action, alsoContacts: true)
                }
            }
            Button("Cancel", role: .cancel) {
                scopeAction = nil
            }
        } message: {
            if isDeleteScope {
                Text("The group and the pending invites are deleted too.")
            }
            Text("Contacts you had before, or that another circle you share keeps, stay.")
        }
        .confirmationDialog(transferTitle(circle), isPresented: Binding(get: { memberToTransfer != nil }, set: { if !$0 { memberToTransfer = nil } }), titleVisibility: .visible) {
            Button("Transfer the circle") {
                if let member = memberToTransfer {
                    memberToTransfer = nil
                    transfer(member)
                }
            }
            Button("Cancel", role: .cancel) {
                memberToTransfer = nil
            }
        }
        .confirmationDialog(supervisionToRemove.map { supervisionRemoveTitle($0) } ?? "", isPresented: Binding(get: { supervisionToRemove != nil }, set: { if !$0 { supervisionToRemove = nil } }), titleVisibility: .visible) {
            Button("Remove supervision", role: .destructive) {
                if let member = supervisionToRemove {
                    supervisionToRemove = nil
                    removeSupervision(member)
                }
            }
            Button("Cancel", role: .cancel) {
                supervisionToRemove = nil
            }
        }
        .confirmationDialog("Transfer supervision", isPresented: Binding(get: { supervisionToPass != nil }, set: { if !$0 { supervisionToPass = nil } }), titleVisibility: .visible) {
            if let member = supervisionToPass {
                //the guardian is a member of this circle who is not supervised (the owner is the guardian now, so not offered)
                ForEach(circle.members.filter { !$0.supervised && $0.jid != myJid }, id: \.self) { guardian in
                    Button(isaCloudCirclePersonName(guardian.jid, account: account)) {
                        supervisionToPass = nil
                        passSupervision(member, to: guardian)
                    }
                }
            }
            Button("Cancel", role: .cancel) {
                supervisionToPass = nil
            }
        }
        .alert("Could not complete", isPresented: Binding(get: { commandError != nil }, set: { if !$0 { commandError = nil } })) {
            Button("OK", role: .cancel) { commandError = nil }
        } message: {
            Text(commandError ?? "")
        }
    }
}

//isaCloud circles: invites a new person with a link to the circle. The invite is made once, when the screen appears;
//coming back to the screen does not make another one.
struct CircleInvitationView: View {
    let account: xmpp
    let circleId: String
    let circleName: String
    let canSupervise: Bool              //isaCloud supervision: only the owner, and only where the server has the feature; then the invite waits for the choice
    @State private var supervised = false
    @State private var label = ""                                  //isaCloud invite label: an optional description, up to 60 characters
    @State private var shownLabel: String? = nil                   //the description of the invite made, shown above the QR code
    @State private var started = false
    @State private var loading = true
    @State private var landing: String? = nil
    @State private var expires: Date? = nil
    @State private var errorText: String? = nil
    @State private var copied = false

    private func invite() {
        loading = true
        errorText = nil
        let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        shownLabel = trimmedLabel.isEmpty ? nil : trimmedLabel
        account.isaCloudInviteNewPerson(toCircle: circleId, supervised: supervised, label: shownLabel) { result, failure in
            loading = false
            if let failure = failure {
                errorText = failure
                return
            }
            //the values come back as text; read them as Any so a missing field is just nil
            let landingValue: Any? = result?["landing-url"]
            let expireValue: Any? = result?["expire"]
            if let link = landingValue as? String, !link.isEmpty {
                landing = link
            } else {
                errorText = NSLocalizedString("Something went wrong. Try again in a moment.", comment: "isaCloud circles: generic error")
            }
            if let expire = expireValue as? String {
                expires = HelperTools.parseDateTime(expire)
            }
        }
    }

    //isaCloud invite label: the choice comes before the invite when the server takes a description or the owner can supervise; otherwise the invite is made at once
    private var askFirst: Bool {
        canSupervise || account.supportsInviteLabel()
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                if !started && askFirst {
                    //isaCloud invite label: the description comes before the invite is made (60 characters at most)
                    TextField("Description (optional)", text: $label)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: label) { _, newLabel in
                            if newLabel.count > 60 {
                                label = String(newLabel.prefix(60))
                            }
                        }
                    Text("For example, the person's name. Everyone in the circle sees it in the invite list.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if canSupervise {
                        //isaCloud supervision: the choice comes before the invite is made
                        Toggle("Supervised account (under 16)", isOn: $supervised)
                            .tint(Color("isaCloudPink"))
                        Text("This person will only talk to the people in your circles. You will be responsible for the account.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Button {
                        started = true
                        invite()
                    } label: {
                        Text("Create invite")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color("isaCloudPink"))
                } else if loading {
                    ProgressView()
                        .padding(.top, 40)
                } else if let landing = landing, let url = URL(string: landing) {
                    if let shownLabel = shownLabel {
                        Text(shownLabel)
                            .font(.headline)
                            .multilineTextAlignment(.center)
                    }
                    Image(uiImage: createQrCode(value: landing))
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 280)
                    if let expires = expires {
                        Text("Valid for one person · expires on \(expires.formatted(date: .abbreviated, time: .omitted))")
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    ShareLink("Share invitation link", item: url)
                        .buttonStyle(.borderedProminent)
                        .tint(Color("isaCloudPink"))
                    Button {
                        UIPasteboard.general.string = landing
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            copied = false
                        }
                    } label: {
                        if copied {
                            Text("Copied")
                        } else {
                            Text("Copy link")
                        }
                    }
                    .buttonStyle(.bordered)
                    .tint(Color("isaCloudPink"))
                } else if let errorText = errorText {
                    Text(errorText)
                        .font(.body)
                        .multilineTextAlignment(.center)
                    Button("Try again") {
                        invite()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color("isaCloudPink"))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(Text("Invite to \(circleName)"))
        .navigationBarTitleDisplayMode(.inline)
        //isaCloud: on iOS 27 the title above disappeared when the screen was opened a second time, so it is also placed in the bar by hand
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("Invite to \(circleName)").font(.headline)
            }
        }
        .onAppear {
            //with the choice of a supervised account or a description, the invite waits for the button (see above)
            if !started && !askFirst {
                started = true
                invite()
            }
        }
    }
}

//isaCloud supervision: the guardian gets a link to choose a new password for a supervised member (contract, section 13.4). The link is made once, when the sheet appears.
struct CirclePasswordResetView: View {
    let account: xmpp
    let jid: String
    @Environment(\.dismiss) private var dismiss
    @State private var started = false
    @State private var loading = true
    @State private var link: String? = nil
    @State private var expires: Date? = nil
    @State private var errorText: String? = nil
    @State private var copied = false

    private func reset() {
        loading = true
        errorText = nil
        account.isaCloudResetPassword(for: jid) { result, failure in
            loading = false
            if let failure = failure {
                errorText = failure
                return
            }
            //the values come back as text; read them as Any so a missing field is just nil
            let linkValue: Any? = result?["reset-url"]
            let expireValue: Any? = result?["expire"]
            if let url = linkValue as? String, !url.isEmpty {
                link = url
            } else {
                errorText = NSLocalizedString("Something went wrong. Try again in a moment.", comment: "isaCloud circles: generic error")
            }
            if let expire = expireValue as? String {
                expires = HelperTools.parseDateTime(expire)
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                if loading {
                    ProgressView()
                        .padding(.top, 40)
                } else if let link = link, let url = URL(string: link) {
                    Image(uiImage: createQrCode(value: link))
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 280)
                    if let expires = expires {
                        Text("Valid until \(expires.formatted(date: .abbreviated, time: .shortened))")      //the link lasts hours, not days: the time matters
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    ShareLink("Share link", item: url)
                        .buttonStyle(.borderedProminent)
                        .tint(Color("isaCloudPink"))
                    Button {
                        UIPasteboard.general.string = link
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            copied = false
                        }
                    } label: {
                        if copied {
                            Text("Copied")
                        } else {
                            Text("Copy link")
                        }
                    }
                    .buttonStyle(.bordered)
                    .tint(Color("isaCloudPink"))
                    Text("When the password is changed, the account is signed out of all devices.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Text("Open this link on any device to choose a new password.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                } else if let errorText = errorText {
                    Text(errorText)
                        .font(.body)
                        .multilineTextAlignment(.center)
                    Button("Try again") {
                        reset()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color("isaCloudPink"))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(Text("Password reset for \(isaCloudCirclePersonName(jid, account: account))"))
        .navigationBarTitleDisplayMode(.inline)
        //isaCloud: as in the invite, the title is also placed in the bar by hand (iOS 27)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("Password reset for \(isaCloudCirclePersonName(jid, account: account))").font(.headline)
            }
            ToolbarItem(placement: .cancellationAction) {
                Button("Close") {
                    dismiss()
                }
            }
        }
        .onAppear {
            if !started {
                started = true
                reset()
            }
        }
    }
}

//isaCloud circles: adds a contact that already has an account, as an invite to the circle. Contacts of other domains are shown but disabled.
struct CircleAddContactView: View {
    let account: xmpp
    let circle: IsaCloudCircle
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var candidate: MLContact? = nil
    @State private var inviting = false
    @State private var inviteError: String? = nil

    private var ownHost: String {
        HelperTools.splitJid(account.connectionProperties.identity.jid)["host"] ?? ""
    }

    private func isSameDomain(_ contact: MLContact) -> Bool {
        (HelperTools.splitJid(contact.contactJid)["host"] ?? "").lowercased() == ownHost.lowercased()
    }

    //the contacts that can still be invited: not members, and no invite waiting for them already
    private var candidates: [MLContact] {
        let taken = Set(circle.members.map { $0.jid } + circle.pending.compactMap { $0.jid })
        let contacts: [MLContact] = DataLayer.sharedInstance().possibleGroupMembers(forAccount: account.accountID)
        return contacts.filter { !taken.contains($0.contactJid.lowercased()) }
    }

    private var filtered: [MLContact] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if term.isEmpty {
            return candidates
        }
        return candidates.filter { contact in
            isaCloudCircleContactName(contact).lowercased().contains(term) || contact.contactJid.lowercased().contains(term)
        }
    }

    private var confirmTitle: LocalizedStringKey {
        let name = candidate.map { isaCloudCircleContactName($0) } ?? ""
        return "Invite \(name) to \(circle.name)?"
    }

    private func invite(_ contact: MLContact) {
        inviting = true
        account.isaCloudInviteContact(contact.contactJid, toCircle: circle.circleId) { _, failure in
            inviting = false
            if let failure = failure {
                inviteError = failure
            } else {
                dismiss()
            }
        }
    }

    var body: some View {
        List {
            Section {
                if filtered.isEmpty {
                    Text("No contacts to add.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
                ForEach(filtered, id: \.contactJid) { contact in
                    let sameDomain = isSameDomain(contact)
                    Button {
                        candidate = contact
                    } label: {
                        //isaCloud: name and address of the contact, and the account it belongs to when more than one is enabled (same look as the contacts list)
                        ContactEntry(contact: contact)
                            .showingAccount(of: contact)
                            .showingFooter(sameDomain ? nil : AnyView(
                                Text("Only accounts of \(ownHost)")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            ))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!sameDomain || inviting)
                }
            }
            //isaCloud: the invite question is an alert (readable, with the address of the contact), not a small dialog
            .alert(confirmTitle, isPresented: Binding(get: { candidate != nil }, set: { if !$0 { candidate = nil } })) {
                Button("Invite") {
                    if let contact = candidate {
                        candidate = nil
                        invite(contact)
                    }
                }
                Button("Cancel", role: .cancel) {
                    candidate = nil
                }
            } message: {
                Text("\(candidate?.contactJid ?? "")\n\nThey get the invite and join when they tap Join.")
            }
        }
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always))
        .navigationTitle(Text("Add to \(circle.name)"))
        .navigationBarTitleDisplayMode(.inline)
        .alert("Could not invite", isPresented: Binding(get: { inviteError != nil }, set: { if !$0 { inviteError = nil } })) {
            Button("OK", role: .cancel) { inviteError = nil }
        } message: {
            Text(inviteError ?? "")
        }
    }
}
